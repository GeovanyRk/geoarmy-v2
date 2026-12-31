(() => {
  'use strict';
  const root = document.getElementById('city');
  const sb = window.GeoArmyAccount?.client;
  if (!sb?.auth || window.top !== window.self) return;
  const api = 'https://geoarmy.duckdns.org/api/neon-city-web/v1/';
  let revision = 0, port, timer, controller, uid;
  function reset() {
    ++revision;
    clearTimeout(timer);
    controller?.abort();
    port?.close();
    uid = null;
    root.textContent = '🔒 PRÓXIMAMENTE';
  }
  async function session() {
    const {data,error} = await sb.auth.getSession();
    return !error && data?.session?.user?.id && data.session.access_token ? data.session : null;
  }
  async function call(id, method, path, body) {
    const current = await session();
    if (revision !== id || !current || current.user.id !== uid) throw Error();
    const headers = {Authorization:'Bearer '+current.access_token};
    if (method === 'POST') Object.assign(headers,{'Content-Type':'application/json','X-Neon':'1'});
    const response = await fetch(api+path, {method,headers,body,cache:'no-store',
      credentials:'omit',redirect:'error',referrerPolicy:'no-referrer',
      signal:AbortSignal.any([controller.signal,AbortSignal.timeout(15000)])});
    if (revision !== id) throw Error();
    if ([401,403].includes(response.status)) { reset(); throw Error(); }
    return response;
  }
  async function load(id) {
    try {
      const current = await session();
      if (!current || id !== revision) return;
      uid = current.user.id;
      const rpc = await sb.rpc('ga_is_my_owner_v1');
      if (rpc.error || rpc.data !== true || id !== revision) return;
      const response = await call(id,'GET','vista');
      if (!response.ok) throw Error();
      const {html} = await response.json();
      if (typeof html !== 'string' || id !== revision) return;
      const frame = document.createElement('iframe');
      frame.title = 'NEON CITY';
      frame.setAttribute('sandbox','allow-scripts');
      frame.referrerPolicy = 'no-referrer';
      const channel = new MessageChannel();
      port = channel.port1;
      port.onmessage = async ({data}) => {
        if (id !== revision || !Number.isSafeInteger(data?.id)) return;
        const post = data.op === 'elegir';
        if (post ? !Number.isInteger(data.modelo) || data.modelo<1 || data.modelo>6 : data.op!=='estado') return;
        try {
          const result = await call(id,post?'POST':'GET',data.op,post?JSON.stringify({modelo:data.modelo}):undefined);
          const payload = await result.json();
          if (id === revision) channel.port1.postMessage({id:data.id,ok:result.ok,payload});
        } catch {
          if (id === revision) channel.port1.postMessage({id:data.id,ok:false});
        }
      };
      frame.addEventListener('load',()=>{
        if (id===revision) frame.contentWindow.postMessage('neon-port','*',[channel.port2]);
      },{once:true});
      frame.srcdoc = html;
      root.replaceChildren(frame);
    } catch { if (id===revision) reset(); }
  }
  function refresh(){
    reset();
    controller = new AbortController();
    const id = revision;
    timer = setTimeout(()=>load(id),0);
  }
  sb.auth.onAuthStateChange((event,s)=>{
    if (event==='SIGNED_OUT' || !s) reset();
    else if (!uid || uid!==s.user.id) refresh();
  });
  addEventListener('pagehide',reset);
  addEventListener('pageshow',e=>{if(e.persisted)refresh();});
  addEventListener('online',refresh);
  refresh();
})();
