-- ONE educational hash chain: audit of non-monetary activity records, not a cryptocurrency network.
create table one_internal.demo_chain_blocks (
 block_number bigint primary key check(block_number>=0),
 kind text not null check(kind in ('genesis','activity')),
 recorded_at timestamptz not null,
 previous_hash bytea not null check(octet_length(previous_hash)=32),
 payload_hash bytea not null check(octet_length(payload_hash)=32),
 block_hash bytea not null unique check(octet_length(block_hash)=32),
 check((block_number=0 and kind='genesis') or (block_number>0 and kind='activity'))
);
create table one_internal.demo_chain_head (
 singleton boolean primary key default true check(singleton),
 block_number bigint not null references one_internal.demo_chain_blocks(block_number),
 block_hash bytea not null check(octet_length(block_hash)=32)
);
alter table one_internal.demo_chain_blocks enable row level security;
alter table one_internal.demo_chain_head enable row level security;
revoke all on one_internal.demo_chain_blocks,one_internal.demo_chain_head from public,anon,authenticated;
create function one_internal.demo_chain_block_digest(p_number bigint,p_kind text,p_time timestamptz,p_previous bytea,p_payload bytea) returns bytea
language sql stable set search_path='' as $$
 select extensions.digest(jsonb_build_array('ONE-DEMO-BLOCK-v1',p_number,p_kind,to_char(p_time at time zone 'UTC','YYYY-MM-DD"T"HH24:MI:SS.US"Z"'),encode(p_previous,'hex'),encode(p_payload,'hex'))::text,'sha256');
$$;
create function one_internal.demo_chain_payload_digest(p_user uuid,p_activity text,p_name text,p_category text,p_units integer,p_time timestamptz,p_nonce bytea) returns bytea
language sql stable set search_path='' as $$
 select extensions.digest(jsonb_build_array('ONE-DEMO-ACTIVITY-v1',p_user::text,p_activity,p_name,p_category,p_units,to_char(p_time at time zone 'UTC','YYYY-MM-DD"T"HH24:MI:SS.US"Z"'),encode(p_nonce,'hex'))::text,'sha256');
$$;
revoke all on function one_internal.demo_chain_block_digest(bigint,text,timestamptz,bytea,bytea),one_internal.demo_chain_payload_digest(uuid,text,text,text,integer,timestamptz,bytea) from public,anon,authenticated;

-- Genesis contains no account or completion information.
with seed as (
 select clock_timestamp() as at,decode(repeat('00',32),'hex') as previous,extensions.digest('ONE-DEMO-CHAIN-v1:GENESIS','sha256') as payload
), genesis as (
 insert into one_internal.demo_chain_blocks(block_number,kind,recorded_at,previous_hash,payload_hash,block_hash)
 select 0,'genesis',at,previous,payload,one_internal.demo_chain_block_digest(0,'genesis',at,previous,payload) from seed returning block_number,block_hash
)
insert into one_internal.demo_chain_head(singleton,block_number,block_hash) select true,block_number,block_hash from genesis;

-- The singleton lock makes competing activity completions append in a single order.
create function one_internal.demo_chain_append(p_payload bytea) returns bigint
language plpgsql set search_path='' as $$
declare v_head one_internal.demo_chain_head%rowtype; v_no bigint; v_at timestamptz; v_hash bytea;
begin
 if p_payload is null or octet_length(p_payload)<>32 then raise exception 'ONE_INVALID_COMMITMENT';end if;
 select * into v_head from one_internal.demo_chain_head where singleton for update;
 if not found then raise exception 'ONE_CHAIN_HEAD_MISSING';end if;
 if not exists(select 1 from one_internal.demo_chain_blocks b where b.block_number=v_head.block_number and b.block_hash=v_head.block_hash) then raise exception 'ONE_CHAIN_HEAD_INVALID';end if;
 v_no:=v_head.block_number+1;
 v_at:=clock_timestamp();
 v_hash:=one_internal.demo_chain_block_digest(v_no,'activity',v_at,v_head.block_hash,p_payload);
 insert into one_internal.demo_chain_blocks(block_number,kind,recorded_at,previous_hash,payload_hash,block_hash) values(v_no,'activity',v_at,v_head.block_hash,p_payload,v_hash);
 update one_internal.demo_chain_head set block_number=v_no,block_hash=v_hash where singleton;
 return v_no;
