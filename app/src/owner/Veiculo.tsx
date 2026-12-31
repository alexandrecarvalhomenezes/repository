import { ArrowRightLeft, CalendarClock, Droplets, FileText, Gauge, QrCode, Settings2, ShieldCheck, Store, Wrench } from 'lucide-react'
import { useState, type FormEvent } from 'react'
import { Link, useNavigate, useParams, useSearchParams } from 'react-router-dom'
import { useAuth } from '../auth'
import { fmtDate } from '../lib/br'
import { MAINT, carStatus, type Maint } from '../lib/data'
import { fmtKm, serviceGroup, type Service } from '../lib/services'
import { rows, rpc, supabase, type OwnerRow, type Vehicle } from '../lib/supabase'
import Cobertura from '../pages/Cobertura'
import Shell from '../pages/Shell'
import { Action, Empty, Field, Info, Load, Plate, Row, Seal, Tabs, toast, useLoad } from '../ui'
import CarImage from '../CarImage'
import { brandName } from '../lib/brands'
import AtualizarKm from './AtualizarKm'
import { Donos } from './Donos'
import { ItemManutencao } from './Manutencao'

type Tab = 'resumo' | 'manutencao' | 'documentos'

export function useCar(plate: string) {
  const { session } = useAuth()
  const id = session!.user.id
  return useLoad(async () => (await rows<Vehicle[]>(supabase.from('vehicles').select('*').eq('plate', plate).eq('owner_id', id)))[0] ?? null, [plate, id])
}
export function NoCar() {
  return <Empty icon={Wrench} title="Carro não encontrado" action={<Link className="btn primary" to="/">Ir para o início</Link>}>Ele não está mais na sua conta.</Empty>
}

export default function Veiculo() {
  const { plate = '' } = useParams()
  const [params, setParams] = useSearchParams()
  const tab = (params.get('aba') as Tab) || 'resumo'
  const q = useCar(plate)
  const extra = useLoad(async () => {
    const [services, items, owners] = await Promise.all([
      rpc<Service[]>('owner_services', { p_plate: plate }), rpc<Maint[]>('maintenance_status', { p_plate: plate }), rpc<OwnerRow[]>('vehicle_owners', { p_plate: plate }),
    ])
    return { services, items, owners }
  }, [plate])
  return (
    <Shell title="Veículo" nav>
      <Load q={q}>{(car) => !car ? <NoCar /> : (
        <>
          <CarImage car={car} credit />
          <Plate>{car.plate}</Plate>
          <div className="center-text"><h1>{brandName(car.brand)} {car.model}</h1><p className="mut">{[car.version, car.model_year, car.color].filter(Boolean).join(' · ')}</p></div>
          <Tabs label="Seções do veículo" value={tab} onChange={(t) => setParams({ aba: t }, { replace: true })} options={[['resumo', 'Resumo'], ['manutencao', 'Manutenção'], ['documentos', 'Documentos']]} />
          <Load q={extra}>{({ services, items, owners }) => (
            <>
              {tab === 'resumo' && <Resumo car={car} services={services} items={items} onKm={() => Promise.all([q.reload(), extra.reload()])} />}
              {tab === 'manutencao' && (
                <>
                  <section className="card list">{items.slice(0, 5).map((m) => <ItemManutencao key={m.id} m={m} />)}
                    {items.length === 0 && <Row icon={CalendarClock} title="O plano ainda não foi criado" sub="Abra o plano para começar." />}</section>
                  <Link className="btn primary block" to={`/carro/${car.plate}/plano`}>Ver plano de manutenção</Link>
                </>
              )}
              {tab === 'documentos' && (
                <>
                  <Cobertura car={car} />
                  <NotasFiscais services={services} />
                  <Donos car={car} owners={owners} onSaved={async () => { await Promise.all([q.reload(), extra.reload()]) }} />
                </>
              )}
            </>
          )}</Load>
        </>
      )}</Load>
    </Shell>
  )
}

function Resumo({ car, services, items, onKm }: { car: Vehicle; services: Service[]; items: Maint[]; onKm: () => Promise<unknown> }) {
  const last = services.find((s) => serviceGroup(s) === 'revisoes') ?? services[0]
  const next = items.filter((m) => m.last_on).sort((a, b) => (a.due_on ?? '9').localeCompare(b.due_on ?? '9'))[0]
  const st = MAINT[carStatus(items)]
  const p = `/carro/${car.plate}`
  return (
    <>
      <div className="pair gap">
        <Link className="card stat" to={`${p}/km`}><span className="mut small">Quilometragem</span><b>{car.odometer_km != null ? fmtKm(car.odometer_km) : 'Sem registro'}</b>{car.odometer_source === 'proprietario' && <span className="mut small">Adicionada pelo proprietário</span>}</Link>
        <Link className="card stat" to={`${p}/plano`}><span className="mut small">Status</span><Seal kind={st.seal}>{st.label}</Seal></Link>
      </div>
      <AtualizarKm car={car} onSaved={onKm} />
      <section className="card list">
        <Info icon={Settings2} label="Motorização">{[car.engine, car.power, car.fuel].filter(Boolean).join(' · ') || 'Não informada'}</Info>
        <Info icon={Droplets} label="Transmissão">{car.transmission || 'Não informada'}</Info>
        <Info icon={Wrench} label="Última revisão">{last ? `${fmtDate(last.service_date)}${last.odometer_km != null ? ` · ${fmtKm(last.odometer_km)}` : ''}` : 'Nenhum serviço ainda'}</Info>
        <Info icon={CalendarClock} label="Próxima manutenção">{next ? `${next.name}: ${next.due_on ? fmtDate(next.due_on) : fmtKm(next.due_km!)}` : 'Aparece depois do primeiro serviço'}</Info>
      </section>
      <section className="card list">
        <Row icon={Settings2} title="Completar dados do veículo" to={`${p}/editar`} />
        <Row icon={Gauge} title="Histórico de km" to={`${p}/km`} />
        <Row icon={Store} title="Oficinas com acesso" to="/acessos" />
        <Row icon={QrCode} title="Relatório para venda" sub="Link ou QR Code, sem dados pessoais" to={`${p}/relatorio`} />
        <Row icon={ArrowRightLeft} title="Transferir veículo" sub="Vendeu, doou ou trocou" to={`${p}/transferir`} />
      </section>
    </>
  )
}

