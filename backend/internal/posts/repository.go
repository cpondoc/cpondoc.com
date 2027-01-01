package posts

import (
	"context"
	"database/sql"
	"errors"
)

var ErrNotFound = errors.New("post not found")

type Summary struct {
	Slug    string `json:"slug"`
	Title   string `json:"title"`
	Date    string `json:"date"`
	Excerpt string `json:"excerpt,omitempty"`
}

type Post struct {
	Summary
	ContentMarkdown string `json:"content_markdown"`
}

type Repository struct {
	db *sql.DB
}

func NewRepository(db *sql.DB) *Repository {
	return &Repository{db: db}
}

func (repository *Repository) ListPublished(ctx context.Context) ([]Summary, error) {
	rows, err := repository.db.QueryContext(ctx, `
		SELECT slug, title, published_at::text, COALESCE(excerpt, '')
		FROM posts
		WHERE status = 'published' AND published_at <= CURRENT_DATE
		ORDER BY published_at DESC, slug ASC
	`)
	if err != nil {
		return nil, err
	}
	defer rows.Close()

	result := make([]Summary, 0)
	for rows.Next() {
		var post Summary
		if err := rows.Scan(&post.Slug, &post.Title, &post.Date, &post.Excerpt); err != nil {
			return nil, err
		}
		result = append(result, post)
	}
	if err := rows.Err(); err != nil {
		return nil, err
	}

	return result, nil
}

func (repository *Repository) GetPublished(ctx context.Context, slug string) (Post, error) {
	var post Post
	err := repository.db.QueryRowContext(ctx, `
		SELECT slug, title, published_at::text, COALESCE(excerpt, ''), body_markdown
		FROM posts
		WHERE slug = $1 AND status = 'published' AND published_at <= CURRENT_DATE
	`, slug).Scan(
		&post.Slug,
		&post.Title,
		&post.Date,
		&post.Excerpt,
		&post.ContentMarkdown,
	)
	if errors.Is(err, sql.ErrNoRows) {
		return Post{}, ErrNotFound
	}
	if err != nil {
		return Post{}, err
	}

	return post, nil
}
