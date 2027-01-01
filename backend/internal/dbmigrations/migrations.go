package dbmigrations

import (
	"context"
	"database/sql"
	"embed"

	"github.com/pressly/goose/v3"
)

// Files contains the SQL migrations that are shipped with the migration binary.
//
//go:embed *.sql
var Files embed.FS

func Up(ctx context.Context, db *sql.DB) error {
	if err := goose.SetDialect("postgres"); err != nil {
		return err
	}
	goose.SetBaseFS(Files)
	return goose.UpContext(ctx, db, ".")
}
