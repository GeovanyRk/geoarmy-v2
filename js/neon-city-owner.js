(() => {
  'use strict';
  function init() {
  const host = document.getElementById('gaWorld02Closed');
  if (!host || !host.querySelector('.ga-city') || host.dataset.neonBound) return;
  host.dataset.neonBound = '1';
  const sb = window.GeoArmyAccount?.client;
  const city = host.querySelector('.ga-city');
  const link = document.createElement('a');
  link.className = 'ga-neon-pin';
  link.referrerPolicy = 'no-referrer';
  link.innerHTML = '<span class="v3-marker-label">NEON CITY</span><span class="v3-marker-icon"><img src="assets/neon/neon-city-256.png" alt="" width="46" height="46"></span>';
  const mount = city || host;
  const caption = city?.querySelector('p') || document.createElement('p');
  if (!city) host.append(caption);
  function paint(owner) {
    link.remove();
    caption.textContent = 'COMPROBANDO ACCESO…';
    if (!owner) return;
    const ended = Date.now() >= Date.parse('2027-03-01T00:00:00-05:00');
    link.href = new URL('neon-city/', document.baseURI).href;
    link.setAttribute('aria-label', ended ? 'Consultar NEON CITY' : 'Entrar a NEON CITY');
    caption.textContent = ended ? 'CONSULTAR CIUDAD' : 'ENTRAR A LA CIUDAD';
    mount.append(link);
  }
  paint(false);
  if (!sb?.auth) { caption.textContent = '🔒 PRÓXIMAMENTE'; return; }
  let revision = 0, timer;
  function reset() {
    ++revision;
    clearTimeout(timer);
    paint(false);
  }
  function refresh() {
    reset();
    const id = revision;
    timer = setTimeout(async () => {
      try {
        const session = await sb.auth.getSession();
        const uid = session.data?.session?.user?.id;
        if (session.error || !uid || id !== revision) { if(id===revision) caption.textContent='🔒 PRÓXIMAMENTE'; return; }
        const access = await fetch('https://geoarmy.duckdns.org/api/neon-city-web/v1/acceso',{
          headers:{Authorization:'Bearer '+session.data.session.access_token},credentials:'omit',
          referrerPolicy:'no-referrer',redirect:'error',cache:'no-store',signal:AbortSignal.timeout(10000)
        });
        if (!access.ok || (await access.json()).acceso!==true || id!==revision) { if(id===revision) caption.textContent='🔒 PRÓXIMAMENTE'; return; }
        const current = await sb.auth.getSession();
        if (id === revision && !current.error && current.data?.session?.user?.id === uid) paint(true);
      } catch { if (id === revision) paint(false); }
    }, 0);
  }
  sb.auth.onAuthStateChange(event => event === 'SIGNED_OUT' ? reset() : refresh());
  window.addEventListener('pagehide',reset);
  window.addEventListener('pageshow',event => { if (event.persisted) refresh(); });
  window.addEventListener('online',refresh);
  refresh();
  }
  if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded',init,{once:true});
  else if (document.readyState === 'interactive') document.addEventListener('DOMContentLoaded',init,{once:true});
  else init();
})();
