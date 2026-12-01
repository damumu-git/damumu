BEGIN;

-- Suggested ages are optional. A missing bound means that side is unrestricted.
ALTER TABLE event ALTER COLUMN min_age DROP NOT NULL;
ALTER TABLE event ALTER COLUMN min_age DROP DEFAULT;

-- Open-ended costs (for example KRW 50,000+) have no upper bound and no
-- misleading exact price_amount. Existing exact amounts remain unchanged.
ALTER TABLE event ALTER COLUMN price_max DROP NOT NULL;
ALTER TABLE event ALTER COLUMN price_amount DROP NOT NULL;

UPDATE event
SET min_age = NULL
WHERE min_age = 14 AND max_age IS NULL;

ALTER TABLE event DROP CONSTRAINT IF EXISTS event_age_range_valid;
ALTER TABLE event ADD CONSTRAINT event_age_range_valid CHECK (
    (min_age IS NULL OR min_age BETWEEN 14 AND 120)
    AND (max_age IS NULL OR max_age BETWEEN 14 AND 120)
    AND (min_age IS NULL OR max_age IS NULL OR max_age >= min_age)
);

ALTER TABLE event DROP CONSTRAINT IF EXISTS event_price_range_valid;
ALTER TABLE event ADD CONSTRAINT event_price_range_valid CHECK (
    price_min >= 0 AND (price_max IS NULL OR price_max >= price_min)
);

COMMIT;
