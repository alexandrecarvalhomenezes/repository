import { CalendarClock, Car, Gauge, Plus, Trash2, Wrench } from 'lucide-react'
import { useState } from 'react'
import { Link, useParams } from 'react-router-dom'
import { addDays, fmtDate, todayISO } from '../lib/br'
import { MAINT, kmPerMonth, type KmRow, type Maint } from '../lib/data'
import { fmtKm } from '../lib/services'
import { rows, rpc, supabase, type Vehicle } from '../lib/supabase'
import Shell from '../pages/Shell'
import { Action, Alert, Empty, Field, Info, Load, PlateTag, Row, Seal, Sheet, Tabs, ask, toast, useLoad } from '../ui'
import { NoCar, useCar } from './Veiculo'

const every = (m: Maint) => `a cada ${[m.every_km && fmtKm(m.every_km), m.every_months && `${m.every_months} meses`].filter(Boolean).join(' ou ')}`
const due = (m: Maint) => [m.due_on && fmtDate(m.due_on), m.due_km && fmtKm(m.due_km)].filter(Boolean).join(' ou ')

export function ItemManutencao({ m, onClick, est }: { m: Maint; onClick?: () => void; est?: string }) {
  const s = MAINT[m.status]
  return <Row icon={Wrench} onClick={onClick} title={m.name} sub={<>{m.last_on ? due(m) : `Recomendado ${every(m)}`}{est && <><br />{est}</>}</>} end={<Seal kind={s.seal}>{s.label}</Seal>} />
}

/** Date in which the car should reach the due km, from its monthly average. */
function estimate(m: Maint, car: Vehicle, avg: number | null) {
  if (!avg || !m.due_km || car.odometer_km == null || m.due_km <= car.odometer_km) return undefined
  const day = addDays(todayISO(), Math.round(((m.due_km - car.odometer_km) / avg) * 30.4))
  return m.due_on && day > m.due_on ? undefined : `No seu ritmo, por volta de ${fmtDate(day)}`
}

export default function Plano() {
  const { plate = '' } = useParams()
  const car = useCar(plate)
  const [tab, setTab] = useState<'proximos' | 'feitos'>('proximos')
  const [edit, setEdit] = useState<Maint | 'novo' | null>(null)
  const q = useLoad(async () => {
    let items = await rpc<Maint[]>('maintenance_status', { p_plate: plate })
    if (!items.length) { await rpc('start_maintenance', { p_plate: plate }); items = await rpc<Maint[]>('maintenance_status', { p_plate: plate }) }
    return { items, avg: kmPerMonth(await rpc<KmRow[]>('km_history', { p_plate: plate })) }
  }, [plate])
  return (
    <Shell title="Plano de manutenção">
      <Load q={car}>{(car) => !car ? <NoCar /> : (
        <>
          <p className="center-text">{car.brand} {car.model} <PlateTag>{car.plate}</PlateTag></p>
          <Tabs label="Plano" value={tab} onChange={setTab} options={[['proximos', 'Próximos'], ['feitos', 'Feitos']]} />
          <Load q={q}>{({ items, avg }) => {
            const done = items.filter((m) => m.last_on)
            return tab === 'proximos' ? (
              <>
                {done.length === 0 && <Alert kind="info" title="Comece pelo que você lembra">Toque em um item e informe quando ele foi feito. Os serviços registrados pelas oficinas entram sozinhos.</Alert>}
                <section className="card list">{items.map((m) => <ItemManutencao key={m.id} m={m} onClick={() => setEdit(m)} est={estimate(m, car, avg)} />)}</section>
                <p className="mut small">Vale o que chegar primeiro: data ou km. Avisamos 15 dias ou 500 km antes. São prazos comuns; o manual do seu carro tem os valores exatos.</p>
                <button className="btn ghost block" onClick={() => setEdit('novo')}><Plus size={20} />Adicionar item</button>
              </>
            ) : done.length ? <section className="card list">{done.map((m) => <Row key={m.id} icon={Wrench} title={m.name} sub={[fmtDate(m.last_on), m.last_km && fmtKm(m.last_km)].filter(Boolean).join(' · ')} />)}</section>
              : <Empty icon={Wrench} title="Nada registrado">Os itens feitos aparecem aqui.</Empty>
          }}</Load>
          {edit && <Editar m={edit === 'novo' ? null : edit} plate={plate} onClose={() => setEdit(null)} onSaved={async () => { setEdit(null); await q.reload() }} />}
        </>
      )}</Load>
    </Shell>
  )
}

