import { CalendarPlus, Clock, MapPin, MessageCircle, ShieldCheck, Store, Wrench } from 'lucide-react'
import { useMemo, useState, type CSSProperties } from 'react'
import { Link, useNavigate, useParams, useSearchParams } from 'react-router-dom'
import { addDays, fmtDay, fmtTime, fmtWhen, isoDay, todayISO, weekday } from '../lib/br'
import { useCars } from '../lib/cars'
import { hoursText, type Appointment, type PublicShop, type Review } from '../lib/data'
import { rpc } from '../lib/supabase'
import Shell from '../pages/Shell'
import { Action, Alert, Chips, Empty, Field, Info, Load, Row, Seal, Stars, Success, useLoad } from '../ui'
import { BrandLogo, typesText } from '../Brands'
import { brandName, serves } from '../lib/brands'
import { photoUrl } from './Oficinas'

function useShop(id: string) {
  return useLoad(async () => (await rpc<PublicShop[]>('shops_public', { p_id: id }))[0] ?? null, [id])
}
const Gone = () => <Empty icon={Store} title="Oficina não disponível" action={<Link className="btn primary" to="/oficinas">Buscar outra oficina</Link>}>O perfil saiu do ar.</Empty>
const address = (s: PublicShop) => `${s.street}, ${s.number} · ${s.district}, ${s.city}/${s.state}`

export function ReviewItem({ r }: { r: Review }) {
  return (
    <article className="review">
      <div className="row-between"><b>{r.author}</b><span className="mut small">{fmtDay(r.rated_at)}</span></div>
      <Stars value={r.stars} />
      {r.comment && <p>{r.comment}</p>}
      {r.after_two_days != null && <p className="mut small">Dois dias depois, nota {r.after_two_days} para o resultado.</p>}
      {r.shop_reply && <p className="reply"><b>Resposta da oficina:</b> {r.shop_reply}</p>}
    </article>
  )
}

export default function PerfilOficina() {
  const { id = '' } = useParams()
  const [params] = useSearchParams()
  const nav = useNavigate()
  const { car } = useCars()
  const q = useShop(id)
  const rev = useLoad(() => rpc<Review[]>('shop_reviews', { p_shop: id }), [id])
  const chat = async () => nav(`/mensagens/${await rpc<string>('open_conversation', { p_shop: id, p_plate: car?.plate ?? null })}`)
  const srv = params.get('servico')
  return (
    <Shell title="Perfil da oficina">
      <Load q={q}>{(s) => !s ? <Gone /> : (
        <>
          {s.photos[0] ? <img className="shop-hero" src={photoUrl(s.photos[0])} alt={`Foto da ${s.trade_name}`} /> : <div className="shop-hero"><Store size={56} /></div>}
          <h1>{s.trade_name}</h1>
          <Stars value={s.stars} n={s.n} />
          <div className="pills"><Seal kind="verificado">Oficina verificada</Seal>{s.founder && <span className="tag static">Oficina Fundadora</span>}</div>
          {s.about && <p>{s.about}</p>}
          {!serves(s, car) && <Alert kind="wait">Esta empresa não informou que atende {car?.vehicle_type === 'moto' ? 'moto ' : ''}{brandName(car!.brand)}. Pergunte antes de agendar.</Alert>}
          <section className="card list">
            <a className="row" target="_blank" rel="noreferrer" href={`https://www.google.com/maps/search/?api=1&query=${encodeURIComponent(s.lat != null ? `${s.lat},${s.lng}` : address(s))}`}><span className="ico"><MapPin size={20} /></span><span className="row-main"><span className="mut small">Endereço · abrir rota</span><b>{address(s)}</b></span></a>
            <Info icon={Clock} label="Horário">{hoursText(s.hours).map((t) => <span className="block" key={t}>{t}</span>)}{!hoursText(s.hours).length && (s.opening_hours || 'Pergunte por mensagem')}</Info>
            <Info icon={ShieldCheck} label="Verificação">CNPJ conferido pela equipe</Info>
          </section>
          <section className="card"><h2>Serviços principais</h2><div className="tags">{s.specialties.map((x) => <span className="tag static" key={x}>{x}</span>)}</div></section>
          <section className="card"><h2>Marcas que atende</h2>
            {s.brands.length ? <div className="brand-board static">{s.brands.map((b) => <span key={b}><BrandLogo name={b} /><span>{brandName(b)}</span></span>)}</div> : <p><b>Todas as marcas</b></p>}
            {s.vehicle_types.length > 0 && <p className="mut small">Tipos de veículo: {typesText(s.vehicle_types).toLowerCase()}.</p>}
            {s.brands.length > 0 && <p className="mut small">As logos são das marcas e mostram só o que a empresa atende. Não indicam concessionária ou serviço autorizado.</p>}</section>
          {s.photos.length > 1 && <div className="photos">{s.photos.slice(1).map((p) => <img key={p} src={photoUrl(p)} alt="" loading="lazy" />)}</div>}
          <Load q={rev}>{(list) => (
            <section className="card">
              <div className="row-between"><h2>Avaliações</h2>{list.length > 0 && <Link to={`/oficina/${id}/avaliacoes`}>Ver todas</Link>}</div>
              {list.length ? list.slice(0, 2).map((r) => <ReviewItem key={r.service_id} r={r} />) : <p className="mut">Ainda sem avaliações. Só avalia quem fez serviço confirmado aqui.</p>}
            </section>
          )}</Load>
          <div className="foot two">
            <Action className="btn ghost" icon={MessageCircle} onRun={chat}>Mensagem</Action>
            <Link className="btn primary" to={`/oficina/${id}/agendar${srv ? `?servico=${encodeURIComponent(srv)}` : ''}`}><CalendarPlus size={20} />Agendar</Link>
          </div>
        </>
      )}</Load>
    </Shell>
  )
}

