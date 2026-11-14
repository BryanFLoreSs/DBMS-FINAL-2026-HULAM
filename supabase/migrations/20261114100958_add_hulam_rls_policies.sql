
-- ============================================================
-- HULAM: Supabase Auth Integration and Resident RLS Security
-- Work in Progress - Not yet deployed or tested
-- ============================================================


-- ============================================================
-- Connect HULAM Accounts to Supabase Auth
-- ============================================================

ALTER TABLE public.user_accounts
ADD COLUMN auth_user_id uuid
UNIQUE REFERENCES auth.users(id);

-- Supabase Auth will manage passwords
ALTER TABLE public.user_accounts
DROP COLUMN password_hash;


-- ============================================================
-- Enable Row-Level Security
-- ============================================================

ALTER TABLE public.user_accounts
ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.equipment_listings
ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.equipment_requests
ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.equipment_transactions
ENABLE ROW LEVEL SECURITY;


-- ============================================================
-- Automatically Create Resident Profiles
-- ============================================================

CREATE OR REPLACE FUNCTION public.handle_new_hulam_user()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
    INSERT INTO public.user_accounts (
        auth_user_id,
        full_name,
        email,
        account_role,
        account_status
    )
    VALUES (
        NEW.id,
        COALESCE(
            NULLIF(btrim(NEW.raw_user_meta_data ->> 'full_name'), ''),
            'New Resident'
        ),
        NEW.email,
        'resident',
        'active'
    );

    RETURN NEW;
END;
$$;

CREATE TRIGGER on_hulam_auth_user_created
AFTER INSERT ON auth.users
FOR EACH ROW
EXECUTE FUNCTION public.handle_new_hulam_user();


-- ============================================================
-- Resident Account RLS Policies
-- ============================================================

-- Residents can view their own accounts
CREATE POLICY "Residents can view their own account"
ON public.user_accounts
FOR SELECT
TO authenticated
USING (
    auth_user_id = (SELECT auth.uid())
);

-- Active residents can update their own accounts
CREATE POLICY "Residents can update their own account"
ON public.user_accounts
FOR UPDATE
TO authenticated
USING (
    auth_user_id = (SELECT auth.uid())
    AND account_role = 'resident'
    AND account_status = 'active'
)
WITH CHECK (
    auth_user_id = (SELECT auth.uid())
    AND account_role = 'resident'
    AND account_status = 'active'
);


-- ============================================================
-- Resident Equipment Listing RLS Policies
-- ============================================================

-- Residents can view active equipment listings
CREATE POLICY "Residents can view active equipment"
ON public.equipment_listings
FOR SELECT
TO authenticated
USING (
    listing_status = 'active'
);

-- Residents can view their own listings
CREATE POLICY "Residents can view their own listings"
ON public.equipment_listings
FOR SELECT
TO authenticated
USING (
    owner_id IN (
        SELECT user_id
        FROM public.user_accounts
        WHERE auth_user_id = (SELECT auth.uid())
    )
);

-- Active residents can create their own listings
CREATE POLICY "Residents can create their own listings"
ON public.equipment_listings
FOR INSERT
TO authenticated
WITH CHECK (
    owner_id IN (
        SELECT user_id
        FROM public.user_accounts
        WHERE auth_user_id = (SELECT auth.uid())
          AND account_role = 'resident'
          AND account_status = 'active'
    )
    AND listing_status = 'active'
);

-- Active residents can update their own listings
CREATE POLICY "Residents can update their own listings"
ON public.equipment_listings
FOR UPDATE
TO authenticated
USING (
    owner_id IN (
        SELECT user_id
        FROM public.user_accounts
        WHERE auth_user_id = (SELECT auth.uid())
          AND account_role = 'resident'
          AND account_status = 'active'
    )
)
WITH CHECK (
    owner_id IN (
        SELECT user_id
        FROM public.user_accounts
        WHERE auth_user_id = (SELECT auth.uid())
          AND account_role = 'resident'
          AND account_status = 'active'
    )
);


