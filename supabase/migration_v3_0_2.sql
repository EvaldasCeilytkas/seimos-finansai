begin;
alter table public.household_state add column if not exists revision bigint not null default 0;
create or replace function public.save_household_state_v2(target_id uuid, expected_revision bigint, next_payload jsonb)
returns table(revision bigint, updated_at timestamptz)
language plpgsql security definer set search_path = '' as $$
begin
  if auth.uid() is null or not public.is_household_member(target_id) then
    raise exception 'Access denied' using errcode = '42501';
  end if;
  if next_payload is null or jsonb_typeof(next_payload) <> 'object' then
    raise exception 'Invalid payload';
  end if;
  return query update public.household_state s
    set payload = next_payload, revision = s.revision + 1,
        updated_at = clock_timestamp(), updated_by = auth.uid()
    where s.household_id = target_id and s.revision = expected_revision
    returning s.revision, s.updated_at;
end;
$$;
revoke all on function public.save_household_state_v2(uuid,bigint,jsonb) from public, anon;
grant execute on function public.save_household_state_v2(uuid,bigint,jsonb) to authenticated;
revoke insert, update, delete, truncate on public.household_state from public, anon, authenticated;
commit;
