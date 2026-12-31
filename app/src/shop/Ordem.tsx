import { CalendarDays, CalendarPlus, Car, ClipboardCheck, Clock, FileText, MessageCircle, Plus, UserRound, Wallet, Wrench } from 'lucide-react'
import { useState } from 'react'
import { Link, useNavigate, useParams } from 'react-router-dom'
import { fmtWhen, isoDay, normalizePlate, todayISO, validPlate } from '../lib/br'
import { OS_STEPS, type Appointment, type OsStatus } from '../lib/data'
import { brl, maskMoney, moneyValue } from '../lib/services'
import { rows, rpc, supabase } from '../lib/supabase'
import { ApSeal } from '../owner/PerfilOficina'
import Shell from '../pages/Shell'
import { CheckinCard, Track } from '../shared/Os'
import { Action, Alert, Empty, Field, Info, Load, PlateTag, Row, Seal, Sheet, Success, ask, toast, useLoad } from '../ui'
import { ProCard } from './ProOnly'
import { isPro, useMechanics, useShop } from './useShop'

export const useAppointment = (id: string) => useLoad(async () => (await rpc<Appointment[]>('my_appointments', { p_id: id }))[0] ?? null, [id])
export const NoAppointment = () => <Empty icon={CalendarDays} title="Agendamento não encontrado" action={<Link className="btn primary" to="/agenda">Ver agenda</Link>} />
const localInput = (d: Date) => `${isoDay(d)}T${String(d.getHours()).padStart(2, '0')}:${String(d.getMinutes()).padStart(2, '0')}`
const DEFAULT_CHECKS = ['Nível de óleo', 'Sistema de freios', 'Pneus (estado e pressão)', 'Luzes e bateria']

export default function Ordem() {
  const { id = '' } = useParams()
  const q = useAppointment(id)
  return <Shell title={q.data?.os_status ? 'Ordem de serviço' : 'Agendamento'}><Load q={q}>{(a) => a ? <Ver a={a} reload={q.reload} /> : <NoAppointment />}</Load></Shell>
}

