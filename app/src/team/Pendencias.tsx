import { Building2, Car, CheckCheck, CreditCard, FileCheck2, Gauge, LifeBuoy, MailPlus, MapPin, ShieldCheck, TrendingDown, UserRound, XCircle, type LucideIcon } from 'lucide-react'
import { Link, useSearchParams } from 'react-router-dom'
import { maskCnpj, maskPhone } from '../lib/br'
import { whatsUrl } from '../lib/services'
import { rpc } from '../lib/supabase'
import Shell from '../pages/Shell'
import { Empty, Load, PlateTag, useLoad } from '../ui'
import { ago, change, queueLink } from './kit'
import type { QueueItem, QueueKind } from './types'

const KINDS: Record<QueueKind, [string, LucideIcon]> = {
  suporte: ['Atendimento', LifeBuoy], contestacao: ['Contestações', XCircle], km: ['Correção de km', Gauge], km_menor: ['Km menor', TrendingDown], nota: ['Notas fiscais', FileCheck2],
  empresa: ['Empresas novas', Building2], cobertura: ['Seguros', ShieldCheck], comprovante: ['Comprovantes', CreditCard], plano: ['Planos', CreditCard], indicacao: ['Indicações', MailPlus], ponto: ['Mudança de endereço', MapPin],
}
type Totals = { people: number; vehicles: number; shops: number; services: number; pending: number }

export default function Pendencias() {
  const [params, setParams] = useSearchParams()
  const kind = params.get('tipo') as QueueKind | null
  const q = useLoad(async () => { const [list, t] = await Promise.all([rpc<QueueItem[]>('staff_queue'), rpc<Totals>('staff_totals')]); return { list, t } }, [])
  return (
    <Shell>
      <div className="row-between"><h1>Pendências</h1><button className="btn ghost sm" onClick={() => q.reload()}>Atualizar</button></div>
      <Load q={q}>{({ list, t }) => {
        const shown = kind ? list.filter((i) => i.kind === kind) : list
        return (
          <>
            <div className="kpis totals">
              <Link to="/equipe/buscar?ver=people"><b>{t.people}</b>Proprietários</Link><Link to="/equipe/buscar?ver=vehicles"><b>{t.vehicles}</b>Veículos</Link>
              <Link to="/equipe/buscar?ver=shops"><b>{t.shops}</b>Empresas aprovadas</Link><span><b>{t.services}</b>Serviços</span>
            </div>
            <div className="tags scroll" role="radiogroup" aria-label="Tipo de pendência">
              <button role="radio" aria-checked={!kind} className={kind ? 'tag' : 'tag on'} onClick={() => setParams({}, { replace: true })}>Todas · {list.length}</button>
              {(Object.keys(KINDS) as QueueKind[]).map((k) => { const n = list.filter((i) => i.kind === k).length; return (n > 0 || k === kind) && <button key={k} role="radio" aria-checked={kind === k} className={kind === k ? 'tag on' : 'tag'} onClick={() => setParams({ tipo: k }, { replace: true })}>{KINDS[k][0]} · {n}</button> })}
            </div>
            {!shown.length ? <Empty icon={CheckCheck} title="Tudo respondido">Quando alguém pedir ajuda, enviar documento ou contestar um serviço, aparece aqui.</Empty>
              : <div className="queue">{shown.map((i) => <Item key={i.kind + i.id} i={i} reload={q.reload} />)}</div>}
          </>
        )
      }}</Load>
    </Shell>
  )
}

/** The database sends bare digits and plan ids; people read them written out. */
function neat({ kind, detail }: QueueItem) {
  const d = detail ?? ''
  if (kind === 'empresa') return d.replace(/\b\d{14}\b/, maskCnpj)
  if (kind === 'indicacao') return d.replace(/^\d{10,11}\b/, maskPhone)
  return kind === 'plano' ? d.replace('gratis', 'Grátis').replace(/: p/, ': P') : d
}

function Item({ i, reload }: { i: QueueItem; reload: () => Promise<void> }) {
  const [, Icon] = KINDS[i.kind]
  const late = Date.now() - Date.parse(i.since) > 2 * 86400000
  const body = (
    <>
      <span className="ico orange"><Icon size={20} aria-hidden="true" /></span>
      <span className="row-main">
        <span className="q-head"><b>{i.title}</b><span className={late ? 'small km-bad' : 'mut small'}>{ago(i.since)}</span></span>
        {i.detail && <span className="small one-line">{neat(i)}</span>}
        <span className="q-who">
          {i.plate && <span><Car size={15} aria-label="Carro" /><PlateTag>{i.plate}</PlateTag>{i.car}</span>}
          {i.person && <span><UserRound size={15} aria-label="Pessoa" />{i.person}</span>}
          {i.shop && <span><Building2 size={15} aria-label="Empresa" />{i.shop}</span>}
        </span>
      </span>
    </>
  )
  if (i.kind !== 'indicacao') return <Link className="card row plain-row" to={queueLink(i)} state={{ fila: i.kind }}>{body}</Link>
  const phone = (i.detail ?? '').split(' · ')[0]
  return (
    <div className="card plain-row">
      <div className="row">{body}</div>
      <div className="pair-btn">
        <a className="btn ghost sm" target="_blank" rel="noreferrer" href={whatsUrl('Olá! Um cliente indicou a sua empresa para o O Meu Mecânico, o app que guarda o histórico de manutenção dos carros. Posso explicar como funciona?', phone)}>Chamar {maskPhone(phone)}</a>
        <button className="btn ghost sm" onClick={() => change({ title: 'Encerrar indicação', text: i.title, reasonLabel: 'O que foi feito', presets: ['Empresa convidada pelo WhatsApp.', 'Empresa não tem interesse.', 'Telefone não existe.'], ok: 'Encerrar', run: async (_, r) => { await rpc('staff_close_request', { p_kind: 'indicacao', p_id: i.id, p_note: r }); await reload() } })}>Encerrar</button>
      </div>
    </div>
  )
}
