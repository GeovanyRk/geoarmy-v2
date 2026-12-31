// Solo visibilidad en beta. El VPS valida la cuenta mediante OAuth de Twitch.
(() => {
  'use strict';
  const host = document.querySelector('.v3-world-slide-03 .v3-world-locked');
  const sb = window.GeoArmyAccount?.client;
  if (!host || !sb?.auth) return;
  const city = host.querySelector('.ga-city');
  const link = document.createElement('a');
  link.referrerPolicy = 'no-referrer';
  link.style.cssText = 'display:grid;justify-items:center;width:100%;color:#87faff;text-decoration:none;pointer-events:auto;border-radius:16px';
  function paint(owner) {
    if (!owner) {
      link.removeAttribute('href');
      if (city) {
        if (link.isConnected) link.replaceWith(city);
        city.querySelector('p').textContent = '🔒 PRÓXIMAMENTE';
      } else link.remove();
      return;
    }
    const ended = Date.now() >= Date.parse('2027-03-01T00:00:00-05:00');
    link.href = 'https://geoarmy.duckdns.org/neon-city/owner/';
    link.setAttribute('aria-label',ended ? 'Consultar NEON CITY' : 'Entrar a NEON CITY');
    if (city) {
      city.querySelector('p').textContent = ended ? 'CONSULTAR CIUDAD ↗' : 'ENTRAR A LA CIUDAD ↗';
      if (!link.isConnected) { city.replaceWith(link); link.append(city); }
    } else {
      link.textContent = link.getAttribute('aria-label');
      if (!link.isConnected) host.append(link);
    }
  }
  let revision = 0, timer;
  function refresh() {
    const id = ++revision;
    clearTimeout(timer);
    paint(false);
    timer = setTimeout(async () => {
      try {
        const session = await sb.auth.getSession();
        const uid = session.data?.session?.user?.id;
        if (session.error || !uid || id !== revision) return;
        const access = await sb.rpc('ga_is_my_owner_v1');
        if (access.error || access.data !== true || id !== revision) return;
        const current = await sb.auth.getSession();
        if (id === revision && !current.error && current.data?.session?.user?.id === uid) paint(true);
      } catch { if (id === revision) paint(false); }
    }, 0);
  }
  sb.auth.onAuthStateChange(event => {
    if (event === 'SIGNED_OUT') { ++revision; clearTimeout(timer); paint(false); }
    else refresh();
  });
  window.addEventListener('pageshow',event => { if (event.persisted) refresh(); });
  window.addEventListener('online',refresh);
  refresh();
})();
