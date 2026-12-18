-- A shared duration calculation, so opening and completion use the same rule.
create function one_internal.demo_activity_wait_seconds(p_started timestamptz,p_checked timestamptz)
returns integer language sql immutable strict set search_path='' as $$
 select greatest(0,ceil(extract(epoch from (p_started+interval '15 seconds'-p_checked)))::integer)
$$;
revoke all on function one_internal.demo_activity_wait_seconds(timestamptz,timestamptz) from public,anon,authenticated;

CREATE OR REPLACE FUNCTION one_rpc_internal.one_demo_start_activity(p_activity_id text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_uid uuid:=one_internal.require_demo_member(false); v_started timestamptz; v_now timestamptz;
begin
 perform 1 from public.one_account_identifiers where user_id=v_uid for update;
 v_now:=clock_timestamp();
 if not exists(select 1 from one_internal.demo_activities a join public.one_demo_catalog c on c.id=a.template_id where a.id=p_activity_id and a.enabled and c.enabled and c.demo_only) then raise exception 'ONE_ACTIVITY_UNAVAILABLE'; end if;
 if exists(select 1 from one_internal.demo_completions where user_id=v_uid and activity_id=p_activity_id) then raise exception 'ONE_ALREADY_COMPLETED'; end if;
 select started_at into v_started from one_internal.demo_starts where user_id=v_uid and activity_id=p_activity_id;
 if v_started is null or v_started < v_now-interval '30 minutes' then
  if (select count(*) from one_internal.demo_starts where user_id=v_uid and started_at>v_now-interval '1 minute')>=8 then raise exception 'ONE_RATE_LIMIT'; end if;
 end if;
 -- Every new opening starts a fresh minimum viewing period.
 v_started:=clock_timestamp();
 insert into one_internal.demo_starts(user_id,activity_id,started_at) values(v_uid,p_activity_id,v_started)
 on conflict(user_id,activity_id) do update set started_at=excluded.started_at;
 return jsonb_build_object('wait_seconds',one_internal.demo_activity_wait_seconds(v_started,clock_timestamp()));
end; $function$;

CREATE OR REPLACE FUNCTION one_rpc_internal.one_demo_finish_activity(p_activity_id text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_uid uuid:=one_internal.require_demo_member(false); v_now timestamptz; v_start timestamptz; v_reward integer; v_title text; v_category text; v_daily integer; v_maximum integer; v_day timestamptz;
begin
 perform 1 from public.one_account_identifiers where user_id=v_uid for update;
 v_now:=clock_timestamp();
 if exists(select 1 from one_internal.demo_completions where user_id=v_uid and activity_id=p_activity_id) then raise exception 'ONE_ALREADY_COMPLETED'; end if;
 select c.reward_units,a.title,c.category into v_reward,v_title,v_category from one_internal.demo_activities a join public.one_demo_catalog c on c.id=a.template_id where a.id=p_activity_id and a.enabled and c.enabled and c.demo_only for share of a,c;
 if not found then raise exception 'ONE_ACTIVITY_UNAVAILABLE'; end if;
 select started_at into v_start from one_internal.demo_starts where user_id=v_uid and activity_id=p_activity_id;
 if v_start is null or v_start < v_now-interval '30 minutes' then raise exception 'ONE_START_REQUIRED'; end if;
 if one_internal.demo_activity_wait_seconds(v_start,v_now)>0 then raise exception 'ONE_WAIT'; end if;
 if exists(select 1 from one_internal.demo_completions where user_id=v_uid and completed_at>v_now-interval '8 seconds') then raise exception 'ONE_RATE_LIMIT'; end if;
 select daily_units,maximum_units into v_daily,v_maximum from public.one_demo_settings where id='one' and demo_only;
 if not found then raise exception 'ONE_ACTIVITY_UNAVAILABLE'; end if;
 v_day:=date_trunc('day',v_now at time zone 'America/Sao_Paulo') at time zone 'America/Sao_Paulo';
 if coalesce((select sum(reward_units) from one_internal.demo_completions where user_id=v_uid and completed_at>=v_day),0)+v_reward>v_daily
 or coalesce((select sum(reward_units) from one_internal.demo_completions where user_id=v_uid),0)+v_reward>v_maximum then raise exception 'ONE_LIMIT'; end if;
 insert into one_internal.demo_completions(user_id,activity_id,activity_name,category,reward_units,completed_at) values(v_uid,p_activity_id,v_title,v_category,v_reward,v_now);
 return jsonb_build_object('id',p_activity_id,'activity_name',v_title,'category',v_category,'reward_units',v_reward,'completed_at',v_now);
end; $function$;

