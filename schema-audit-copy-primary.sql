-- ONE: read-only replication of non-monetary demo audit headers.
-- Before installing, provision identical random secrets in Vault in both projects,
-- name: one_demo_replication_2226_v1. Never commit the secret.

create schema one_network_rpc;
revoke all on schema one_network_rpc from public, anon, authenticated;
grant usage on schema one_network_rpc to anon;
create function one_network_rpc.export_audit(p_after bigint,p_timestamp bigint,p_nonce text,p_signature text)
returns jsonb language plpgsql security definer set search_path='' as $$
declare
  secret text; expected text; payload text;
begin
  if p_after is null or p_after < -1 or p_after > 9007199254740991
     or p_timestamp is null or abs(extract(epoch from clock_timestamp())-p_timestamp)>180
     or p_nonce is null or p_nonce !~ '^[a-f0-9]{32}$'
     or p_signature is null or p_signature !~ '^[a-f0-9]{64}$' then
    raise exception 'Not authorized' using errcode='42501';
  end if;
  select decrypted_secret into secret from vault.decrypted_secrets where name='one_demo_replication_2226_v1';
  if secret is null then raise exception 'Not authorized' using errcode='42501'; end if;
  expected := encode(extensions.hmac('ONE-AUDIT-READ-v1|2226|'||p_after||'|'||p_timestamp||'|'||p_nonce,secret,'sha256'),'hex');
  if extensions.digest(p_signature,'sha256') is distinct from extensions.digest(expected,'sha256') then
    raise exception 'Not authorized' using errcode='42501';
  end if;
  -- An atomic statement snapshots the tip, anchor and eligible headers.
  select jsonb_build_object(
    'node','2225','after',p_after,'nonce',p_nonce,
    'anchor_hash',(select encode(block_hash,'hex') from one_internal.demo_chain_blocks where block_number=p_after),
    'tip',h.block_number,'tip_hash',encode(h.block_hash,'hex'),
    'blocks',coalesce((select jsonb_agg(b.doc order by b.block_number) from (
      select block_number,jsonb_build_object(
        'number',block_number,'kind',kind,
        'recorded_at',to_char(recorded_at at time zone 'UTC','YYYY-MM-DD"T"HH24:MI:SS.US"Z"'),
        'previous_hash',encode(previous_hash,'hex'),'payload_hash',encode(payload_hash,'hex'),
        'hash',encode(block_hash,'hex')) as doc
      from one_internal.demo_chain_blocks where block_number>p_after and block_number<=h.block_number
      order by block_number limit 250
    ) b),'[]'::jsonb)
  )::text into payload from one_internal.demo_chain_head h where singleton;
  if payload is null then raise exception 'Audit unavailable'; end if;
  return jsonb_build_object('payload',payload,'signature',encode(extensions.hmac('ONE-AUDIT-RESPONSE-v1|'||payload,secret,'sha256'),'hex'));
end $$;
revoke all on function one_network_rpc.export_audit(bigint,bigint,text,text) from public,anon,authenticated;
grant execute on function one_network_rpc.export_audit(bigint,bigint,text,text) to anon;
create function public.one_network_audit_export(p_after bigint,p_timestamp bigint,p_nonce text,p_signature text)
returns jsonb language sql security invoker set search_path='' as $$
  select one_network_rpc.export_audit(p_after,p_timestamp,p_nonce,p_signature)
$$;
revoke all on function public.one_network_audit_export(bigint,bigint,text,text) from public,anon,authenticated;
grant execute on function public.one_network_audit_export(bigint,bigint,text,text) to anon;
notify pgrst,'reload schema';
