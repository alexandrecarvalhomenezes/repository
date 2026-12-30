import { useCallback, useEffect, useState, type FormEvent } from 'react'
import { Link, useParams } from 'react-router-dom'
import { useAuth } from '../auth'
import { fmtDate, normalizePlate, showPlate, validPlate } from '../lib/br'
import { CATEGORIES, INVOICE_STATUS, SERVICE_STATUS, fmtKm, inviteText, whatsUrl, type Category, type InvoiceStatus, type LinkStatus, type ServiceStatus } from '../lib/services'
import { dbMessage, supabase, uploadPrivate, type Shop } from '../lib/supabase'
import { Alert, Field, Spinner } from '../ui'
import LancarServico from './LancarServico'
import type { ShopCar } from './OficinaCarros'
import Shell from './Shell'

export type PlateStatus = {
  plate: string; brand: string; model: string; model_year: number | null; color: string | null
  has_owner: boolean; link_status: LinkStatus | null; odometer_km: number | null
}
type HistoryRow = {
  id: string; service_date: string; category: Category; odometer_km: number | null; odometer_flagged: boolean; problem: string; work_done: string
  parts: string | null; status: ServiceStatus; invoice_status: InvoiceStatus; declared: boolean; is_mine: boolean
}

export default function Placa() {
  const plate = normalizePlate(useParams().plate ?? '')
  const { session } = useAuth()
  const [shop, setShop] = useState<Shop | null>(null)
  const [car, setCar] = useState<PlateStatus | null | undefined>(undefined)
  const [history, setHistory] = useState<HistoryRow[]>([])
  const [invite, setInvite] = useState<string | null>(null)
  const [launching, setLaunching] = useState(false)
  const [failed, setFailed] = useState('')
  const [msg, setMsg] = useState<{ kind: 'ok' | 'bad'; text: string } | null>(null)
  const [busy, setBusy] = useState(false)

  const load = useCallback(async () => {
    const [s, st, h, cars] = await Promise.all([
      supabase.from('shops').select('*').eq('account_id', session!.user.id).maybeSingle(),
      supabase.rpc('shop_plate_status', { p_plate: plate }),
      supabase.rpc('shop_car_history', { p_plate: plate }),
      supabase.rpc('shop_cars'),
    ])
    const error = s.error ?? st.error ?? h.error ?? cars.error
    if (error) return setFailed(dbMessage(error.message, 'Não conseguimos carregar este carro. Verifique a internet e tente de novo.'))
    setFailed('')
    setShop(s.data as Shop | null)
    setCar((st.data as PlateStatus[])[0] ?? null)
    setHistory(h.data as HistoryRow[])
    setInvite((cars.data as ShopCar[]).find((c) => c.plate === plate)?.invite_code ?? null)
  }, [plate, session])

  useEffect(() => { load() }, [load])

  async function add(extra: Record<string, unknown> = {}) {
    setBusy(true)
    setMsg(null)
    const { data, error } = await supabase.rpc('shop_add_plate', { p_plate: plate, ...extra })
    setBusy(false)
    if (error) return setMsg({ kind: 'bad', text: dbMessage(error.message) })
    if (data === 'pendente') setMsg({ kind: 'ok', text: 'Pedido enviado. Quando o dono aceitar no app, você lança o serviço.' })
    else setLaunching(true)
    await load()
  }

  const back = <Link to="/" className="back">← Início</Link>
  if (!validPlate(plate)) return <Shell>{back}<Alert>Placa inválida.</Alert></Shell>
  if (failed) return <Shell>{back}<Alert>{failed}</Alert></Shell>
  if (car === undefined) return <Shell><Spinner /></Shell>

  if (car === null) {
    return (
      <Shell>
        {back}
        <h1>Carro novo no app <span className="plate-tag">{showPlate(plate)}</span></h1>
        {msg && <Alert kind={msg.kind}>{msg.text}</Alert>}
        <CarroSemDono busy={busy} onSave={add} />
      </Shell>
    )
  }

  const canLaunch = car.link_status === 'ativo' || (car.link_status === 'convite' && !car.has_owner)

  if (launching && canLaunch && shop) {
    return (
      <Shell>
        <LancarServico car={car} shop={shop} onCancel={() => setLaunching(false)} onDone={() => {
          setLaunching(false)
          setMsg({ kind: 'ok', text: car.has_owner ? 'Serviço lançado. O dono recebeu no app para confirmar.' : 'Serviço lançado. Agora envie o convite para o dono.' })
          load()
          window.scrollTo(0, 0)
        }} />
      </Shell>
    )
  }

  return (
    <Shell>
      {back}
      <h1>{car.brand} {car.model} <span className="plate-tag">{showPlate(plate)}</span></h1>
      <p className="mut">{[car.model_year, car.color, car.odometer_km != null && fmtKm(car.odometer_km)].filter(Boolean).join(' · ')}</p>
      {msg && <Alert kind={msg.kind}>{msg.text}</Alert>}

      {canLaunch ? (
        <button className="btn primary block gap" onClick={() => { setMsg(null); setLaunching(true) }}>Lançar serviço</button>
      ) : car.link_status === 'pendente' ? (
        <Alert kind="wait">O dono precisa aceitar a sua empresa. O pedido aparece no app dele, na página do carro.</Alert>
      ) : (
        <section className="card">
          <p>{car.has_owner ? 'Este carro já tem dono no app. Peça acesso para ver o histórico e lançar serviços.' : 'O dono deste carro ainda não está no app. Você pode lançar o serviço e enviar o convite.'}</p>
          <button className="btn primary block" disabled={busy} onClick={() => add()}>{car.has_owner ? 'Pedir acesso ao dono' : 'Atender este carro'}</button>
        </section>
      )}

      {invite && shop && history.length > 0 && (
        <section className="card incoming">
          <h2>Convide o dono</h2>
          <p>Envie o link pelo WhatsApp. Ele cria a conta, recebe o carro com o serviço e confirma o que foi feito.</p>
          <a className="btn primary" target="_blank" rel="noreferrer" href={whatsUrl(inviteText(shop.trade_name, car, invite))}>Enviar pelo WhatsApp</a>
          <p className="mut small invite-code">Ou passe o código: <b className="code">{invite}</b>. Quem tiver o código fica com o carro; envie só para o dono.</p>
        </section>
      )}

      <h2>Histórico</h2>
      {history.length === 0 && <p className="mut">{canLaunch ? 'Nenhum serviço registrado neste carro.' : 'O histórico aparece quando o dono aceitar.'}</p>}
      {history.map((s) => <Linha key={s.id} s={s} shop={shop} plate={plate} onChange={load} />)}
    </Shell>
  )
}

