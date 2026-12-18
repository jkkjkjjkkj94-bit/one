create schema one_internal;
revoke all on schema one_internal from public, anon, authenticated;
create table one_internal.server_config (
  singleton boolean primary key default true check (singleton),
  agency_code text not null check (agency_code ~ '^[0-9]{3}$'),
  server_code text not null check (server_code ~ '^[0-9]{3,4}$')
);
alter table one_internal.server_config enable row level security;
revoke all on table one_internal.server_config from public, anon, authenticated;
insert into one_internal.server_config(singleton,agency_code,server_code) values(true,'001','2225');

create table public.one_account_identifiers (
  user_id uuid primary key references auth.users(id) on delete cascade,
  agency_code text not null check (agency_code ~ '^[0-9]{3}$'),
  server_code text not null check (server_code ~ '^[0-9]{3,4}$'),
  account_number bigint generated always as identity (start with 1 increment by 1),
  account_code text generated always as (lpad(account_number::text, greatest(4, length(account_number::text)), '0')) stored,
  is_admin boolean not null default false,
  created_at timestamptz not null default now(),
  unique(agency_code,server_code,account_number)
);
alter table public.one_account_identifiers enable row level security;
revoke all on table public.one_account_identifiers from public, anon, authenticated;
grant select on table public.one_account_identifiers to authenticated;
create policy one_read_own_account_identifier on public.one_account_identifiers
  for select to authenticated using ((select auth.uid()) = user_id);

create function one_internal.assign_account_identifier()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  insert into public.one_account_identifiers(user_id,agency_code,server_code)
  select new.id, agency_code, server_code from one_internal.server_config where singleton;
  if not found then
    raise exception 'ONE server configuration missing';
  end if;
  return new;
end;
$$;
revoke all on function one_internal.assign_account_identifier() from public, anon, authenticated;
create trigger one_assign_account_identifier
  after insert on auth.users
  for each row execute function one_internal.assign_account_identifier();
insert into public.one_account_identifiers(user_id,agency_code,server_code)
select u.id,c.agency_code,c.server_code from auth.users u cross join one_internal.server_config c
where c.singleton and not exists(select 1 from public.one_account_identifiers p where p.user_id=u.id)
order by u.created_at,u.id;
