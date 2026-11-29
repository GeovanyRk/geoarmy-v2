/* OWNER CONTROL: branch candidate. No feature flags enabled by this file. */
(() => {
'use strict';
const client=window.GeoArmyAccount?.client;
if(!client)return;
const wallet=window.GEOARMY_OWNER_WALLET_ENABLED===true;
const recovery=wallet&&window.GEOARMY_OWNER_WALLET_RECOVERY_ENABLED===true;
const vps=window.GEOARMY_OWNER_VPS_ENABLED===true;
const api='https://geoarmy.duckdns.org/api/owner/v1';
let generation=0,uid=null,pending=null,busy=false,auxBusy=false;
const root=document.createElement('section');
root.hidden=true;root.setAttribute('aria-label','Owner Control');
root.style.cssText='max-width:960px;margin:24px auto;padding:24px;border:1px solid #927339;border-radius:18px;background:linear-gradient(135deg,#191711,#101116);color:#f9efd6;box-shadow:0 16px 40px #0005';
root.innerHTML=`<style>
[data-ga-owner] label{display:block;margin:8px 0}
[data-ga-owner] input,[data-ga-owner] select{display:block;box-sizing:border-box;width:100%;padding:10px;border:1px solid #777;border-radius:8px;background:#232329;color:#fff}
[data-ga-owner] button{padding:10px 14px;border:1px solid #aa884c;border-radius:8px;background:#d9b763;color:#15120a;font-weight:700;cursor:pointer;margin:4px 4px 4px 0}
[data-ga-owner] button:disabled{opacity:.5;cursor:default}
[data-ga-owner] pre{white-space:pre-wrap;overflow-wrap:anywhere;font-size:13px;max-height:260px;overflow:auto}
[data-ga-owner] [hidden]{display:none!important}
</style><div data-ga-owner>
<div style="color:#d9b763;font-size:12px;letter-spacing:.16em">GEO ARMY • PROPIETARIO</div>
<h2 style="color:#f8df99">♛ OWNER CONTROL</h2><p>Ajustes exclusivos, auditados y separados de las competiciones.</p>
<p data-resources role="status"></p>
<form style="max-width:640px">
<label>Control<select name="action"><option value="set_xp">Establecer XP</option><option value="set_streak">Establecer racha protegida</option></select></label>
<label data-currency hidden>Moneda<select name="currency"><option value="GCOIN">G-Coins</option><option value="VBUCKS">V-Bucks</option><option value="OWCOINS">OWCoins</option><option value="PAYPAL_USD">PayPal USD</option><option value="TWITCH_SUB">Twitch Sub</option></select></label>
<label data-value>Valor<input name="value" type="number" min="0" max="1000000" step="1" required></label>
<label data-original hidden><span data-original-label>ID de la operación original</span><input name="original" maxlength="36" autocomplete="off"></label>
<label>Motivo<input name="reason" maxlength="300" required></label>
<button type="submit">Aplicar cambio</button><button data-retry type="button" hidden>Reintentar misma operación</button>
<p data-status role="status" aria-live="polite"></p>
</form>
<div data-vps hidden>
<hr><h3>OWNER SANDBOX</h3><p>Simulaciones sin premios reales ni consumo de oportunidades.</p>
<label>Juego<select data-game></select></label><label data-sim-action-row hidden>Acción<select data-sim-action></select></label><label data-sim-amount-row hidden>Apuesta simulada<input data-sim-amount type="number" min="10" max="100" step="1" value="10"></label>
<label data-practice-answer-row hidden>Respuesta de práctica<input data-practice-answer maxlength="256" autocomplete="off"></label><button type="button" data-play>Simular</button><button type="button" data-reset>Reiniciar simulaciones</button>
<p data-sim role="status"></p>
<hr><h3>Protecciones y actividad</h3>
<button type="button" data-refresh>Actualizar recursos</button><button type="button" data-history>Historial de puntos</button><button type="button" data-preview>Vista previa de tienda y pase</button>
<pre data-info></pre></div>
<p style="font-size:13px;color:#c5bba9">Las protecciones globales y el acceso universal requieren validación. Los controles del VPS y billeteras permanecen deshabilitados hasta aprobar las pruebas de integración.</p></div>`;
root.setAttribute('data-ga-owner-root','');
(document.querySelector('main')||document.body).append(root);
const $=s=>root.querySelector(s),form=$('form'),action=form.elements.action,value=form.elements.value,original=form.elements.original,submit=$('[type=submit]'),retry=$('[data-retry]'),status=$('[data-status]'),game=$('[data-game]');
const simActions={imperio:[['status','Estado'],['join','Entrar'],['recovery','Recuperar']],arena:[['train','Entrenar'],['status','Estado'],['challenge','Duelo']],atracos:[['start','Iniciar'],['join','Unirse'],['status','Estado'],['tick','Consultar resolución'],['advance','Adelantar temporizador']],forajidos:[['status','Estado'],['optin','Activar'],['optout','Salir'],['steal','Robar'],['wanted','Buscados']],expediciones:[['start','Iniciar'],['status','Estado'],['catalog','Catálogo'],['tick','Consultar resolución'],['advance','Adelantar temporizador']],tesoros:[['relics','Reliquias'],['tick','Consultar resolución']]};
function syncSim(){const sel=$('[data-sim-action]'),a=Object.hasOwn(simActions,game.value)?simActions[game.value]:[],prev=sel.value;sel.replaceChildren();for(const [v,label] of a){const o=document.createElement('option');o.value=v;o.textContent=label;sel.append(o)}if(a.some(x=>x[0]===prev))sel.value=prev;$('[data-sim-action-row]').hidden=!a.length;$('[data-sim-amount-row]').hidden=game.value!=='dados';$('[data-practice-answer-row]').hidden=game.value!=='onepiece:practice';if(game.value!=='onepiece:practice')$('[data-practice-answer]').value='';}
game.addEventListener('change',syncSim);
function option(v,label){const o=document.createElement('option');o.value=v;o.textContent=label;action.append(o)}
if(wallet)option('adjust_wallet','Añadir o retirar monedas');
if(recovery)option('recover_wallet','Recuperar débito de billetera');
if(vps){option('points_add','Añadir puntos Geo Army');option('points_remove','Retirar puntos Geo Army');option('points_set','Establecer puntos Geo Army');option('points_recover','Recuperar débito de puntos');$('[data-vps]').hidden=false;}
function sync(){const a=action.value,w=a==='adjust_wallet',r=a==='recover_wallet',p=a==='points_recover';$('[data-currency]').hidden=!w;$('[data-original]').hidden=!(r||p);original.required=r||p;original.maxLength=r?19:36;original.inputMode=r?'numeric':'text';$('[data-original-label]').textContent=r?'ID numérico de la transacción original':'UUID de la operación original';$('[data-value]').hidden=r;value.required=!r;value.min=w?'-1000000':(a==='points_add'||a==='points_remove'||p?'1':'0');value.step=w&&form.elements.currency.value==='PAYPAL_USD'?'0.01':'1';}
action.addEventListener('change',sync);form.elements.currency.addEventListener('change',sync);
function resetForm(){form.reset();sync()}
function clear(){generation++;uid=null;pending=null;busy=false;auxBusy=false;root.hidden=true;resetForm();status.textContent='';retry.hidden=true;submit.disabled=false;for(const q of ['[data-resources]','[data-info]','[data-sim]'])$(q).textContent='';game.replaceChildren();$('[data-practice-answer]').value='';syncSim();}
function current(t,u){return t===generation&&u===uid&&!!u}
async function sessionFor(u){const s=await client.auth.getSession();if(s.error||s.data?.session?.user?.id!==u)throw Error('session_changed');return s.data.session}
async function request(path,u,body){const s=await sessionFor(u);const res=await fetch(api+path,{method:body===undefined?'GET':'POST',headers:{Authorization:'Bearer '+s.access_token,...(body===undefined?{}:{'Content-Type':'application/json'})},...(body===undefined?{}:{body:JSON.stringify(body)}),cache:'no-store',redirect:'error'});if(!res.ok)throw Error('http_'+res.status);return await res.json()}
async function verify(){const t=++generation;root.hidden=true;try{const s=await client.auth.getSession(),u=s.data?.session?.user?.id;if(t!==generation)return;if(s.error||!u){clear();return}const a=await client.rpc('ga_is_my_owner_v1');if(t!==generation)return;if(a.error||a.data!==true){clear();return}if(uid!==u){pending=null;busy=false;auxBusy=false;resetForm();retry.hidden=true;submit.disabled=false;status.textContent='';}uid=u;root.hidden=false;if(vps)refresh();}catch{if(t===generation)clear()}}
async function refresh(){const t=generation,u=uid;if(!u||!vps)return;try{const [p,g,h]=await Promise.all([request('/points',u),request('/sandbox/games',u),request('/protections',u)]);if(!current(t,u))return;$('[data-resources]').textContent='Puntos Geo Army: '+(Number.isSafeInteger(p.points)?p.points:'No disponible');const prev=game.value;game.replaceChildren();for(const name of Array.isArray(g.games)?g.games:[]){if(typeof name!=='string')continue;const o=document.createElement('option');o.value=name;o.textContent=name;game.append(o)}if([...game.options].some(o=>o.value===prev))game.value=prev;syncSim();$('[data-info]').textContent='Protección económica global: '+(h.globalEconomyProtection===true?'activa':'pendiente')+'\nExclusión ranking de puntos: '+(h.pointsRankingExcluded===true?'activa':'pendiente');}catch{if(current(t,u))$('[data-resources]').textContent='Recursos del VPS no disponibles.'}}
async function apply(){if(!pending||!uid||busy)return;const req=pending,u=uid,t=generation;busy=true;submit.disabled=true;retry.hidden=true;status.textContent='Procesando…';try{await sessionFor(u);let result;if(req.action.startsWith('points_')){const a=req.action.slice(7);result=await request(a==='recover'?'/points/recover':'/points',u,a==='recover'?{requestId:req.id,originalRequestId:req.original,amount:req.value,reason:req.reason}:{requestId:req.id,action:a,amount:req.value,reason:req.reason});if(result?.requestId!==req.id)throw Error('unconfirmed');}else if(req.action==='adjust_wallet'||req.action==='recover_wallet'){const r=await client.functions.invoke('ga-owner-wallet-v1',{body:req.action==='recover_wallet'?{request:req.id,originalTransactionId:req.original,reason:req.reason}:{request:req.id,currency:req.currency,delta:req.value,reason:req.reason}});if(r.error||!r.data?.transaction_id)throw Error('unconfirmed');result=r.data;}else{const r=await client.rpc('ga_owner_control_v1',{p_request:req.id,p_action:req.action,p_value:req.value,p_reason:req.reason});if(r.error||!r.data)throw Error('unconfirmed');result=r.data;}if(!current(t,u))return;pending=null;submit.disabled=false;resetForm();status.textContent='Cambio confirmado. Actualiza tu perfil para ver los valores.';if(vps)refresh();}catch{if(current(t,u)){status.textContent='Resultado no confirmado. Reintenta con el mismo identificador.';retry.hidden=false;}}finally{if(current(t,u))busy=false;}}
form.addEventListener('submit',e=>{e.preventDefault();if(!uid||pending||busy||!form.reportValidity())return;const a=action.value,n=Number(value.value),reason=form.elements.reason.value.trim(),id=original.value.trim(),r=a==='recover_wallet',p=a==='points_recover',w=a==='adjust_wallet';if(!reason||(!r&&(!Number.isFinite(n)||Math.abs(n)>1000000||(!w&&!Number.isInteger(n))||(!w&&n<0)))||(w&&n===0)||((a==='points_add'||a==='points_remove'||p)&&n<=0)||(p&&!(/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(id)))||(r&&!(/^[1-9][0-9]{0,18}$/.test(id))))return;if(!confirm('¿Aplicar este ajuste únicamente a tu cuenta?'))return;pending={id:crypto.randomUUID(),action:a,value:n,reason,original:id,currency:form.elements.currency.value};apply()});
retry.addEventListener('click',apply);
async function aux(path,body,out){if(!uid||auxBusy||!vps)return;const t=generation,u=uid;auxBusy=true;try{const r=await request(path,u,body);if(current(t,u))$(out).textContent=JSON.stringify(r,null,2);}catch{if(current(t,u))$(out).textContent='Operación no confirmada. No se reintentó automáticamente.';}finally{if(current(t,u))auxBusy=false;}}
$('[data-play]').addEventListener('click',()=>{if(!game.value)return;const body={game:game.value};if(Object.hasOwn(simActions,game.value))body.action=$('[data-sim-action]').value;if(game.value==='dados'){const amount=Number($('[data-sim-amount]').value);if(!Number.isInteger(amount)||amount<10||amount>100){$('[data-sim]').textContent='Apuesta simulada entre 10 y 100.';return;}body.amount=amount;}if(game.value==='onepiece:practice'){const answer=$('[data-practice-answer]').value;if(answer.trim()){if(new TextEncoder().encode(answer).length>256){$('[data-sim]').textContent='Respuesta demasiado larga.';return;}body.answer=answer;}}aux('/sandbox/play',body,'[data-sim]')});
$('[data-reset]').addEventListener('click',()=>{if(confirm('¿Reiniciar solo el estado simulado?'))aux('/sandbox/reset',{},'[data-sim]')});
$('[data-history]').addEventListener('click',()=>aux('/history/points',undefined,'[data-info]'));
$('[data-preview]').addEventListener('click',()=>aux('/content',undefined,'[data-info]'));
$('[data-refresh]').addEventListener('click',refresh);
client.auth.onAuthStateChange((event,s)=>{if(event==='SIGNED_OUT'||!s){clear();return}if(uid&&uid!==s.user?.id)clear();if(event==='TOKEN_REFRESHED'&&uid===s.user?.id)return;setTimeout(verify,0)});
sync();verify();
})();