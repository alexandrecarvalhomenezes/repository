import { useCallback, useEffect, useState, type FormEvent } from 'react'
import { useAuth } from '../auth'
import { fmtDate } from '../lib/br'
import { CATEGORIES, CONTEST, INVOICE_STATUS, SERVICE_SELECT, SERVICE_STATUS, brl, fmtKm, maskMoney, moneyValue, openServiceDoc, type ContestReason, type LinkStatus, type Service } from '../lib/services'
import { dbMessage, supabase } from '../lib/supabase'
import { Alert, Field } from '../ui'

type LinkRow = { shop_id: string; status: LinkStatus; shops: { trade_name: string; city: string } | null }

// Owner's side of the car page: which shops have access, and every service with confirm / contest.
export default function Servicos({ plate }: { plate: string }) {
  const [links, setLinks] = useState<LinkRow[]>([])
  const [services, setServices] = useState<Service[] | null>(null)
  const [error, setError] = useState('')

  const load = useCallback(async () => {
    const [l, s] = await Promise.all([
      supabase.from('vehicle_links').select('shop_id, status, shops(trade_name, city)').eq('plate', plate).in('status', ['pendente', 'ativo']),
      supabase.from('services').select(SERVICE_SELECT).eq('plate', plate).order('service_date', { ascending: false }).order('created_at', { ascending: false }),
    ])
    if (l.error || s.error) return setError('Não conseguimos carregar os serviços. Verifique a internet e abra de novo.')
    setLinks(l.data as unknown as LinkRow[])
    setServices(s.data as unknown as Service[])
  }, [plate])
  useEffect(() => { load() }, [load])

  async function decide(shop: string, accept: boolean) {
    setError('')
    const { error } = await supabase.rpc('decide_link', { p_plate: plate, p_shop: shop, p_accept: accept })
    if (error) setError(dbMessage(error.message))
    load()
  }

  const pending = links.filter((l) => l.status === 'pendente')
  const active = links.filter((l) => l.status === 'ativo')
  return (
    <>
      {error && <Alert>{error}</Alert>}
      {pending.map((l) => (
        <section className="card incoming" key={l.shop_id}>
          <h2>{l.shops?.trade_name ?? 'Uma empresa'} quer acessar este carro</h2>
          <p className="mut">{l.shops?.city ? `${l.shops.city}. ` : ''}Se aceitar, ela vê o histórico (sem nomes nem valores de outras empresas) e pode lançar serviços.</p>
          <div className="actions">
            <button className="btn ghost" onClick={() => decide(l.shop_id, false)}>Recusar</button>
            <button className="btn primary" onClick={() => decide(l.shop_id, true)}>Aceitar</button>
          </div>
        </section>
      ))}
      <section className="card">
        <h2>Serviços</h2>
        {services?.length === 0 && <p className="mut">Nenhum serviço ainda. Quando uma oficina lançar, ele aparece aqui para você confirmar.</p>}
        {services?.map((s) => <Item key={s.id} s={s} onChange={load} />)}
      </section>
      {active.length > 0 && (
        <section className="card">
          <h2>Empresas com acesso</h2>
          {active.map((l) => (
            <div className="row-between" key={l.shop_id}>
              <span>{l.shops?.trade_name ?? 'Empresa'}</span>
              <button className="btn ghost sm danger" onClick={() => decide(l.shop_id, false)}>Remover acesso</button>
            </div>
          ))}
        </section>
      )}
    </>
  )
}

