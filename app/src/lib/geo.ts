export type Point = { lat: number; lng: number }

/** Straight-line distance in km. Computed on the phone: the person's position never leaves it. */
export function distanceKm(a: Point, b: Point) {
  const rad = (d: number) => (d * Math.PI) / 180
  const h = Math.sin(rad(b.lat - a.lat) / 2) ** 2 + Math.cos(rad(a.lat)) * Math.cos(rad(b.lat)) * Math.sin(rad(b.lng - a.lng) / 2) ** 2
  return 12742 * Math.asin(Math.sqrt(h))
}
export const fmtDistance = (km: number) => (km < 1 ? `${Math.max(50, Math.round((km * 1000) / 50) * 50)} m` : `${km.toFixed(1).replace('.', ',')} km`)

/** Asks for the position only when a feature needs it. "precise" turns the GPS on; "accuracy" is the error in metres. */
export const askPosition = (precise = false) =>
  new Promise<Point & { accuracy: number }>((ok, fail) => {
    const other = precise ? 'Marque o ponto tocando no mapa.' : 'Busque pela cidade ou bairro.'
    if (!navigator.geolocation) return fail(new Error(`Este aparelho não informa a localização. ${other}`))
    navigator.geolocation.getCurrentPosition(
      (p) => ok({ lat: p.coords.latitude, lng: p.coords.longitude, accuracy: p.coords.accuracy }),
      (e) => fail(new Error(e.code === 1 ? `A localização está bloqueada. Libere no navegador ou use outra forma: ${other.toLowerCase()}` : `Não conseguimos achar sua localização. ${other}`)),
      precise ? { enableHighAccuracy: true, timeout: 20000, maximumAge: 0 } : { timeout: 12000, maximumAge: 300000 },
    )
  })

export type Address = { cep: string; street: string; number: string; district: string; city: string; state: string }
/** "numero": the door. "rua": somewhere on the street. "cidade": only the town. */
export type Found = Point & { level: 'numero' | 'rua' | 'cidade' }
export const addressKey = (a: Address) => [a.cep.replace(/\D/g, ''), a.street, a.number, a.city, a.state].map((x) => x.trim().toLowerCase()).join('|')
export const addressReady = (a: Address) => !!(a.cep.replace(/\D/g, '').length === 8 && a.street.trim() && a.number.trim() && a.city.trim() && a.state)

/*
 * Address to point, by OpenStreetMap's public Nominatim. Its policy (https://operations.osmfoundation.org/policies/nominatim/)
 * allows at most one request per second for the whole app, no search while typing, and only light use. It is called once per
 * company address and the answer is kept. With many registrations a day, change this function to a paid provider.
 */
const cache = new Map<string, Promise<Found | null>>()
let turn: Promise<unknown> = Promise.resolve()
async function ask(params: Record<string, string>) {
  const wait = turn
  turn = wait.then(() => new Promise((r) => setTimeout(r, 1100)))
  await wait
  const r = await fetch(`https://nominatim.openstreetmap.org/search?${new URLSearchParams({ format: 'jsonv2', limit: '1', countrycodes: 'br', ...params })}`, { signal: AbortSignal.timeout(10000) })
  if (!r.ok) throw new Error('O mapa não respondeu.')
  const [x] = await r.json() as { lat: string; lon: string; place_rank: number }[]
  return x && { lat: Number(x.lat), lng: Number(x.lon), rank: x.place_rank }
}
export function findAddress(a: Address): Promise<Found | null> {
  const key = addressKey(a)
  const known = cache.get(key)
  if (known) return known
  const run = (async () => {
    const town = { city: a.city.trim(), state: a.state }
    const street = `${a.number.trim()} ${a.street.trim()}`
    // The CEP picks the right stretch of a long street, but many are missing from the map.
    const x = await ask({ street, ...town, postalcode: a.cep.replace(/\D/g, '').replace(/^(\d{5})/, '$1-') }) ?? await ask({ street, ...town })
    if (x && x.rank >= 26) return { lat: x.lat, lng: x.lng, level: x.rank >= 30 ? 'numero' as const : 'rua' as const }
    const c = await ask(town)
    return c ? { lat: c.lat, lng: c.lng, level: 'cidade' as const } : null
  })()
  cache.set(key, run)
  run.catch(() => cache.delete(key))
  return run
}
/** How far the point may be from what the search found before it looks wrong. */
export const farFrom = (p: Point, f: Found) => {
  const km = distanceKm(p, f)
  return km > { numero: 0.5, rua: 3, cidade: 40 }[f.level] ? km : null
}
