-- Retire ONE Web Push without changing the in-app notice center.
alter table one_internal.demo_notices disable trigger one_queue_message_push;
select cron.unschedule(jobid) from cron.job where jobname='one-demo-push-worker';
revoke all on function public.one_push_public_key(),public.one_push_subscribe(text,text,text),public.one_push_unsubscribe(text),public.one_push_service_claim(text),public.one_push_service_finish(text,bigint,bigint,integer,text),public.one_push_service_init(text,text,text) from public,anon,authenticated,service_role;
revoke all on function one_rpc_internal.one_push_public_key(),one_rpc_internal.one_push_subscribe(text,text,text),one_rpc_internal.one_push_unsubscribe(text) from public,anon,authenticated,service_role;
delete from one_internal.push_subscriptions;
delete from one_internal.push_worker_tickets;
-- Retained inactive schema and migration history; app messages and reads are unchanged.
