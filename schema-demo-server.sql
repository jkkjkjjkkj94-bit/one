-- ONE: catálogo, conclusão e notificações exclusivamente demonstrativos.
create table one_internal.demo_activities (
 id text primary key check (id ~ '^[a-z0-9-]{1,80}$'),
 template_id text not null references public.one_demo_catalog(id),
 title text not null check (char_length(btrim(title)) between 1 and 80),
 description text not null default '' check (char_length(description)<=400),
 questions jsonb not null default '[]'::jsonb check (jsonb_typeof(questions)='array'),
 enabled boolean not null default true,
 created_at timestamptz not null default now(),
 updated_at timestamptz not null default now()
);
create table one_internal.demo_starts (
 user_id uuid not null references auth.users(id) on delete cascade,
 activity_id text not null references one_internal.demo_activities(id),
 started_at timestamptz not null default now(),
 primary key(user_id,activity_id)
);
create index demo_starts_user_time_idx on one_internal.demo_starts(user_id,started_at);
create table one_internal.demo_completions (
 user_id uuid not null references auth.users(id) on delete cascade,
 activity_id text not null references one_internal.demo_activities(id),
 activity_name text not null,
 category text not null check (category in ('Pesquisas','Anúncios')),
 reward_units integer not null check (reward_units between 1 and 1000),
 completed_at timestamptz not null default now(),
 primary key(user_id,activity_id)
);
create index demo_completions_user_time_idx on one_internal.demo_completions(user_id,completed_at);
create table one_internal.demo_notices (
 id bigint generated always as identity primary key,
 recipient uuid references auth.users(id) on delete cascade,
 sender uuid references auth.users(id) on delete set null,
 kind text not null check (kind in ('activity','message')),
 title text not null check (char_length(title) between 1 and 80),
 body text not null check (char_length(body) between 1 and 500),
 created_at timestamptz not null default now(),
 check ((kind='activity' and recipient is null) or (kind='message' and recipient is not null))
);
create index demo_notices_recipient_time_idx on one_internal.demo_notices(recipient,created_at desc);
create index demo_notices_sender_time_idx on one_internal.demo_notices(sender,created_at);
create table one_internal.demo_notice_reads (
 user_id uuid not null references auth.users(id) on delete cascade,
 notice_id bigint not null references one_internal.demo_notices(id) on delete cascade,
 read_at timestamptz not null default now(),
 primary key(user_id,notice_id)
);
create index demo_notice_reads_notice_idx on one_internal.demo_notice_reads(notice_id);
alter table one_internal.demo_activities enable row level security;
alter table one_internal.demo_starts enable row level security;
alter table one_internal.demo_completions enable row level security;
alter table one_internal.demo_notices enable row level security;
alter table one_internal.demo_notice_reads enable row level security;
revoke all on one_internal.demo_activities,one_internal.demo_starts,one_internal.demo_completions,one_internal.demo_notices,one_internal.demo_notice_reads from public,anon,authenticated;
insert into one_internal.demo_activities(id,template_id,title,questions)
select c.id,c.id,c.title,case c.id
 when 'short' then '[["Qual formato de interface é mais fácil de ler?",["Lista","Cartões","Ambos"]]]'::jsonb
 when 'medium' then '[["Como prefere encontrar atividades?",["Lista única","Categorias","Busca"]],["O que torna um aplicativo mais prático?",["Poucos cliques","Botões maiores","Textos claros"]]]'::jsonb
 when 'long' then '[["Qual tema facilita a leitura?",["Escuro","Claro","Automático"]],["Como prefere consultar um histórico?",["Por data","Por categoria","Todos os registros"]],["Onde prefere acessar configurações?",["Perfil","Menu","Tela inicial"]]]'::jsonb
 else '[]'::jsonb end from public.one_demo_catalog c where c.demo_only;
