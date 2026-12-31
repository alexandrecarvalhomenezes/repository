import { CalendarClock, FileText, Plus, Send, Store } from 'lucide-react'
import { useState, type FormEvent } from 'react'
import { Link, useParams, useSearchParams } from 'react-router-dom'
import { fmtDate, normalizePlate, validPlate } from '../lib/br'
import { CATEGORIES, fmtKm, inviteText, serviceTitle, whatsUrl, type Category, type InvoiceStatus, type LinkStatus, type ServiceStatus } from '../lib/services'
import { rpc } from '../lib/supabase'
import { StatusSeals } from '../owner/ServiceRow'
import Shell from '../pages/Shell'
import { Action, Alert, Empty, Field, Load, Plate, Steps, Success, toast, useLoad } from '../ui'
import { VehiclePicker, type Picked } from '../VehiclePicker'
import Registrar from './Registrar'
import { AnexarNota, PASSOS, type ShopCar } from './Servicos'
import { isPro, useShop } from './useShop'

export type PlateStatus = { plate: string; brand: string; model: string; model_year: number | null; color: string | null; has_owner: boolean; link_status: LinkStatus | null; odometer_km: number | null; odometer_source: 'oficina' | 'proprietario' | null; shop_km: number | null }
type HistoryRow = {
  id: string; service_date: string; category: Category; odometer_km: number | null; odometer_flagged: boolean; problem: string; work_done: string
  parts: string | null; status: ServiceStatus; invoice_status: InvoiceStatus; declared: boolean; is_mine: boolean
}

export default function Placa() {
  const plate = normalizePlate(useParams().plate ?? '')
  const shop = useShop()
  const [params, setParams] = useSearchParams()
  const launching = params.get('registrar') === '1'
  const setLaunching = (on: boolean) => setParams(on ? { registrar: '1' } : {}, { replace: true })
  const [done, setDone] = useState(false)
  const q = useLoad(async () => {
    const [st, history, cars, wantsQuote] = await Promise.all([rpc<PlateStatus[]>('shop_plate_status', { p_plate: plate }), rpc<HistoryRow[]>('shop_car_history', { p_plate: plate }), rpc<ShopCar[]>('shop_cars'), rpc<boolean | null>('car_wants_quote', { p_plate: plate })])
    return { car: st[0] ?? null, history, invite: cars.find((c) => c.plate === plate)?.invite_code ?? null, wantsQuote: wantsQuote !== false }
  }, [plate])

  async function add(extra: Record<string, unknown> = {}) {
    const r = await rpc<string>('shop_add_plate', { p_plate: plate, ...extra })
    if (r === 'pendente') { setLaunching(false); toast('Pedido enviado. O dono recebe um aviso no app.') } else setLaunching(true)
    await q.reload()
  }
  if (!validPlate(plate)) return <Shell title="Veículo"><Empty icon={Store} title="Placa inválida" action={<Link className="btn primary" to="/servicos/novo">Digitar de novo</Link>} /></Shell>
  return (
    <Shell title={launching ? 'Novo serviço' : 'Veículo'}>
      <Load q={q}>{({ car, history, invite, wantsQuote }) => {
        if (!car) return <><Steps now={0} names={PASSOS} /><Plate>{plate}</Plate><CarroNovo onSave={add} /></>
        const canLaunch = car.link_status === 'ativo' || (car.link_status === 'convite' && !car.has_owner)
        const inviteCard = invite && history.length > 0 && (
          <section className="card incoming">
            <h2>Convide o dono</h2>
            <p>Envie o link pelo WhatsApp. Ele cria a conta, recebe o carro com o serviço e confirma o que foi feito.</p>
            <a className="btn primary block" target="_blank" rel="noreferrer" href={whatsUrl(inviteText(shop.trade_name, car, invite))}><Send size={20} />Enviar pelo WhatsApp</a>
            <p className="mut small invite-code">Ou passe o código: <b className="code">{invite}</b>. Quem tiver o código fica com o carro; envie só para o dono.</p>
          </section>
        )
        if (done) {
          return (
            <>
              <Steps now={3} names={PASSOS} />
              <Success title="Serviço registrado!">{car.has_owner ? 'O dono recebeu no app para confirmar.' : 'Agora convide o dono para confirmar.'}</Success>
              {inviteCard}
              <div className="foot"><button className="btn primary block" onClick={() => setDone(false)}>Ver o carro</button><Link className="btn ghost block" to="/servicos/novo">Registrar outro serviço</Link></div>
            </>
          )
        }
        if (launching && canLaunch) return <Registrar car={car} onCancel={() => setLaunching(false)} onDone={async () => { setLaunching(false); setDone(true); window.scrollTo(0, 0); await q.reload() }} />
        return (
          <>
            <Plate>{plate}</Plate>
            <div className="center-text"><h1>{car.brand} {car.model}</h1><p className="mut">{[car.model_year, car.color, car.odometer_km != null && `${fmtKm(car.odometer_km)}${car.odometer_source === 'proprietario' ? ' (informado pelo dono)' : ''}`].filter(Boolean).join(' · ')}</p></div>
            {canLaunch ? (
              <div className="stack">
                <button className="btn primary block" onClick={() => setLaunching(true)}><Plus size={20} />Registrar serviço</button>
                {car.link_status === 'ativo' && !wantsQuote ? <p className="mut small center-text">Este cliente aprova o orçamento pessoalmente. Registre só o serviço.</p>
                  : car.link_status === 'ativo' && isPro(shop.plan) && <Link className="btn ghost block" to={`/orcamento/novo?placa=${plate}`}><FileText size={20} />Montar orçamento</Link>}
              </div>
            ) : car.link_status === 'pendente' ? <Alert kind="wait" title="Aguardando o dono">Ele precisa autorizar a sua empresa no app. Você recebe um aviso quando ele responder.</Alert> : (
              <section className="card">
                <p>{car.has_owner ? 'Este carro já tem dono no app. Peça acesso para ver o histórico e registrar serviços.' : 'O dono deste carro ainda não está no app. Você pode registrar o serviço e enviar o convite.'}</p>
                <Action className="btn primary block" onRun={() => add()}>{car.has_owner ? 'Pedir acesso ao dono' : 'Atender este carro'}</Action>
              </section>
            )}
            {inviteCard}
            <h2>Histórico</h2>
            {history.length === 0 && <Empty icon={CalendarClock} title="Nada por aqui">{canLaunch ? 'Nenhum serviço registrado neste carro.' : 'O histórico aparece quando o dono autorizar.'}</Empty>}
            {history.map((s) => (
              <article className="card" key={s.id}>
                <div className="row-between"><b>{serviceTitle(s)}</b><span className="mut small">{fmtDate(s.service_date)}</span></div>
                <p className="mut small">{CATEGORIES[s.category]} · {s.is_mine ? 'sua empresa' : s.declared ? 'declarado pelo dono' : 'outra empresa'}{s.odometer_km != null && ` · ${fmtKm(s.odometer_km)}`}{s.odometer_flagged && ' (menor que o anterior)'}</p>
                <p className="small"><b>Problema:</b> {s.problem}</p>
                <p className="small"><b>Feito:</b> {s.work_done}</p>
                {s.parts && <p className="small"><b>Peças:</b> {s.parts}</p>}
                <StatusSeals status={s.status} invoice={s.invoice_status} />
                {s.is_mine && s.status !== 'contestado' && (s.invoice_status === 'nenhuma' || s.invoice_status === 'recusada') && <AnexarNota service={s.id} plate={plate} onDone={q.reload} />}
              </article>
            ))}
          </>
        )
      }}</Load>
    </Shell>
  )
}