end; $$;
revoke all on function one_internal.demo_chain_append(bytea) from public,anon,authenticated;

alter table one_internal.demo_completions add column chain_block bigint references one_internal.demo_chain_blocks(block_number),add column chain_nonce bytea check(octet_length(chain_nonce)=32);
-- Link existing authoritative server records without changing their amounts or timestamps.
do $backfill$
declare item record; v_nonce bytea; v_no bigint;
begin
 for item in select * from one_internal.demo_completions order by completed_at,user_id,activity_id loop
  v_nonce:=extensions.gen_random_bytes(32);
  v_no:=one_internal.demo_chain_append(one_internal.demo_chain_payload_digest(item.user_id,item.activity_id,item.activity_name,item.category,item.reward_units,item.completed_at,v_nonce));
  update one_internal.demo_completions set chain_block=v_no,chain_nonce=v_nonce where user_id=item.user_id and activity_id=item.activity_id;
 end loop;
end $backfill$;
alter table one_internal.demo_completions alter column chain_block set not null,alter column chain_nonce set not null,add constraint demo_completion_chain_unique unique(chain_block),add constraint demo_completion_chain_non_genesis check(chain_block>0);

create function one_internal.demo_chain_link_completion() returns trigger language plpgsql security definer set search_path='' as $$
begin
 new.chain_nonce:=extensions.gen_random_bytes(32);
 new.chain_block:=one_internal.demo_chain_append(one_internal.demo_chain_payload_digest(new.user_id,new.activity_id,new.activity_name,new.category,new.reward_units,new.completed_at,new.chain_nonce));
 return new;
end; $$;
revoke all on function one_internal.demo_chain_link_completion() from public,anon,authenticated;
create trigger one_link_activity_chain before insert on one_internal.demo_completions for each row execute function one_internal.demo_chain_link_completion();

-- Guard against accidental ordinary edits. Database owners can still change schema: not decentralized.
create function one_internal.demo_chain_prevent_edit() returns trigger language plpgsql set search_path='' as $$
begin raise exception 'ONE_CHAIN_APPEND_ONLY' using errcode='42501';end; $$;
revoke all on function one_internal.demo_chain_prevent_edit() from public,anon,authenticated;
create trigger one_chain_no_edit before update or delete on one_internal.demo_chain_blocks for each row execute function one_internal.demo_chain_prevent_edit();
create trigger one_chain_no_truncate before truncate on one_internal.demo_chain_blocks for each statement execute function one_internal.demo_chain_prevent_edit();
create trigger one_completion_no_edit before update on one_internal.demo_completions for each row execute function one_internal.demo_chain_prevent_edit();
-- Deleting an Auth account can still cascade its completion rows. Detached salted commitments
-- remain unlinkable to that account via the chain; no personal fields are copied into blocks.

-- Logged-in users see only their own latest receipts, not other participants or nonces.
create function one_rpc_internal.one_demo_chain_receipts() returns jsonb language plpgsql stable security definer set search_path='' as $$
declare v_uid uuid:=one_internal.require_demo_member(false);
begin
 return jsonb_build_object('total',(select count(*) from one_internal.demo_completions where user_id=v_uid),'receipts',coalesce((
 select jsonb_agg(jsonb_build_object('block',x.chain_block,'activity',x.activity_name,'recorded_at',x.recorded_at,'hash',x.block_hash,'previous_hash',x.previous_hash,'valid',x.valid) order by x.chain_block desc)
 from (select c.chain_block,c.activity_name,b.recorded_at,encode(b.block_hash,'hex') as block_hash,encode(b.previous_hash,'hex') as previous_hash,
 coalesce(b.kind='activity' and b.previous_hash=p.block_hash and b.block_hash=one_internal.demo_chain_block_digest(b.block_number,b.kind,b.recorded_at,b.previous_hash,b.payload_hash)
 and b.payload_hash=one_internal.demo_chain_payload_digest(c.user_id,c.activity_id,c.activity_name,c.category,c.reward_units,c.completed_at,c.chain_nonce),false) as valid
 from one_internal.demo_completions c join one_internal.demo_chain_blocks b on b.block_number=c.chain_block left join one_internal.demo_chain_blocks p on p.block_number=b.block_number-1
 where c.user_id=v_uid order by c.chain_block desc limit 30) x
 ),'[]'::jsonb));