create index demo_activities_template_idx on one_internal.demo_activities(template_id);
create function one_internal.require_demo_member(p_admin boolean default false)
returns uuid language plpgsql stable security definer set search_path='' as $$
declare v_uid uuid:=auth.uid();
begin
 if v_uid is null or not exists(
 select 1 from public.one_account_identifiers p join auth.users u on u.id=p.user_id
 where p.user_id=v_uid and u.email_confirmed_at is not null and not coalesce(u.is_anonymous,false)
 and (u.banned_until is null or u.banned_until<=now()) and (not p_admin or p.is_admin)
 ) then raise exception 'ONE_ACCESS_DENIED' using errcode='42501'; end if;
 return v_uid;
end; $$;
revoke all on function one_internal.require_demo_member(boolean) from public,anon,authenticated;

create function public.one_demo_member_feed() returns jsonb language plpgsql stable security definer set search_path='' as $$
declare v_uid uuid:=one_internal.require_demo_member(false); v_admin boolean;
begin
 select is_admin into v_admin from public.one_account_identifiers where user_id=v_uid;
 return jsonb_build_object(
 'activities',coalesce((select jsonb_agg(jsonb_build_object('id',a.id,'type',a.template_id,'name',a.title,'description',a.description,'questions',a.questions,'enabled',a.enabled and c.enabled,'reward_units',c.reward_units,'category',c.category) order by a.created_at,a.id) from one_internal.demo_activities a join public.one_demo_catalog c on c.id=a.template_id where c.demo_only and (v_admin or (a.enabled and c.enabled))),'[]'::jsonb),
 'completions',coalesce((select jsonb_agg(jsonb_build_object('id',h.activity_id,'activity_name',h.activity_name,'category',h.category,'reward_units',h.reward_units,'completed_at',h.completed_at) order by h.completed_at) from one_internal.demo_completions h where h.user_id=v_uid),'[]'::jsonb),
 'notifications',coalesce((select jsonb_agg(jsonb_build_object('id',n.id,'kind',n.kind,'title',n.title,'body',n.body,'created_at',n.created_at,'read',r.notice_id is not null) order by n.created_at desc,n.id desc) from (select * from one_internal.demo_notices x where x.recipient is null or x.recipient=v_uid order by x.created_at desc,x.id desc limit 100) n left join one_internal.demo_notice_reads r on r.notice_id=n.id and r.user_id=v_uid),'[]'::jsonb),
 'is_admin',v_admin);
end; $$;

create function public.one_demo_start_activity(p_activity_id text) returns jsonb language plpgsql security definer set search_path='' as $$
declare v_uid uuid:=one_internal.require_demo_member(false); v_started timestamptz; v_now timestamptz:=clock_timestamp(); v_wait integer:=8;
begin
 perform 1 from public.one_account_identifiers where user_id=v_uid for update;
 if not exists(select 1 from one_internal.demo_activities a join public.one_demo_catalog c on c.id=a.template_id where a.id=p_activity_id and a.enabled and c.enabled and c.demo_only) then raise exception 'ONE_ACTIVITY_UNAVAILABLE'; end if;
 if exists(select 1 from one_internal.demo_completions where user_id=v_uid and activity_id=p_activity_id) then raise exception 'ONE_ALREADY_COMPLETED'; end if;
 select started_at into v_started from one_internal.demo_starts where user_id=v_uid and activity_id=p_activity_id;
 if v_started is null or v_started < v_now-interval '30 minutes' then
  if (select count(*) from one_internal.demo_starts where user_id=v_uid and started_at>v_now-interval '1 minute')>=8 then raise exception 'ONE_RATE_LIMIT'; end if;
  insert into one_internal.demo_starts(user_id,activity_id,started_at) values(v_uid,p_activity_id,v_now)
  on conflict(user_id,activity_id) do update set started_at=excluded.started_at;
  v_started:=v_now;
 end if;
 return jsonb_build_object('wait_seconds',greatest(0,ceil(extract(epoch from (v_started+make_interval(secs=>v_wait)-clock_timestamp())))::integer));
