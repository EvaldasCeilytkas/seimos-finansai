BEGIN;

CREATE OR REPLACE FUNCTION public.is_household_member(target_id uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
    SELECT EXISTS (
        SELECT 1
        FROM public.household_members m
        WHERE m.household_id = target_id
          AND m.user_id = auth.uid()
    );
$$;

REVOKE ALL ON FUNCTION public.is_household_member(uuid)
FROM PUBLIC, anon;

GRANT EXECUTE ON FUNCTION public.is_household_member(uuid)
TO authenticated;

COMMIT;

NOTIFY pgrst, 'reload schema';