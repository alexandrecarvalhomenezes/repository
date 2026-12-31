import { CalendarPlus, CalendarX, ChevronLeft, ChevronRight, Plus } from 'lucide-react'
import { useState } from 'react'
import { Link, useNavigate, useSearchParams } from 'react-router-dom'
import { addDays, fmtDate, fmtTime, isoDay, todayISO } from '../lib/br'
import { osLabel, type Appointment } from '../lib/data'
import { rows, rpc, supabase } from '../lib/supabase'
import { ApSeal } from '../owner/PerfilOficina'
import Shell from '../pages/Shell'
import { Action, Alert, Chips, Empty, Field, Load, Seal, toast, useLoad } from '../ui'
import { useClients, useMechanics, useShop } from './useShop'

const MONTHS = ['Janeiro', 'Fevereiro', 'Março', 'Abril', 'Maio', 'Junho', 'Julho', 'Agosto', 'Setembro', 'Outubro', 'Novembro', 'Dezembro']
const live = (a: Appointment) => a.status !== 'cancelado' && a.status !== 'recusado'
const dayOf = (a: Appointment) => isoDay(new Date(a.starts_at))

export function AgendaRow({ a }: { a: Appointment }) {
  const tone = a.status === 'pedido' ? ' wait' : a.status === 'concluido' ? ' ok' : live(a) ? '' : ' off'
  return (
    <Link className="row" to={`/agendamento/${a.id}`}>
      <b className="hour">{fmtTime(a.starts_at)}</b>
      <span className={`row-main agenda-row${tone}`}><b>{a.service}</b><span className="mut small">{[a.client, a.plate, a.mechanic].filter(Boolean).join(' · ')}</span></span>
      {a.os_status && a.status === 'confirmado' ? <Seal kind={a.os_status === 'pronto' ? 'ok' : 'previsto'}>{osLabel(a.os_status)}</Seal> : <ApSeal a={a} />}
    </Link>
  )
}

export default function Agenda() {
  const [params, setParams] = useSearchParams()
  const requests = params.get('ver') === 'pedidos'
  const [day, setDay] = useState(params.get('dia') ?? todayISO())
  const [month, setMonth] = useState(day.slice(0, 7))
  const [mech, setMech] = useState('todos')
  const mechanics = useMechanics()
  const q = useLoad(() => rpc<Appointment[]>('my_appointments', { p_from: new Date(`${month}-01T00:00`).toISOString() }), [month])
  const [y, m] = month.split('-').map(Number)
  const move = (n: number) => { const d = isoDay(new Date(y, m - 1 + n, 1)); setMonth(d.slice(0, 7)); setDay(d.slice(0, 7) === todayISO().slice(0, 7) ? todayISO() : d) }
  const blanks = new Date(y, m - 1, 1).getDay()
  const total = new Date(y, m, 0).getDate()
  const team = (mechanics.data ?? []).filter((x) => x.active)
  return (
    <Shell>
      <div className="row-between"><h1>Agenda</h1><Link className="btn primary sm" to={`/agenda/novo?dia=${day}`}><Plus size={18} />Agendar</Link></div>
      <Chips label="Ver" value={requests ? 'pedidos' : 'mes'} onChange={(v) => setParams(v === 'pedidos' ? { ver: 'pedidos' } : {}, { replace: true })} options={[['mes', 'Calendário'], ['pedidos', 'Pedidos para confirmar']]} />
      {!requests && (
        <section className="card">
          <div className="row-between"><button className="icon-btn blue-ink" aria-label="Mês anterior" onClick={() => move(-1)}><ChevronLeft /></button><b aria-live="polite">{MONTHS[m - 1]} {y}</b><button className="icon-btn blue-ink" aria-label="Próximo mês" onClick={() => move(1)}><ChevronRight /></button></div>
          <div className="cal">
            {['D', 'S', 'T', 'Q', 'Q', 'S', 'S'].map((d, i) => <span key={i} aria-hidden="true">{d}</span>)}
            {Array.from({ length: blanks }, (_, i) => <i key={i} />)}
            {Array.from({ length: total }, (_, i) => {
              const d = `${month}-${String(i + 1).padStart(2, '0')}`
              const n = (q.data ?? []).filter((a) => live(a) && dayOf(a) === d).length
              return <button key={d} className={[d === day && 'on', d === todayISO() && 'today', n && 'busy'].filter(Boolean).join(' ')} aria-pressed={d === day} aria-label={`${fmtDate(d)}, ${n} ${n === 1 ? 'agendamento' : 'agendamentos'}`} onClick={() => setDay(d)}>{i + 1}</button>
            })}
          </div>
        </section>
      )}
      {!requests && team.length > 1 && <Chips label="Mecânico" value={mech} onChange={setMech} options={[['todos', 'Todos'], ...team.map((x) => [x.id, x.name.split(' ')[0]] as [string, string])]} />}
      <Load q={q}>{(all) => {
        if (requests) {
          const list = all.filter((a) => a.status === 'pedido')
          return list.length ? <section className="card list">{list.map((a) => <div key={a.id}><p className="mut small day-label">{fmtDate(dayOf(a))}</p><AgendaRow a={a} /></div>)}</section> : <Empty icon={CalendarX} title="Nenhum pedido esperando">Quando um cliente pedir um horário, ele aparece aqui.</Empty>
        }
        return [day, addDays(day, 1)].map((d) => {
          const list = all.filter((a) => dayOf(a) === d && (mech === 'todos' || a.mechanic_id === mech))
          const n = list.filter(live).length
          return (
            <section key={d}>
              <h2>{d === todayISO() ? 'Hoje, ' : d === addDays(todayISO(), 1) ? 'Amanhã, ' : ''}{fmtDate(d)} · {n} {n === 1 ? 'agendamento' : 'agendamentos'}</h2>
              <div className="card list">{list.length ? list.map((a) => <AgendaRow key={a.id} a={a} />) : <p className="mut pad">Nada marcado.</p>}</div>
            </section>
          )
        })
      }}</Load>
    </Shell>
  )
}