end; $$;

create function public.one_demo_finish_activity(p_activity_id text) returns jsonb language plpgsql security definer set search_path='' as $$
declare v_uid uuid:=one_internal.require_demo_member(false); v_now timestamptz:=clock_timestamp(); v_start timestamptz; v_reward integer; v_title text; v_category text; v_daily integer; v_maximum integer; v_day timestamptz;
begin
 perform 1 from public.one_account_identifiers where user_id=v_uid for update;
 if exists(select 1 from one_internal.demo_completions where user_id=v_uid and activity_id=p_activity_id) then raise exception 'ONE_ALREADY_COMPLETED'; end if;
 select c.reward_units,a.title,c.category into v_reward,v_title,v_category from one_internal.demo_activities a join public.one_demo_catalog c on c.id=a.template_id where a.id=p_activity_id and a.enabled and c.enabled and c.demo_only for share of a,c;
 if not found then raise exception 'ONE_ACTIVITY_UNAVAILABLE'; end if;
 select started_at into v_start from one_internal.demo_starts where user_id=v_uid and activity_id=p_activity_id;
 if v_start is null or v_start < v_now-interval '30 minutes' then raise exception 'ONE_START_REQUIRED'; end if;
 if v_now < v_start+interval '8 seconds' then raise exception 'ONE_WAIT'; end if;
 if exists(select 1 from one_internal.demo_completions where user_id=v_uid and completed_at>v_now-interval '8 seconds') then raise exception 'ONE_RATE_LIMIT'; end if;
 select daily_units,maximum_units into v_daily,v_maximum from public.one_demo_settings where id='one' and demo_only;
 if not found then raise exception 'ONE_ACTIVITY_UNAVAILABLE'; end if;
 v_day:=date_trunc('day',v_now at time zone 'America/Sao_Paulo') at time zone 'America/Sao_Paulo';
 if coalesce((select sum(reward_units) from one_internal.demo_completions where user_id=v_uid and completed_at>=v_day),0)+v_reward>v_daily
 or coalesce((select sum(reward_units) from one_internal.demo_completions where user_id=v_uid),0)+v_reward>v_maximum then raise exception 'ONE_LIMIT'; end if;
 insert into one_internal.demo_completions(user_id,activity_id,activity_name,category,reward_units,completed_at) values(v_uid,p_activity_id,v_title,v_category,v_reward,v_now);
 return jsonb_build_object('id',p_activity_id,'activity_name',v_title,'category',v_category,'reward_units',v_reward,'completed_at',v_now);
end; $$;

create function public.one_demo_admin_accounts(p_after bigint default 0) returns jsonb language plpgsql stable security definer set search_path='' as $$
declare v_uid uuid:=one_internal.require_demo_member(true);
begin
 return coalesce((select jsonb_agg(jsonb_build_object('agency_code',a.agency_code,'server_code',a.server_code,'account_code',a.account_code,'account_number',a.account_number,'is_admin',a.is_admin,'status',a.status) order by a.account_number) from (
 select p.agency_code,p.server_code,p.account_code,p.account_number,p.is_admin,case when u.banned_until>now() then 'Bloqueada' when u.email_confirmed_at is null then 'Pendente' else 'Ativa' end status
 from public.one_account_identifiers p join auth.users u on u.id=p.user_id where p.account_number>greatest(coalesce(p_after,0),0) order by p.account_number limit 100
 ) a),'[]'::jsonb);
end; $$;