function Ver({ a, reload }: { a: Appointment; reload: () => Promise<void> }) {
  const shop = useShop()
  const nav = useNavigate()
  const pro = isPro(shop.plan)
  const mechanics = useMechanics()
  const [sheet, setSheet] = useState<'etapa' | 'hora' | 'pronto' | 'placa' | null>(null)
  const change = async (row: Record<string, unknown>, text: string) => { await rows(supabase.from('appointments').update(row).eq('id', a.id)); toast(text); setSheet(null); await reload() }
  const advance = async (p_status: OsStatus, p_value: number | null = null) => {
    if ((p_status === 'execucao' || (p_status === 'pronto' && os !== 'execucao')) && a.has_owner && a.wants_quote && !answered && !(await ask({ title: 'Começar sem orçamento aprovado?', text: 'Este cliente pediu para receber o orçamento antes do serviço.', ok: 'Começar mesmo assim' }))) return
    await rpc('advance_os', { p_id: a.id, p_status, p_value })
    toast(a.has_owner && (a.wants_tracking || p_status === 'pronto') ? 'Etapa atualizada. O dono recebeu um aviso.' : 'Etapa atualizada.')
    setSheet(null)
    await reload()
  }
  async function drop(status: 'recusado' | 'cancelado') {
    const no = status === 'recusado'
    if (await ask({ title: no ? 'Recusar o pedido?' : 'Cancelar o agendamento?', text: a.has_owner ? 'O cliente recebe um aviso. Se puder atender em outro horário, prefira remarcar.' : undefined, ok: no ? 'Recusar pedido' : 'Cancelar agendamento', danger: true })) await change({ status }, no ? 'Pedido recusado.' : 'Agendamento cancelado.')
  }
  const open = a.status === 'confirmado'
  const os = a.os_status
  const waiting = a.quotes.find((x) => x.status === 'enviado' && x.valid_until >= todayISO())
  const answered = a.quotes.some((x) => x.status === 'respondido')
  // "Waiting for part" is not a step everyone goes through; a customer who does not follow the steps goes straight to "ready".
  const path: OsStatus[] = !a.wants_tracking ? ['pronto', 'entregue'] : a.wants_quote ? ['diagnostico', 'orcamento', 'execucao', 'pronto', 'entregue'] : ['diagnostico', 'execucao', 'pronto', 'entregue']
  const place = (s: OsStatus) => OS_STEPS.findIndex((x) => x[0] === s)
  const next = os ? OS_STEPS.find((x) => x[0] === path.find((s) => place(s) > place(os))) ?? null : null
  const checks = a.checklist
  const saveChecks = (list: Appointment['checklist']) => change({ checklist: list }, 'Checklist salvo.').catch((e) => toast(e.message, 'bad'))
  const team = (mechanics.data ?? []).filter((m) => m.active || m.id === a.mechanic_id)
  return (
    <>
      {os === 'pronto' && <Success title="Carro pronto!">{a.has_owner ? 'O dono já recebeu o aviso para retirar.' : 'Avise o cliente que o carro está liberado.'}</Success>}
      <div className="row-between"><h1>{a.service}</h1>{!os && <ApSeal a={a} />}</div>
      <p className="mut">{os && <>OS nº {String(a.os_number).padStart(7, '0')} · </>}{a.client ?? 'Cliente'}{a.plate && <> · <PlateTag>{a.plate}</PlateTag></>}</p>

      {a.status === 'pedido' && <Alert kind="wait" title="Pedido de agendamento">O cliente pediu {fmtWhen(a.starts_at)}. Confirme ou sugira outro horário.</Alert>}
      {a.presence_confirmed_at && !os && <Alert kind="ok">O cliente confirmou a presença.</Alert>}

      {open && a.has_owner && os !== 'pronto' && !(a.wants_quote && a.wants_tracking) && (
        <Alert kind="info" title="Preferência do cliente">{[!a.wants_quote && 'Aprova o orçamento pessoalmente: combine com ele e registre só o serviço.', !a.wants_tracking && 'Não acompanha as etapas: recebe só o aviso de carro pronto.'].filter(Boolean).join(' ')}</Alert>
      )}
      {os && <section className="card"><Track a={a} /></section>}
      <section className="card list">
        <Info icon={CalendarDays} label="Data e hora">{fmtWhen(a.starts_at)}</Info>
        {a.plate ? <Info icon={Car} label="Veículo">{a.plate} · {a.brand} {a.model}</Info> : <Row icon={Car} title="Informar a placa" sub="Liga o agendamento ao carro" onClick={() => setSheet('placa')} />}
        {a.note && <Info icon={FileText} label="Observação">{a.note}</Info>}
        {a.service_value != null && <Info icon={Wallet} label={answered ? 'Valor aprovado pelo dono' : 'Valor final'} strong>{brl(a.service_value)}</Info>}
        {a.ready_at && <Info icon={Clock} label="Previsão de entrega">{fmtWhen(a.ready_at)}</Info>}
      </section>

      {open && (
        <section className="card">
          {team.length > 0 ? (
            <Field label="Mecânico responsável"><select value={a.mechanic_id ?? ''} onChange={(e) => change({ mechanic_id: e.target.value || null }, 'Mecânico definido.').catch((x) => toast(x.message, 'bad'))}><option value="">Definir</option>{team.map((m) => <option key={m.id} value={m.id}>{m.name}</option>)}</select></Field>
          ) : <Row icon={UserRound} title="Cadastrar mecânico" to="/mecanicos" />}
          {os && <Field label="Previsão de entrega"><input type="datetime-local" defaultValue={a.ready_at ? localInput(new Date(a.ready_at)) : ''} onBlur={(e) => { const v = e.target.value ? new Date(e.target.value).toISOString() : null; if (v !== (a.ready_at && new Date(a.ready_at).toISOString())) change({ ready_at: v }, 'Previsão salva.').catch((x) => toast(x.message, 'bad')) }} /></Field>}
        </section>
      )}

      {open && !pro && <ProCard>Checklist de entrada, ordem de serviço com etapas e orçamento.</ProCard>}
      {open && pro && !a.checkin && os !== 'pronto' && <section className="card"><Row icon={ClipboardCheck} title="Checklist de entrada" sub="Avarias, combustível, objetos e 4 fotos" to={`/agendamento/${a.id}/checklist`} /></section>}
      {a.checkin && <CheckinCard c={a.checkin} />}

      {os && (
        <section className="card">
          <h2>Checklist técnico{checks.length > 0 && ` · ${checks.filter((c) => c.done).length} de ${checks.length}`}</h2>
          {checks.map((c, i) => <label className="check" key={i}><input type="checkbox" checked={c.done} disabled={!open} onChange={() => saveChecks(checks.map((x, j) => (j === i ? { ...x, done: !x.done } : x)))} /><span>{c.name}</span></label>)}
          {open && (checks.length === 0 ? <button className="btn ghost sm" onClick={() => saveChecks(DEFAULT_CHECKS.map((name) => ({ name, done: false })))}>Usar checklist padrão</button> : <NewCheck onAdd={(name) => saveChecks([...checks, { name, done: false }])} />)}
        </section>
      )}

      {(a.quotes.length > 0 || (open && pro && os && a.wants_quote)) && (
        <section className="card">
          <h2>Orçamento</h2>
          {a.quotes.map((x) => <Row key={x.id} icon={FileText} title={x.title} to={`/orcamento/${x.id}`} end={<Seal kind={x.status === 'respondido' ? 'confirmado' : 'pendente'}>{x.status === 'respondido' ? 'Respondido' : 'Aguardando'}</Seal>} />)}
          {open && pro && os && a.wants_quote && !waiting && (a.has_owner ? <Link className="btn ghost block" to={`/orcamento/novo?agendamento=${a.id}`}><Plus size={20} />Montar orçamento</Link> : <p className="mut small">O orçamento pelo app precisa do dono com conta. Convide pelo serviço.</p>)}
        </section>
      )}

      <div className="foot">
        {a.status === 'pedido' && <><Action onRun={() => change({ status: 'confirmado' }, 'Agendamento confirmado.')}>Confirmar horário</Action><div className="pair"><button className="btn ghost" onClick={() => setSheet('hora')}>Remarcar</button><Action className="btn ghost danger" onRun={() => drop('recusado')}>Recusar</Action></div></>}
        {open && !os && <>
          {pro && <Action icon={Wrench} onRun={() => advance('recebido')}>Receber o carro</Action>}
          <div className="pair"><button className="btn ghost" onClick={() => setSheet('hora')}>Remarcar</button><Action className="btn ghost danger" onRun={() => drop('cancelado')}>Cancelar</Action></div>
        </>}
        {open && next && <>
          {next[0] === 'pronto' ? <button className="btn primary" onClick={() => setSheet('pronto')}>Marcar como pronto</button>
            : <Action onRun={() => advance(next[0])}>{next[0] === 'entregue' ? 'Carro entregue' : `Avançar para: ${next[1]}`}</Action>}
          <button className="btn ghost" onClick={() => setSheet('etapa')}>Escolher outra etapa</button>
        </>}
        {a.plate && (os === 'pronto' || os === 'entregue' || (open && !pro)) && <Link className="btn ghost" to={`/placa/${a.plate}?registrar=1`}><FileText size={20} />Registrar no histórico do carro</Link>}
        {os === 'entregue' && <Link className="btn ghost" to={`/agenda/novo?servico=${encodeURIComponent('Revisão periódica')}`}><CalendarPlus size={20} />Agendar próxima revisão</Link>}
        {a.conversation_id && <button className="btn plain" onClick={() => nav(`/mensagens/${a.conversation_id}`)}><MessageCircle size={20} />Falar com o cliente</button>}
      </div>

      {sheet === 'etapa' && <Sheet title="Mudar etapa" onClose={() => setSheet(null)}>{OS_STEPS.map(([k, t, s]) => <Row key={k} title={t} sub={s} onClick={k === os ? undefined : () => (k === 'pronto' ? setSheet('pronto') : advance(k).catch((e) => toast(e.message, 'bad')))} end={k === os && <Seal kind="ok">Agora</Seal>} />)}</Sheet>}
      {sheet === 'hora' && <Remarcar a={a} onClose={() => setSheet(null)} onSave={(row) => change(row, a.has_owner ? 'Horário alterado. O cliente recebeu um aviso.' : 'Horário alterado.')} />}
      {sheet === 'pronto' && <Pronto a={a} answered={answered} onClose={() => setSheet(null)} onSave={(v) => advance('pronto', v)} />}
      {sheet === 'placa' && <InformarPlaca onClose={() => setSheet(null)} onSave={(plate) => change({ plate }, 'Placa informada.')} />}
    </>
  )
}

