BEGIN;

-- The trigger function refers to its tables without a schema. Pin the search
-- path like the other HULAM functions so a caller's search_path cannot
-- redirect those names (Supabase advisor: function_search_path_mutable).
ALTER FUNCTION public.sync_owner_block_calendar() SET search_path = pg_catalog, public, pg_temp;

COMMIT;