function NotasFiscais({ services }: { services: Service[] }) {
  const list = services.filter((s) => s.invoice_path)
  return (
    <section className="card">
      <h2>Notas fiscais</h2>
      {list.length === 0 && <p className="mut">As notas enviadas pelas oficinas aparecem aqui.</p>}
      {list.map((s) => <Row key={s.id} icon={FileText} to={`/servico/${s.id}`} title={s.shop_name ?? 'Oficina'} sub={fmtDate(s.service_date)} end={s.invoice_status === 'verificada' ? <Seal kind="verificado">Verificada</Seal> : s.invoice_status === 'recusada' ? <Seal kind="contestado">Recusada</Seal> : <Seal kind="analise">Em análise</Seal>} />)}
    </section>
  )
}

export function EditarVeiculo() {
  const { plate = '' } = useParams()
  const q = useCar(plate)
  return <Shell title="Dados do veículo"><Load q={q}>{(car) => car ? <Form car={car} /> : <NoCar />}</Load></Shell>
}
const USAGE = { particular: 'Particular', app: 'Aplicativo ou táxi', frota: 'Frota ou empresa' }
function Form({ car }: { car: Vehicle }) {
  const nav = useNavigate()
  const [f, setF] = useState({ version: car.version ?? '', model_year: String(car.model_year ?? ''), color: car.color ?? '', engine: car.engine ?? '', power: car.power ?? '', fuel: car.fuel ?? '', transmission: car.transmission ?? '', usage: car.usage })
  const [error, setError] = useState('')
  const set = (k: keyof typeof f, v: string) => setF((p) => ({ ...p, [k]: v }))
  async function save() {
    const y = Number(f.model_year)
    if (f.model_year && (y < 1950 || y > new Date().getFullYear() + 1)) return setError('Ano inválido.')
    const clean = Object.fromEntries(Object.entries(f).map(([k, v]) => [k, v.trim() || null]))
    await rows(supabase.from('vehicles').update({ ...clean, model_year: f.model_year ? y : null }).eq('plate', car.plate))
    toast('Dados salvos.')
    nav(-1)
  }
  return (
    <form onSubmit={(e: FormEvent) => e.preventDefault()} noValidate>
      <section className="card grid2">
        <Field label="Versão"><input value={f.version} onChange={(e) => set('version', e.target.value)} maxLength={80} /></Field>
        <Field label="Ano do modelo" error={error}><input inputMode="numeric" value={f.model_year} onChange={(e) => { set('model_year', e.target.value.replace(/\D/g, '').slice(0, 4)); setError('') }} /></Field>
        <Field label="Cor"><input value={f.color} onChange={(e) => set('color', e.target.value)} maxLength={40} /></Field>
        <Field label="Motor"><input value={f.engine} onChange={(e) => set('engine', e.target.value)} placeholder="Ex.: 2.0" maxLength={40} /></Field>
        <Field label="Potência"><input value={f.power} onChange={(e) => set('power', e.target.value)} placeholder="Ex.: 155 cv" maxLength={20} /></Field>
        <Field label="Combustível">
          <select value={f.fuel} onChange={(e) => set('fuel', e.target.value)}><option value="">Escolha</option>{['Flex', 'Gasolina', 'Etanol', 'Diesel', 'GNV', 'Híbrido', 'Elétrico'].map((x) => <option key={x}>{x}</option>)}</select>
        </Field>
        <Field label="Transmissão">
          <select value={f.transmission} onChange={(e) => set('transmission', e.target.value)}><option value="">Escolha</option>{['Manual', 'Automática', 'Automática (CVT)', 'Automatizada'].map((x) => <option key={x}>{x}</option>)}</select>
        </Field>
        <Field label="Uso" hint="Ajuda a calcular o prazo da troca de óleo.">
          <select value={f.usage} onChange={(e) => set('usage', e.target.value)}>{Object.entries(USAGE).map(([k, t]) => <option key={k} value={k}>{t}</option>)}</select>
        </Field>
      </section>
      <div className="foot"><Action onRun={save} className="btn primary block" icon={ShieldCheck}>Salvar</Action></div>
    </form>
  )
}
