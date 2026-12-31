import { supabase, type VehicleType } from './supabase'

export type Body = 'hatch' | 'seda' | 'suv' | 'picape' | 'moto' | 'van' | 'caminhao' | 'onibus'
export const BODIES: Record<Body, string> = { hatch: 'Hatch', seda: 'Sedã', suv: 'SUV', picape: 'Picape', moto: 'Moto', van: 'Van', caminhao: 'Caminhão', onibus: 'Ônibus' }
export type CarPhoto = { id: string; vehicle_type: VehicleType; brand: string; model: string; year_from: number | null; year_to: number | null; body: Body | null; path: string | null; credit: string | null; license: string | null; source_url: string | null }
export type CarLike = { vehicle_type?: VehicleType; brand: string; model: string; model_year?: number | null; color?: string | null }

const norm = (s: string) => s.normalize('NFD').replace(/[\u0300-\u036f]/g, '').toLowerCase().replace(/[^a-z0-9]+/g, ' ').trim()
/** FIPE writes "GM - Chevrolet" and "VW - VolksWagen"; people write "Chevrolet", "VW" or "Volks". */
export function brandKey(b: string) {
  const n = norm(b)
  if (/\b(gm|chevrolet)\b/.test(n)) return 'chevrolet'
  if (/\b(vw|volks|volkswagen)\b/.test(n)) return 'volkswagen'
  if (/\b(caoa|chery)\b/.test(n)) return 'chery'
  if (/^(kia)/.test(n)) return 'kia'
  if (/^(mercedes)/.test(n)) return 'mercedes'
  return n
}
const starts = (model: string, start: string) => { const m = norm(model), s = norm(start); return m === s || m.startsWith(`${s} `) }

// Shape of the most common models, by the beginning of the name. Cars that are not here use the hatch.
const SHAPES: [Body, string][] = [
  ['seda', 'onix sedan|onix plus|hb20s|corolla|civic|city sedan|virtus|voyage|cronos|siena|grand siena|prisma|cobalt|logan|versa|sentra|cruze sedan|vectra|astra sedan|classic|corsa sedan|jetta|santana|fusion|linea|elantra|accord|camry|cerato|focus sedan|fiesta sedan|ka sedan|ka plus|yaris sedan|etios sedan|monza|omega|kadett|parati|a3 sedan|a4|320i|c 180|king|seal|passat|polo sedan|marea|tempra|megane sedan|fluence|symbol|c4 lounge|c4 pallas|408|bora'],
  ['suv', 'cr v|hr v|wr v|zr v|t cross|tcross|nivus|taos|tiguan|tera|kicks|creta|compass|renegade|commander|tracker|equinox|trailblazer|captiva|pulse|fastback|duster|kardian|captur|koleos|corolla cross|sw4|hilux sw4|rav4|yaris cross|ecosport|territory|bronco|edge|tucson|ix35|santa fe|sportage|sorento|tiggo|song|yuan|haval|h6|2008|3008|c3 aircross|aircross|basalt|outlander|asx|eclipse cross|pajero|forester|q3|q5|x1|x3|x5|gla|glb|glc|xc40|xc60|discovery|range rover|evoque|defender|cherokee|grand cherokee|wrangler|vitara|grand vitara|jimny|blazer|boreal|spin|livina|zafira|meriva|idea|doblo|stepway'],
  ['picape', 'strada|toro|saveiro|montana|s10|hilux|ranger|amarok|frontier|l200|triton|rampage|maverick|oroch|duster oroch|titano|ram|f 250|f 150|d20|d 20|courier|pampa|hoggar|silverado|gladiator|fiorino pick up|ranger cabine|poer|shark'],
  ['van', 'kombi|fiorino|ducato|sprinter|master|transit|kangoo|partner|berlingo|expert|jumpy|boxer|jumper|scudo|daily|topic|besta|h100|hr|bongo|kg|towner|express|trafic|vito|uno furgao|doblo cargo'],
]
export function guessBody(c: CarLike): Body {
  if (c.vehicle_type === 'moto') return 'moto'
  if (c.vehicle_type === 'onibus') return 'onibus'
  if (c.vehicle_type === 'van') return 'van'
  if (c.vehicle_type === 'caminhao') return 'caminhao'
  let best: Body = 'hatch', size = 0
  for (const [body, names] of SHAPES) for (const n of names.split('|')) if (n.length > size && starts(c.model, n)) { best = body; size = n.length }
  if (/\bsedan\b/.test(norm(c.model))) return 'seda'
  if (/\b(hatch|sportback)\b/.test(norm(c.model))) return 'hatch'
  return best
}

const COLORS: [RegExp, string][] = [
  [/branc|perola/, '#f1f3f5'], [/pret|negr/, '#23272d'], [/prat|silver/, '#c2c8cf'], [/grafite|chumbo/, '#535b64'], [/cinz/, '#828a94'], [/vinho|bordo/, '#6d1f2d'], [/vermelh/, '#b4212b'],
  [/marinho/, '#1d2f57'], [/azul/, '#2a5fb0'], [/verde/, '#3b7052'], [/amarel/, '#e9bb27'], [/laranja/, '#e3691f'], [/marrom/, '#6b4b37'], [/beg|areia|champagn/, '#cfbf9f'], [/dourad|ouro/, '#b99b58'], [/ros/, '#d98aa4'], [/rox|lilas|violeta/, '#6b4a94'],
]
export function colorHex(color?: string | null) {
  const n = norm(color ?? '')
  return (n && COLORS.find(([r]) => r.test(n))?.[1]) || '#93a6c0'
}

let table: Promise<CarPhoto[]> | null = null
/** Pictures added by the team plus the ones that ship with the app. The team's win. */
export function carPhotos(fresh = false) {
  if (fresh || !table) {
    table = Promise.all([
      supabase.from('car_photos').select('id, vehicle_type, brand, model, year_from, year_to, body, path, credit, license, source_url').limit(2000),
      import('./carphotos.shipped').then((m) => m.SHIPPED),
    ]).then(([{ data, error }, shipped]) => { if (error) table = null; return [...((data as CarPhoto[] | null) ?? []), ...shipped] })
  }
  return table
}
export const photoUrl = (path: string) => (path.startsWith('/') ? path : supabase.storage.from('car-photos').getPublicUrl(path).data.publicUrl)

/** The longest model name wins ("Corolla Cross" before "Corolla"); a row with the right years beats one without years. */
export function findPhoto(list: CarPhoto[], c: CarLike, has: 'path' | 'body') {
  const brand = brandKey(c.brand)
  let best: CarPhoto | null = null, score = 0
  for (const p of list) {
    if (!p[has] || brandKey(p.brand) !== brand || !starts(c.model, p.model)) continue
    if ((p.vehicle_type === 'moto') !== (c.vehicle_type === 'moto')) continue
    if (c.model_year && ((p.year_from && c.model_year < p.year_from) || (p.year_to && c.model_year > p.year_to))) continue
    const s = norm(p.model).length * 4 + (p.id.startsWith('app-') ? 0 : 2) + (c.model_year && (p.year_from || p.year_to) ? 1 : 0)
    if (s > score) { best = p; score = s }
  }
  return best
}