export function Bars({ s }: { s: Pick<PublicShop, 'attendance' | 'service' | 'agility' | 'punctuality'> }) {
  return <>{([['Atendimento', s.attendance], ['Serviço', s.service], ['Agilidade', s.agility], ['Pontualidade', s.punctuality]] as const).map(([t, v]) => (
    <div className="bar" key={t}><span>{t}</span><i style={{ '--w': `${Number(v ?? 0) * 20}%` } as CSSProperties} /><b>{v != null ? Number(v).toFixed(1).replace('.', ',') : '–'}</b></div>
  ))}</>
}

export function AvaliacoesOficina() {
  const { id = '' } = useParams()
  const q = useShop(id)
  const rev = useLoad(() => rpc<Review[]>('shop_reviews', { p_shop: id }), [id])
  return (
    <Shell title="Avaliações">
      <Load q={q}>{(s) => !s ? <Gone /> : (
        <>
          <section className="card"><p className="big center-text">{s.stars != null ? Number(s.stars).toFixed(1).replace('.', ',') : '–'}</p><p className="center-text mut">{s.trade_name} · {s.n} {s.n === 1 ? 'avaliação' : 'avaliações'}</p><Bars s={s} /></section>
          <Load q={rev}>{(list) => <section className="card"><h2>Comentários</h2>{list.map((r) => <ReviewItem key={r.service_id} r={r} />)}{!list.length && <p className="mut">Ainda sem avaliações.</p>}</section>}</Load>
          <p className="mut small">Só avalia quem teve serviço confirmado nesta oficina. O convite é enviado pelo app, nunca pela oficina.</p>
        </>
      )}</Load>
    </Shell>
  )
}

const COMMON = ['Revisão periódica', 'Troca de óleo e filtro', 'Freios', 'Suspensão', 'Diagnóstico', 'Estética']