function Item({ s, onChange }: { s: Service; onChange: () => void }) {
  const { session } = useAuth()
  const [contesting, setContesting] = useState(false)
  const [reason, setReason] = useState<ContestReason>('valor_diferente')
  const [paid, setPaid] = useState('')
  const [note, setNote] = useState('')
  const [error, setError] = useState('')
  const [busy, setBusy] = useState(false)
  const mine = s.owner_id === session!.user.id
  const total = Number(s.labor_value) + Number(s.parts_value) + Number(s.detailing_value)

  async function run(fn: string, args: Record<string, unknown>) {
    setBusy(true)
    setError('')
    const { error } = await supabase.rpc(fn, args)
    setBusy(false)
    if (error) return setError(dbMessage(error.message))
    setContesting(false)
    onChange()
  }
  function contest(e: FormEvent) {
    e.preventDefault()
    if (reason === 'valor_diferente' && !paid) return setError('Informe quanto você pagou.')
    run('contest_service', { p_service: s.id, p_reason: reason, p_paid: reason === 'valor_diferente' ? moneyValue(paid) : null, p_note: note || null })
  }
  const open = async (path: string) => { if (!(await openServiceDoc(path))) setError('Não conseguimos abrir o arquivo. Tente de novo.') }

  return (
    <article className="service line">
      <div className="row-between">
        <b>{CATEGORIES[s.category]} · {s.declared ? s.declared_shop_name : s.shops?.trade_name ?? 'Empresa'}</b>
        <span className="mut small">{fmtDate(s.service_date)}</span>
      </div>
      <p><b>Problema:</b> {s.problem}</p>
      <p><b>Feito:</b> {s.work_done}</p>
      {s.service_detailing.length > 0 && <p>{s.service_detailing.map((d) => `${d.detailing_services.emoji} ${d.detailing_services.name}`).join(' · ')}</p>}
      {s.service_parts.length > 0 && (
        <ul className="parts">{s.service_parts.map((p) => <li key={p.id}><span>{p.quantity}× {p.name}</span><span>{brl(p.unit_value * p.quantity)}</span></li>)}</ul>
      )}
      <p>Mão de obra {brl(s.labor_value)}{Number(s.detailing_value) > 0 && ` · estética ${brl(s.detailing_value)}`} · <b>total {brl(total)}</b></p>
      {s.odometer_km != null && (
        <p className={s.odometer_photo_path ? '' : 'km-bad'}>{fmtKm(s.odometer_km)}, {s.odometer_photo_path ? 'com foto do painel' : 'não verificada (sem foto)'}</p>
      )}
      {s.odometer_note && <Alert kind="wait">Quilometragem menor que a anterior. Explicação da empresa: {s.odometer_note}</Alert>}
      <p className="small mut">{SERVICE_STATUS[s.status]}{!s.declared && ` · ${INVOICE_STATUS[s.invoice_status]}`}{s.contest_reason && ` · ${CONTEST[s.contest_reason]}`}</p>
      <div className="seal-actions">
        {s.odometer_photo_path && <button className="btn ghost sm" onClick={() => open(s.odometer_photo_path!)}>Ver foto do painel</button>}
        {s.invoice_path && mine && <button className="btn ghost sm" onClick={() => open(s.invoice_path!)}>Ver nota fiscal</button>}
      </div>
      {error && <Alert>{error}</Alert>}
      {s.status === 'aguardando' && mine && !contesting && (
        <div className="actions">
          <button className="btn ghost" disabled={busy} onClick={() => setContesting(true)}>Algo está errado</button>
          <button className="btn primary" disabled={busy} onClick={() => run('confirm_service', { p_service: s.id })}>Confirmar serviço</button>
        </div>
      )}
      {contesting && (
        <form className="sub-form" onSubmit={contest} noValidate>
          <Field label="O que está errado?">
            <select value={reason} onChange={(e) => setReason(e.target.value as ContestReason)}>
              {(Object.keys(CONTEST) as ContestReason[]).map((r) => <option key={r} value={r}>{CONTEST[r]}</option>)}
            </select>
          </Field>
          {reason === 'valor_diferente' && <Field label="Quanto você pagou? (R$)"><input inputMode="numeric" value={paid} onChange={(e) => setPaid(maskMoney(e.target.value))} placeholder="0,00" /></Field>}
          <Field label="Detalhes (opcional)"><input value={note} maxLength={500} onChange={(e) => setNote(e.target.value)} /></Field>
          <div className="actions">
            <button type="button" className="btn ghost" onClick={() => setContesting(false)}>Cancelar</button>
            <button className="btn primary" disabled={busy}>Contestar serviço</button>
          </div>
        </form>
      )}
    </article>
  )
}
