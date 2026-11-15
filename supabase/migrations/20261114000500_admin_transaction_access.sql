BEGIN;

CREATE POLICY administrator_read_transactions ON public.equipment_transactions
    FOR SELECT TO authenticated
    USING (
        EXISTS (
            SELECT 1 FROM public.user_accounts
            WHERE auth_user_id = (SELECT auth.uid())
              AND account_role = 'administrator'
              AND account_status = 'active'
        )
    );

CREATE POLICY administrator_read_requests ON public.equipment_requests
    FOR SELECT TO authenticated
    USING (
        EXISTS (
            SELECT 1 FROM public.user_accounts
            WHERE auth_user_id = (SELECT auth.uid())
              AND account_role = 'administrator'
              AND account_status = 'active'
        )
    );

COMMIT;
