-- Least-privilege signup email availability check for Create Account Step 1.
-- Returns ONLY a boolean (true = available, false = already registered)
-- without exposing any auth.users or user_accounts columns.

create or replace function public.is_signup_email_available(target_email text)
returns boolean
language plpgsql
security definer
set search_path = public, auth
as $$
declare
  normalized text := lower(trim(coalesce(target_email, '')));
begin
  if normalized = '' or position('@' in normalized) < 2 then
    return false;
  end if;

  return not exists (
    select 1
    from auth.users u
    where lower(u.email) = normalized
  );
end;
$$;

revoke all on function public.is_signup_email_available(text) from public;
grant execute on function public.is_signup_email_available(text) to anon, authenticated;
