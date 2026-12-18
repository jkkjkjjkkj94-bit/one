import webpush from "npm:web-push@3.6.7";
const json=(status:number,body:unknown)=>new Response(JSON.stringify(body),{status,headers:{"Content-Type":"application/json","Cache-Control":"no-store"}});
const project=Deno.env.get("SUPABASE_URL")??"";
const service=Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")??"";
async function rpc(name:string,params:Record<string,unknown>){
 if(!project||!service)throw new Error("service unavailable");
 const response=await fetch(project+"/rest/v1/rpc/"+name,{method:"POST",headers:{"apikey":service,"Authorization":"Bearer "+service,"Content-Type":"application/json"},body:JSON.stringify(params)});
 if(!response.ok)throw new Error(response.status===403?"access denied":"database error");
 return await response.json();
}
function isPushEndpoint(value:unknown):value is string{
 if(typeof value!=="string"||value.length>2048)return false;
 try{
  const url=new URL(value);
  return url.protocol==="https:"&&!url.username&&!url.password&&!url.port&&!url.hash&&
    (/^(fcm\.googleapis\.com|updates\.push\.services\.mozilla\.com|push\.services\.mozilla\.com|[a-z0-9-]+\.push\.apple\.com)$/).test(url.hostname);
 }catch{return false;}
}
type Job={notice_id:number;subscription_id:number;attempt:number;endpoint:string;p256dh:string;auth:string};
Deno.serve(async(req:Request)=>{
 if(req.method!=="POST")return json(405,{error:"method not allowed"});
 const token=req.headers.get("x-one-dispatch")??"";
 if(!/^[a-f0-9]{64}$/.test(token))return json(401,{error:"unauthorized"});
 let batch;
 try{batch=await rpc("one_push_service_claim",{p_token:token});}catch{return json(401,{error:"unauthorized or unavailable"});}
 if(!batch?.initialized){
  try{
   const keys=webpush.generateVAPIDKeys();
   await rpc("one_push_service_init",{p_token:token,p_public:keys.publicKey,p_private:keys.privateKey});
   return json(200,{initialized:true});
  }catch{return json(503,{error:"initialization unavailable"});}
 }
 if(!/^[a-zA-Z0-9_-]{87}$/.test(batch.public_key??"")||!/^[a-zA-Z0-9_-]{43}$/.test(batch.private_key??"")||!Array.isArray(batch.jobs))return json(503,{error:"invalid batch"});
 const stats={accepted:0,retry:0,failed:0,expired:0};
 await Promise.all((batch.jobs as Job[]).slice(0,10).map(async job=>{
  let result:"accepted"|"retry"|"failed"|"expired"="failed";
  if(isPushEndpoint(job.endpoint)&&/^[a-zA-Z0-9_-]{87}$/.test(job.p256dh)&&/^[a-zA-Z0-9_-]{22}$/.test(job.auth)){
   try{
    await webpush.sendNotification({endpoint:job.endpoint,keys:{p256dh:job.p256dh,auth:job.auth}},JSON.stringify({tag:"one-message-"+job.notice_id}),{
     vapidDetails:{subject:"https://jkkjkjjkkj94-bit.github.io/one/",publicKey:batch.public_key,privateKey:batch.private_key},TTL:3600,urgency:"normal",timeout:8000
    });
    result="accepted";
   }catch(err){
    const code=typeof err==="object"&&err!==null&&"statusCode" in err?Number(err.statusCode):0;
    result=code===404||code===410?"expired":code===429||code>=500||code===0?"retry":"failed";
   }
  }
  stats[result]++;
  try{await rpc("one_push_service_finish",{p_token:token,p_notice:job.notice_id,p_subscription:job.subscription_id,p_attempt:job.attempt,p_result:result});}catch{/* Worker will retry a stale claim; do not leak endpoint or credentials. */}
 }));
 return json(200,{processed:batch.jobs.length,...stats});
});
