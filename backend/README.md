# Go API

The API requires `DATABASE_URL` to connect to PostgreSQL. Keep the value out of source control; the ECS task will receive it from Secrets Manager in the infrastructure integration step.

For local development, set `DATABASE_URL` to a PostgreSQL connection URL, then run the schema migrations and API separately:

```powershell
$env:DATABASE_URL = "postgres://user:password@localhost:5432/cpondoc?sslmode=disable"
go run ./cmd/migrate
go run ./cmd/api
```

Use TLS verification for the RDS connection URL in AWS, for example `sslmode=verify-full`.

## Post endpoints

- `GET /api/posts` returns published post summaries, newest first.
- `GET /api/posts/{slug}` returns one published post, including its Markdown body as `content_markdown`.

## Migrations

SQL migrations live in `internal/dbmigrations` and are embedded in the `/migrate` binary. The API does not apply migrations during startup; production deployment will run `/migrate` as a one-off ECS task before replacing the API service tasks.
