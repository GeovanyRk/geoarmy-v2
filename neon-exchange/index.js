// Supabase Edge. Verify the user's session before any privileged request.
Deno.serve(async (req) => {
  const headers = {'Access-Control-Allow-Origin':'*','Access-Control-Allow-Headers':'authorization, x-client-info, apikey, content-type','Access-Control-Allow-Methods':'POST, OPTIONS','Cache-Control':'no-store'};
  const reply=(data,status=200)=>Response.json(data,{headers,status});
  if(req.method==='OPTIONS') return new Response(null,{headers});
  if(req.method!=='POST') return reply({},405);
  const auth=req.headers.get('authorization')||'';
  if(!/^Bearer [^ ]+$/i.test(auth)) return reply({},401);
  try {
    const url=Deno.env.get('SUPABASE_URL'), key=Deno.env.get('SUPABASE_SERVICE_ROLE_KEY');
    if(!url||!key) return reply({},503);
    const user=await fetch(url+'/auth/v1/user',{headers:{apikey:key,Authorization:auth}});
    if(!user.ok) return reply({},401);
    const {id}=await user.json();
    if(!id) return reply({},403);
    const x=await req.json();
    if(x?.actor!==id) return reply({},403);
    const history=x?.action==='history';
    if(!history && (x?.action!=='convert'||typeof x.id!=='string'||!/^[a-f0-9]{8}-[a-f0-9]{4}-4[a-f0-9]{3}-[89ab][a-f0-9]{3}-[a-f0-9]{12}$/i.test(x.id)||
      !['OWCOINS','VBUCKS'].includes(x.to)||!Number.isSafeInteger(x.received)||!Number.isSafeInteger(x.cost))) return reply({error:'INVALID'});
    const body={p_actor:id,p_action:x.action,...(history?{}:{p_request:x.id,p_to:x.to,p_receive:x.received,p_cost:x.cost})};
    const result=await fetch(url+'/rest/v1/rpc/ga_neon_exchange_v1',{method:'POST',headers:{apikey:key,Authorization:'Bearer '+key,'Content-Type':'application/json'},body:JSON.stringify(body)});
    const data=await result.json();
    if(!result.ok){
      if(data.message==='LOCKED') return reply({},403);
      if(['INVALID','REQUOTE','INSUFFICIENT','REVIEW','CONFLICT'].includes(data.message)) return reply({error:data.message});
      return reply({},503);
    }
    return reply(data);
  }catch{return reply({},503)}
});