/** Booking made by the shop itself (phone, counter or next maintenance). */
export function NovoAgendamento() {
  const shop = useShop()
  const nav = useNavigate()
  const [params] = useSearchParams()
  const clients = useClients()
  const mechanics = useMechanics()
  const [f, setF] = useState({ client: params.get('cliente') ?? '', name: '', service: params.get('servico') ?? '', day: params.get('dia') ?? todayISO(), time: '', minutes: String(shop.slot_minutes), mechanic: '', note: '' })
  const [error, setError] = useState('')
  const set = (k: keyof typeof f, v: string) => { setF((p) => ({ ...p, [k]: v })); setError('') }
  const client = clients.data?.find((c) => c.id === f.client)

  async function save() {
    if (!f.service.trim()) return setError('Informe o serviço.')
    if (!f.day || !f.time) return setError('Informe o dia e o horário.')
    const start = new Date(`${f.day}T${f.time}`)
    if (start.getTime() < Date.now() - 600000) return setError('Escolha um horário a partir de agora.')
    const owner = client?.has_account ? (await rows<{ owner_id: string }[]>(supabase.from('crm_contacts').select('owner_id').eq('id', client.id)))[0]?.owner_id : null
    const note = [!client && f.name.trim() && `Cliente: ${f.name.trim()}`, f.note.trim()].filter(Boolean).join('. ')
    const r = await rows<{ id: string }[]>(supabase.from('appointments').insert({
      shop_id: shop.id, owner_id: owner ?? null, contact_id: client && !owner ? client.id : null, plate: owner ? client?.plate ?? null : null, service: f.service.trim(),
      starts_at: start.toISOString(), ends_at: new Date(start.getTime() + Number(f.minutes) * 60000).toISOString(), mechanic_id: f.mechanic || null, note: note || null, status: 'confirmado',
    }).select('id'))
    toast('Agendamento criado.')
    nav(`/agendamento/${r[0].id}`, { replace: true })
  }
  const team = (mechanics.data ?? []).filter((x) => x.active)
  return (
    <Shell title="Novo agendamento">
      {error && <Alert>{error}</Alert>}
      <section className="card">
        <Field label="Cliente" hint={client?.has_account ? 'O cliente recebe um aviso no app.' : undefined}>
          <select value={f.client} onChange={(e) => set('client', e.target.value)}>
            <option value="">Sem cadastro</option>{clients.data?.map((c) => <option key={c.id} value={c.id}>{c.name}{c.plate ? ` · ${c.plate}` : ''}</option>)}
          </select>
        </Field>
        {!client && <Field label="Nome (opcional)"><input value={f.name} maxLength={80} onChange={(e) => set('name', e.target.value)} /></Field>}
        <Field label="Serviço"><input value={f.service} maxLength={120} onChange={(e) => set('service', e.target.value)} placeholder="Ex.: revisão periódica" /></Field>
        <div className="pair">
          <Field label="Dia"><input type="date" min={todayISO()} value={f.day} onChange={(e) => set('day', e.target.value)} /></Field>
          <Field label="Horário"><input type="time" step={900} value={f.time} onChange={(e) => set('time', e.target.value)} /></Field>
        </div>
        <Field label="Duração"><select value={f.minutes} onChange={(e) => set('minutes', e.target.value)}>{[30, 60, 90, 120, 180, 240, 480].map((n) => <option key={n} value={n}>{n < 60 ? `${n} min` : `${Math.floor(n / 60)} h${n % 60 ? ' 30' : ''}`}</option>)}</select></Field>
        {team.length > 0 && <Field label="Mecânico (opcional)"><select value={f.mechanic} onChange={(e) => set('mechanic', e.target.value)}><option value="">Definir depois</option>{team.map((x) => <option key={x.id} value={x.id}>{x.name}</option>)}</select></Field>}
        <Field label="Observação (opcional)"><textarea rows={2} maxLength={400} value={f.note} onChange={(e) => set('note', e.target.value)} /></Field>
      </section>
      <div className="foot"><Action className="btn primary block" icon={CalendarPlus} onRun={save}>Salvar agendamento</Action></div>
    </Shell>
  )
}