function Editar({ m, plate, onClose, onSaved }: { m: Maint | null; plate: string; onClose: () => void; onSaved: () => Promise<void> }) {
  const [f, setF] = useState({ name: m?.name ?? '', km: String(m?.every_km ?? ''), months: String(m?.every_months ?? ''), last: m?.last_on ?? '' })
  const [error, setError] = useState('')
  const num = (v: string) => v.replace(/\D/g, '').slice(0, 6)
  async function save() {
    const km = Number(f.km), months = Number(f.months)
    if (f.name.trim().length < 2) return setError('Dê um nome ao item.')
    if (!km && !months) return setError('Informe o intervalo em km, em meses ou os dois.')
    if (km && (km < 500 || km > 300000)) return setError('O intervalo vai de 500 a 300.000 km.')
    if (months > 120) return setError('O intervalo vai até 120 meses.')
    if (f.last > todayISO()) return setError('A data não pode ser no futuro.')
    const row = { name: f.name.trim(), every_km: km || null, every_months: months || null, last_on: f.last || null }
    await rows(m ? supabase.from('maintenance_items').update(row).eq('id', m.id) : supabase.from('maintenance_items').insert({ ...row, plate }))
    toast('Plano atualizado.')
    await onSaved()
  }
  async function remove() {
    if (!(await ask({ title: 'Remover item?', text: `“${m!.name}” sai do plano e você não recebe mais lembretes dele.`, ok: 'Remover item', danger: true }))) return
    await rows(supabase.from('maintenance_items').delete().eq('id', m!.id))
    await onSaved()
  }
  return (
    <Sheet title={m ? m.name : 'Novo item'} onClose={onClose}>
      {error && <Alert>{error}</Alert>}
      {!m && <Field label="Nome"><input value={f.name} maxLength={80} onChange={(e) => setF({ ...f, name: e.target.value })} placeholder="Ex.: correia dentada" /></Field>}
      <Field label="Feito pela última vez em"><input type="date" max={todayISO()} value={f.last} onChange={(e) => setF({ ...f, last: e.target.value })} /></Field>
      <div className="pair">
        <Field label="A cada (km)"><input inputMode="numeric" value={f.km} onChange={(e) => setF({ ...f, km: num(e.target.value) })} /></Field>
        <Field label="A cada (meses)"><input inputMode="numeric" value={f.months} onChange={(e) => setF({ ...f, months: num(e.target.value) })} /></Field>
      </div>
      <Action className="btn primary block" onRun={save}>Salvar</Action>
      {m && <Action className="btn danger block" icon={Trash2} onRun={remove}>Remover do plano</Action>}
    </Sheet>
  )
}

export function Lembrete() {
  const { plate = '', id = '' } = useParams()
  const car = useCar(plate)
  const q = useLoad(async () => (await rpc<Maint[]>('maintenance_status', { p_plate: plate })).find((m) => m.id === id) ?? null, [plate, id])
  return (
    <Shell title="Lembrete de manutenção">
      <Load q={car}>{(car) => !car ? <NoCar /> : <Load q={q}>{(m) => !m ? <Empty icon={Wrench} title="Este item saiu do plano" action={<Link className="btn primary" to={`/carro/${plate}/plano`}>Ver plano</Link>} /> : (
        <>
          <div className="success orange"><span><CalendarClock size={44} /></span><h1>{m.status === 'atrasado' ? 'Passou da hora!' : 'Hora de cuidar do carro!'}</h1><p className="mut">Manutenção preventiva recomendada.</p></div>
          <section className="card list">
            <Info icon={Car} label="Veículo">{car.plate} · {car.brand} {car.model}</Info>
            <Info icon={Wrench} label="Serviço recomendado">{m.name}</Info>
            <Info icon={CalendarClock} label="Prazo">{m.last_on ? due(m) : every(m)}</Info>
            {m.last_on && <Info icon={Gauge} label="Última vez">{[fmtDate(m.last_on), m.last_km && fmtKm(m.last_km)].filter(Boolean).join(' · ')}</Info>}
          </section>
          <div className="foot">
            <Link className="btn primary block" to={`/oficinas?servico=${encodeURIComponent(m.name)}`}>Agendar agora</Link>
            <Link className="btn ghost block" to={`/carro/${plate}/plano`}>Ver plano de manutenção</Link>
          </div>
        </>
      )}</Load>}</Load>
    </Shell>
  )
}
