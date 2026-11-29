/* OWNER CONTROL - experimental branch. Fail closed until backend grants access. */
(() => {
  'use strict';
  const client = window.GeoArmyAccount?.client;
  if (!client) return;
  let generation = 0, activeUid = null, pending = null;
  const walletEnabled = window.GEOARMY_OWNER_WALLET_ENABLED === true;
  const section = document.createElement('section');
  section.hidden = true;
  section.setAttribute('aria-label','Owner Control');
  section.style.cssText='max-width:960px;margin:24px auto;padding:24px;border:1px solid #927339;border-radius:18px;background:linear-gradient(135deg,#191711,#101116);color:#f9efd6;box-shadow:0 16px 40px #0005';
  section.innerHTML = `<div style="color:#d9b763;font-size:12px;letter-spacing:.16em">GEO ARMY • PROPIETARIO</div>
  <h2 style="margin:8px 0 12px;color:#f8df99;font-size:26px">♛ OWNER CONTROL</h2>
  <p>Controles privados de tu cuenta. Los ajustes quedan registrados.</p>
  <form data-owner-form style="display:grid;gap:12px;max-width:640px">
  <label>Control <select name="action" required style="display:block;width:100%;padding:12px;color:#fff;background:#232329;border:1px solid #777;border-radius:8px"><option value="set_xp">Establecer experiencia (XP)</option><option value="set_streak">Establecer racha protegida</option></select></label>
  <label data-owner-currency hidden>Moneda <select name="currency"><option value="GCOIN">G-Coins</option><option value="VBUCKS">V-Bucks</option><option value="OWCOINS">OWCoins</option><option value="PAYPAL_USD">PayPal USD</option><option value="TWITCH_SUB">Twitch Sub</option></select></label>
  <label><span data-owner-value-label>Nuevo valor</span> <input name="value" type="number" min="0" max="1000000" step="1" required style="display:block;width:100%;padding:12px;color:#fff;background:#232329;border:1px solid #777;border-radius:8px"></label>
  <label>Motivo del ajuste <input name="reason" maxlength="300" required style="display:block;width:100%;padding:12px;color:#fff;background:#232329;border:1px solid #777;border-radius:8px"></label>
  <button type="submit" style="padding:12px;border:0;border-radius:8px;background:#d9b763;color:#15120a;font-weight:700;cursor:pointer">Aplicar cambio</button>
  <button type="button" data-owner-retry hidden style="padding:12px;border:1px solid #d9b763;border-radius:8px;background:#242017;color:#f8df99">Reintentar misma operación</button>
  <p data-owner-status role="status" aria-live="polite"></p>
  </form>
  <p style="font-size:13px;color:#c5bba9">${walletEnabled?"Billetera habilitada para pruebas; las operaciones respetan el saldo disponible y las reservas.":"Billetera deshabilitada hasta validar el servidor."} Puntos, premios y acceso universal a eventos: integración pendiente.</p>`;
  const form = section.querySelector('form');
  const action = form.elements.action, valueInput=form.elements.value, currencyRow=section.querySelector('[data-owner-currency]');
  if(walletEnabled){const opt=document.createElement('option');opt.value='adjust_wallet';opt.textContent='Añadir o retirar monedas';action.append(opt);}
  function syncInputs(){const wallet=action.value==='adjust_wallet';currencyRow.hidden=!wallet;valueInput.min=wallet?'-1000000':'0';valueInput.step=wallet&&form.elements.currency.value==='PAYPAL_USD'?'0.01':'1';section.querySelector('[data-owner-value-label]').textContent=wallet?'Cantidad (+ añadir, − retirar)':'Nuevo valor';}
  action.addEventListener('change',syncInputs);form.elements.currency.addEventListener('change',syncInputs);
  const status = section.querySelector('[data-owner-status]');
  const retry = section.querySelector('[data-owner-retry]');
  const submit = form.querySelector('[type=submit]');
  (document.querySelector('main') || document.body).append(section);
  function hide() { generation++; activeUid = null; pending = null; section.hidden=true; form.reset();syncInputs(); status.textContent=''; retry.hidden=true; submit.disabled=false; }
  async function verify() {
    const ticket=++generation;
    section.hidden=true;
    try {
      const session=await client.auth.getSession();
      const uid=session.data?.session?.user?.id;
      if(ticket!==generation) return;
      if(!uid || session.error){hide();return;}
      const result=await client.rpc('ga_is_my_owner_v1');
      if(ticket!==generation)return;
      if(result.error || result.data!==true){hide();return;}
      if(activeUid!==uid){pending=null;form.reset();syncInputs();status.textContent='';retry.hidden=true;submit.disabled=false;}
      activeUid=uid;section.hidden=false;
    } catch {if(ticket===generation)hide();}
  }
  async function apply() {
    if(!pending || !activeUid)return;
    const req=pending, uid=activeUid, ticket=generation;
    submit.disabled=true;retry.hidden=true;status.textContent='Procesando…';
    try{
      const session=await client.auth.getSession();
      if(session.error || session.data?.session?.user?.id!==uid){hide();return;}
      const result=req.p_action==='adjust_wallet'?await client.functions.invoke('ga-owner-wallet-v1',{body:{request:req.p_request,currency:req.p_currency,delta:req.p_value,reason:req.p_reason}}):await client.rpc('ga_owner_control_v1',req);
      if(generation!==ticket||activeUid!==uid)return;
      if(result.error) throw result.error;
      pending=null;submit.disabled=false;
      status.textContent='Cambio guardado. Actualiza Mi Geo Army para ver los valores.';
      form.reset();syncInputs();
    }catch{
      if(generation!==ticket||activeUid!==uid)return;
      status.textContent='No se pudo confirmar el resultado. Reintenta la misma operación para evitar duplicados.';
      retry.hidden=false;
    }
  }
  form.addEventListener('submit',e=>{
    e.preventDefault();
    if(!activeUid||pending||!form.reportValidity())return;
    const data=new FormData(form), value=Number(data.get('value')), reason=String(data.get('reason')).trim();
    const wallet=action.value==='adjust_wallet';
    if(!Number.isFinite(value)||Math.abs(value)>1000000||(!wallet&&(!Number.isInteger(value)||value<0))||(wallet&&value===0)||!reason)return;
    if(!window.confirm('¿Aplicar este ajuste exclusivamente a tu cuenta?'))return;
    pending={p_request:crypto.randomUUID(),p_action:String(data.get('action')),p_value:value,p_reason:reason};if(wallet)pending.p_currency=String(data.get('currency'));apply();
  });
  retry.addEventListener('click',apply);
  client.auth.onAuthStateChange((event,session)=>{
    if(event==='SIGNED_OUT'||!session){hide();return;}
    if(event==='TOKEN_REFRESHED'&&activeUid===session.user?.id)return;
    setTimeout(verify,0);
  });
  verify();
})();