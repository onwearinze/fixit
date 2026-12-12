ALTER TABLE private.user_engagement ADD COLUMN IF NOT EXISTS welcome_push_sent_at timestamptz;
