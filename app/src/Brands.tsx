import { Check, X } from 'lucide-react'
import { useMemo, useState } from 'react'
import { brandInfo, brandName, brandsFor } from './lib/brands'
import { brandKey } from './lib/carphotos'
import { rows, supabase, type VehicleType } from './lib/supabase'
import { useLoad } from './ui'
import { Combo, VEHICLE_TYPES } from './VehiclePicker'

/** The logo of the brand, or its first letters when we have no drawing of it. */
export function BrandLogo({ name }: { name: string }) {
  const logo = brandInfo(name)?.logo
  if (logo) return <img className="brand-logo" src={logo} alt="" loading="lazy" />
  const words = name.split(/[\s-]+/).filter(Boolean)
  return <span className="brand-logo" aria-hidden="true">{(words.length > 1 ? words.map((w) => w[0]).join('') : name).slice(0, 3).toUpperCase()}</span>
}

const TYPE_PLURAL: Record<VehicleType, string> = { carro: 'Carros', moto: 'Motos', caminhao: 'Caminhões', van: 'Vans', onibus: 'Ônibus', outro: 'Outros' }
export const typesText = (types: VehicleType[]) => VEHICLE_TYPES.filter((t) => types.includes(t.id)).map((t) => TYPE_PLURAL[t.id]).join(', ')

/** Short line for the search: the logos of the brands, with the owner's brand first. */
export function BrandLine({ brands, first, max = 5 }: { brands: string[]; first?: string; max?: number }) {
  if (!brands.length) return <span className="brand-line"><span className="tag static">Todas as marcas</span></span>
  const mine = first ? brandKey(first) : ''
  const list = [...brands].sort((a, b) => Number(brandKey(b) === mine) - Number(brandKey(a) === mine))
  return (
    <span className="brand-line">
      {list.slice(0, max).map((b) => <span className="brand-chip" key={b}><BrandLogo name={b} />{brandName(b)}</span>)}
      {list.length > max && <span className="mut small">+{list.length - max}</span>}
    </span>
  )
}

export type Serving = { vehicle_types: VehicleType[]; brands: string[]; allBrands: boolean | null }

/** What the company serves: types of vehicle and every brand or only some. allBrands = null while there is no answer. */
export function ServingPicker({ value, onChange, errors = {} }: { value: Serving; onChange: (v: Partial<Serving>) => void; errors?: { vehicle_types?: string; brands?: string } }) {
  const [other, setOther] = useState('')
  const { vehicle_types: types, brands, allBrands } = value
  const known = useLoad(async () => [...new Set((await rows<{ name: string }[]>(supabase.from('vehicle_brands').select('name').order('name'))).map((b) => b.name))], [])
  const options = useMemo(() => (known.data ?? []).filter((b) => !brandInfo(b)), [known.data])
  const has = (b: string) => brands.some((x) => brandKey(x) === brandKey(b))
  const toggle = (b: string) => onChange({ brands: has(b) ? brands.filter((x) => brandKey(x) !== brandKey(b)) : [...brands, b] })
  // A chosen brand stays on the board even after its type is switched off, so that nothing is saved out of sight.
  const board = [...new Set([...brandsFor(types).map((b) => b.name), ...brands.map(brandName)])]
  function add(name: string) {
    const b = brandName(name.trim())
    if (b && !has(b) && brands.length < 80) onChange({ brands: [...brands, b.slice(0, 40)] })
    setOther('')
  }
  return (
    <>
      <h2>Veículos que atende</h2>
      <div className={errors.vehicle_types ? 'tags has-error' : 'tags'} role="group" aria-label="Tipos de veículo">
        {VEHICLE_TYPES.map((t) => <button type="button" key={t.id} aria-pressed={types.includes(t.id)} className={types.includes(t.id) ? 'tag on' : 'tag'}
          onClick={() => onChange({ vehicle_types: types.includes(t.id) ? types.filter((x) => x !== t.id) : [...types, t.id] })}>{TYPE_PLURAL[t.id]}</button>)}
      </div>
      {errors.vehicle_types && <span className="err" role="alert">{errors.vehicle_types}</span>}

      <h2>Marcas que atende</h2>
      <p className="mut small">O dono só vê na busca as empresas que atendem a marca do veículo dele.</p>
      <div className={errors.brands ? 'tags has-error' : 'tags'} role="radiogroup" aria-label="Marcas que atende">
        <button type="button" role="radio" aria-checked={allBrands === true} className={allBrands === true ? 'tag on' : 'tag'} onClick={() => onChange({ allBrands: true })}>Todas as marcas</button>
        <button type="button" role="radio" aria-checked={allBrands === false} className={allBrands === false ? 'tag on' : 'tag'} onClick={() => onChange({ allBrands: false })}>Só algumas marcas</button>
      </div>
      {allBrands === false && (
        <>
          <div className="brand-board" role="group" aria-label="Marcas">
            {board.map((b) => <button type="button" key={b} aria-pressed={has(b)} className={has(b) ? 'on' : ''} onClick={() => toggle(b)}>
              {has(b) && <i>{brandInfo(b) ? <Check size={13} strokeWidth={3} /> : <X size={13} strokeWidth={3} />}</i>}<BrandLogo name={b} /><span>{b}</span></button>)}
          </div>
          <div className="inline-form brand-other"><Combo label="Outra marca" value={other} options={options} placeholder="Digite e escolha" onChange={(v) => (options.includes(v) ? add(v) : setOther(v))} />
            <button type="button" className="btn ghost sm" disabled={!other.trim()} onClick={() => add(other)}>Adicionar</button></div>
          <p className="mut small" role="status">{brands.length ? `${brands.length} ${brands.length === 1 ? 'marca escolhida' : 'marcas escolhidas'}.` : 'Toque nas marcas que a empresa atende.'}</p>
        </>
      )}
      {errors.brands && <span className="err" role="alert">{errors.brands}</span>}
    </>
  )
}
/** Same rules for the registration and for the profile. */
export function servingErrors(v: Serving) {
  const e: { vehicle_types?: string; brands?: string } = {}
  if (!v.vehicle_types.length) e.vehicle_types = 'Escolha pelo menos um tipo de veículo.'
  if (v.allBrands == null) e.brands = 'Diga se atende todas as marcas ou só algumas.'
  else if (!v.allBrands && !v.brands.length) e.brands = 'Escolha pelo menos uma marca, ou marque “Todas as marcas”.'
  return e
}
export const servingRow = (v: Serving) => ({ vehicle_types: v.vehicle_types, brands: v.allBrands ? [] : v.brands })
