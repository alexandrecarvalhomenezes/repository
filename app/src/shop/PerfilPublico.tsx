import { Crosshair, Eye, ImagePlus, X } from 'lucide-react'
import { lazy, Suspense, useState } from 'react'
import { Link } from 'react-router-dom'
import { useAuth } from '../auth'
import { askPosition, type Point } from '../lib/geo'
import { rows, supabase, type Hours } from '../lib/supabase'
import { photoUrl } from '../owner/Oficinas'
import { SPECIALTIES } from '../pages/Oficina'
import Shell from '../pages/Shell'
import { Action, Alert, Field, Load, toast, useLoad } from '../ui'
import { useShop } from './useShop'

const PinPicker = lazy(() => import('../Map').then((m) => ({ default: m.PinPicker })))
const DAYS: [string, string][] = [['1', 'Segunda'], ['2', 'Terça'], ['3', 'Quarta'], ['4', 'Quinta'], ['5', 'Sexta'], ['6', 'Sábado'], ['0', 'Domingo']]
type Media = { id: string; storage_path: string; position: number }

export default function PerfilPublico() {
  const shop = useShop()
  const { refreshShop } = useAuth()
  const [about, setAbout] = useState(shop.about ?? '')
  const [spec, setSpec] = useState(shop.specialties)
  const [brands, setBrands] = useState(shop.brands)
  const [brand, setBrand] = useState('')
  const [hours, setHours] = useState<Hours>(shop.hours)
  const [slot, setSlot] = useState(String(shop.slot_minutes))
  const [point, setPoint] = useState<Point | null>(shop.lat != null && shop.lng != null ? { lat: shop.lat, lng: shop.lng } : null)
  const [error, setError] = useState('')
  const known = useLoad(async () => [...new Set((await rows<{ name: string }[]>(supabase.from('vehicle_brands').select('name').order('name'))).map((b) => b.name))], [])

  const setDay = (d: string, v: [string, string][]) => setHours((h) => { const n = { ...h }; if (v.length) n[d] = v; else delete n[d]; return n })
  function addBrand() {
    const b = brand.trim()
    if (b && !brands.some((x) => x.toLowerCase() === b.toLowerCase())) setBrands([...brands, b])
    setBrand('')
  }
  async function save() {
    if (!spec.length) return setError('Escolha pelo menos um serviço.')
    for (const [d, name] of DAYS) {
      const r = hours[d] ?? []
      if (r.some(([a, b]) => !a || !b || a >= b) || (r[1] && r[1][0] < r[0][1])) return setError(`Confira os horários de ${name.toLowerCase()}.`)
    }
    setError('')
    await rows(supabase.from('shops').update({ about: about.trim() || null, specialties: spec, brands, hours, slot_minutes: Number(slot), lat: point?.lat ?? null, lng: point?.lng ?? null }).eq('id', shop.id))
    await refreshShop()
    toast('Perfil salvo.')
  }
  return (
    <Shell title="Perfil da oficina">
      <h1>{shop.trade_name}</h1>
      <p className="mut">É assim que os clientes encontram a sua empresa.</p>
      <Fotos />
      <section className="card"><h2>Sobre a empresa</h2><Field label="Apresentação" hint={`${about.length} de 600`}><textarea rows={3} maxLength={600} value={about} onChange={(e) => setAbout(e.target.value)} placeholder="Ex.: 15 anos cuidando de carros nacionais e importados." /></Field></section>

      <section className="card">
        <h2>Horário de funcionamento</h2>
        <p className="mut small">Define os horários que o cliente pode escolher na agenda.</p>
        {DAYS.map(([d, name]) => {
          const r = hours[d] ?? []
          return (
            <div className="day-row" key={d}>
              <label className="check"><input type="checkbox" checked={r.length > 0} onChange={(e) => setDay(d, e.target.checked ? [['08:00', '18:00']] : [])} /><span>{name}</span></label>
              {r.map((x, i) => <span className="time-pair" key={i}>
                <input type="time" aria-label={`${name}, abre`} value={x[0]} onChange={(e) => setDay(d, r.map((y, j) => (j === i ? [e.target.value, y[1]] : y)))} />
                <input type="time" aria-label={`${name}, fecha`} value={x[1]} onChange={(e) => setDay(d, r.map((y, j) => (j === i ? [y[0], e.target.value] : y)))} />
              </span>)}
              {r.length === 1 && <button className="linkish small" onClick={() => setDay(d, [[r[0][0], '12:00'], ['13:30', r[0][1] > '13:30' ? r[0][1] : '18:00']])}>+ Pausa para almoço</button>}
              {r.length > 1 && <button className="linkish small" onClick={() => setDay(d, [[r[0][0], r[r.length - 1][1]]])}>Sem pausa</button>}
            </div>
          )
        })}
        {hours['1'] && <button className="btn ghost sm" onClick={() => setHours((h) => ({ ...h, 2: h['1'], 3: h['1'], 4: h['1'], 5: h['1'] }))}>Repetir segunda até sexta</button>}
        <Field label="Duração de cada horário"><select value={slot} onChange={(e) => setSlot(e.target.value)}><option value="30">30 minutos</option><option value="60">1 hora</option><option value="90">1 hora e 30</option><option value="120">2 horas</option></select></Field>
      </section>

      <section className="card">
        <h2>Ponto no mapa</h2>
        <p className="mut small">{shop.street}, {shop.number}, {shop.city}. Toque no mapa ou arraste o ponto até a porta da empresa.</p>
        <Suspense fallback={<div className="map small-map" />}><PinPicker value={point} onChange={setPoint} /></Suspense>
        <Action className="btn ghost block" icon={Crosshair} onRun={async () => setPoint(await askPosition())}>Estou na empresa agora</Action>
      </section>

      <section className="card">
        <h2>Serviços oferecidos</h2>
        <div className="tags">{SPECIALTIES.map((s) => <button key={s} className={spec.includes(s) ? 'tag on' : 'tag'} aria-pressed={spec.includes(s)} onClick={() => setSpec((x) => (x.includes(s) ? x.filter((y) => y !== s) : [...x, s]))}>{s}</button>)}</div>
        <h2>Marcas atendidas</h2>
        <p className="mut small">{brands.length ? 'O dono de um carro de outra marca não vê a empresa na busca principal.' : 'Sem marcas na lista, a empresa aparece para todos os carros.'}</p>
        <div className="tags">{brands.map((b) => <button key={b} className="tag on" aria-label={`Remover ${b}`} onClick={() => setBrands(brands.filter((x) => x !== b))}>{b}<X size={16} /></button>)}</div>
        <form className="inline-form" onSubmit={(e) => { e.preventDefault(); addBrand() }}><input list="brands" aria-label="Marca" placeholder="Ex.: Honda" value={brand} onChange={(e) => setBrand(e.target.value)} /><button className="btn ghost sm" disabled={!brand.trim()}>Adicionar</button></form>
        <datalist id="brands">{known.data?.map((b) => <option key={b} value={b} />)}</datalist>
      </section>
      {error && <Alert>{error}</Alert>}
      <div className="foot"><Action className="btn primary block" onRun={save}>Salvar perfil</Action>{shop.status === 'aprovada' && <Link className="btn ghost block" to={`/oficina/${shop.id}`}><Eye size={20} />Ver como o cliente vê</Link>}</div>
    </Shell>
  )
}