function NewCheck({ onAdd }: { onAdd: (name: string) => void }) {
  const [v, setV] = useState('')
  return <form className="inline-form" onSubmit={(e) => { e.preventDefault(); if (v.trim()) { onAdd(v.trim()); setV('') } }}><input aria-label="Novo item do checklist" placeholder="Outro item" maxLength={80} value={v} onChange={(e) => setV(e.target.value)} /><button className="btn ghost sm" disabled={!v.trim()}>Adicionar</button></form>
}
function Remarcar({ a, onClose, onSave }: { a: Appointment; onClose: () => void; onSave: (row: Record<string, unknown>) => Promise<void> }) {
  const [when, setWhen] = useState(localInput(new Date(a.starts_at)))
  return (
    <Sheet title="Remarcar" onClose={onClose}>
      <Field label="Novo dia e horário"><input type="datetime-local" min={localInput(new Date())} value={when} onChange={(e) => setWhen(e.target.value)} /></Field>
      <Action className="btn primary block" onRun={async () => {
        const t = new Date(when)
        if (!when || t.getTime() < Date.now()) throw new Error('Escolha um horário a partir de agora.')
        await onSave({ starts_at: t.toISOString(), ends_at: new Date(t.getTime() + Date.parse(a.ends_at) - Date.parse(a.starts_at)).toISOString(), status: 'confirmado' })
      }}>Salvar horário</Action>
    </Sheet>
  )
}
function Pronto({ a, answered, onClose, onSave }: { a: Appointment; answered: boolean; onClose: () => void; onSave: (v: number | null) => Promise<void> }) {
  const [v, setV] = useState(a.service_value != null ? maskMoney(String(Math.round(a.service_value * 100))) : '')
  return (
    <Sheet title="Carro pronto" onClose={onClose}>
      {answered ? <p>Valor final: o total que o dono aprovou no orçamento.</p> : <Field label="Valor final (R$, opcional)"><input inputMode="numeric" value={v} onChange={(e) => setV(maskMoney(e.target.value))} placeholder="0,00" /></Field>}
      <p className="mut small">{a.has_owner ? 'O dono recebe o aviso de que pode retirar o carro.' : 'O cliente não tem conta no app. Avise por telefone.'}</p>
      <Action className="btn primary block" onRun={() => onSave(!answered && v ? moneyValue(v) : null)}>Marcar como pronto</Action>
    </Sheet>
  )
}
function InformarPlaca({ onClose, onSave }: { onClose: () => void; onSave: (p: string) => Promise<void> }) {
  const [v, setV] = useState('')
  return (
    <Sheet title="Informar a placa" onClose={onClose}>
      <Field label="Placa" hint="O carro precisa estar liberado pelo dono ou cadastrado por você em Serviços."><input className="plate-input" value={v} onChange={(e) => setV(normalizePlate(e.target.value))} placeholder="ABC1D34" autoCapitalize="characters" autoComplete="off" /></Field>
      <Action className="btn primary block" disabled={!validPlate(v)} onRun={() => onSave(v)}>Salvar</Action>
    </Sheet>
  )
}
