import { CalendarClock, Car, Check, ChevronDown, FileText, Plus, QrCode, ShieldCheck, Store } from 'lucide-react'
import { useEffect, useState } from 'react'
import { Link } from 'react-router-dom'
import { useAuth } from '../auth'
import { fmtDate, fmtWhen } from '../lib/br'
import { useCars } from '../lib/cars'
import { MAINT, carStatus, osLabel, type Appointment, type Maint, type OwnerLink, type Quote } from '../lib/data'
import { brl, fmtKm, serviceTitle, serviceTotal, type Service } from '../lib/services'
import { REASONS, rpc, type TransferReason, type Vehicle } from '../lib/supabase'
import Shell from '../pages/Shell'
import { Action, Alert, Empty, Load, PlateTag, Row, Seal, toast, useLoad } from '../ui'
import CarImage from '../CarImage'
import { shortModel } from '../lib/carphotos'
import { EscolhasForm } from '../shared/Escolhas'
import AtualizarKm from './AtualizarKm'
import { ServiceRow } from './ServiceRow'

type Incoming = { id: string; plate: string; brand: string; model: string; model_year: number | null; reason: TransferReason; transfer_date: string; from_name: string | null }
type Pending = { incoming: Incoming[]; links: OwnerLink[]; appointments: Appointment[]; quotes: Quote[] }

let synced = false   // reminders are created once per visit

export default function Inicio() {
  const { profile } = useAuth()
  const { q, car, cars, choose } = useCars()
  const pend = useLoad<Pending>(async () => {
    const [incoming, links, appointments, quotes] = await Promise.all([
      rpc<Incoming[]>('my_incoming_transfers'), rpc<OwnerLink[]>('my_links'),
      rpc<Appointment[]>('my_appointments', { p_from: new Date(Date.now() - 3600000).toISOString() }), rpc<Quote[]>('my_quotes'),
    ])
    return { incoming, links, appointments, quotes }
  }, [])
  useEffect(() => {
    if (synced) return
    synced = true
    rpc('sync_reminders').catch(() => { synced = false })
  }, [])

  async function answer(t: Incoming, accept: boolean) {
    await rpc(accept ? 'accept_transfer' : 'decline_transfer', { p_id: t.id })
    toast(accept ? 'O carro agora está na sua garagem.' : 'Transferência recusada.')
    if (accept) choose(t.plate)
    await Promise.all([q.reload(), pend.reload()])
  }

  const first = profile?.full_name?.split(' ')[0]
  const p = pend.data
  const today = new Date().toISOString().slice(0, 10)
  return (
    <Shell>
      <h1>Olá{first ? `, ${first}` : ''}!</h1>
      {cars.length > 0 && <p className="mut">Seu veículo, sempre em dia.</p>}
      {pend.error && !p && <Alert title="Alguns avisos não carregaram">{pend.error}</Alert>}
      {p?.incoming.map((t) => (
        <section className="card incoming" key={t.id}>
          <h2>Novo veículo para você</h2>
          <p><b>{t.brand} {t.model}{t.model_year ? ` ${t.model_year}` : ''}</b> <PlateTag>{t.plate}</PlateTag></p>
          <p className="mut small">{t.from_name ?? 'O dono atual'} transferiu este carro para você. {REASONS[t.reason]} em {fmtDate(t.transfer_date)}. O histórico vem junto; os valores pagos não aparecem.</p>
          <div className="pair">
            <Action className="btn ghost danger" onRun={() => answer(t, false)}>Recusar</Action>
            <Action onRun={() => answer(t, true)}>Aceitar veículo</Action>
          </div>
        </section>
      ))}
      {p && <Avisos p={p} today={today} />}
      {profile && (profile.wants_quote === null || profile.wants_tracking === null) && <EscolhasForm />}

      <Load q={q}>{() => !car ? <SemCarro /> : (
        <>
          <CarCard car={car} others={cars.filter((c) => c.plate !== car.plate)} choose={choose} key={`card${car.plate}`} />
          <Resumo car={car} key={car.plate} onKm={q.reload} />
          <Link className="btn ghost block" to="/veiculo/novo"><Plus size={20} />Adicionar veículo</Link>
        </>
      )}</Load>
    </Shell>
  )
}

