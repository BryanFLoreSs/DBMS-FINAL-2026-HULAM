BEGIN;

-- Keep numeric application IDs and existing foreign keys. Provision the link
-- through trusted administration after matching each account to an Auth user.
ALTER TABLE public.user_accounts
    ADD COLUMN auth_user_id uuid UNIQUE REFERENCES auth.users (id) ON DELETE SET NULL,
    DROP COLUMN password_hash;

GRANT SELECT (user_id, auth_user_id, full_name, account_role, account_status)
    ON public.user_accounts TO authenticated;

CREATE POLICY read_own_active_account ON public.user_accounts
    FOR SELECT TO authenticated
    USING (auth_user_id = (SELECT auth.uid()) AND account_status = 'active');

COMMIT;
