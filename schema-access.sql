-- ONE Access: native Supabase Auth bans are enforced by require_demo_member.
-- A user may inspect only their own application access state.
create function one_rpc_internal.one_demo_access_state() returns text
language sql stable security definer set search_path='' as $$
 select coalesce((
  select case when u.banned_until>now() then 'blocked'
   when u.email_confirmed_at is null or coalesce(u.is_anonymous,false) then 'denied'
   else 'active' end
  from auth.users u join public.one_account_identifiers a on a.user_id=u.id
  where u.id=auth.uid()
 ),'denied');
$$;
revoke all on function one_rpc_internal.one_demo_access_state() from public,anon,authenticated;
grant execute on function one_rpc_internal.one_demo_access_state() to authenticated;
create function public.one_demo_access_state() returns text
language sql stable security invoker set search_path='' as $$select one_rpc_internal.one_demo_access_state();$$;
revoke all on function public.one_demo_access_state() from public,anon,authenticated;
grant execute on function public.one_demo_access_state() to authenticated;

-- Only Edge's service role may resolve a target, using the actor UUID obtained from a verified Auth token.
create function one_rpc_internal.one_access_resolve_target(p_actor uuid,p_agency text,p_server text,p_account text) returns uuid
language plpgsql stable security definer set search_path='' as $$
declare target_id uuid;
begin
 if p_actor is null or not exists(
  select 1 from public.one_account_identifiers a join auth.users u on u.id=a.user_id
  where a.user_id=p_actor and a.is_admin and u.email_confirmed_at is not null
  and not coalesce(u.is_anonymous,false) and (u.banned_until is null or u.banned_until<=now())
 ) then raise exception 'ONE_ACCESS_DENIED' using errcode='42501'; end if;
 if p_agency is null or p_server is null or p_account is null
  or p_agency!~'^[0-9]{3}$' or p_server!~'^[0-9]{3,4}$' or p_account!~'^[0-9]{4,20}$'
 then raise exception 'ONE_INVALID_ACCOUNT'; end if;
 select a.user_id into target_id from public.one_account_identifiers a
 where a.agency_code=p_agency and a.server_code=p_server and a.account_code=p_account
 and not a.is_admin and a.user_id<>p_actor;
 if target_id is null then raise exception 'ONE_ACCOUNT_PROTECTED' using errcode='42501'; end if;
 return target_id;
end; $$;
revoke all on function one_rpc_internal.one_access_resolve_target(uuid,text,text,text) from public,anon,authenticated;
grant usage on schema one_rpc_internal to service_role;
grant execute on function one_rpc_internal.one_access_resolve_target(uuid,text,text,text) to service_role;
create function public.one_access_resolve_target(p_actor uuid,p_agency text,p_server text,p_account text) returns uuid
language sql stable security invoker set search_path='' as $$select one_rpc_internal.one_access_resolve_target(p_actor,p_agency,p_server,p_account);$$;
revoke all on function public.one_access_resolve_target(uuid,text,text,text) from public,anon,authenticated;
grant execute on function public.one_access_resolve_target(uuid,text,text,text) to service_role;
