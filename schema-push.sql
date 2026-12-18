-- ONE Mobile Push migrations, already applied in order; do not reapply to the existing project.
create extension if not exists pg_net with schema extensions;
create extension if not exists pg_cron with schema pg_catalog;

-- Private, opt-in Web Push for administrative notices.
create table one_internal.push_settings(
 singleton boolean primary key default true check(singleton),
 public_key text check(public_key is null or public_key ~ '^[A-Za-z0-9_-]{87}$'),
 private_secret_id uuid,
 dispatch_secret_id uuid not null
);
insert into one_internal.push_settings(singleton,dispatch_secret_id)
values(true,vault.create_secret(encode(extensions.gen_random_bytes(32),'hex'),'one_demo_push_dispatch','ONE push worker authentication'));
create table one_internal.push_subscriptions(
 id bigint generated always as identity primary key,
 user_id uuid not null references auth.users(id) on delete cascade,
 endpoint text not null unique check(char_length(endpoint)<=2048),
 p256dh text not null check(p256dh ~ '^[A-Za-z0-9_-]{87}$'),
 auth_key text not null check(auth_key ~ '^[A-Za-z0-9_-]{22}$'),
 updated_at timestamptz not null default now()
);
create index push_subscriptions_user_idx on one_internal.push_subscriptions(user_id);
create table one_internal.push_jobs(
 notice_id bigint not null references one_internal.demo_notices(id) on delete cascade,
 subscription_id bigint not null references one_internal.push_subscriptions(id) on delete cascade,
 recipient uuid not null references auth.users(id) on delete cascade,
 status text not null default 'pending' check(status in ('pending','sending','accepted','failed')),
 attempts integer not null default 0 check(attempts between 0 and 4),
 available_at timestamptz not null default now(),
 claimed_at timestamptz,
 created_at timestamptz not null default now(),
 primary key(notice_id,subscription_id)
);
create index push_jobs_pending_idx on one_internal.push_jobs(status,available_at,claimed_at);
create index push_jobs_subscription_idx on one_internal.push_jobs(subscription_id);
create index push_jobs_recipient_idx on one_internal.push_jobs(recipient);
alter table one_internal.push_settings enable row level security;
alter table one_internal.push_subscriptions enable row level security;
alter table one_internal.push_jobs enable row level security;
revoke all on one_internal.push_settings,one_internal.push_subscriptions,one_internal.push_jobs from public,anon,authenticated;
create function one_rpc_internal.one_push_public_key() returns text language plpgsql stable security definer set search_path='' as $$
declare v_uid uuid:=one_internal.require_demo_member(false); v_key text;
begin select public_key into v_key from one_internal.push_settings where singleton; return v_key; end; $$;
create function one_rpc_internal.one_push_subscribe(p_endpoint text,p_p256dh text,p_auth text) returns boolean language plpgsql security definer set search_path='' as $$
declare v_uid uuid:=one_internal.require_demo_member(false); v_existing bigint;
begin
 perform 1 from public.one_account_identifiers where user_id=v_uid for update;
 if p_endpoint is null or char_length(p_endpoint)>2048 or p_endpoint !~ '^https://(fcm[.]googleapis[.]com|updates[.]push[.]services[.]mozilla[.]com|push[.]services[.]mozilla[.]com|[a-z0-9-]+[.]push[.]apple[.]com)/[^[:space:]#]+$'
 or p_p256dh is null or p_p256dh !~ '^[A-Za-z0-9_-]{87}$' or p_auth is null or p_auth !~ '^[A-Za-z0-9_-]{22}$' then raise exception 'ONE_PUSH_INVALID'; end if;
 select id into v_existing from one_internal.push_subscriptions where endpoint=p_endpoint and user_id=v_uid;
 if v_existing is null and (select count(*) from one_internal.push_subscriptions where user_id=v_uid)>=5 then raise exception 'ONE_PUSH_DEVICE_LIMIT'; end if;
 insert into one_internal.push_subscriptions(user_id,endpoint,p256dh,auth_key) values(v_uid,p_endpoint,p_p256dh,p_auth)
 on conflict(endpoint) do update set user_id=excluded.user_id,p256dh=excluded.p256dh,auth_key=excluded.auth_key,updated_at=now();
 return true;
