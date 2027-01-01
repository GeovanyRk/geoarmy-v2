// Candidato para la portada. Invocar únicamente tras confirmar OWNER en servidor.
// La autorización efectiva siempre corresponde al OAuth de la tienda.
export function mountVaultPin() {
  const previous = []
  for (const link of document.querySelectorAll('a[href="puntos.html"]')) {
    const label = link.querySelector('.v3-marker-label') || link
    if (label.textContent.trim() !== 'Ruleta de Subs') continue
    const copy = link.cloneNode(true)
    previous.push(() => link.replaceWith(copy))
    link.href = 'https://geoarmy.duckdns.org/neon-vault/owner/'
    link.setAttribute('aria-label', 'Bóveda de Subs')
    label.textContent = 'Bóveda de Subs'
    const icon = link.querySelector('.v3-marker-icon')
    if (icon) icon.innerHTML = '<svg width="32" height="32" viewBox="0 0 48 48" fill="#151535" stroke="#6bfaff" stroke-width="3" aria-hidden="true"><rect x="4" y="4" width="40" height="40" rx="8"/><circle cx="24" cy="24" r="14" stroke="#fa59ef"/><path d="M24 11v26M11 24h26"/><circle cx="24" cy="24" r="6"/></svg>'
  }
  return () => previous.forEach(restore => restore())
}

// A stale response from a previous session must never change the next user's pin.
const client = window.GeoArmyAccount?.client
let version = 0, restore, publicEnabled = false
async function refreshPublic() {
  try { const r = await fetch("https://geoarmy.duckdns.org/neon-vault/public-status", {cache:"no-store"}); publicEnabled = r.ok && (await r.json()).enabled === true } catch { publicEnabled = false }
  if (publicEnabled && !restore) restore = mountVaultPin()
}
refreshPublic()
function refresh(session) {
  const token = ++version
  restore?.()
  restore = null
  if (publicEnabled) { restore = mountVaultPin(); return }
  if (!session) return
  setTimeout(async () => {
    try {
      const { data, error } = await client.rpc('ga_is_my_owner_v1')
      if (version === token && !error && data === true) restore = mountVaultPin()
    } catch { /* conservar la ruleta */ }
  }, 0)
}
client?.auth.onAuthStateChange((_event, session) => refresh(session))
