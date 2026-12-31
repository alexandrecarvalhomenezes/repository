import { Car, FileUp, Plus, Search, Wrench } from 'lucide-react'
import { useState, type FormEvent } from 'react'
import { Link, useNavigate, useSearchParams } from 'react-router-dom'
import { fmtDate, normalizePlate, validPlate } from '../lib/br'
import { CONTEST, brl, fmtKm, serviceTitle, type ContestReason, type InvoiceStatus, type LinkStatus, type ServiceStatus } from '../lib/services'
import { rpc, uploadPrivate } from '../lib/supabase'
import { StatusSeals } from '../owner/ServiceRow'
import Shell from '../pages/Shell'
import { Alert, Chips, Empty, Load, PlateTag, Row, Seal, Stars, Steps, Tabs, toast, useLoad } from '../ui'
import { useShop } from './useShop'

export type ShopService = {
  id: string; plate: string; brand: string; model: string; service_date: string; work_done: string; odometer_km: number | null; has_photo: boolean; total: number
  status: ServiceStatus; invoice_status: InvoiceStatus; contest_reason: ContestReason | null; contest_paid: number | null; contest_note: string | null; stars: number | null; comment: string | null; shop_reply: string | null
}
export type ShopCar = { plate: string; brand: string; model: string; model_year: number | null; link_status: LinkStatus; has_owner: boolean; invite_code: string | null; last_service: string | null }
type Filter = 'todos' | 'aguardando' | 'nota' | 'contestado' | 'confirmado'
const noInvoice = (s: { invoice_status: InvoiceStatus }) => s.invoice_status === 'nenhuma' || s.invoice_status === 'recusada'
const LINK: Partial<Record<LinkStatus, ['ok' | 'pendente' | 'neutro', string]>> = { ativo: ['ok', 'Liberado'], pendente: ['pendente', 'Aguardando o dono'], convite: ['neutro', 'Dono sem conta'] }

export function AnexarNota({ service, plate, onDone }: { service: string; plate: string; onDone: () => Promise<void> }) {
  const shop = useShop()
  const [busy, setBusy] = useState(false)
  const [failed, setFailed] = useState<File | null>(null)
  async function send(file: File | null | undefined) {
    if (!file) return
    if (file.size > 10485760) return toast('O arquivo passa de 10 MB.', 'bad')
    setBusy(true)
    try {
      const p_path = await uploadPrivate('service-docs', shop.id, plate, file)
      await rpc('attach_invoice', { p_service: service, p_path })
      setFailed(null)
      toast('Nota enviada para análise.')
      await onDone()
    } catch { setFailed(file) }
    setBusy(false)
  }
  if (failed) return <Alert title="Não foi possível enviar a nota">Verifique a conexão. O arquivo “{failed.name}” continua escolhido.<span className="actions"><button className="btn plain sm" onClick={() => setFailed(null)}>Cancelar</button><button className="btn primary sm" disabled={busy} onClick={() => send(failed)}>{busy ? 'Enviando…' : 'Tentar novamente'}</button></span></Alert>
  return <label className="btn ghost sm file-btn"><FileUp size={18} />{busy ? 'Enviando…' : 'Anexar nota fiscal'}<input type="file" hidden disabled={busy} accept="application/pdf,image/jpeg,image/png,image/webp,image/heic" onChange={(e) => send(e.target.files?.[0])} /></label>
}

