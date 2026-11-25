
-- ============================================================
-- HULAM: Authentication and Role-Based Database Security
-- Purpose: Control access to accounts, listings, requests, and reviews.
-- ============================================================


-- ============================================================
-- Supabase Authentication Account Linking
-- ============================================================

-- Reference: Link each HULAM profile to its Supabase Auth account.
-- ALTER TABLE public.user_accounts
-- ADD COLUMN auth_user_id uuid
-- UNIQUE REFERENCES auth.users(id);

-- Reference: Supabase Authentication manages user passwords.

-- ALTER TABLE public.user_accounts
-- DROP COLUMN password_hash;


-- ============================================================
-- Enable Row-Level Security on HULAM Tables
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
-- Automatically Create Profiles for New Residents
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
-- Resident Account Access
-- ============================================================

-- Reference: Users view their own account information.
-- Reference policy (not executed).
-- CREATE POLICY "Residents can view their own account"
-- ON public.user_accounts
-- FOR SELECT
-- TO authenticated
-- USING (
--     auth_user_id = (SELECT auth.uid())
-- );

-- Allow active residents to edit their own profile details.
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
-- Resident Equipment Listing Access
-- ============================================================

-- Allow active residents to browse active equipment listings.
CREATE POLICY "Residents can view active equipment"
ON public.equipment_listings
FOR SELECT
TO authenticated
USING (
    listing_status = 'active'
    AND EXISTS (
        SELECT 1
        FROM public.user_accounts AS u
        WHERE u.auth_user_id = (SELECT auth.uid())
          AND u.account_role = 'resident'
          AND u.account_status = 'active'
    )
);

-- Reference: Equipment owners view their own listings.
-- Reference policy (not executed).
-- CREATE POLICY "Residents can view their own listings"
-- ON public.equipment_listings
-- FOR SELECT
-- TO authenticated
-- USING (
--     owner_id IN (
--         SELECT user_id
--         FROM public.user_accounts
--         WHERE auth_user_id = (SELECT auth.uid())
--     )
-- );

-- Allow active residents to publish listings for their own equipment.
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

-- Reference: Equipment owners update their own listings.
-- Reference policy (not executed).
-- CREATE POLICY "Residents can update their own listings"
-- ON public.equipment_listings
-- FOR UPDATE
-- TO authenticated
-- USING (
--     owner_id IN (
--         SELECT user_id
--         FROM public.user_accounts
--         WHERE auth_user_id = (SELECT auth.uid())
--           AND account_role = 'resident'
--           AND account_status = 'active'
--     )
-- )
-- WITH CHECK (
--     owner_id IN (
--         SELECT user_id
--         FROM public.user_accounts
--         WHERE auth_user_id = (SELECT auth.uid())
--           AND account_role = 'resident'
--           AND account_status = 'active'
--     )
-- );


-- ============================================================
-- Resident Equipment Request Access
-- ============================================================

-- Reference: Requesters view the requests they submitted.
-- Reference policy (not executed).
-- CREATE POLICY "Residents can view their own requests"
-- ON public.equipment_requests
-- FOR SELECT
-- TO authenticated
-- USING (
--     requester_id IN (
--         SELECT user_id
--         FROM public.user_accounts
--         WHERE auth_user_id = (SELECT auth.uid())
--     )
-- );

-- Reference: Owners view requests involving their equipment.
-- Reference policy (not executed).
-- CREATE POLICY "Owners can view requests for their equipment"
-- ON public.equipment_requests
-- FOR SELECT
-- TO authenticated
-- USING (
--     listing_id IN (
--         SELECT listing_id
--         FROM public.equipment_listings
--         WHERE owner_id IN (
--             SELECT user_id
--             FROM public.user_accounts
--             WHERE auth_user_id = (SELECT auth.uid())
--         )
--     )
-- );

-- Allow active residents to submit pending equipment requests.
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
-- Equipment Transaction Visibility
-- ============================================================

-- Reference: Requesters and owners view their related transactions.
-- Reference policy (not executed).
-- CREATE POLICY "Residents can view their related transactions"
-- ON public.equipment_transactions
-- FOR SELECT
-- TO authenticated
-- USING (
--     EXISTS (
--         SELECT 1
--         FROM public.equipment_requests AS r
--         JOIN public.equipment_listings AS l
--             ON l.listing_id = r.listing_id
--         JOIN public.user_accounts AS u
--             ON u.auth_user_id = (SELECT auth.uid())
--         WHERE r.request_id = equipment_transactions.request_id
--           AND (
--               r.requester_id = u.user_id
--               OR l.owner_id = u.user_id
--           )
--     )
-- );


