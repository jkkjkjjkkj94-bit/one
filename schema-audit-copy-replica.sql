-- ONE: read-only replication of non-monetary demo audit headers.
-- Before installing, provision identical random secrets in Vault in both projects,
-- name: one_demo_replication_2226_v1. Never commit the secret.
-- On replica, also store the source public anon API key in Vault under one_demo_source_anon_2226_v1.

create extension if not exists http with schema extensions;
create extension if not exists pg_cron;
create schema one_audit_copy;
revoke all on schema one_audit_copy from public,anon,authenticated;
create table one_audit_copy.headers (
 block_number bigint primary key check(block_number>=0),
 kind text not null check(kind in ('genesis','activity')),
 recorded_at timestamptz not null,
 previous_hash bytea not null check(octet_length(previous_hash)=32),
 payload_hash bytea not null check(octet_length(payload_hash)=32),
 block_hash bytea not null unique check(octet_length(block_hash)=32)
);
create table one_audit_copy.state (
 singleton boolean primary key default true check(singleton),
 status text not null default 'starting' check(status in ('starting','synced','syncing','offline','divergent')),
 last_success_at timestamptz,
 last_checked_at timestamptz,
 source_tip bigint,
 error_code text
);
insert into one_audit_copy.state(singleton) values(true);
alter table one_audit_copy.headers enable row level security;
alter table one_audit_copy.state enable row level security;
revoke all on all tables in schema one_audit_copy from public,anon,authenticated;
create function one_audit_copy.immutable_headers() returns trigger language plpgsql set search_path='' as $$
begin raise exception 'Audit copy is append-only'; end $$;
revoke all on function one_audit_copy.immutable_headers() from public,anon,authenticated;
create trigger headers_no_change before update or delete or truncate on one_audit_copy.headers
for each statement execute function one_audit_copy.immutable_headers();
create function one_audit_copy.header_digest(n bigint,k text,t timestamptz,prev bytea,payload bytea) returns bytea
language sql stable set search_path='' as $$
select extensions.digest(jsonb_build_array('ONE-DEMO-BLOCK-v1',n,k,to_char(t at time zone 'UTC','YYYY-MM-DD"T"HH24:MI:SS.US"Z"'),encode(prev,'hex'),encode(payload,'hex'))::text,'sha256')
$$;
revoke all on function one_audit_copy.header_digest(bigint,text,timestamptz,bytea,bytea) from public,anon,authenticated;

-- Only the scheduled database owner can request and append audit headers.
do $$declare f record; begin
 for f in select p.oid::regprocedure as fn from pg_proc p join pg_namespace n on n.oid=p.pronamespace where n.nspname='extensions' and p.proname like 'http%' loop
  execute format('revoke execute on function %s from public,anon,authenticated',f.fn);
 end loop;
end$$;
create function one_audit_copy.sync() returns text language plpgsql security invoker set search_path='' as $$
declare
 secret text; api_key text; cursor_no bigint; original_cursor bigint; last_hash bytea;
 nonce text; ts bigint; signature text; status_code integer; content text;
 envelope jsonb; document jsonb; payload text; b jsonb;
 n bigint; k text; t timestamptz; prev bytea; ph bytea; bh bytea; v_source_tip bigint; expected_tip bytea;
 step text := 'offline'; err text; result text;
