-- Connect HULAM accounts to Supabase Auth
ALTER TABLE public.user_accounts
ADD COLUMN auth_user_id uuid
UNIQUE REFERENCES auth.users(id);


-- Remove duplicate password storage
ALTER TABLE public.user_accounts
DROP COLUMN password_hash;

-- Protect user accounts
ALTER TABLE public.user_accounts
ENABLE ROW LEVEL SECURITY;

-- Protect equipment listings
ALTER TABLE public.equipment_listings
ENABLE ROW LEVEL SECURITY;

-- Protect equipment requests
ALTER TABLE public.equipment_requests
ENABLE ROW LEVEL SECURITY;

-- Protect equipment transactions
ALTER TABLE public.equipment_transactions
ENABLE ROW LEVEL SECURITY;



-- Automatically create HULAM resident profiles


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

-- Run the function whenever a new Supabase Auth user is created
CREATE TRIGGER on_hulam_auth_user_created
AFTER INSERT ON auth.users
FOR EACH ROW
EXECUTE FUNCTION public.handle_new_hulam_user();