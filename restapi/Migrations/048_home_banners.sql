CREATE TABLE IF NOT EXISTS home_banner (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    copy jsonb NOT NULL,
    target_path text,
    image_url text NOT NULL,
    surface text NOT NULL CHECK (surface IN ('both', 'app', 'web')),
    theme text NOT NULL CHECK (theme IN ('ocean', 'violet', 'forest')),
    sort_order integer NOT NULL DEFAULT 0 CHECK (sort_order BETWEEN 0 AND 9999),
    is_enabled boolean NOT NULL DEFAULT false,
    starts_at timestamptz,
    ends_at timestamptz,
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now(),
    CHECK (starts_at IS NULL OR ends_at IS NULL OR starts_at < ends_at)
);

CREATE INDEX IF NOT EXISTS home_banner_display_idx ON home_banner (sort_order, created_at, id) WHERE is_enabled;
CREATE UNIQUE INDEX IF NOT EXISTS home_banner_image_idx ON home_banner (image_url);

DO $$
BEGIN
    IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'damumu_app') THEN
        GRANT SELECT, INSERT, UPDATE ON home_banner TO damumu_app;
    END IF;
END $$;
