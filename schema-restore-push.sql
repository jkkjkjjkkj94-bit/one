-- Re-enable optional ONE Web Push. Existing internal messages are not resent.
grant execute on function public.one_push_public_key(),public.one_push_subscribe(text,text,text),public.one_push_unsubscribe(text) to authenticated;
grant execute on function one_rpc_internal.one_push_public_key(),one_rpc_internal.one_push_subscribe(text,text,text),one_rpc_internal.one_push_unsubscribe(text) to authenticated;
grant execute on function public.one_push_service_claim(text),public.one_push_service_finish(text,bigint,bigint,integer,text),public.one_push_service_init(text,text,text) to service_role;
alter table one_internal.demo_notices enable trigger one_queue_message_push;
select cron.schedule('one-demo-push-worker','* * * * *','select one_internal.kick_push_worker()');
