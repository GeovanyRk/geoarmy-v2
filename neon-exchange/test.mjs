import assert from 'node:assert/strict'
import fs from 'node:fs'
const page=fs.readFileSync('mi-geoarmy.html','utf8')
for(const match of page.matchAll(/<script>([\s\S]*?)<\/script>/g))new Function(match[1])
const fragment=page.slice(page.indexOf('    let gxActor='),page.indexOf('    var walletSeq = 0;'))
assert(fragment.includes('showExchange'))
class Element {
 children=[];hidden=true
 setAttribute(k,v){this[k]=v}
 append(el){this.children.push(el)}
 replaceChildren(){this.children=[]}
 querySelector(k){return this[k]??=new Element()}
}
for(const enabled of [false,true]){
 const panel=new Element(),document={getElementById:()=>panel,createElement:()=>new Element()}
 const cache=new Map()
 const storage={getItem:k=>cache.get(k),setItem:(k,v)=>cache.set(k,v),removeItem:k=>cache.delete(k)}
 let done=0, ids=[]
 const api=new Function('document','localStorage','loadWallets',
   'var walletSeq=1;'+fragment.replace(/const connected = (true|false);/, 'const connected = '+enabled+';')+
   'gxActor="actor";return {showExchange,gxClear}') (document,storage,()=>done++)
 const pos={available_to_redeem:1300,balance:1400,reserved:100,can_redeem:true,debt:0,pending_penalty:0}
 const positions={OWCOINS:pos,VBUCKS:pos}
 const sb={auth:{getSession:async()=>({data:{session:null}})},functions:{invoke:async(name,{body})=>{
   assert(enabled)
   if(body.action==='history')return {data:{history:[]}}
   ids.push(body.id)
   if(ids.length===1)throw Error('network')
   return {data:body}
 }}}
 const run=()=>api.showExchange(sb,1,positions,'actor')
 await run();assert(panel.hidden)
 sb.auth.getSession=async()=>({data:{session:{user:{id:'actor'}}}})
 await run();assert(!panel.hidden)
 const btn=panel['.gx-submit']
 for(const [i,prices] of [[77,193,308,385,577,770],[1300,2600,5200]].entries()){
   panel['.gx-tabs'].children[i].onclick()
   assert.equal(panel['.gx-grid'].children.length,prices.length)
   for(const [j,c] of prices.entries()){
     panel['.gx-grid'].children[j].onclick()
     assert(panel.output.textContent.replaceAll(',','').includes(String(c)))
     assert.equal(btn.hidden,!enabled)
     assert.equal(btn.disabled,c>1300)
   }
 }
 if(enabled){
   panel['.gx-grid'].children[0].onclick()
   await Promise.all([btn.onclick(),btn.onclick()])
   assert.equal(ids.length,1)
   await run();await btn.onclick()
   assert.equal(ids[0],ids[1]);assert.equal(done,1);assert.equal(cache.size,0)
   pos.pending_penalty=1;await run();panel['.gx-grid'].children[0].onclick();assert(btn.disabled)
 }
 api.gxClear();assert(panel.hidden);assert.equal(panel.output.textContent,'')
}
let handler,body,auth=true
const Deno={serve:f=>handler=f,env:{get:()=> 'local'}}
const fetch=async(url,options)=>{
 if(url.endsWith('/user'))return Response.json({id:'verified'},{status:auth?200:401})
 body=JSON.parse(options.body);return Response.json({history:[]})
}
new Function('Deno','fetch',fs.readFileSync('neon-exchange/index.js','utf8'))(Deno,fetch)
const call=(x,token='Bearer mock')=>handler(new Request('https://localhost',{method:'POST',headers:{Authorization:token},body:JSON.stringify({actor:'verified',...x})}))
assert.equal((await call({},'')).status,401)
auth=false;assert.equal((await call({action:'history'})).status,401);auth=true
assert.equal((await call({action:'history',actor:'other'})).status,403)
await call({action:'history',p_actor:'other'});assert.equal(body.p_actor,'verified')
assert.equal((await (await call({action:'convert'})).json()).error,'INVALID')
await call({action:'convert',id:crypto.randomUUID(),to:'VBUCKS',received:800,cost:308,p_actor:'other'})
assert.equal(body.p_actor,'verified');assert.equal(body.p_cost,308)
console.log('OK: syntax, authenticated profile, nine quotes, reserved funds, pending penalty, duplicate clicks, retry, session clear, Edge identity')