function CarroNovo({ onSave }: { onSave: (v: Record<string, unknown>) => Promise<void> }) {
  const [f, setF] = useState({ year: '', color: '' })
  const [v, setV] = useState<Picked>({ type: 'carro', brand: '', model: '' })
  const [errors, setErrors] = useState<Record<string, string>>({})
  const [busy, setBusy] = useState(false)
  async function submit(e: FormEvent) {
    e.preventDefault()
    const er: Record<string, string> = {}
    if (!v.brand.trim()) er.brand = 'Informe a marca.'
    if (!v.model.trim()) er.model = 'Informe o modelo.'
    const y = Number(f.year)
    if (f.year && (y < 1950 || y > new Date().getFullYear() + 1)) er.year = 'Ano inválido.'
    setErrors(er)
    if (Object.keys(er).length) return
    setBusy(true)
    try { await onSave({ p_type: v.type, p_brand: v.brand, p_model: v.model, p_year: f.year ? y : null, p_color: f.color || null }) } catch (x) { toast((x as Error).message, 'bad') }
    setBusy(false)
  }
  return (
    <form onSubmit={submit} noValidate>
      <section className="card">
        <h2>Carro novo no app</h2>
        <p className="mut small">Confira a placa com atenção: ela identifica o carro para sempre. Depois do registro, você convida o dono pelo WhatsApp.</p>
        <div className="grid2">
          <VehiclePicker value={v} onChange={setV} errors={errors} />
          <Field label="Ano (opcional)" error={errors.year}><input inputMode="numeric" value={f.year} onChange={(e) => setF({ ...f, year: e.target.value.replace(/\D/g, '').slice(0, 4) })} /></Field>
          <Field label="Cor (opcional)"><input value={f.color} onChange={(e) => setF({ ...f, color: e.target.value })} /></Field>
        </div>
      </section>
      <div className="foot"><button className="btn primary block" disabled={busy}>{busy ? 'Salvando…' : 'Continuar'}</button></div>
    </form>
  )
}