export default function Servicos() {
  const shop = useShop()
  const [params, setParams] = useSearchParams()
  const tab = params.get('aba') === 'veiculos' ? 'veiculos' : 'servicos'
  const filter = (params.get('filtro') as Filter) || 'todos'
  const [text, setText] = useState('')
  const q = useLoad(() => rpc<ShopService[]>('shop_services'), [])
  const cars = useLoad(() => rpc<ShopCar[]>('shop_cars'), [])
  const match = (s: { plate: string; brand: string; model: string; work_done?: string }) => `${s.plate} ${s.brand} ${s.model} ${s.work_done ?? ''}`.toLowerCase().includes(text.trim().toLowerCase())
  return (
    <Shell>
      <div className="row-between"><h1>Serviços</h1>{shop.status === 'aprovada' && <Link className="btn primary sm" to="/servicos/novo"><Plus size={18} />Novo serviço</Link>}</div>
      <Tabs label="Ver" value={tab} onChange={(t) => setParams(t === 'veiculos' ? { aba: t } : {}, { replace: true })} options={[['servicos', 'Serviços'], ['veiculos', 'Veículos']]} />
      <div className="search"><Search size={20} /><input type="search" aria-label="Buscar" placeholder="Placa, carro ou serviço" value={text} onChange={(e) => setText(e.target.value)} /></div>
      {tab === 'veiculos' ? <Load q={cars}>{(l) => {
        const list = l.filter(match)
        return list.length ? <section className="card list">{list.map((c) => <Row key={c.plate} icon={Car} to={`/placa/${c.plate}`} title={<>{c.brand} {c.model} <PlateTag>{c.plate}</PlateTag></>} sub={c.last_service ? `Último serviço em ${fmtDate(c.last_service)}` : 'Nenhum serviço seu'} end={LINK[c.link_status] && <Seal kind={LINK[c.link_status]![0]}>{LINK[c.link_status]![1]}</Seal>} />)}</section>
          : <Empty icon={Car} title="Nenhum veículo">Os carros aparecem aqui depois do primeiro serviço ou pedido de acesso.</Empty>
      }}</Load> : (
        <>
          <Chips label="Filtro" value={filter} onChange={(f) => setParams(f === 'todos' ? {} : { filtro: f }, { replace: true })} options={[['todos', 'Todos'], ['aguardando', 'Aguardando o dono'], ['nota', 'Sem nota fiscal'], ['contestado', 'Contestados'], ['confirmado', 'Confirmados']]} />
          <Load q={q}>{(l) => {
            const list = l.filter((s) => match(s) && (filter === 'todos' || (filter === 'nota' ? noInvoice(s) && s.status !== 'contestado' && s.status !== 'anulado' : s.status === filter)))
            if (!list.length) return <Empty icon={Wrench} title={l.length ? 'Nada neste filtro' : 'Nenhum serviço registrado'} action={!l.length && shop.status === 'aprovada' && <Link className="btn primary" to="/servicos/novo">Registrar o primeiro</Link>}>{l.length ? 'Mude o filtro ou a busca.' : 'Digite a placa do carro e registre o que foi feito.'}</Empty>
            return list.map((s) => (
              <article className="card" key={s.id}>
                <div className="row-between"><b>{serviceTitle(s)}</b><b>{brl(s.total)}</b></div>
                <p className="mut small"><Link to={`/placa/${s.plate}`}>{s.plate}</Link> · {s.brand} {s.model} · {fmtDate(s.service_date)}{s.odometer_km != null && ` · ${fmtKm(s.odometer_km)}`}</p>
                <StatusSeals status={s.status} invoice={s.invoice_status} km={s.odometer_km != null} photo={s.has_photo} />
                {s.status === 'anulado' && <Alert kind="wait">Este serviço foi anulado pela equipe e não aparece no histórico de venda.</Alert>}
                {s.status === 'contestado' && <Alert title={s.contest_reason ? CONTEST[s.contest_reason] : 'Contestado'}>{s.contest_paid != null && `O dono diz que pagou ${brl(s.contest_paid)}. `}{s.contest_note} A equipe analisa os dois lados.</Alert>}
                {s.invoice_status === 'recusada' && <Alert kind="wait">A nota foi recusada: os dados não batem com o serviço. Envie outra.</Alert>}
                {s.stars != null && <p className="small"><Stars value={s.stars} /> {s.comment} <Link to="/avaliacoes">{s.shop_reply ? 'Ver resposta' : 'Responder'}</Link></p>}
                {noInvoice(s) && s.status !== 'contestado' && s.status !== 'anulado' && <AnexarNota service={s.id} plate={s.plate} onDone={q.reload} />}
              </article>
            ))
          }}</Load>
        </>
      )}
    </Shell>
  )
}

export const PASSOS = ['Veículo', 'Serviço', 'Confirmação']
export function NovoServico() {
  const nav = useNavigate()
  const shop = useShop()
  const [plate, setPlate] = useState('')
  const [error, setError] = useState('')
  function submit(e: FormEvent) {
    e.preventDefault()
    if (!validPlate(plate)) return setError('Placa inválida. Ex.: ABC1D34 ou ABC1234.')
    nav(`/placa/${plate}?registrar=1`)
  }
  if (shop.status !== 'aprovada') return <Shell title="Novo serviço"><Alert kind="wait" title="Empresa em análise">Você registra serviços depois que a equipe conferir o CNPJ.</Alert></Shell>
  return (
    <Shell title="Novo serviço">
      <Steps now={0} names={PASSOS} />
      <form onSubmit={submit} noValidate>
        <h1 className="center-text">Placa do veículo</h1>
        <label className="plate-big"><i>BRASIL</i><input aria-label="Placa" value={plate} onChange={(e) => { setPlate(normalizePlate(e.target.value)); setError('') }} placeholder="ABC1D34" autoCapitalize="characters" autoComplete="off" autoFocus /></label>
        {error && <Alert>{error}</Alert>}
        <div className="foot"><button className="btn primary block">Avançar</button></div>
      </form>
    </Shell>
  )
}
