package main

import (
	"context"
	"log"
	"os"
	"time"

	"github.com/cpondoc/cpondoc.com/backend/internal/database"
	"github.com/cpondoc/cpondoc.com/backend/internal/dbmigrations"
)

func main() {
	ctx, cancel := context.WithTimeout(context.Background(), 2*time.Minute)
	defer cancel()

	db, err := database.Open(ctx, os.Getenv("DATABASE_URL"))
	if err != nil {
		log.Fatalf("connect to database: %v", err)
	}
	defer db.Close()

	if err := dbmigrations.Up(ctx, db); err != nil {
		log.Fatalf("apply database migrations: %v", err)
	}
	log.Print("database migrations applied")
}
