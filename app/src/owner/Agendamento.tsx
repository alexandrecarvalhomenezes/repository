import { CalendarDays, Car, Clock, FileText, MapPin, MessageCircle, Store, UserRound, Wallet, Wrench } from 'lucide-react'
import { useEffect } from 'react'
import { Link, useNavigate, useParams } from 'react-router-dom'
import { fmtTime, fmtWhen } from '../lib/br'
import { APPOINTMENT_STATUS, type Appointment } from '../lib/data'
import { brl } from '../lib/services'
import { rows, rpc, supabase } from '../lib/supabase'
import Shell from '../pages/Shell'
import { CheckinCard, Track } from '../shared/Os'
import { Action, Alert, Empty, Info, Load, PlateTag, Row, Seal, Success, ask, toast, useLoad } from '../ui'
import { ApSeal } from './PerfilOficina'

export default function Agendamento() {
  const { id = '' } = useParams()
  const nav = useNavigate()
  const q = useLoad(async () => (await rpc<Appointment[]>('my_appointments', { p_id: id }))[0] ?? null, [id])
  // The order moves while the person watches.
  const { reload } = q
  useEffect(() => { const t = setInterval(() => { if (!document.hidden) reload() }, 20000); return () => clearInterval(t) }, [reload])

  async function cancel() {
    if (!(await ask({ title: 'Cancelar agendamento?', text: 'A oficina recebe um aviso e o horário fica livre para outra pessoa.', ok: 'Cancelar agendamento', danger: true }))) return
    await rows(supabase.from('appointments').update({ status: 'cancelado' }).eq('id', id))
    toast('Agendamento cancelado.')
    await reload()
  }
  return (
    <Shell title={q.data?.os_status ? 'Ordem de serviço' : 'Agendamento'}>
      <Load q={q}>{(a) => {
        if (!a) return <Empty icon={CalendarDays} title="Agendamento não encontrado" action={<Link className="btn primary" to="/agendamentos">Meus agendamentos</Link>} />
        const chat = async () => nav(`/mensagens/${a.conversation_id ?? await rpc<string>('open_conversation', { p_shop: a.shop_id, p_plate: a.plate })}`)
        const quote = a.quotes.find((x) => x.status === 'enviado')
        const upcoming = Date.parse(a.starts_at) > Date.now()
        return (
          <>
            {a.os_status === 'pronto' && <Success title="Carro pronto!">O serviço foi concluído e o carro está liberado para retirada.</Success>}
            <div className="row-between"><h1>{a.service}</h1>{!a.os_status && <ApSeal a={a} />}</div>
            {a.os_status && <p className="mut">OS nº {String(a.os_number).padStart(7, '0')}{a.plate && <> · <PlateTag>{a.plate}</PlateTag></>}</p>}
            {a.status === 'pedido' && <Alert kind="wait">Aguardando confirmação da oficina. Você recebe um aviso.</Alert>}
            {(a.status === 'recusado' || a.status === 'cancelado') && <Alert kind="bad" title={APPOINTMENT_STATUS[a.status]}>Escolha outro horário ou outra oficina.</Alert>}
            {quote && <Link className="card pending row" to={`/orcamento/${quote.id}`}><span className="ico orange"><FileText size={20} /></span><span className="row-main"><b>Orçamento para aprovar</b><span className="small">{quote.title}</span></span><Seal kind="pendente">Pendente</Seal></Link>}
            {a.os_status && (a.wants_tracking ? <section className="card"><Track a={a} /></section> : a.os_status !== 'pronto' && a.os_status !== 'entregue' && <Alert kind="info" title="Seu carro está na oficina">Você escolheu não acompanhar cada etapa. O aviso chega quando ficar pronto. <Link to="/preferencias">Mudar escolha</Link></Alert>)}
            <section className="card list">
              <Info icon={CalendarDays} label="Data e hora">{fmtWhen(a.starts_at)}</Info>
              {!a.os_status && a.plate && <Info icon={Car} label="Veículo">{a.plate} · {a.brand} {a.model}</Info>}
              {a.mechanic && <Info icon={UserRound} label="Mecânico">{a.mechanic}</Info>}
              {a.ready_at && a.os_status !== 'entregue' && <Info icon={Clock} label="Previsão de entrega">{fmtWhen(a.ready_at)}</Info>}
              {a.service_value != null && <Info icon={Wallet} label="Valor final" strong>{brl(a.service_value)}</Info>}
              {a.note && <Info icon={Wrench} label="Seu recado">{a.note}</Info>}
              <Row icon={Store} title={a.shop_name} sub="Ver perfil da oficina" to={`/oficina/${a.shop_id}`} />
              <a className="row" target="_blank" rel="noreferrer" href={`https://www.google.com/maps/search/?api=1&query=${encodeURIComponent(a.address)}`}><span className="ico"><MapPin size={20} /></span><span className="row-main"><span className="mut small">Endereço · abrir rota</span><b>{a.address}</b></span></a>
            </section>
            {a.quotes.some((x) => x.status === 'respondido') && <section className="card list">{a.quotes.filter((x) => x.status === 'respondido').map((x) => <Row key={x.id} icon={FileText} title="Orçamento respondido" sub={x.title} to={`/orcamento/${x.id}`} />)}</section>}
            {a.checkin && <CheckinCard c={a.checkin} onConfirm={a.checkin.owner_confirmed_at ? undefined : async () => { await rows(supabase.from('checkins').update({ owner_confirmed_at: new Date().toISOString() }).eq('appointment_id', a.id)); toast('Checklist confirmado.'); await reload() }} />}
            <div className="foot">
              {a.status === 'confirmado' && !a.os_status && upcoming && !a.presence_confirmed_at && <Action onRun={async () => { await rows(supabase.from('appointments').update({ presence_confirmed_at: new Date().toISOString() }).eq('id', a.id)); toast(`Presença confirmada para ${fmtTime(a.starts_at)}.`); await reload() }}>Confirmar presença</Action>}
              {(a.status === 'recusado' || a.status === 'cancelado') && <Link className="btn primary" to={`/oficina/${a.shop_id}/agendar?servico=${encodeURIComponent(a.service)}`}>Escolher outro horário</Link>}
              <Action className="btn ghost" icon={MessageCircle} onRun={chat}>Falar com a oficina</Action>
              {(a.status === 'pedido' || (a.status === 'confirmado' && !a.os_status)) && <Action className="btn danger" onRun={cancel}>Cancelar agendamento</Action>}
            </div>
          </>
        )
      }}</Load>
    </Shell>
  )
}