end; $$;
create function one_rpc_internal.one_push_unsubscribe(p_endpoint text) returns boolean language plpgsql security definer set search_path='' as $$
declare v_uid uuid:=one_internal.require_demo_member(false);
begin delete from one_internal.push_subscriptions where user_id=v_uid and endpoint=p_endpoint; return true; end; $$;
revoke all on function one_rpc_internal.one_push_public_key(),one_rpc_internal.one_push_subscribe(text,text,text),one_rpc_internal.one_push_unsubscribe(text) from public,anon,authenticated;
grant execute on function one_rpc_internal.one_push_public_key(),one_rpc_internal.one_push_subscribe(text,text,text),one_rpc_internal.one_push_unsubscribe(text) to authenticated;
create function public.one_push_public_key() returns text language sql stable security invoker set search_path='' as $$select one_rpc_internal.one_push_public_key();$$;
create function public.one_push_subscribe(p_endpoint text,p_p256dh text,p_auth text) returns boolean language sql security invoker set search_path='' as $$select one_rpc_internal.one_push_subscribe(p_endpoint,p_p256dh,p_auth);$$;
create function public.one_push_unsubscribe(p_endpoint text) returns boolean language sql security invoker set search_path='' as $$select one_rpc_internal.one_push_unsubscribe(p_endpoint);$$;
revoke all on function public.one_push_public_key(),public.one_push_subscribe(text,text,text),public.one_push_unsubscribe(text) from public,anon,authenticated;
grant execute on function public.one_push_public_key(),public.one_push_subscribe(text,text,text),public.one_push_unsubscribe(text) to authenticated;

create function one_internal.require_push_worker(p_token text) returns boolean language plpgsql stable security definer set search_path='' as $$
begin
 if p_token is null or p_token !~ '^[0-9a-f]{64}$' or not exists(select 1 from one_internal.push_settings s join vault.decrypted_secrets d on d.id=s.dispatch_secret_id where s.singleton and d.decrypted_secret=p_token) then raise exception 'ONE_PUSH_ACCESS_DENIED' using errcode='42501'; end if;
 return true;
end; $$;
revoke all on function one_internal.require_push_worker(text) from public,anon,authenticated;
create function public.one_push_service_init(p_token text,p_public text,p_private text) returns boolean language plpgsql security definer set search_path='' as $$
begin
 perform one_internal.require_push_worker(p_token);
 if p_public is null or p_public !~ '^[A-Za-z0-9_-]{87}$' or p_private is null or p_private !~ '^[A-Za-z0-9_-]{43}$' then raise exception 'ONE_PUSH_INVALID_KEY'; end if;
 perform 1 from one_internal.push_settings where singleton for update;
 if exists(select 1 from one_internal.push_settings where singleton and public_key is null) then
  update one_internal.push_settings set public_key=p_public,private_secret_id=vault.create_secret(p_private,'one_demo_push_vapid_private','ONE Web Push VAPID private key') where singleton;
 end if;
 return true;
end; $$;
create function public.one_push_service_claim(p_token text) returns jsonb language plpgsql security definer set search_path='' as $$
declare v_public text;v_private text;v_jobs jsonb;
begin
 perform one_internal.require_push_worker(p_token);
 select s.public_key,d.decrypted_secret into v_public,v_private from one_internal.push_settings s left join vault.decrypted_secrets d on d.id=s.private_secret_id where s.singleton;
 if v_public is null or v_private is null then return jsonb_build_object('initialized',false,'jobs','[]'::jsonb); end if;
 update one_internal.push_jobs set status='failed' where (status in ('pending','sending') and created_at<now()-interval '1 day') or (status='sending' and attempts>=4 and claimed_at<now()-interval '5 minutes');
 with candidates as (
  select j.notice_id,j.subscription_id from one_internal.push_jobs j join one_internal.push_subscriptions s on s.id=j.subscription_id and s.user_id=j.recipient
  join auth.users u on u.id=j.recipient where (u.banned_until is null or u.banned_until<=now()) and j.attempts<4 and j.created_at>now()-interval '1 day'
  and ((j.status='pending' and j.available_at<=now()) or (j.status='sending' and j.claimed_at<now()-interval '5 minutes'))
  order by j.created_at limit 10 for update of j skip locked
 ), claimed as (
  update one_internal.push_jobs j set status='sending',claimed_at=now(),attempts=j.attempts+1 from candidates c where j.notice_id=c.notice_id and j.subscription_id=c.subscription_id returning j.*
 )
 select coalesce(jsonb_agg(jsonb_build_object('notice_id',j.notice_id,'subscription_id',j.subscription_id,'attempt',j.attempts,'endpoint',s.endpoint,'p256dh',s.p256dh,'auth',s.auth_key)),'[]'::jsonb) into v_jobs
 from claimed j join one_internal.push_subscriptions s on s.id=j.subscription_id and s.user_id=j.recipient;
 return jsonb_build_object('initialized',true,'public_key',v_public,'private_key',v_private,'jobs',v_jobs);