function Fotos() {
  const shop = useShop()
  const [busy, setBusy] = useState(false)
  const q = useLoad(() => rows<Media[]>(supabase.from('shop_media').select('id, storage_path, position').eq('shop_id', shop.id).eq('kind', 'foto').order('position')), [shop.id])
  async function add(files: FileList | null) {
    if (!files?.length) return
    setBusy(true)
    let position = Math.max(0, ...(q.data ?? []).map((m) => m.position + 1))
    try {
      for (const f of [...files].slice(0, 10 - (q.data?.length ?? 0))) {
        if (f.size > 5242880) { toast(`“${f.name}” passa de 5 MB.`, 'bad'); continue }
        const path = `${shop.id}/${crypto.randomUUID()}.${f.type.split('/')[1]}`
        const { error } = await supabase.storage.from('shop-photos').upload(path, f, { contentType: f.type })
        if (error) throw error
        await rows(supabase.from('shop_media').insert({ shop_id: shop.id, kind: 'foto', storage_path: path, position: position++ }))
      }
    } catch { toast('Não foi possível enviar a foto. Tente de novo.', 'bad') }
    setBusy(false)
    await q.reload()
  }
  async function remove(m: Media) {
    try {
      await rows(supabase.from('shop_media').delete().eq('id', m.id))
      await supabase.storage.from('shop-photos').remove([m.storage_path])
    } catch (e) { toast((e as Error).message, 'bad') }
    await q.reload()
  }
  return (
    <section className="card">
      <h2>Fotos</h2>
      <Load q={q}>{(l) => (
        <div className="photos">
          {l.map((m, i) => <figure key={m.id}><img src={photoUrl(m.storage_path)} alt={i ? `Foto ${i + 1}` : 'Foto principal'} /><button aria-label={`Remover foto ${i + 1}`} onClick={() => remove(m)}><X size={16} /></button></figure>)}
          {l.length < 10 && <label className="add" aria-label="Adicionar foto">{busy ? '…' : <ImagePlus size={26} />}<input type="file" hidden multiple disabled={busy} accept="image/jpeg,image/png,image/webp" onChange={(e) => add(e.target.files)} /></label>}
        </div>
      )}</Load>
      <p className="mut small">A primeira é a principal. Até 10 fotos de 5 MB. Mostre a fachada, a equipe e o espaço, sem placas de clientes.</p>
    </section>
  )
}