function Linha({ s, shop, plate, onChange }: { s: HistoryRow; shop: Shop | null; plate: string; onChange: () => void }) {
  const [error, setError] = useState('')
  const [busy, setBusy] = useState(false)

  async function invoice(file: File | undefined) {
    if (!file || !shop) return
    if (file.size > 10485760) return setError('O arquivo passa de 10 MB.')
    setBusy(true)
    setError('')
    try {
      const path = await uploadPrivate('service-docs', shop.id, plate, file)
      const { error } = await supabase.rpc('attach_invoice', { p_service: s.id, p_path: path })
      if (error) setError(dbMessage(error.message))
      else onChange()
    } catch {
      setError('Não foi possível enviar. Use PDF ou foto e tente de novo.')
    }
    setBusy(false)
  }

  return (
    <article className="card service">
      <div className="row-between">
        <b>{CATEGORIES[s.category]}</b>
        <span className="mut small">{fmtDate(s.service_date)}</span>
      </div>
      <p className="mut small">
        {s.is_mine ? 'Sua empresa' : s.declared ? 'Declarado pelo dono' : 'Outra empresa'}
        {s.odometer_km != null && ` · ${fmtKm(s.odometer_km)}`}{s.odometer_flagged && ' (menor que o registro anterior)'}
      </p>
      <p><b>Problema:</b> {s.problem}</p>
      <p><b>Feito:</b> {s.work_done}</p>
      {s.parts && <p><b>Peças:</b> {s.parts}</p>}
      {!s.declared && <p className="small mut">{SERVICE_STATUS[s.status]} · {INVOICE_STATUS[s.invoice_status]}</p>}
      {s.is_mine && (s.invoice_status === 'nenhuma' || s.invoice_status === 'recusada') && (
        <label className="btn ghost sm file-btn">
          {busy ? 'Enviando…' : 'Anexar nota fiscal'}
          <input type="file" hidden accept="application/pdf,image/*" disabled={busy} onChange={(e) => invoice(e.target.files?.[0])} />
        </label>
      )}
      {error && <Alert>{error}</Alert>}
    </article>
  )
}

function CarroSemDono({ busy, onSave }: { busy: boolean; onSave: (v: Record<string, unknown>) => void }) {
  const [f, setF] = useState({ brand: '', model: '', year: '', color: '' })
  const [errors, setErrors] = useState<Record<string, string>>({})
  const set = (k: keyof typeof f, v: string) => setF((p) => ({ ...p, [k]: v }))

  function submit(e: FormEvent) {
    e.preventDefault()
    const er: Record<string, string> = {}
    if (!f.brand.trim()) er.brand = 'Informe a marca.'
    if (!f.model.trim()) er.model = 'Informe o modelo.'
    const y = Number(f.year)
    if (f.year && (y < 1950 || y > new Date().getFullYear() + 1)) er.year = 'Ano inválido.'
    setErrors(er)
    if (!Object.keys(er).length) onSave({ p_brand: f.brand, p_model: f.model, p_year: f.year ? y : null, p_color: f.color || null })
  }

  return (
    <form className="card" onSubmit={submit} noValidate>
      <p className="mut">Confira a placa com atenção: ela identifica o carro para sempre. Depois de lançar, você convida o dono pelo WhatsApp.</p>
      <div className="grid2">
        <Field label="Marca" error={errors.brand}><input value={f.brand} onChange={(e) => set('brand', e.target.value)} placeholder="Ex.: Fiat" /></Field>
        <Field label="Modelo" error={errors.model}><input value={f.model} onChange={(e) => set('model', e.target.value)} placeholder="Ex.: Argo" /></Field>
        <Field label="Ano (opcional)" error={errors.year}><input inputMode="numeric" value={f.year} onChange={(e) => set('year', e.target.value.replace(/\D/g, '').slice(0, 4))} /></Field>
        <Field label="Cor (opcional)"><input value={f.color} onChange={(e) => set('color', e.target.value)} /></Field>
      </div>
      <button className="btn primary block" disabled={busy}>{busy ? 'Salvando…' : 'Continuar para o serviço'}</button>
    </form>
  )
}