end; $$;
create function public.one_push_service_finish(p_token text,p_notice bigint,p_subscription bigint,p_attempt integer,p_result text) returns boolean language plpgsql security definer set search_path='' as $$
declare v_attempt integer;
begin
 perform one_internal.require_push_worker(p_token);
 select attempts into v_attempt from one_internal.push_jobs where notice_id=p_notice and subscription_id=p_subscription and status='sending' and attempts=p_attempt for update;
 if not found then return false; end if;
 if p_result='expired' then delete from one_internal.push_subscriptions where id=p_subscription;
 elsif p_result='accepted' then update one_internal.push_jobs set status='accepted' where notice_id=p_notice and subscription_id=p_subscription;
 elsif p_result='retry' and v_attempt<4 then update one_internal.push_jobs set status='pending',available_at=now()+make_interval(mins=>v_attempt) where notice_id=p_notice and subscription_id=p_subscription;
 else update one_internal.push_jobs set status='failed' where notice_id=p_notice and subscription_id=p_subscription;
 end if;
 return true;
end; $$;
revoke all on function public.one_push_service_init(text,text,text),public.one_push_service_claim(text),public.one_push_service_finish(text,bigint,bigint,integer,text) from public,anon,authenticated,service_role;
grant execute on function public.one_push_service_init(text,text,text),public.one_push_service_claim(text),public.one_push_service_finish(text,bigint,bigint,integer,text) to service_role;

create function one_internal.kick_push_worker() returns void language plpgsql security definer set search_path='' as $$
declare v_token text;
begin
 if not exists(select 1 from one_internal.push_settings where singleton and public_key is null)
 and not exists(select 1 from one_internal.push_jobs j join one_internal.push_subscriptions s on s.id=j.subscription_id and s.user_id=j.recipient join auth.users u on u.id=j.recipient where (u.banned_until is null or u.banned_until<=now()) and j.attempts<4 and j.created_at>now()-interval '1 day' and ((j.status='pending' and j.available_at<=now()) or (j.status='sending' and j.claimed_at<now()-interval '5 minutes'))) then return; end if;
 select d.decrypted_secret into v_token from one_internal.push_settings s join vault.decrypted_secrets d on d.id=s.dispatch_secret_id where singleton;
 if v_token is null then return; end if;
 perform net.http_post(url:='https://htllbeiwtkhbggtkeukg.supabase.co/functions/v1/one-push-worker',headers:=jsonb_build_object('Content-Type','application/json','x-one-dispatch',v_token),body:='{}'::jsonb,timeout_milliseconds:=15000);
end; $$;
revoke all on function one_internal.kick_push_worker() from public,anon,authenticated;
create function one_internal.queue_message_push() returns trigger language plpgsql security definer set search_path='' as $$
begin
 if new.kind='message' and new.recipient is not null then
  insert into one_internal.push_jobs(notice_id,subscription_id,recipient)
  select new.id,s.id,s.user_id from one_internal.push_subscriptions s where s.user_id=new.recipient on conflict do nothing;
  if found then
   begin perform one_internal.kick_push_worker(); exception when others then null; end;
  end if;
 end if;
 return new;
end; $$;
revoke all on function one_internal.queue_message_push() from public,anon,authenticated;
create trigger one_queue_message_push after insert on one_internal.demo_notices for each row execute function one_internal.queue_message_push();
-- Retry only when there is an outstanding eligible delivery or the keys still need initialization.
select cron.schedule('one-demo-push-worker','* * * * *','select one_internal.kick_push_worker()');


revoke all on table net.http_request_queue, net._http_response from public,anon,authenticated;
revoke execute on all functions in schema net from public,anon,authenticated;
revoke usage on schema net from public,anon,authenticated;
update one_internal.push_settings set dispatch_secret_id=vault.create_secret(encode(extensions.gen_random_bytes(32),'hex'),'one_demo_push_dispatch_v2','ONE push worker rotated dispatch key') where singleton;


-- Use single-use, expiring dispatch tickets rather than a persistent credential in pg_net.
create table one_internal.push_worker_tickets(
 ticket_hash bytea primary key,
 expires_at timestamptz not null,
 claimed_at timestamptz
);
alter table one_internal.push_worker_tickets enable row level security;
revoke all on one_internal.push_worker_tickets from public,anon,authenticated;
create function one_internal.consume_push_ticket(p_token text) returns boolean language plpgsql security definer set search_path='' as $$
begin
 if p_token is null or p_token !~ '^[0-9a-f]{64}$' then raise exception 'ONE_PUSH_ACCESS_DENIED' using errcode='42501'; end if;
 update one_internal.push_worker_tickets set claimed_at=now() where ticket_hash=extensions.digest(p_token,'sha256') and expires_at>now() and claimed_at is null;
 if not found then raise exception 'ONE_PUSH_ACCESS_DENIED' using errcode='42501'; end if;
 return true;
end; $$;
revoke all on function one_internal.consume_push_ticket(text) from public,anon,authenticated;
create or replace function one_internal.require_push_worker(p_token text) returns boolean language plpgsql stable security definer set search_path='' as $$
begin
 if p_token is null or p_token !~ '^[0-9a-f]{64}$' or not exists(select 1 from one_internal.push_worker_tickets where ticket_hash=extensions.digest(p_token,'sha256') and claimed_at is not null and expires_at>now()) then raise exception 'ONE_PUSH_ACCESS_DENIED' using errcode='42501'; end if;
 return true;