-- ============================================================
-- Limit Direct UPDATE Permissions
-- ============================================================

-- Allow authenticated residents to change their full name only.
REVOKE UPDATE ON public.user_accounts
FROM authenticated;

GRANT UPDATE (full_name)
ON public.user_accounts
TO authenticated;


-- Restrict listing edits to selected columns.
REVOKE UPDATE ON public.equipment_listings
FROM authenticated;

GRANT UPDATE (
    item_name,
    description,
    offer_type,
    listing_status,
    rental_rate
)
ON public.equipment_listings
TO authenticated;

-- Only the specified listing columns receive UPDATE privileges.




-- Prevent direct updates to equipment requests.
REVOKE UPDATE ON public.equipment_requests
FROM authenticated;

-- Prevent direct updates to equipment transactions.
REVOKE UPDATE ON public.equipment_transactions
FROM authenticated;


-- ============================================================
-- Grant SELECT Permissions for RLS-Protected Data
-- ============================================================

-- Allow authenticated users to read rows permitted by RLS.
GRANT SELECT ON
    public.user_accounts,
    public.equipment_listings,
    public.equipment_requests,
    public.equipment_transactions
TO authenticated;

-- RLS policies determine which account records are visible.



-- ============================================================
-- Limit Direct INSERT Permissions
-- ============================================================

-- Remove broad table-level INSERT privileges.
REVOKE INSERT ON public.equipment_listings
FROM authenticated;

REVOKE INSERT ON public.equipment_requests
FROM authenticated;


-- Allow residents to provide listing and rental details.
-- New listings receive the default active status.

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


-- Allow residents to submit equipment requests.
-- New requests receive the default pending status.
GRANT INSERT (
    requester_id,
    listing_id,
    request_type,
    requested_start_date,
    requested_end_date
)
ON public.equipment_requests
TO authenticated;


-- Reference: Verify whether the signed-in user is an active administrator.
-- The role-check function returns true only for active administrators.
-- Reference function and permissions (not executed).
-- -- ============================================================
-- Administrator Role Verification (Reference)
-- -- ============================================================

-- Check administrator role and account status.
-- Use the authenticated user ID for the role lookup.


-- CREATE OR REPLACE FUNCTION public.is_hulam_admin()
-- RETURNS boolean
-- LANGUAGE sql
-- STABLE
-- SECURITY DEFINER
-- SET search_path = ''
-- AS $$
--     SELECT EXISTS (
--         SELECT 1
--         FROM public.user_accounts
--         WHERE auth_user_id = (SELECT auth.uid())
--           AND account_role = 'administrator'
--           AND account_status = 'active'
--     );
-- $$;

-- Reference: Deny unrestricted function execution.
-- REVOKE ALL ON FUNCTION public.is_hulam_admin()
-- FROM PUBLIC;

-- REVOKE ALL ON FUNCTION public.is_hulam_admin()
-- FROM anon;

-- Reference: Allow signed-in users to run the role check.
-- GRANT EXECUTE ON FUNCTION public.is_hulam_admin()
-- TO authenticated;

-- ============================================================
-- Administrator Account Monitoring
-- ============================================================

-- Reference: Administrators view account records.
-- Reference policy (not executed).
-- CREATE POLICY "Administrators can view all accounts"
-- ON public.user_accounts
-- FOR SELECT
-- TO authenticated
-- USING (
--     (SELECT public.is_active_hulam_administrator())
-- );





-- ============================================================
-- Administrator Account Status Permissions
-- ============================================================

-- Account status changes are handled through a secure function.



-- Reference policy for direct account updates (not executed).
-- CREATE POLICY "Administrators can manage account status"
-- ON public.user_accounts
-- FOR UPDATE
-- TO authenticated
-- USING (
--     (SELECT public.is_active_hulam_administrator())
-- )
-- WITH CHECK (
--     (SELECT public.is_active_hulam_administrator())
-- );

-- Direct account status editing is not granted.
-- Use the secure function for administrator status changes.

