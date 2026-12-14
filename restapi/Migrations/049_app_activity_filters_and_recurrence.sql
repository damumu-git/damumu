BEGIN;

ALTER TABLE event_recurrence DROP CONSTRAINT IF EXISTS event_recurrence_frequency_check;
ALTER TABLE event_recurrence ADD CONSTRAINT event_recurrence_frequency_check
    CHECK (frequency IN ('daily','weekly','biweekly','monthly','custom'));
ALTER TABLE event_recurrence ADD COLUMN IF NOT EXISTS occurrence_starts_at timestamptz[];

CREATE TABLE IF NOT EXISTS my_activity_filter (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    state text NOT NULL CHECK (state IN ('upcoming','feedback','history','ended','cancelled','recurring')),
    scope text NOT NULL CHECK (scope IN ('both','joined','hosted')),
    name_zh text NOT NULL,
    name_ko text NOT NULL,
    name_en text NOT NULL,
    sort_order integer NOT NULL CHECK (sort_order BETWEEN 0 AND 9999),
    is_enabled boolean NOT NULL DEFAULT true,
    UNIQUE(state, scope),
    CHECK (state <> 'feedback' OR scope = 'joined')
);

INSERT INTO my_activity_filter (id,state,scope,name_zh,name_ko,name_en,sort_order) VALUES
    ('bbfa77bc-db5c-4e86-b1c1-368b7d800001','upcoming','both','进行中','진행 중','Current',10),
    ('bbfa77bc-db5c-4e86-b1c1-368b7d800002','feedback','joined','待评价','평가 대기','To review',20),
    ('bbfa77bc-db5c-4e86-b1c1-368b7d800003','history','both','历史','지난 활동','History',30)
ON CONFLICT DO NOTHING;

DO $$ BEGIN
    IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'damumu_app') THEN
        GRANT SELECT,INSERT,UPDATE,DELETE ON my_activity_filter TO damumu_app;
    END IF;
END $$;

COMMIT;
