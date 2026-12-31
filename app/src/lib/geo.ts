export type Point = { lat: number; lng: number }

/** Straight-line distance in km. Computed on the phone: the person's position never leaves it. */
export function distanceKm(a: Point, b: Point) {
  const rad = (d: number) => (d * Math.PI) / 180
  const h = Math.sin(rad(b.lat - a.lat) / 2) ** 2 + Math.cos(rad(a.lat)) * Math.cos(rad(b.lat)) * Math.sin(rad(b.lng - a.lng) / 2) ** 2
  return 12742 * Math.asin(Math.sqrt(h))
}
export const fmtDistance = (km: number) => (km < 1 ? `${Math.max(50, Math.round((km * 1000) / 50) * 50)} m` : `${km.toFixed(1).replace('.', ',')} km`)

/** Asks for the position only when a feature needs it. */
export const askPosition = () =>
  new Promise<Point>((ok, fail) => {
    if (!navigator.geolocation) return fail(new Error('Este aparelho não informa a localização. Busque pela cidade ou bairro.'))
    navigator.geolocation.getCurrentPosition(
      (p) => ok({ lat: p.coords.latitude, lng: p.coords.longitude }),
      (e) => fail(new Error(e.code === 1 ? 'A localização está bloqueada. Libere no navegador ou busque pela cidade ou bairro.' : 'Não conseguimos achar sua localização. Busque pela cidade ou bairro.')),
      { timeout: 12000, maximumAge: 300000 },
    )
  })
