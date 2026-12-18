// Retired: ONE notifications now appear only in its authenticated inbox.
Deno.serve(()=>new Response(JSON.stringify({error:'ONE_PUSH_DISABLED'}),{
 status:410,headers:{'Content-Type':'application/json','Cache-Control':'no-store'}
}));