create function public.one_demo_admin_save_activity(p_id text,p_type text,p_title text,p_description text,p_questions jsonb) returns text language plpgsql security definer set search_path='' as $$
declare v_uid uuid:=one_internal.require_demo_member(true); v_id text; v_q jsonb; v_opt jsonb; v_old_type text;
begin
 perform 1 from public.one_account_identifiers where user_id=v_uid for update;
 if not exists(select 1 from public.one_demo_catalog where id=p_type and demo_only) then raise exception 'ONE_INVALID_ACTIVITY'; end if;
 if p_title is null or char_length(btrim(p_title)) not between 1 and 80 or char_length(coalesce(p_description,''))>400 then raise exception 'ONE_INVALID_ACTIVITY'; end if;
 if p_type='sponsored' then p_questions:='[]'::jsonb;
 else
 if p_questions is null or jsonb_typeof(p_questions)<>'array' then raise exception 'ONE_INVALID_ACTIVITY'; end if;
 if jsonb_array_length(p_questions) not between 1 and 10 then raise exception 'ONE_INVALID_ACTIVITY'; end if;
 for v_q in select value from jsonb_array_elements(p_questions) loop
  if jsonb_typeof(v_q)<>'array' or jsonb_array_length(v_q)<>2 then raise exception 'ONE_INVALID_ACTIVITY'; end if;
  if jsonb_typeof(v_q->0)<>'string' or char_length(btrim(v_q->>0)) not between 1 and 200 or jsonb_typeof(v_q->1)<>'array' then raise exception 'ONE_INVALID_ACTIVITY'; end if;
  if jsonb_array_length(v_q->1) not between 2 and 6 then raise exception 'ONE_INVALID_ACTIVITY'; end if;
  for v_opt in select value from jsonb_array_elements(v_q->1) loop
   if jsonb_typeof(v_opt)<>'string' or char_length(btrim(v_opt#>>'{}')) not between 1 and 120 then raise exception 'ONE_INVALID_ACTIVITY'; end if;
  end loop;
  if (select count(distinct lower(btrim(value))) from jsonb_array_elements_text(v_q->1)) <> jsonb_array_length(v_q->1) then raise exception 'ONE_INVALID_ACTIVITY'; end if;
 end loop;
 end if;
 if p_id is null then
  if (select count(*) from one_internal.demo_activities)>=500 then raise exception 'ONE_LIMIT'; end if;
  v_id:='custom-'||gen_random_uuid()::text;
  insert into one_internal.demo_activities(id,template_id,title,description,questions) values(v_id,p_type,btrim(p_title),coalesce(p_description,''),p_questions);
  insert into one_internal.demo_notices(sender,kind,title,body) values(v_uid,'activity','Nova atividade disponível',btrim(p_title));
 else
  select template_id into v_old_type from one_internal.demo_activities where id=p_id for update;
  if not found or v_old_type<>p_type then raise exception 'ONE_INVALID_ACTIVITY'; end if;
  update one_internal.demo_activities set title=btrim(p_title),description=coalesce(p_description,''),questions=p_questions,updated_at=now() where id=p_id;
  v_id:=p_id;
 end if;
 return v_id;
end; $$;

create function public.one_demo_admin_toggle_activity(p_id text,p_enabled boolean) returns boolean language plpgsql security definer set search_path='' as $$
declare v_uid uuid:=one_internal.require_demo_member(true);
begin
 if p_enabled is null then raise exception 'ONE_INVALID_ACTIVITY'; end if;
 update one_internal.demo_activities set enabled=p_enabled,updated_at=now() where id=p_id;
 if not found then raise exception 'ONE_INVALID_ACTIVITY'; end if;
 return p_enabled;
end; $$;

create function public.one_demo_admin_message(p_agency text,p_server text,p_account text,p_title text,p_body text) returns bigint language plpgsql security definer set search_path='' as $$
declare v_uid uuid:=one_internal.require_demo_member(true); v_target uuid; v_id bigint;
begin
 perform 1 from public.one_account_identifiers where user_id=v_uid for update;
 if p_title is null or char_length(btrim(p_title)) not between 1 and 80 or p_body is null or char_length(btrim(p_body)) not between 1 and 500 then raise exception 'ONE_INVALID_MESSAGE'; end if;
 select user_id into v_target from public.one_account_identifiers where agency_code=p_agency and server_code=p_server and account_code=p_account;
 if v_target is null then raise exception 'ONE_ACCOUNT_NOT_FOUND'; end if;
 if (select count(*) from one_internal.demo_notices where sender=v_uid and kind='message' and created_at>now()-interval '1 minute')>=15 then raise exception 'ONE_RATE_LIMIT'; end if;
 insert into one_internal.demo_notices(recipient,sender,kind,title,body) values(v_target,v_uid,'message',btrim(p_title),btrim(p_body)) returning id into v_id;
 return v_id;
end; $$;

create function public.one_demo_mark_notice(p_id bigint) returns boolean language plpgsql security definer set search_path='' as $$
declare v_uid uuid:=one_internal.require_demo_member(false);
begin
 if not exists(select 1 from one_internal.demo_notices where id=p_id and (recipient is null or recipient=v_uid)) then raise exception 'ONE_NOTICE_UNAVAILABLE'; end if;
 insert into one_internal.demo_notice_reads(user_id,notice_id) values(v_uid,p_id) on conflict do nothing;
 return true;
end; $$;

revoke all on function public.one_demo_member_feed(),public.one_demo_start_activity(text),public.one_demo_finish_activity(text),public.one_demo_admin_accounts(bigint),public.one_demo_admin_save_activity(text,text,text,text,jsonb),public.one_demo_admin_toggle_activity(text,boolean),public.one_demo_admin_message(text,text,text,text,text),public.one_demo_mark_notice(bigint) from public,anon,authenticated;
grant execute on function public.one_demo_member_feed(),public.one_demo_start_activity(text),public.one_demo_finish_activity(text),public.one_demo_admin_accounts(bigint),public.one_demo_admin_save_activity(text,text,text,text,jsonb),public.one_demo_admin_toggle_activity(text,boolean),public.one_demo_admin_message(text,text,text,text,text),public.one_demo_mark_notice(bigint) to authenticated;

-- Keep privileged implementations outside the Data API schema.
create schema one_rpc_internal;
revoke all on schema one_rpc_internal from public,anon,authenticated;
grant usage on schema one_rpc_internal to authenticated;
alter function public.one_demo_member_feed() set schema one_rpc_internal;
revoke all on function one_rpc_internal.one_demo_member_feed() from public,anon,authenticated;
grant execute on function one_rpc_internal.one_demo_member_feed() to authenticated;
create function public.one_demo_member_feed() returns jsonb language sql stable security invoker set search_path='' as $$ select one_rpc_internal.one_demo_member_feed(); $$;
revoke all on function public.one_demo_member_feed() from public,anon,authenticated;
grant execute on function public.one_demo_member_feed() to authenticated;

alter function public.one_demo_start_activity(text) set schema one_rpc_internal;
revoke all on function one_rpc_internal.one_demo_start_activity(text) from public,anon,authenticated;
grant execute on function one_rpc_internal.one_demo_start_activity(text) to authenticated;
create function public.one_demo_start_activity(p_activity_id text) returns jsonb language sql security invoker set search_path='' as $$ select one_rpc_internal.one_demo_start_activity(p_activity_id); $$;
revoke all on function public.one_demo_start_activity(text) from public,anon,authenticated;
grant execute on function public.one_demo_start_activity(text) to authenticated;

alter function public.one_demo_finish_activity(text) set schema one_rpc_internal;
revoke all on function one_rpc_internal.one_demo_finish_activity(text) from public,anon,authenticated;
grant execute on function one_rpc_internal.one_demo_finish_activity(text) to authenticated;
create function public.one_demo_finish_activity(p_activity_id text) returns jsonb language sql security invoker set search_path='' as $$ select one_rpc_internal.one_demo_finish_activity(p_activity_id); $$;
revoke all on function public.one_demo_finish_activity(text) from public,anon,authenticated;
grant execute on function public.one_demo_finish_activity(text) to authenticated;

alter function public.one_demo_admin_accounts(bigint) set schema one_rpc_internal;
revoke all on function one_rpc_internal.one_demo_admin_accounts(bigint) from public,anon,authenticated;
grant execute on function one_rpc_internal.one_demo_admin_accounts(bigint) to authenticated;
create function public.one_demo_admin_accounts(p_after bigint default 0) returns jsonb language sql stable security invoker set search_path='' as $$ select one_rpc_internal.one_demo_admin_accounts(p_after); $$;
revoke all on function public.one_demo_admin_accounts(bigint) from public,anon,authenticated;
grant execute on function public.one_demo_admin_accounts(bigint) to authenticated;

alter function public.one_demo_admin_save_activity(text,text,text,text,jsonb) set schema one_rpc_internal;
revoke all on function one_rpc_internal.one_demo_admin_save_activity(text,text,text,text,jsonb) from public,anon,authenticated;
grant execute on function one_rpc_internal.one_demo_admin_save_activity(text,text,text,text,jsonb) to authenticated;
create function public.one_demo_admin_save_activity(p_id text,p_type text,p_title text,p_description text,p_questions jsonb) returns text language sql security invoker set search_path='' as $$ select one_rpc_internal.one_demo_admin_save_activity(p_id,p_type,p_title,p_description,p_questions); $$;
revoke all on function public.one_demo_admin_save_activity(text,text,text,text,jsonb) from public,anon,authenticated;
grant execute on function public.one_demo_admin_save_activity(text,text,text,text,jsonb) to authenticated;

alter function public.one_demo_admin_toggle_activity(text,boolean) set schema one_rpc_internal;
revoke all on function one_rpc_internal.one_demo_admin_toggle_activity(text,boolean) from public,anon,authenticated;
grant execute on function one_rpc_internal.one_demo_admin_toggle_activity(text,boolean) to authenticated;
create function public.one_demo_admin_toggle_activity(p_id text,p_enabled boolean) returns boolean language sql security invoker set search_path='' as $$ select one_rpc_internal.one_demo_admin_toggle_activity(p_id,p_enabled); $$;
revoke all on function public.one_demo_admin_toggle_activity(text,boolean) from public,anon,authenticated;
grant execute on function public.one_demo_admin_toggle_activity(text,boolean) to authenticated;

alter function public.one_demo_admin_message(text,text,text,text,text) set schema one_rpc_internal;
revoke all on function one_rpc_internal.one_demo_admin_message(text,text,text,text,text) from public,anon,authenticated;
grant execute on function one_rpc_internal.one_demo_admin_message(text,text,text,text,text) to authenticated;
create function public.one_demo_admin_message(p_agency text,p_server text,p_account text,p_title text,p_body text) returns bigint language sql security invoker set search_path='' as $$ select one_rpc_internal.one_demo_admin_message(p_agency,p_server,p_account,p_title,p_body); $$;
revoke all on function public.one_demo_admin_message(text,text,text,text,text) from public,anon,authenticated;
grant execute on function public.one_demo_admin_message(text,text,text,text,text) to authenticated;

alter function public.one_demo_mark_notice(bigint) set schema one_rpc_internal;
revoke all on function one_rpc_internal.one_demo_mark_notice(bigint) from public,anon,authenticated;
grant execute on function one_rpc_internal.one_demo_mark_notice(bigint) to authenticated;
create function public.one_demo_mark_notice(p_id bigint) returns boolean language sql security invoker set search_path='' as $$ select one_rpc_internal.one_demo_mark_notice(p_id); $$;
revoke all on function public.one_demo_mark_notice(bigint) from public,anon,authenticated;
grant execute on function public.one_demo_mark_notice(bigint) to authenticated;
