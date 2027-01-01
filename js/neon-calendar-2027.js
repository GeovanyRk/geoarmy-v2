/* Solo apariencia. Conserva GeoArmySeason y sus fechas de eventos. */
(function () {
  'use strict';
  const start = Date.parse('2027-01-02T00:00:00-05:00');
  const end = Date.parse('2027-03-01T00:00:00-05:00');
  const root = document.documentElement;
  const page = document.currentScript.dataset.neonPage;
  const home = page === 'index';
  const active = () => true; // Preview branch only; never merge into production.
  const initial = active();
  function mount() {
    const host = document.querySelector('.v3-page');
    if (!host) return;
    if (!home) { host.classList.add('neon-interior'); return; }
    const source = host.querySelector('.v3-globe-wrap picture source');
    if (source) source.srcset = 'assets/neon/tierra.webp';
    const closed = document.getElementById('gaWorld02Closed');
    if (!closed) return;
    const teaser = closed.querySelector('.world-02-teaser');
    if (!teaser) return;
    const city = document.createElement('div');
    city.className = 'ga-city';
    city.innerHTML = '<img width="840" height="840" alt="Rascacielos de neón" src="assets/neon/ciudad.webp"><p>EVENTO DE TEMPORADA</p><h3>NEON CITY</h3>';
    teaser.replaceWith(city);
    closed.setAttribute('aria-label','Neon City · Próximamente');
  }
  if (initial) {
    root.setAttribute('data-ga-neon','enero-2027');
    const sheets = ['community'];
    if (home) sheets.push('home');
    if (page === 'misiones') sheets.push('misiones');
    sheets.forEach(name => {
      const link = document.createElement('link');
      link.rel = 'stylesheet';
      link.href = 'css/seasons/neon-' + name + '.css?v=20270102';
      document.head.appendChild(link);
    });
    if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded',mount,{once:true});
    else mount();
  }
  function check() {
    if (active() !== initial) { location.reload(); return; }
    const remaining = (initial ? end : start) - Date.now();
    if (remaining > 0) setTimeout(check,Math.min(remaining,86400000));
  }
  check();
  window.addEventListener('pageshow',() => { if (active() !== initial) location.reload(); });
})();
