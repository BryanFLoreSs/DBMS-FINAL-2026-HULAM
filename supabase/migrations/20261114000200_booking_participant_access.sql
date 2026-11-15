BEGIN;

GRANT SELECT ON public.equipment_requests, public.equipment_transactions
    TO authenticated;

CREATE POLICY participant_read_requests ON public.equipment_requests
    FOR SELECT TO authenticated
    USING (
        requester_id IN (SELECT user_id FROM public.user_accounts)
        OR listing_id IN (
            SELECT listing_id FROM public.equipment_listings
            WHERE owner_id IN (SELECT user_id FROM public.user_accounts)
        )
    );

CREATE POLICY participant_read_transactions ON public.equipment_transactions
    FOR SELECT TO authenticated
    USING (request_id IN (SELECT request_id FROM public.equipment_requests));

COMMIT;