function Avisos({ p, today }: { p: Pending; today: string }) {
  const links = p.links.filter((l) => l.status === 'pendente')
  const open = p.appointments.filter((a) => a.status === 'pedido' || a.status === 'confirmado')
  const quotes = p.quotes.filter((x) => x.status === 'enviado' && x.valid_until >= today)
  if (!links.length && !open.length && !quotes.length) return null
  return (
    <section className="card list" aria-label="Pendências">
      {links.map((l) => <Row key={l.shop_id + l.plate} tone="orange" icon={Store} to={`/acessos/${l.shop_id}/${l.plate}`} title={`${l.shop_name} pede acesso`} sub={`Quer acessar o histórico do ${l.plate}.`} />)}
      {quotes.map((x) => <Row key={x.id} tone="orange" icon={FileText} to={`/orcamento/${x.id}`} title="Orçamento para aprovar" sub={`${x.shop_name} · ${x.title}`} />)}
      {open.slice(0, 3).map((a) => (
        <Row key={a.id} icon={CalendarClock} to={`/agendamento/${a.id}`} title={a.service} sub={`${a.shop_name} · ${a.os_status ? (a.wants_tracking || a.os_status === 'pronto' ? osLabel(a.os_status) : 'Na oficina') : fmtWhen(a.starts_at)}`}
          end={!a.os_status && <Seal kind={a.status === 'pedido' ? 'pendente' : 'confirmado'}>{a.status === 'pedido' ? 'Pendente' : 'Confirmado'}</Seal>} />
      ))}
      {open.length > 3 && <Row icon={CalendarClock} to="/agendamentos" title="Ver todos os agendamentos" />}
    </section>
  )
}

function SemCarro() {
  return (
    <>
      <Empty icon={Car} title="Adicione um veículo" action={<Link className="btn primary" to="/veiculo/novo">Adicionar pela placa</Link>}>
        Cadastre o veículo para guardar serviços, revisões e manutenções.
      </Empty>
      <section className="card">
        <h2>Com o veículo cadastrado, você:</h2>
        <Row icon={Check} title="Guarda revisões e trocas" />
        <Row icon={CalendarClock} title="Recebe lembretes de manutenção" />
        <Row icon={QrCode} title="Compartilha o histórico na venda" />
      </section>
    </>
  )
}

/** Photo, name and plate. The arrow opens the other vehicles. */
function CarCard({ car, others, choose }: { car: Vehicle; others: Vehicle[]; choose: (plate: string) => void }) {
  const [open, setOpen] = useState(false)
  return (
    <section className="car-card">
      <div className="car-row">
        <Link to={`/carro/${car.plate}`}><CarFace car={car} /></Link>
        {others.length > 0 && <button className="car-more" aria-expanded={open} aria-label="Trocar de veículo" onClick={() => setOpen(!open)}><ChevronDown size={26} /></button>}
      </div>
      {open && others.map((c) => <button className="car-row other" key={c.plate} onClick={() => choose(c.plate)}><CarFace car={c} /></button>)}
    </section>
  )
}
function CarFace({ car }: { car: Vehicle }) {
  return <><CarImage car={car} /><span className="car-id"><span className="car-name">{shortModel(car)}</span><b className="car-plate">{car.plate.slice(0, 3)}<span>{car.plate.slice(3)}</span></b><span className="small">{[car.model_year, car.color].filter(Boolean).join(' · ')}</span></span></>
}

function Resumo({ car, onKm }: { car: Vehicle; onKm: () => Promise<unknown> }) {
  const q = useLoad(async () => {
    const load = () => rpc<Maint[]>('maintenance_status', { p_plate: car.plate })
    const [services, items] = await Promise.all([rpc<Service[]>('owner_services', { p_plate: car.plate }), load()])
    if (items.length) return { services, items }
    await rpc('start_maintenance', { p_plate: car.plate })
    return { services, items: await load() }
  }, [car.plate])
  return (
    <>
      <Link className="card car-facts" to={`/carro/${car.plate}`}>
        <span className="pair">
          <span><span className="mut small">Quilometragem</span><b>{car.odometer_km != null ? fmtKm(car.odometer_km) : 'Sem registro'}</b>{car.odometer_source === 'proprietario' && <span className="mut small">Adicionada pelo proprietário</span>}</span>
          <span><span className="mut small">Status</span>{q.data ? <Seal kind={MAINT[carStatus(q.data.items)].seal}>{MAINT[carStatus(q.data.items)].label}</Seal> : '…'}</span>
        </span>
      </Link>
      <AtualizarKm car={car} onSaved={() => Promise.all([onKm(), q.reload()])} />
      <Load q={q}>{({ services }) => {
        const wait = services.filter((s) => s.status === 'aguardando' && s.mine)
        return (
          <>
            {wait.map((s) => (
              <Link className="card pending row" to={`/servico/${s.id}`} key={s.id}>
                <span className="ico orange"><ShieldCheck size={20} /></span>
                <span className="row-main"><b>Confirme: {serviceTitle(s)}</b><span className="small">{s.shop_name} · {fmtDate(s.service_date)} · {brl(serviceTotal(s))}</span></span>
                <Seal kind="pendente">Pendente</Seal>
              </Link>
            ))}
            <div className="row-between"><h2>Histórico de serviços</h2>{services.length > 0 && <Link to="/historico">Ver tudo</Link>}</div>
            {services.length === 0
              ? <section className="card"><p className="mut">Nenhum serviço ainda. Quando uma oficina registrar um serviço, ele aparece aqui.</p><Link className="btn ghost block" to="/oficinas">Buscar oficinas</Link></section>
              : <section className="card list">{services.slice(0, 3).map((s) => <ServiceRow key={s.id} s={s} />)}</section>}
          </>
        )
      }}</Load>
    </>
  )
}
