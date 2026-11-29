// Deployment candidate for a dedicated Edge Function. Do not deploy from this docs folder.
// Requires SUPABASE_URL, SUPABASE_ANON_KEY, SUPABASE_SERVICE_ROLE_KEY in the server environment.
const origins = new Set(["https://geoarmy.tv","https://www.geoarmy.tv","https://geovanyrk.github.io"]);
Deno.serve(async (req: Request) => {
  const origin=req.headers.get("origin")||"";
  if(!origins.has(origin))return new Response(null,{status:403});
  const headers={"Access-Control-Allow-Origin":origin,"Access-Control-Allow-Headers":"authorization, apikey, content-type, x-client-info","Access-Control-Allow-Methods":"POST, OPTIONS","Vary":"Origin","Content-Type":"application/json","Cache-Control":"no-store"};
  const reply=(status:number,body:unknown)=>new Response(JSON.stringify(body),{status,headers});
  if(req.method==="OPTIONS")return new Response(null,{status:204,headers});
  if(req.method!=="POST")return reply(405,{error:"method_not_allowed"});
  const url=Deno.env.get("SUPABASE_URL"), anon=Deno.env.get("SUPABASE_ANON_KEY"), service=Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  if(!url||!anon||!service)return reply(503,{error:"not_configured"});
  const bearer=req.headers.get("authorization");
  if(!bearer||!/^Bearer [^ ]+$/.test(bearer))return reply(401,{error:"unauthorized"});
  try{
    const who=await fetch(url+"/auth/v1/user",{headers:{apikey:anon,Authorization:bearer}});
    if(!who.ok)return reply(401,{error:"unauthorized"});
    const user=await who.json();
    if(typeof user.id!=="string")return reply(401,{error:"unauthorized"});
    const body=await req.text();
    if(body.length>4096)return reply(413,{error:"invalid_request"});
    let input;
    try{input=JSON.parse(body)}catch{return reply(400,{error:"invalid_request"})}
    if(!input||Object.keys(input).some(k=>!["request","currency","delta","reason"].includes(k))||
      typeof input.request!=="string"||!(/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(input.request))||
      !["GCOIN","VBUCKS","OWCOINS","PAYPAL_USD","TWITCH_SUB"].includes(input.currency)||
      typeof input.delta!=="number"||!Number.isFinite(input.delta)||input.delta===0||Math.abs(input.delta)>1000000||
      typeof input.reason!=="string"||!input.reason.trim()||input.reason.trim().length>300)return reply(400,{error:"invalid_request"});
    const res=await fetch(url+"/rest/v1/rpc/ga_owner_wallet_adjust_v1",{
      method:"POST",headers:{apikey:service,Authorization:"Bearer "+service,"Content-Type":"application/json"},
      body:JSON.stringify({p_actor:user.id,p_request:input.request,p_currency:input.currency,p_delta:input.delta,p_reason:input.reason.trim()})
    });
    if(!res.ok)return reply(res.status===403?403:409,{error:"adjustment_not_confirmed"});
    return reply(200,await res.json());
  }catch{return reply(503,{error:"adjustment_not_confirmed"})}
});