begin
 perform 1 from one_audit_copy.state where singleton for update;
 select decrypted_secret into secret from vault.decrypted_secrets where name='one_demo_replication_2226_v1';
 select decrypted_secret into api_key from vault.decrypted_secrets where name='one_demo_source_anon_2226_v1';
 if secret is null or api_key is null then
   update one_audit_copy.state set status='offline',last_checked_at=clock_timestamp(),error_code='config' where singleton;
   return 'offline';
 end if;
 select block_number,block_hash into cursor_no,last_hash from one_audit_copy.headers order by block_number desc limit 1;
 cursor_no:=coalesce(cursor_no,-1);
 original_cursor:=cursor_no;
 nonce:=encode(extensions.gen_random_bytes(16),'hex');
 ts:=extract(epoch from clock_timestamp())::bigint;
 signature:=encode(extensions.hmac('ONE-AUDIT-READ-v1|2226|'||cursor_no||'|'||ts||'|'||nonce,secret,'sha256'),'hex');
 begin
   perform set_config('http.curlopt_timeout_ms','10000',true);
   perform set_config('http.curlopt_connecttimeout_ms','5000',true);
   select r.status,r.content into status_code,content
   from extensions.http(row('POST','https://htllbeiwtkhbggtkeukg.supabase.co/rest/v1/rpc/one_network_audit_export',
     array[extensions.http_header('apikey',api_key),extensions.http_header('Authorization','Bearer '||api_key)],
     'application/json',jsonb_build_object('p_after',cursor_no,'p_timestamp',ts,'p_nonce',nonce,'p_signature',signature)::text
   )::extensions.http_request) r;
   if status_code is distinct from 200 then raise exception 'HTTP %',status_code; end if;
   step:='divergent';
   if content is null or length(content)>500000 then raise exception 'Unexpected reply'; end if;
   envelope:=content::jsonb;
   payload:=envelope->>'payload';
   if payload is null or (envelope->>'signature') is distinct from encode(extensions.hmac('ONE-AUDIT-RESPONSE-v1|'||payload,secret,'sha256'),'hex') then
     raise exception 'Invalid response signature';
   end if;
   document:=payload::jsonb;
   if document->>'node' is distinct from '2225'
      or document->>'nonce' is distinct from nonce
      or (document->>'after')::bigint is distinct from original_cursor
      or document->>'anchor_hash' is distinct from encode(last_hash,'hex')
      or jsonb_typeof(document->'blocks') is distinct from 'array'
      or jsonb_array_length(document->'blocks')>250
      or coalesce(document->>'tip_hash','') !~ '^[a-f0-9]{64}$' then
     raise exception 'Wrong source or anchor';
   end if;
   v_source_tip:=(document->>'tip')::bigint;
   if v_source_tip is null or v_source_tip<original_cursor then raise exception 'Source is behind copy'; end if;
   expected_tip:=decode(document->>'tip_hash','hex');
   for b in select value from jsonb_array_elements(document->'blocks') loop
     n:=(b->>'number')::bigint; k:=b->>'kind'; t:=(b->>'recorded_at')::timestamptz;
     if n is distinct from cursor_no+1 or n>v_source_tip
       or k is distinct from (case when n=0 then 'genesis' else 'activity' end)
       or t is null or not isfinite(t)
       or coalesce(b->>'previous_hash','') !~ '^[a-f0-9]{64}$'
       or coalesce(b->>'payload_hash','') !~ '^[a-f0-9]{64}$'
       or coalesce(b->>'hash','') !~ '^[a-f0-9]{64}$' then
       raise exception 'Invalid audit header';
     end if;
     prev:=decode(b->>'previous_hash','hex'); ph:=decode(b->>'payload_hash','hex'); bh:=decode(b->>'hash','hex');
     if prev is distinct from coalesce(last_hash,decode(repeat('00',32),'hex'))
       or (n=0 and ph is distinct from extensions.digest('ONE-DEMO-CHAIN-v1:GENESIS','sha256'))
       or bh is distinct from one_audit_copy.header_digest(n,k,t,prev,ph) then
       raise exception 'Header integrity failure';
     end if;
     insert into one_audit_copy.headers values(n,k,t,prev,ph,bh);
     cursor_no:=n; last_hash:=bh;
   end loop;
   if cursor_no=v_source_tip and last_hash is distinct from expected_tip then raise exception 'Tip mismatch'; end if;
   if cursor_no<v_source_tip and cursor_no-original_cursor<>250 then raise exception 'Incomplete batch'; end if;
   result:=case when cursor_no=v_source_tip then 'synced' else 'syncing' end;
   update one_audit_copy.state set status=result,last_success_at=clock_timestamp(),last_checked_at=clock_timestamp(),source_tip=v_source_tip,error_code=null where singleton;
   return result;
 exception when others then
   -- A rejected batch is rolled back completely. Never overwrite an existing copy.
   err:=case when step='offline' then coalesce('http_'||status_code::text,sqlstate) else sqlstate end;
   update one_audit_copy.state set status=step,last_checked_at=clock_timestamp(),error_code=err where singleton;
   return step;
 end;
end $$;
revoke all on function one_audit_copy.sync() from public,anon,authenticated;
create schema one_audit_health;
revoke all on schema one_audit_health from public,anon,authenticated;
grant usage on schema one_audit_health to anon,authenticated;
create function one_audit_health.status() returns jsonb language sql security definer set search_path='' as $$
 select jsonb_build_object('node','2226','status',case when status in ('synced','syncing') and (last_success_at is null or last_success_at<now()-interval '3 minutes') then 'offline' else status end,
 'last_sync_at',last_success_at) from one_audit_copy.state where singleton
$$;
revoke all on function one_audit_health.status() from public,anon,authenticated;
grant execute on function one_audit_health.status() to anon,authenticated;
create function public.one_network_health() returns jsonb language sql security invoker set search_path='' as $$
 select one_audit_health.status()
$$;
revoke all on function public.one_network_health() from public,anon,authenticated;
grant execute on function public.one_network_health() to anon,authenticated;
notify pgrst,'reload schema';

select cron.schedule('one-demo-audit-copy-2226','* * * * *','select one_audit_copy.sync()');