end; $$;
create or replace function public.one_push_service_claim(p_token text) returns jsonb language plpgsql security definer set search_path='' as $$
declare v_public text;v_private text;v_jobs jsonb;
begin
 perform one_internal.consume_push_ticket(p_token);
 select s.public_key,d.decrypted_secret into v_public,v_private from one_internal.push_settings s left join vault.decrypted_secrets d on d.id=s.private_secret_id where s.singleton;
 if v_public is null or v_private is null then return jsonb_build_object('initialized',false,'jobs','[]'::jsonb); end if;
 update one_internal.push_jobs set status='failed' where (status in ('pending','sending') and created_at<now()-interval '1 day') or (status='sending' and attempts>=4 and claimed_at<now()-interval '5 minutes');
 with candidates as (
  select j.notice_id,j.subscription_id from one_internal.push_jobs j join one_internal.push_subscriptions s on s.id=j.subscription_id and s.user_id=j.recipient
  join auth.users u on u.id=j.recipient where (u.banned_until is null or u.banned_until<=now()) and j.attempts<4 and j.created_at>now()-interval '1 day'
  and ((j.status='pending' and j.available_at<=now()) or (j.status='sending' and j.claimed_at<now()-interval '5 minutes'))
  order by j.created_at limit 10 for update of j skip locked
 ), claimed as (
  update one_internal.push_jobs j set status='sending',claimed_at=now(),attempts=j.attempts+1 from candidates c where j.notice_id=c.notice_id and j.subscription_id=c.subscription_id returning j.*
 )
 select coalesce(jsonb_agg(jsonb_build_object('notice_id',j.notice_id,'subscription_id',j.subscription_id,'attempt',j.attempts,'endpoint',s.endpoint,'p256dh',s.p256dh,'auth',s.auth_key)),'[]'::jsonb) into v_jobs
 from claimed j join one_internal.push_subscriptions s on s.id=j.subscription_id and s.user_id=j.recipient;
 return jsonb_build_object('initialized',true,'public_key',v_public,'private_key',v_private,'jobs',v_jobs);
end; $$;
create or replace function public.one_push_service_finish(p_token text,p_notice bigint,p_subscription bigint,p_attempt integer,p_result text) returns boolean language plpgsql security definer set search_path='' as $$
declare v_attempt integer; v_recipient uuid;
begin
 perform one_internal.require_push_worker(p_token);
 select attempts,recipient into v_attempt,v_recipient from one_internal.push_jobs where notice_id=p_notice and subscription_id=p_subscription and status='sending' and attempts=p_attempt for update;
 if not found then return false; end if;
 if p_result='expired' then delete from one_internal.push_subscriptions where id=p_subscription and user_id=v_recipient;
  if not found then update one_internal.push_jobs set status='failed' where notice_id=p_notice and subscription_id=p_subscription; end if;
 elsif p_result='accepted' then update one_internal.push_jobs set status='accepted' where notice_id=p_notice and subscription_id=p_subscription;
 elsif p_result='retry' and v_attempt<4 then update one_internal.push_jobs set status='pending',available_at=now()+make_interval(mins=>v_attempt) where notice_id=p_notice and subscription_id=p_subscription;
 else update one_internal.push_jobs set status='failed' where notice_id=p_notice and subscription_id=p_subscription;
 end if;
 return true;
end; $$;
create or replace function one_internal.kick_push_worker() returns void language plpgsql security definer set search_path='' as $$
declare v_token text;
begin
 delete from one_internal.push_worker_tickets where expires_at<now();
 if not exists(select 1 from one_internal.push_settings where singleton and public_key is null)
 and not exists(select 1 from one_internal.push_jobs j join one_internal.push_subscriptions s on s.id=j.subscription_id and s.user_id=j.recipient join auth.users u on u.id=j.recipient where (u.banned_until is null or u.banned_until<=now()) and j.attempts<4 and j.created_at>now()-interval '1 day' and ((j.status='pending' and j.available_at<=now()) or (j.status='sending' and j.claimed_at<now()-interval '5 minutes'))) then return; end if;
 v_token:=encode(extensions.gen_random_bytes(32),'hex');
 insert into one_internal.push_worker_tickets(ticket_hash,expires_at) values(extensions.digest(v_token,'sha256'),now()+interval '2 minutes');
 perform net.http_post(url:='https://htllbeiwtkhbggtkeukg.supabase.co/functions/v1/one-push-worker',headers:=jsonb_build_object('Content-Type','application/json','x-one-dispatch',v_token),body:='{}'::jsonb,timeout_milliseconds:=15000);
end; $$;