export function Agendar() {
  const { id = '' } = useParams()
  const [params] = useSearchParams()
  const { q: cq, car, cars, choose } = useCars()
  const q = useShop(id)
  const preset = params.get('servico') ?? ''
  const [service, setService] = useState(preset)
  const [day, setDay] = useState('')
  const [slot, setSlot] = useState('')
  const [note, setNote] = useState('')
  const [done, setDone] = useState('')
  const hours = q.data?.hours
  // Two weeks of open days, so the person never lands on a closed one.
  const days = useMemo(() => {
    const out: string[] = []
    for (let i = 0; i < 45 && out.length < 14; i++) {
      const d = addDays(todayISO(), i)
      if (hours?.[new Date(`${d}T12:00`).getDay()]?.length) out.push(d)
    }
    return out
  }, [hours])
  const chosen = day || days[0] || ''
  const slots = useLoad(async () => (chosen ? rpc<{ starts_at: string; free: boolean }[]>('shop_day_slots', { p_shop: id, p_day: chosen }) : []), [id, chosen])

  async function book() {
    try {
      setDone(await rpc<string>('book_appointment', { p_shop: id, p_plate: car!.plate, p_service: service.trim(), p_starts: slot, p_note: note || null }))
      window.scrollTo(0, 0)
    } catch (e) { setSlot(''); slots.reload(); throw e }
  }
  if (done && q.data) {
    return (
      <Shell title="Agendamento">
        <Success title="Agendamento enviado!">A oficina vai confirmar o horário. Você recebe um aviso no app.</Success>
        <section className="card list">
          <Info icon={Store} label="Oficina">{q.data.trade_name}</Info><Info icon={Clock} label="Data e hora">{fmtWhen(slot)}</Info><Info icon={Wrench} label="Serviço">{service} · {car?.plate}</Info>
        </section>
        <Alert kind="wait">Aguardando confirmação da oficina.</Alert>
        <div className="foot"><Link className="btn primary block" to={`/agendamento/${done}`} replace>Ver agendamento</Link></div>
      </Shell>
    )
  }
  return (
    <Shell title="Agendar serviço">
      <Load q={q}>{(s) => !s ? <Gone /> : <Load q={cq}>{() => !car ? (
        <Empty icon={Wrench} title="Cadastre o veículo primeiro" action={<Link className="btn primary" to="/veiculo/novo">Adicionar veículo</Link>}>A oficina precisa saber qual carro vai receber.</Empty>
      ) : !days.length ? (
        <Empty icon={Clock} title="Agenda ainda não aberta" action={<Action onRun={async () => { location.assign(`/mensagens/${await rpc<string>('open_conversation', { p_shop: id, p_plate: car.plate })}`) }}>Mandar mensagem</Action>}>{s.trade_name} não informou os horários no app. Combine por mensagem.</Empty>
      ) : (
        <>
          <h1>{s.trade_name}</h1>
          {cars.length > 1 ? <Chips label="Veículo" value={car.plate} onChange={choose} options={cars.map((c) => [c.plate, `${c.model.split(' ')[0]} · ${c.plate}`])} /> : <p className="mut">{car.brand} {car.model} · {car.plate}</p>}
          <section className="card">
            <Field label="Qual serviço?"><input value={service} maxLength={120} onChange={(e) => setService(e.target.value)} placeholder="Ex.: revisão periódica" /></Field>
            <div className="tags">{COMMON.map((c) => <button key={c} className={service === c ? 'tag on' : 'tag'} aria-pressed={service === c} onClick={() => setService(c)}>{c}</button>)}</div>
          </section>
          <h2>Escolha o dia</h2>
          <div className="days" role="radiogroup" aria-label="Dia">{days.map((d) => { const x = new Date(`${d}T12:00`); return <button key={d} role="radio" aria-checked={d === chosen} aria-label={`${weekday(x)} ${x.getDate()}/${x.getMonth() + 1}`} className={d === chosen ? 'on' : ''} onClick={() => { setDay(d); setSlot('') }}>{isoDay(new Date()) === d ? 'Hoje' : weekday(x)}<b>{x.getDate()}</b></button> })}</div>
          <h2>Horários disponíveis</h2>
          <Load q={slots}>{(l) => l.some((x) => x.free) ? (
            <div className="slots" role="radiogroup" aria-label="Horário">{l.map((x) => <button key={x.starts_at} role="radio" aria-checked={slot === x.starts_at} disabled={!x.free} aria-label={`${fmtTime(x.starts_at)}${x.free ? '' : ', ocupado'}`} className={slot === x.starts_at ? 'on' : ''} onClick={() => setSlot(x.starts_at)}>{fmtTime(x.starts_at)}</button>)}</div>
          ) : <p className="mut">Sem horário livre neste dia. Escolha outro.</p>}</Load>
          <section className="card spaced"><Field label="Recado para a oficina (opcional)"><textarea rows={2} maxLength={500} value={note} onChange={(e) => setNote(e.target.value)} placeholder="Ex.: barulho ao frear" /></Field></section>
          <div className="foot"><Action className="btn primary block" disabled={!slot || !service.trim()} onRun={book}>{slot && service.trim() ? 'Confirmar agendamento' : 'Escolha serviço e horário'}</Action></div>
        </>
      )}</Load>}</Load>
    </Shell>
  )
}

export function Agendamentos() {
  const q = useLoad(() => rpc<Appointment[]>('my_appointments'), [])
  return (
    <Shell title="Meus agendamentos">
      <Load q={q}>{(all) => {
        if (!all.length) return <Empty icon={CalendarPlus} title="Nenhum agendamento" action={<Link className="btn primary" to="/oficinas">Buscar oficinas</Link>}>Escolha uma oficina e marque o horário.</Empty>
        const open = all.filter((a) => a.status === 'pedido' || a.status === 'confirmado')
        const past = all.filter((a) => !open.includes(a)).reverse()
        const row = (a: Appointment) => <Row key={a.id} icon={CalendarPlus} to={`/agendamento/${a.id}`} title={a.service} sub={`${a.shop_name} · ${fmtWhen(a.starts_at)}`} end={<ApSeal a={a} />} />
        return <>{open.length > 0 && <><h2>Em aberto</h2><section className="card list">{open.map(row)}</section></>}{past.length > 0 && <><h2>Anteriores</h2><section className="card list">{past.map(row)}</section></>}</>
      }}</Load>
    </Shell>
  )
}
export function ApSeal({ a }: { a: Pick<Appointment, 'status'> }) {
  return a.status === 'pedido' ? <Seal kind="pendente">Pendente</Seal> : a.status === 'confirmado' ? <Seal kind="confirmado">Confirmado</Seal>
    : a.status === 'concluido' ? <Seal kind="ok">Concluído</Seal> : <Seal kind="contestado">{a.status === 'recusado' ? 'Recusado' : 'Cancelado'}</Seal>
}