-- ============================================================
-- Resident Equipment Request RLS Policies
-- ============================================================

-- Residents can view requests they submitted
CREATE POLICY "Residents can view their own requests"
ON public.equipment_requests
FOR SELECT
TO authenticated
USING (
    requester_id IN (
        SELECT user_id
        FROM public.user_accounts
        WHERE auth_user_id = (SELECT auth.uid())
    )
);

-- Equipment owners can view requests for their listings
CREATE POLICY "Owners can view requests for their equipment"
ON public.equipment_requests
FOR SELECT
TO authenticated
USING (
    listing_id IN (
        SELECT listing_id
        FROM public.equipment_listings
        WHERE owner_id IN (
            SELECT user_id
            FROM public.user_accounts
            WHERE auth_user_id = (SELECT auth.uid())
        )
    )
);

-- Active residents can create their own pending requests
CREATE POLICY "Residents can create their own requests"
ON public.equipment_requests
FOR INSERT
TO authenticated
WITH CHECK (
    requester_id IN (
        SELECT user_id
        FROM public.user_accounts
        WHERE auth_user_id = (SELECT auth.uid())
          AND account_role = 'resident'
          AND account_status = 'active'
    )
    AND request_status = 'pending'
);


-- ============================================================
-- Resident Equipment Transaction RLS Policies
-- ============================================================

-- Requesters and equipment owners can view related transactions
CREATE POLICY "Residents can view their related transactions"
ON public.equipment_transactions
FOR SELECT
TO authenticated
USING (
    EXISTS (
        SELECT 1
        FROM public.equipment_requests AS r
        JOIN public.equipment_listings AS l
            ON l.listing_id = r.listing_id
        JOIN public.user_accounts AS u
            ON u.auth_user_id = (SELECT auth.uid())
        WHERE r.request_id = equipment_transactions.request_id
          AND (
              r.requester_id = u.user_id
              OR l.owner_id = u.user_id
          )
    )
);


-- ============================================================
-- Restrict UPDATE Permissions
-- ============================================================

-- Residents can update only their full name
REVOKE UPDATE ON public.user_accounts
FROM authenticated;

GRANT UPDATE (full_name)
ON public.user_accounts
TO authenticated;


-- Residents can update permitted listing details only
REVOKE UPDATE ON public.equipment_listings
FROM authenticated;

GRANT UPDATE (
    item_name,
    description,
    offer_type,
    listing_status
)
ON public.equipment_listings
TO authenticated;


-- No direct request updates for residents
REVOKE UPDATE ON public.equipment_requests
FROM authenticated;

-- No direct transaction updates for residents
REVOKE UPDATE ON public.equipment_transactions
FROM authenticated;


-- ============================================================
-- Grant SELECT Permissions
-- ============================================================

-- Authenticated users can read records allowed by RLS
GRANT SELECT ON
    public.user_accounts,
    public.equipment_listings,
    public.equipment_requests,
    public.equipment_transactions
TO authenticated;


-- ============================================================
-- Restrict INSERT Permissions
-- ============================================================

-- Remove table-wide INSERT permissions
REVOKE INSERT ON public.equipment_listings
FROM authenticated;

REVOKE INSERT ON public.equipment_requests
FROM authenticated;


-- Residents can create equipment listings
-- including category and rental information
-- Listing status uses the database default: active
GRANT INSERT (
    owner_id,
    category_id,
    item_name,
    description,
    offer_type,
    rental_rate,
    rate_unit
)
ON public.equipment_listings
TO authenticated;


-- Residents can submit equipment requests
-- Request status uses the database default: pending
GRANT INSERT (
    requester_id,
    listing_id,
    request_type,
    requested_start_date,
    requested_end_date
)
ON public.equipment_requests
TO authenticated;