-- GRANT UPDATE (account_status)
-- ON public.user_accounts
-- TO authenticated;





-- ============================================================
-- Secure Resident Account Status Management
-- ============================================================

-- Prevent direct changes to resident account status.
-- Route status changes through the administrator function.

REVOKE UPDATE (account_status)
ON public.user_accounts
FROM authenticated;

-- Allow active administrators to activate or deactivate resident accounts.


CREATE OR REPLACE FUNCTION public.set_hulam_account_status(
    p_user_id bigint,
    p_new_status text
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
    -- Confirm that the caller is an active administrator.
    IF NOT public.is_active_hulam_administrator() THEN
        RAISE EXCEPTION 'Administrator access required'
            USING ERRCODE = '42501';
    END IF;

    -- Accept only active or inactive status values.
    IF p_new_status NOT IN ('active', 'inactive')
       OR p_new_status IS NULL THEN
        RAISE EXCEPTION 'Invalid account status';
    END IF;

    -- Change the status of a resident account only.
    UPDATE public.user_accounts
    SET account_status = p_new_status
    WHERE user_id = p_user_id
      AND account_role = 'resident';

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Resident account not found';
    END IF;
END;
$$;

-- Restrict function access to authenticated users.
REVOKE ALL ON FUNCTION public.set_hulam_account_status(bigint, text)
FROM PUBLIC;

REVOKE ALL ON FUNCTION public.set_hulam_account_status(bigint, text)
FROM anon;

GRANT EXECUTE ON FUNCTION public.set_hulam_account_status(bigint, text)
TO authenticated;




-- ============================================================
-- Administrator Equipment Listing Monitoring
-- ============================================================

-- Reference: Administrators monitor all equipment listings.
-- This includes active and inactive listings.

-- Reference policy (not executed).
-- CREATE POLICY "Administrators can view all equipment listings"
-- ON public.equipment_listings
-- FOR SELECT
-- TO authenticated
-- USING (
--     (SELECT public.is_active_hulam_administrator())
-- );




-- ============================================================
-- Administrator Equipment Request Monitoring
-- ============================================================

-- Reference: Administrators monitor equipment requests.


-- Reference policy (not executed).
-- CREATE POLICY "Administrators can view all equipment requests"
-- ON public.equipment_requests
-- FOR SELECT
-- TO authenticated
-- USING (
--     (SELECT public.is_active_hulam_administrator())
-- );




-- ============================================================
-- Administrator Equipment Transaction Monitoring
-- ============================================================

-- Reference: Administrators monitor equipment transactions.


-- Reference policy (not executed).
-- CREATE POLICY "Administrators can view all equipment transactions"
-- ON public.equipment_transactions
-- FOR SELECT
-- TO authenticated
-- USING (
--     (SELECT public.is_active_hulam_administrator())
-- );




-- ============================================================
-- Administrator Listing Review Access
-- ============================================================

-- Protect listing reviews with row-level security.
ALTER TABLE public.listing_reviews
ENABLE ROW LEVEL SECURITY;

-- Reference: Administrators view listing review records.
-- Reference policy (not executed).
-- CREATE POLICY "Administrators can view listing reviews"
-- ON public.listing_reviews
-- FOR SELECT
-- TO authenticated
-- USING (
--     (SELECT public.is_active_hulam_administrator())
-- );

-- Reference: Administrators submit reviews using their own account ID.

-- Reference policy (not executed).
-- CREATE POLICY "Administrators can create listing reviews"
-- ON public.listing_reviews
-- FOR INSERT
-- TO authenticated
-- WITH CHECK (
--     (SELECT public.is_active_hulam_administrator())
--     AND administrator_id = (
--         SELECT user_id
--         FROM public.user_accounts
--         WHERE auth_user_id = (SELECT auth.uid())
--           AND account_role = 'administrator'
--           AND account_status = 'active'
--     )
-- );

-- Allow authenticated users to read reviews permitted by RLS.
-- Keep INSERT permission limited to approved review fields.
-- Do not grant table-wide INSERT privileges.


GRANT SELECT
ON public.listing_reviews
TO authenticated;

REVOKE INSERT ON public.listing_reviews
FROM authenticated;

-- Prevent modification or deletion of submitted reviews.
REVOKE UPDATE, DELETE
ON public.listing_reviews
FROM authenticated;
