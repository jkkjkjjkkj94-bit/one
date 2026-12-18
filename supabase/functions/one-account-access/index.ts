// ONE native Auth access management. The browser never receives a service credential.
const APP_ORIGIN='https://jkkjkjjkkj94-bit.github.io';
const URL_ROOT=Deno.env.get('SUPABASE_URL')||'';
const SERVICE=Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')||'';
const ANON=Deno.env.get('SUPABASE_ANON_KEY')||SERVICE;
const UUID=/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const cors={'Access-Control-Allow-Origin':APP_ORIGIN,'Access-Control-Allow-Headers':'authorization,apikey,x-client-info,content-type','Access-Control-Allow-Methods':'POST, OPTIONS','Vary':'Origin','Cache-Control':'no-store'};
const json=(status:number,data:object)=>new Response(JSON.stringify(data),{status,headers:{...cors,'Content-Type':'application/json'}});
const privateHeaders={'apikey':SERVICE,'Authorization':'Bearer '+SERVICE,'Content-Type':'application/json'};
Deno.serve(async(req:Request)=>{
 const origin=req.headers.get('origin');
 if(origin&&origin!==APP_ORIGIN)return json(403,{error:'ONE_ACCESS_DENIED'});
 if(req.method==='OPTIONS')return new Response(null,{status:204,headers:cors});
 if(req.method!=='POST')return json(405,{error:'ONE_METHOD'});
 const bearer=req.headers.get('authorization')||'';
 if(!/^Bearer [A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+$/.test(bearer)||bearer.length>8192)return json(401,{error:'ONE_ACCESS_DENIED'});
 if(!URL_ROOT||!SERVICE)return json(503,{error:'ONE_UNAVAILABLE'});
 try{
  // Auth server verifies the actual caller. Never trust an actor ID from the body.
  const check=await fetch(URL_ROOT+'/auth/v1/user',{headers:{apikey:ANON,Authorization:bearer},signal:AbortSignal.timeout(10000)});
  if(!check.ok)return json(401,{error:'ONE_ACCESS_DENIED'});
  const user=await check.json();
  if(typeof user.id!=='string'||!UUID.test(user.id))return json(401,{error:'ONE_ACCESS_DENIED'});
  const raw=await req.text();
  if(raw.length>1024)return json(400,{error:'ONE_INVALID_ACCOUNT'});
  let body;try{body=JSON.parse(raw)}catch{return json(400,{error:'ONE_INVALID_ACCOUNT'})}
  if(!body||typeof body.blocked!=='boolean'||typeof body.agency!=='string'||!/^\d{3}$/.test(body.agency)||typeof body.server!=='string'||!/^\d{3,4}$/.test(body.server)||typeof body.account!=='string'||!/^\d{4,20}$/.test(body.account))return json(400,{error:'ONE_INVALID_ACCOUNT'});
  const target=await fetch(URL_ROOT+'/rest/v1/rpc/one_access_resolve_target',{method:'POST',headers:privateHeaders,body:JSON.stringify({p_actor:user.id,p_agency:body.agency,p_server:body.server,p_account:body.account}),signal:AbortSignal.timeout(10000)});
  if(!target.ok)return json(target.status===400||target.status===401||target.status===403?403:503,{error:'ONE_ACCOUNT_PROTECTED'});
  const id=await target.json();
  if(typeof id!=='string'||!UUID.test(id)||id===user.id)return json(403,{error:'ONE_ACCOUNT_PROTECTED'});
  // Official Auth Admin endpoint: native ban denies new login and refresh.
  const update=await fetch(URL_ROOT+'/auth/v1/admin/users/'+id,{method:'PUT',headers:privateHeaders,body:JSON.stringify({ban_duration:body.blocked?'876000h':'none'}),signal:AbortSignal.timeout(10000)});
  if(!update.ok)return json(502,{error:'ONE_AUTH_UPDATE_FAILED'});
  const data=await update.json(),updated=data.user??data;
  if(updated.id!==id||Boolean(updated.banned_until&&Date.parse(updated.banned_until)>Date.now())!==body.blocked)return json(502,{error:'ONE_AUTH_UPDATE_UNCONFIRMED'});
  return json(200,{ok:true,blocked:body.blocked});
 }catch{return json(503,{error:'ONE_UNAVAILABLE'})}
});
