BEGIN;

CREATE SCHEMA IF NOT EXISTS extensions;
CREATE EXTENSION IF NOT EXISTS btree_gist WITH SCHEMA extensions;
SET LOCAL search_path = public, extensions;

CREATE TABLE user_accounts (
    user_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    full_name text NOT NULL CHECK (btrim(full_name) <> ''),
    email text NOT NULL CHECK (email = btrim(email) AND email <> ''),
    password_hash text NOT NULL CHECK (btrim(password_hash) <> ''),
    account_role text NOT NULL DEFAULT 'resident'
        CHECK (account_role IN ('resident', 'administrator')),
    account_status text NOT NULL DEFAULT 'active'
        CHECK (account_status IN ('active', 'inactive')),
    registered_at timestamptz NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE UNIQUE INDEX user_accounts_email_unique ON user_accounts (lower(email));

CREATE TABLE equipment_categories (
    category_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    category_name text NOT NULL CHECK (btrim(category_name) <> ''),
    description text,
    category_status text NOT NULL DEFAULT 'active'
        CHECK (category_status IN ('active', 'inactive'))
);

CREATE UNIQUE INDEX equipment_categories_name_unique
    ON equipment_categories (lower(btrim(category_name)));

CREATE TABLE equipment_listings (
    listing_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    owner_id bigint NOT NULL REFERENCES user_accounts (user_id),
    category_id bigint REFERENCES equipment_categories (category_id),
    item_name text NOT NULL CHECK (btrim(item_name) <> ''),
    description text NOT NULL CHECK (btrim(description) <> ''),
    offer_type text NOT NULL CHECK (offer_type IN ('borrow', 'rent', 'both')),
    rental_rate numeric(12, 2),
    rate_unit text,
    listing_status text NOT NULL DEFAULT 'active'
        CHECK (listing_status IN ('active', 'inactive')),
    posted_at timestamptz NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT listing_rental_terms CHECK (
        (offer_type = 'borrow' AND rental_rate IS NULL AND rate_unit IS NULL)
        OR (offer_type IN ('rent', 'both') AND rental_rate IS NOT NULL
            AND rental_rate > 0 AND rental_rate <> 'NaN'::numeric
            AND rate_unit IS NOT NULL AND btrim(rate_unit) <> '')
    )
);

CREATE TABLE listing_photos (
    photo_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    listing_id bigint NOT NULL REFERENCES equipment_listings (listing_id) ON DELETE CASCADE,
    image_location text NOT NULL CHECK (btrim(image_location) <> ''),
    display_order integer NOT NULL CHECK (display_order >= 0),
    UNIQUE (listing_id, display_order) DEFERRABLE INITIALLY IMMEDIATE
);

CREATE TABLE equipment_availability (
    availability_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    listing_id bigint NOT NULL REFERENCES equipment_listings (listing_id) ON DELETE CASCADE,
    blocked_start_date date NOT NULL,
    blocked_end_date date NOT NULL,
    CHECK (isfinite(blocked_start_date) AND isfinite(blocked_end_date)
        AND blocked_start_date <= blocked_end_date)
);

CREATE TABLE equipment_requests (
    request_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    listing_id bigint NOT NULL REFERENCES equipment_listings (listing_id),
    requester_id bigint NOT NULL REFERENCES user_accounts (user_id),
    request_type text NOT NULL CHECK (request_type IN ('borrow', 'rent')),
    requested_start_date date NOT NULL,
    requested_end_date date NOT NULL,
    submitted_at timestamptz NOT NULL DEFAULT CURRENT_TIMESTAMP,
    request_status text NOT NULL DEFAULT 'pending'
        CHECK (request_status IN ('pending', 'approved', 'declined')),
    decided_at timestamptz,
    CHECK (isfinite(requested_start_date) AND isfinite(requested_end_date)
        AND requested_start_date <= requested_end_date),
    CHECK (
        (request_status = 'pending' AND decided_at IS NULL)
        OR (request_status IN ('approved', 'declined')
            AND decided_at IS NOT NULL AND decided_at >= submitted_at)
    ),
    UNIQUE (request_id, request_status, request_type)
);

CREATE TABLE equipment_transactions (
    transaction_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    request_id bigint NOT NULL UNIQUE,
    request_status text GENERATED ALWAYS AS ('approved'::text) STORED NOT NULL,
    request_type text NOT NULL,
    released_at timestamptz,
    return_due_at timestamptz NOT NULL,
    returned_at timestamptz,
    transaction_status text NOT NULL DEFAULT 'awaiting_release',
    agreed_rental_fee numeric(12, 2),
    FOREIGN KEY (request_id, request_status, request_type)
        REFERENCES equipment_requests (request_id, request_status, request_type),
    CHECK (
        (request_type = 'borrow' AND agreed_rental_fee IS NULL)
        OR (request_type = 'rent' AND agreed_rental_fee IS NOT NULL
            AND agreed_rental_fee > 0 AND agreed_rental_fee <> 'NaN'::numeric)
    ),
    CHECK (
        (transaction_status = 'awaiting_release' AND released_at IS NULL AND returned_at IS NULL)
        OR (transaction_status = 'released' AND released_at IS NOT NULL AND returned_at IS NULL)
        OR (transaction_status = 'returned' AND released_at IS NOT NULL
            AND returned_at IS NOT NULL AND returned_at >= released_at)
    )
);

CREATE TABLE listing_reviews (
    review_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    listing_id bigint NOT NULL REFERENCES equipment_listings (listing_id),
    administrator_id bigint NOT NULL REFERENCES user_accounts (user_id),
    review_outcome text NOT NULL CHECK (review_outcome IN ('approved', 'rejected')),
    notes text,
    reviewed_at timestamptz NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE INDEX equipment_listings_owner_idx ON equipment_listings (owner_id);
CREATE INDEX equipment_listings_category_idx ON equipment_listings (category_id);
CREATE INDEX equipment_availability_listing_idx ON equipment_availability (listing_id);
CREATE INDEX equipment_requests_listing_idx ON equipment_requests (listing_id);
CREATE INDEX equipment_requests_requester_idx ON equipment_requests (requester_id);
CREATE INDEX listing_reviews_listing_idx ON listing_reviews (listing_id);
CREATE INDEX listing_reviews_administrator_idx ON listing_reviews (administrator_id);

-- Both source tables feed this calendar so concurrent writes share the same
-- overlap constraints. A shared start or end date counts as occupied.
CREATE TABLE equipment_calendar (
    listing_id bigint NOT NULL REFERENCES equipment_listings (listing_id) ON DELETE CASCADE,
    occupied_dates daterange NOT NULL,
    request_id bigint UNIQUE REFERENCES equipment_requests (request_id) ON DELETE CASCADE,
    availability_id bigint UNIQUE
        REFERENCES equipment_availability (availability_id) ON DELETE CASCADE,
    is_reservation boolean GENERATED ALWAYS AS (request_id IS NOT NULL) STORED NOT NULL,
    CHECK ((request_id IS NULL) <> (availability_id IS NULL)),
    CONSTRAINT approved_reservations_do_not_overlap EXCLUDE USING gist (
        listing_id WITH =, occupied_dates WITH &&
    ) WHERE (is_reservation),
    CONSTRAINT reservations_do_not_overlap_owner_blocks EXCLUDE USING gist (
        listing_id WITH =, occupied_dates WITH &&, is_reservation WITH <>
    )
);

CREATE FUNCTION sync_request_calendar() RETURNS trigger
LANGUAGE plpgsql AS $$
DECLARE
    listing equipment_listings%ROWTYPE;
BEGIN
    IF TG_OP = 'UPDATE' THEN
        DELETE FROM equipment_calendar WHERE request_id = OLD.request_id;
    END IF;

    IF NEW.request_status IN ('pending', 'approved') THEN
        SELECT * INTO STRICT listing
        FROM equipment_listings
        WHERE listing_id = NEW.listing_id
        FOR SHARE;

        IF listing.listing_status <> 'active' OR listing.owner_id = NEW.requester_id
            OR listing.offer_type NOT IN ('both', NEW.request_type) THEN
            RAISE EXCEPTION 'Request is incompatible with listing %', NEW.listing_id
                USING ERRCODE = 'check_violation';
        END IF;
    END IF;

    IF NEW.request_status = 'approved' THEN
        INSERT INTO equipment_calendar (listing_id, occupied_dates, request_id)
        VALUES (
            NEW.listing_id,
            daterange(NEW.requested_start_date, NEW.requested_end_date, '[]'),
            NEW.request_id
        );
    END IF;

    RETURN NEW;
END;
$$;

CREATE TRIGGER sync_request_calendar
AFTER INSERT OR UPDATE OF listing_id, requester_id, request_type,
    requested_start_date, requested_end_date, request_status ON equipment_requests
FOR EACH ROW EXECUTE FUNCTION sync_request_calendar();

CREATE FUNCTION sync_owner_block_calendar() RETURNS trigger
LANGUAGE plpgsql AS $$
BEGIN
    IF TG_OP = 'UPDATE' THEN
        DELETE FROM equipment_calendar WHERE availability_id = OLD.availability_id;
    END IF;

    INSERT INTO equipment_calendar (listing_id, occupied_dates, availability_id)
    VALUES (
        NEW.listing_id,
        daterange(NEW.blocked_start_date, NEW.blocked_end_date, '[]'),
        NEW.availability_id
    );

    RETURN NEW;
END;
$$;

CREATE TRIGGER sync_owner_block_calendar
AFTER INSERT OR UPDATE OF listing_id, blocked_start_date, blocked_end_date ON equipment_availability
FOR EACH ROW EXECUTE FUNCTION sync_owner_block_calendar();

CREATE FUNCTION require_listing_review_administrator() RETURNS trigger
LANGUAGE plpgsql AS $$
BEGIN
    PERFORM 1 FROM user_accounts
    WHERE user_id = NEW.administrator_id AND account_role = 'administrator'
    FOR SHARE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Listing reviews require an administrator account'
            USING ERRCODE = 'check_violation';
    END IF;

    RETURN NEW;
END;
$$;

CREATE TRIGGER require_listing_review_administrator
BEFORE INSERT OR UPDATE OF administrator_id ON listing_reviews
FOR EACH ROW EXECUTE FUNCTION require_listing_review_administrator();

-- Keep the schema private to database maintenance until Auth and RLS policies are added.
ALTER TABLE public.user_accounts ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.equipment_categories ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.equipment_listings ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.listing_photos ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.equipment_availability ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.equipment_requests ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.equipment_transactions ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.listing_reviews ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.equipment_calendar ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON TABLE
    public.user_accounts,
    public.equipment_categories,
    public.equipment_listings,
    public.listing_photos,
    public.equipment_availability,
    public.equipment_requests,
    public.equipment_transactions,
    public.listing_reviews,
    public.equipment_calendar
FROM PUBLIC, anon, authenticated;

REVOKE EXECUTE ON FUNCTION
    public.sync_request_calendar(),
    public.sync_owner_block_calendar(),
    public.require_listing_review_administrator()
FROM PUBLIC, anon, authenticated;

COMMIT;