end; $$;
create function public.one_demo_chain_receipts() returns jsonb language sql stable security invoker set search_path='' as $$select one_rpc_internal.one_demo_chain_receipts();$$;
revoke all on function one_rpc_internal.one_demo_chain_receipts(),public.one_demo_chain_receipts() from public,anon,authenticated;
grant execute on function one_rpc_internal.one_demo_chain_receipts(),public.one_demo_chain_receipts() to authenticated;

-- Administrative verification checks continuity, every hash, genesis, live commitments and head.
-- No account identifiers or personal data are included in the result.
create function one_rpc_internal.one_demo_chain_audit() returns jsonb language plpgsql stable security definer set search_path='' as $$
declare v_uid uuid:=one_internal.require_demo_member(true);v_blocks bigint;v_links bigint;v_bad bigint;v_bad_links bigint;v_tip one_internal.demo_chain_head%rowtype;v_tip_valid boolean;
begin
 with chain as (
  select b.*,row_number() over(order by block_number)-1 as expected_number,lag(block_hash) over(order by block_number) as preceding_hash from one_internal.demo_chain_blocks b
 )
 select count(*),count(*) filter(where block_number<>expected_number or block_hash<>one_internal.demo_chain_block_digest(block_number,kind,recorded_at,previous_hash,payload_hash) or
  (block_number=0 and (kind<>'genesis' or previous_hash<>decode(repeat('00',32),'hex') or payload_hash<>extensions.digest('ONE-DEMO-CHAIN-v1:GENESIS','sha256'))) or
  (block_number>0 and (kind<>'activity' or previous_hash is distinct from preceding_hash)))
 into v_blocks,v_bad from chain;
 select count(*),count(*) filter(where b.block_number is null or b.kind<>'activity' or b.payload_hash is distinct from one_internal.demo_chain_payload_digest(c.user_id,c.activity_id,c.activity_name,c.category,c.reward_units,c.completed_at,c.chain_nonce))
 into v_links,v_bad_links from one_internal.demo_completions c left join one_internal.demo_chain_blocks b on b.block_number=c.chain_block;
 select * into v_tip from one_internal.demo_chain_head where singleton;
 v_tip_valid:=coalesce(v_tip.block_number=v_blocks-1 and exists(select 1 from one_internal.demo_chain_blocks b where b.block_number=v_tip.block_number and b.block_hash=v_tip.block_hash),false);
 return jsonb_build_object('valid',v_blocks>0 and v_bad=0 and v_bad_links=0 and v_tip_valid,'blocks',v_blocks,'linked_records',v_links,'detached_commitments',greatest(v_blocks-1-v_links,0),'bad_blocks',v_bad,'bad_records',v_bad_links,'tip_valid',v_tip_valid,'tip_hash',encode(v_tip.block_hash,'hex'));
end; $$;
create function public.one_demo_chain_audit() returns jsonb language sql stable security invoker set search_path='' as $$select one_rpc_internal.one_demo_chain_audit();$$;
revoke all on function one_rpc_internal.one_demo_chain_audit(),public.one_demo_chain_audit() from public,anon,authenticated;
grant execute on function one_rpc_internal.one_demo_chain_audit(),public.one_demo_chain_audit() to authenticated;
