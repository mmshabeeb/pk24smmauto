-- PK24 SMM Auto - Core PostgreSQL Schema (v1.0)
-- Safe to run repeatedly (IF NOT EXISTS)

CREATE EXTENSION IF NOT EXISTS "pgcrypto";
CREATE EXTENSION IF NOT EXISTS "pg_trgm";

-- 1. Users (internal team auth & RBAC)
CREATE TABLE IF NOT EXISTS users (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  name VARCHAR(120) NOT NULL,
  email VARCHAR(255) NOT NULL UNIQUE,
  password_hash TEXT NOT NULL,
  role VARCHAR(20) NOT NULL DEFAULT 'editor' CHECK (role IN ('admin', 'editor')),
  is_active BOOLEAN NOT NULL DEFAULT TRUE,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- 2. Monitored News Sources
CREATE TABLE IF NOT EXISTS sources (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  group_name VARCHAR(120) NOT NULL DEFAULT 'General',
  name VARCHAR(160) NOT NULL,
  platform VARCHAR(20) NOT NULL CHECK (platform IN ('website', 'instagram', 'facebook')),
  source_mode VARCHAR(20) NOT NULL DEFAULT 'rss' CHECK (source_mode IN ('rss', 'html', 'sitemap', 'meta_api')),
  url TEXT NOT NULL,
  config_json JSONB NOT NULL DEFAULT '{}'::jsonb,
  is_active BOOLEAN NOT NULL DEFAULT TRUE,
  last_fetched_at TIMESTAMPTZ,
  last_error TEXT,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_sources_active ON sources(is_active, platform);

-- 3. Background Jobs (Refresh, Rewrite/Poster pipeline, Publish)
CREATE TABLE IF NOT EXISTS jobs (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  job_type VARCHAR(40) NOT NULL CHECK (job_type IN ('feed_refresh', 'article_pipeline', 'poster_regen', 'publish')),
  status VARCHAR(20) NOT NULL DEFAULT 'queued' CHECK (status IN ('queued', 'running', 'completed', 'partial', 'failed')),
  total_items INT NOT NULL DEFAULT 0,
  processed_items INT NOT NULL DEFAULT 0,
  failed_items INT NOT NULL DEFAULT 0,
  meta_json JSONB NOT NULL DEFAULT '{}'::jsonb,
  error_message TEXT,
  created_by UUID REFERENCES users(id) ON DELETE SET NULL,
  started_at TIMESTAMPTZ,
  finished_at TIMESTAMPTZ,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_jobs_type_status ON jobs(job_type, status, created_at DESC);

-- 4. Raw Aggregated Articles (awaiting triage)
CREATE TABLE IF NOT EXISTS raw_articles (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  source_id UUID NOT NULL REFERENCES sources(id) ON DELETE CASCADE,
  external_id TEXT,
  title TEXT NOT NULL,
  body_text TEXT NOT NULL DEFAULT '',
  media_url TEXT,
  stored_thumb_url TEXT,
  source_url TEXT NOT NULL,
  content_hash CHAR(64) NOT NULL UNIQUE,
  title_hash CHAR(64),
  published_at TIMESTAMPTZ,
  status VARCHAR(20) NOT NULL DEFAULT 'pending' CHECK (status IN ('pending', 'approved', 'rejected')),
  reviewed_by UUID REFERENCES users(id) ON DELETE SET NULL,
  reviewed_at TIMESTAMPTZ,
  fetched_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_raw_articles_status_fetched ON raw_articles(status, fetched_at DESC);
CREATE INDEX IF NOT EXISTS idx_raw_articles_source ON raw_articles(source_id, fetched_at DESC);
CREATE INDEX IF NOT EXISTS idx_raw_articles_title_trgm ON raw_articles USING GIN (title gin_trgm_ops);

-- 5. Poster Templates (Layer 2 deterministic HTML/CSS layouts)
CREATE TABLE IF NOT EXISTS poster_templates (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  name VARCHAR(120) NOT NULL,
  aspect_ratio VARCHAR(10) NOT NULL CHECK (aspect_ratio IN ('4:5', '1:1')),
  html_template_key VARCHAR(80) NOT NULL UNIQUE,
  width INT NOT NULL DEFAULT 1080,
  height INT NOT NULL DEFAULT 1350,
  config_json JSONB NOT NULL DEFAULT '{}'::jsonb,
  is_default BOOLEAN NOT NULL DEFAULT FALSE,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- 6. Generated Posts (AI rewrite + Layer 1 BG + Layer 2 final poster)
CREATE TABLE IF NOT EXISTS generated_posts (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  raw_article_id UUID NOT NULL REFERENCES raw_articles(id) ON DELETE CASCADE,
  ai_provider VARCHAR(30) NOT NULL DEFAULT 'mock',
  ai_model VARCHAR(100),
  image_provider VARCHAR(30) NOT NULL DEFAULT 'mock',
  category_badge VARCHAR(60) DEFAULT 'BREAKING',
  poster_headline TEXT,
  poster_subheadline TEXT,
  detailed_description TEXT,
  social_caption TEXT,
  x_post_text VARCHAR(320),
  hashtags TEXT[] NOT NULL DEFAULT '{}',
  image_prompt TEXT,
  bg_image_url TEXT,
  final_poster_url TEXT,
  layout_json JSONB,
  template_id UUID REFERENCES poster_templates(id) ON DELETE SET NULL,
  version INT NOT NULL DEFAULT 1,
  status VARCHAR(25) NOT NULL DEFAULT 'generating'
    CHECK (status IN ('generating', 'rewriting', 'imaging', 'rendering', 'ready', 'published', 'failed')),
  error_message TEXT,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_generated_posts_article ON generated_posts(raw_article_id);
CREATE INDEX IF NOT EXISTS idx_generated_posts_status ON generated_posts(status, created_at DESC);

-- 7. Social Accounts (encrypted OAuth/API tokens)
CREATE TABLE IF NOT EXISTS social_accounts (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  platform VARCHAR(20) NOT NULL CHECK (platform IN ('instagram', 'facebook', 'x', 'threads')),
  account_name VARCHAR(120) NOT NULL,
  remote_account_id VARCHAR(160) NOT NULL,
  access_token_enc TEXT NOT NULL,
  token_expires_at TIMESTAMPTZ,
  is_active BOOLEAN NOT NULL DEFAULT TRUE,
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  UNIQUE (platform, remote_account_id)
);

-- 8. Per-Platform Publish Logs
CREATE TABLE IF NOT EXISTS publish_logs (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  generated_post_id UUID NOT NULL REFERENCES generated_posts(id) ON DELETE CASCADE,
  social_account_id UUID REFERENCES social_accounts(id) ON DELETE SET NULL,
  platform VARCHAR(20) NOT NULL CHECK (platform IN ('instagram', 'facebook', 'x', 'threads')),
  remote_post_id VARCHAR(160),
  remote_url TEXT,
  status VARCHAR(20) NOT NULL DEFAULT 'queued' CHECK (status IN ('queued', 'publishing', 'published', 'failed')),
  attempts INT NOT NULL DEFAULT 0,
  error_message TEXT,
  published_at TIMESTAMPTZ,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_publish_logs_post ON publish_logs(generated_post_id, platform);

-- 9. Global Brand Settings (single-row config with key='default')
CREATE TABLE IF NOT EXISTS brand_settings (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  key VARCHAR(40) NOT NULL UNIQUE DEFAULT 'default',
  brand_name VARCHAR(120) NOT NULL DEFAULT 'PK24 News',
  logo_url TEXT,
  primary_color VARCHAR(20) NOT NULL DEFAULT '#0B132B',
  accent_color VARCHAR(20) NOT NULL DEFAULT '#E11D48',
  default_rewrite_provider VARCHAR(30) NOT NULL DEFAULT 'mock'
    CHECK (default_rewrite_provider IN ('mock', 'gemini', 'openai', 'anthropic')),
  default_image_provider VARCHAR(30) NOT NULL DEFAULT 'mock'
    CHECK (default_image_provider IN ('mock', 'gemini', 'openai')),
  rewrite_system_prompt TEXT NOT NULL DEFAULT 'You are a senior digital news editor for PK24 News. Rewrite the provided story in clear, factual, engaging Malayalam (or match the requested language) with zero plagiarism. Keep headlines punchy and mobile-friendly. Never invent facts not present in the source.',
  few_shot_examples_json JSONB NOT NULL DEFAULT '[]'::jsonb,
  default_template_id UUID REFERENCES poster_templates(id) ON DELETE SET NULL,
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
