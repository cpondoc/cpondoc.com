package main

import (
	"context"
	"crypto/rand"
	"database/sql"
	"encoding/base64"
	"errors"
	"fmt"
	"log"
	"net"
	"net/url"
	"os"
	"time"

	"github.com/aws/aws-sdk-go-v2/aws"
	awsconfig "github.com/aws/aws-sdk-go-v2/config"
	"github.com/aws/aws-sdk-go-v2/service/secretsmanager"
	"github.com/cpondoc/cpondoc.com/backend/internal/database"
)

func main() {
	ctx, cancel := context.WithTimeout(context.Background(), 2*time.Minute)
	defer cancel()

	master := databaseCredentials{
		host:     requiredEnv("MASTER_DB_HOST"),
		port:     requiredEnv("MASTER_DB_PORT"),
		database: requiredEnv("MASTER_DB_NAME"),
		username: requiredEnv("MASTER_DB_USERNAME"),
		password: requiredEnv("MASTER_DB_PASSWORD"),
	}

	masterDB, err := database.Open(ctx, master.connectionURL())
	if err != nil {
		log.Fatalf("connect to PostgreSQL: %v", err)
	}
	defer masterDB.Close()

	awsCfg, err := awsconfig.LoadDefaultConfig(ctx)
	if err != nil {
		log.Fatalf("load AWS task credentials: %v", err)
	}
	secrets := secretsmanager.NewFromConfig(awsCfg)

	for _, account := range []databaseAccount{
		{role: "blog_api", secretARN: requiredEnv("BLOG_API_SECRET_ARN")},
		{role: "blog_migrator", secretARN: requiredEnv("BLOG_MIGRATOR_SECRET_ARN")},
	} {
		password, shouldStore, err := loadOrGeneratePassword(ctx, secrets, account.secretARN, account.role, master)
		if err != nil {
			log.Fatalf("prepare credentials for %s: %v", account.role, err)
		}

		if err := setLoginPassword(ctx, masterDB, account.role, password); err != nil {
			log.Fatalf("configure database role %s: %v", account.role, err)
		}
		if shouldStore {
			if err := storeDatabaseURL(ctx, secrets, account.secretARN, account.role, password, master); err != nil {
				log.Fatalf("store credentials for %s: %v", account.role, err)
			}
		}
	}

	if err := grantDatabaseAccess(ctx, masterDB, master.database); err != nil {
		log.Fatalf("grant database access: %v", err)
	}

	log.Print("database application and migration accounts are ready")
}

type databaseCredentials struct {
	host     string
	port     string
	database string
	username string
	password string
}

func (credentials databaseCredentials) connectionURL() string {
	connectionURL := url.URL{
		Scheme: "postgres",
		User:   url.UserPassword(credentials.username, credentials.password),
		Host:   net.JoinHostPort(credentials.host, credentials.port),
		Path:   "/" + credentials.database,
	}
	query := connectionURL.Query()
	query.Set("sslmode", "verify-full")
	connectionURL.RawQuery = query.Encode()
	return connectionURL.String()
}

type databaseAccount struct {
	role      string
	secretARN string
}

func loadOrGeneratePassword(
	ctx context.Context,
	secrets *secretsmanager.Client,
	secretARN string,
	role string,
	master databaseCredentials,
) (string, bool, error) {
	description, err := secrets.DescribeSecret(ctx, &secretsmanager.DescribeSecretInput{
		SecretId: aws.String(secretARN),
	})
	if err != nil {
		return "", false, err
	}

	for versionID, stages := range description.VersionIdsToStages {
		for _, stage := range stages {
			if stage != "AWSCURRENT" {
				continue
			}

			secret, err := secrets.GetSecretValue(ctx, &secretsmanager.GetSecretValueInput{
				SecretId:  aws.String(secretARN),
				VersionId: aws.String(versionID),
			})
			if err != nil {
				return "", false, err
			}
			if secret.SecretString == nil {
				return "", false, errors.New("current secret has no string value")
			}

			parsed, err := url.Parse(*secret.SecretString)
			if err != nil {
				return "", false, fmt.Errorf("parse current database URL: %w", err)
			}
			if parsed.User == nil {
				return "", false, fmt.Errorf("current secret has no username for role %s", role)
			}
			username := parsed.User.Username()
			password, ok := parsed.User.Password()
			if username != role || !ok || password == "" {
				return "", false, fmt.Errorf("current secret is not a valid URL for role %s", role)
			}
			if parsed.Hostname() != master.host || parsed.Port() != master.port || parsed.Path != "/"+master.database || parsed.Query().Get("sslmode") != "verify-full" {
				return "", false, fmt.Errorf("current secret does not target the configured database for role %s", role)
			}
			return password, false, nil
		}
	}

	passwordBytes := make([]byte, 32)
	if _, err := rand.Read(passwordBytes); err != nil {
		return "", false, err
	}
	return base64.RawURLEncoding.EncodeToString(passwordBytes), true, nil
}

func setLoginPassword(ctx context.Context, db *sql.DB, role string, password string) error {
	var exists bool
	if err := db.QueryRowContext(ctx, `
		SELECT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = $1)
	`, role).Scan(&exists); err != nil {
		return err
	}

	format := "CREATE ROLE %I WITH LOGIN PASSWORD %L NOSUPERUSER NOCREATEDB NOCREATEROLE NOREPLICATION"
	if exists {
		format = "ALTER ROLE %I WITH LOGIN PASSWORD %L NOSUPERUSER NOCREATEDB NOCREATEROLE NOREPLICATION"
	}

	var statement string
	if err := db.QueryRowContext(ctx, `SELECT format($1, $2, $3)`, format, role, password).Scan(&statement); err != nil {
		return err
	}
	_, err := db.ExecContext(ctx, statement)
	return err
}

func grantDatabaseAccess(ctx context.Context, db *sql.DB, databaseName string) error {
	for _, role := range []string{"blog_api", "blog_migrator"} {
		var statement string
		if err := db.QueryRowContext(ctx, `
			SELECT format('GRANT CONNECT ON DATABASE %I TO %I', $1, $2)
		`, databaseName, role).Scan(&statement); err != nil {
			return err
		}
		if _, err := db.ExecContext(ctx, statement); err != nil {
			return err
		}
	}

	grants := []string{
		"GRANT USAGE ON SCHEMA public TO blog_api",
		"GRANT USAGE, CREATE ON SCHEMA public TO blog_migrator",
		"GRANT SELECT ON ALL TABLES IN SCHEMA public TO blog_api",
	}
	for _, statement := range grants {
		if _, err := db.ExecContext(ctx, statement); err != nil {
			return err
		}
	}
	return nil
}

func storeDatabaseURL(
	ctx context.Context,
	secrets *secretsmanager.Client,
	secretARN string,
	role string,
	password string,
	master databaseCredentials,
) error {
	databaseURL := (databaseCredentials{
		host:     master.host,
		port:     master.port,
		database: master.database,
		username: role,
		password: password,
	}).connectionURL()

	_, err := secrets.PutSecretValue(ctx, &secretsmanager.PutSecretValueInput{
		SecretId:     aws.String(secretARN),
		SecretString: aws.String(databaseURL),
	})
	return err
}

func requiredEnv(name string) string {
	value := os.Getenv(name)
	if value == "" {
		log.Fatalf("%s is required", name)
	}
	return value
}
