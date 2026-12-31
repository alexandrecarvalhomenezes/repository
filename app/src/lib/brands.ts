import { brandKey } from './carphotos'
import type { VehicleType } from './supabase'

type Kind = 'carro' | 'moto' | 'pesado'
export type BrandInfo = { name: string; key: string; kinds: Kind[]; logo?: string }

// Most common first. "*" = there is a drawing of the logo in public/marcas; the others show the first letters.
const LIST: [names: string, kinds: Kind[]][] = [
  ['Chevrolet* Fiat* Volkswagen* Hyundai* Toyota* Honda* Renault* Jeep* Ford* Nissan* Citroën* Peugeot* BYD GWM Caoa_Chery Mitsubishi* Kia* RAM* BMW* Mercedes-Benz Audi* Volvo* Land_Rover Suzuki* Subaru* MINI* Porsche* JAC Dodge Lexus Jaguar Troller', ['carro']],
  ['Honda* Yamaha* Shineray Suzuki* Kawasaki BMW* Royal_Enfield Haojue Triumph Harley-Davidson Dafra KTM* Ducati* Bajaj Kasinski', ['moto']],
  ['Mercedes-Benz Volkswagen* Scania* Volvo* Iveco* Ford* DAF* MAN* Fiat* Renault* Peugeot* Citroën* Hyundai* Kia* Agrale Marcopolo Foton', ['pesado']],
]
export const BRANDS: BrandInfo[] = []
for (const [names, kinds] of LIST) for (const raw of names.split(' ')) {
  const name = raw.replace('*', '').replace('_', ' '), key = brandKey(name)
  const known = BRANDS.find((b) => b.key === key)
  if (known) known.kinds.push(...kinds)
  else BRANDS.push({ name, key, kinds: [...kinds], logo: raw.endsWith('*') ? `/marcas/${key.replace(/ /g, '-')}.svg` : undefined })
}
export const brandInfo = (name: string) => BRANDS.find((b) => b.key === brandKey(name))
export const brandName = (name: string) => brandInfo(name)?.name ?? name

const KIND: Partial<Record<VehicleType, Kind>> = { carro: 'carro', moto: 'moto', caminhao: 'pesado', van: 'pesado', onibus: 'pesado' }
/** Brands of the chosen types; without a type, or with "other", all of them. */
export function brandsFor(types: VehicleType[]) {
  const kinds = types.map((t) => KIND[t])
  if (!types.length || kinds.includes(undefined)) return BRANDS
  // Each type keeps its own order: Yamaha comes second for motorcycles.
  const keys = LIST.filter(([, k]) => kinds.includes(k[0])).flatMap(([names]) => names.split(' ').map((n) => brandKey(n)))
  return [...new Set(keys)].map((k) => BRANDS.find((b) => b.key === k)!)
}

type Serving = { brands: string[]; vehicle_types: VehicleType[] }
type Of = { brand: string; vehicle_type: VehicleType }
/** No brand in the list = every brand; no type = the company has not told, so it is not hidden. */
export function serves(s: Serving, car?: Of | null) {
  if (!car) return true
  const type = !s.vehicle_types.length || car.vehicle_type === 'outro' || s.vehicle_types.includes(car.vehicle_type)
  return type && (!s.brands.length || s.brands.some((b) => brandKey(b) === brandKey(car.brand)))
}
