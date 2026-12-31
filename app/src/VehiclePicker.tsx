import { useEffect, useId, useMemo, useState } from 'react'
import { supabase, type VehicleType } from './lib/supabase'
import { Field } from './ui'

export const VEHICLE_TYPES: { id: VehicleType; label: string }[] = [
  { id: 'carro', label: 'Carro' },
  { id: 'moto', label: 'Moto' },
  { id: 'caminhao', label: 'Caminhão' },
  { id: 'van', label: 'Van ou ambulância' },
  { id: 'onibus', label: 'Ônibus' },
  { id: 'outro', label: 'Outro' },
]

// The FIPE table only has three lists; vans are split between cars and trucks.
const LISTS: Record<VehicleType, string[]> = {
  carro: ['carro'],
  moto: ['moto'],
  caminhao: ['caminhao'],
  van: ['carro', 'caminhao'],
  onibus: ['caminhao', 'carro'],
  outro: ['carro', 'moto', 'caminhao'],
}

const norm = (s: string) => s.normalize('NFD').replace(/[\u0300-\u036f]/g, '').toLowerCase().trim()

export type Picked = { type: VehicleType; brand: string; model: string }
type Brand = { name: string; ids: number[] }

/** Type, brand and model. Suggests from the catalog, but any typed text is accepted. */
export function VehiclePicker({ value, onChange, errors }: { value: Picked; onChange: (v: Picked) => void; errors: Record<string, string> }) {
  const [brands, setBrands] = useState<Brand[]>([])
  const [models, setModels] = useState<{ key: string; names: string[] }>({ key: '', names: [] })

  useEffect(() => {
    let on = true
    supabase.from('vehicle_brands').select('id, name').in('vehicle_type', LISTS[value.type]).order('name').then(({ data }) => {
      if (!on) return
      const byName = new Map<string, Brand>()
      for (const b of (data as { id: number; name: string }[]) ?? []) {
        const known = byName.get(norm(b.name))
        if (known) {
          known.ids.push(b.id)
          if (known.name === known.name.toUpperCase()) known.name = b.name   // prefer "Mercedes-Benz" to "MERCEDES-BENZ"
        }
        else byName.set(norm(b.name), { name: b.name, ids: [b.id] })
      }
      setBrands([...byName.values()].sort((a, b) => a.name.localeCompare(b.name, 'pt-BR')))
    })
    return () => { on = false }
  }, [value.type])

  const key = brands.find((b) => norm(b.name) === norm(value.brand))?.ids.join(',') ?? ''
  useEffect(() => {
    if (!key) return
    let on = true
    supabase.from('vehicle_models').select('name').in('brand_id', key.split(',')).order('name').then(({ data }) => {
      if (on) setModels({ key, names: [...new Set(((data as { name: string }[]) ?? []).map((m) => m.name))] })
    })
    return () => { on = false }
  }, [key])

  return (
    <>
      <Field label="Tipo de veículo">
        <select value={value.type} onChange={(e) => onChange({ type: e.target.value as VehicleType, brand: '', model: '' })}>
          {VEHICLE_TYPES.map((t) => <option key={t.id} value={t.id}>{t.label}</option>)}
        </select>
      </Field>
      <Combo label="Marca" value={value.brand} options={brands.map((b) => b.name)} error={errors.brand} placeholder="Toque e escolha"
        onChange={(brand) => onChange({ ...value, brand, model: '' })} />
      <Combo label="Modelo" value={value.model} options={key && models.key === key ? models.names : []} error={errors.model}
        placeholder={value.brand ? 'Digite o nome. Ex.: Strada 1.4' : 'Escolha a marca primeiro'}
        onChange={(model) => onChange({ ...value, model })} />
    </>
  )
}

const MAX = 60

export function Combo({ label, value, options, error, placeholder, onChange }: { label: string; value: string; options: string[]; error?: string; placeholder: string; onChange: (v: string) => void }) {
  const id = useId()
  const [open, setOpen] = useState(false)
  const [active, setActive] = useState(-1)

  // Every typed word must appear, in any order: "gol 1.0" finds "Gol City 1.0".
  const found = useMemo(() => {
    const words = norm(value).split(/\s+/).filter(Boolean)
    if (options.some((o) => o === value)) return options
    return options.filter((o) => { const n = norm(o); return words.every((w) => n.includes(w)) })
  }, [options, value])
  const shown = found.slice(0, MAX)
  const visible = open && options.length > 0

  function pick(v: string) { onChange(v); setOpen(false); setActive(-1) }

  return (
    <div className="combo">
      <Field label={label} error={error}>
        <input
          value={value} placeholder={placeholder} autoComplete="off" role="combobox"
          aria-expanded={visible} aria-controls={id} aria-autocomplete="list"
          aria-activedescendant={visible && active >= 0 ? `${id}-${active}` : undefined}
          onFocus={() => setOpen(true)} onClick={() => setOpen(true)} onBlur={() => setOpen(false)}
          onChange={(e) => { onChange(e.target.value); setOpen(true); setActive(-1) }}
          onKeyDown={(e) => {
            if (e.key === 'Escape') return setOpen(false)
            if (!visible) return
            if (e.key === 'ArrowDown' || e.key === 'ArrowUp') {
              e.preventDefault()
              const next = Math.max(0, Math.min(shown.length - 1, active + (e.key === 'ArrowDown' ? 1 : -1)))
              setActive(next)
              document.getElementById(`${id}-${next}`)?.scrollIntoView({ block: 'nearest' })
            } else if (e.key === 'Enter' && active >= 0 && shown[active]) { e.preventDefault(); pick(shown[active]) }
          }}
        />
      </Field>
      {visible && (
        <div className="combo-pop" onMouseDown={(e) => e.preventDefault()}>
          <ul id={id} role="listbox" aria-label={label}>
            {shown.map((o, i) => (
              <li key={o} id={`${id}-${i}`} role="option" aria-selected={i === active} className={i === active ? 'on' : ''} onClick={() => pick(o)}>{o}</li>
            ))}
          </ul>
          {found.length > MAX && <p className="combo-note">Mais {found.length - MAX} opções. Digite para filtrar.</p>}
          {found.length === 0 && <p className="combo-note">Não está na lista. Pode deixar como você escreveu.</p>}
        </div>
      )}
    </div>
  )
}
