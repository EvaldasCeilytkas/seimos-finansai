
create extension if not exists pgcrypto;

create table if not exists public.households (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  join_code text not null unique,
  created_by uuid not null references auth.users(id) on delete cascade,
  created_at timestamptz not null default now()
);

create table if not exists public.household_members (
  household_id uuid not null references public.households(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  role text not null default 'member' check (role in ('owner','member')),
  created_at timestamptz not null default now(),
  primary key (household_id, user_id),
  unique (user_id)
);

create table if not exists public.household_state (
  household_id uuid primary key references public.households(id) on delete cascade,
  payload jsonb not null default '{}'::jsonb,
  updated_by uuid references auth.users(id) on delete set null,
  updated_at timestamptz not null default now()
);

create or replace function public.add_household_creator()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  insert into public.household_members (household_id, user_id, role)
  values (new.id, new.created_by, 'owner');

  insert into public.household_state (household_id, payload, updated_by)
  values (new.id, '{}'::jsonb, new.created_by)
  on conflict (household_id) do nothing;

  return new;
end;
$$;

drop trigger if exists household_creator_trigger on public.households;

create trigger household_creator_trigger
after insert on public.households
for each row execute function public.add_household_creator();

create or replace function public.join_household_by_code(requested_code text)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  target_household uuid;
begin
  select id into target_household
  from public.households
  where upper(join_code) = upper(trim(requested_code));

  if target_household is null then
    raise exception 'Šeimos kodas nerastas';
  end if;

  if exists (
    select 1
    from public.household_members
    where user_id = auth.uid()
  ) then
    raise exception 'Naudotojas jau priklauso šeimai';
  end if;

  insert into public.household_members (household_id, user_id, role)
  values (target_household, auth.uid(), 'member');

  return target_household;
end;
$$;

grant execute on function public.join_household_by_code(text)
to authenticated;

-- Narystės tikrinimas be RLS rekursijos

create or replace function public.is_household_member(target_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1
    from public.household_members
    where household_id = target_id
      and user_id = auth.uid()
  );
$$;

revoke all on function public.is_household_member(uuid) from public;

grant execute on function public.is_household_member(uuid)
to authenticated;

-- RLS apsauga

alter table public.households enable row level security;
alter table public.household_members enable row level security;
alter table public.household_state enable row level security;

-- Pašalinamos ankstesnės taisyklės, jei jos jau egzistuoja

drop policy if exists "authenticated can create household"
on public.households;

drop policy if exists "members can read household"
on public.households;

drop policy if exists "members can read memberships"
on public.household_members;

drop policy if exists "members can read state"
on public.household_state;

drop policy if exists "members can insert state"
on public.household_state;

drop policy if exists "members can update state"
on public.household_state;

-- Šeimos sukūrimas

create policy "authenticated can create household"
on public.households for insert
to authenticated
with check (created_by = auth.uid());

-- Šeimos duomenų skaitymas

create policy "members can read household"
on public.households for select
to authenticated
using (
  public.is_household_member(id)
);

-- Šeimos narių skaitymas

create policy "members can read memberships"
on public.household_members for select
to authenticated
using (
  user_id = auth.uid()
  or public.is_household_member(household_id)
);

-- Finansinių duomenų skaitymas

create policy "members can read state"
on public.household_state for select
to authenticated
using (
  public.is_household_member(household_id)
);

-- Finansinių duomenų įrašymas

create policy "members can insert state"
on public.household_state for insert
to authenticated
with check (
  public.is_household_member(household_id)
);

-- Finansinių duomenų atnaujinimas

create policy "members can update state"
on public.household_state for update
to authenticated
using (
  public.is_household_member(household_id)
)
with check (
  public.is_household_member(household_id)
);

-- Explicit API privileges; RLS still applies.
grant usage on schema public to authenticated;
grant select, insert on public.households to authenticated;
grant select on public.household_members to authenticated;
grant select, insert, update on public.household_state to authenticated;
revoke execute on function public.join_household_by_code(text) from public, anon;
grant execute on function public.join_household_by_code(text) to authenticated;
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
