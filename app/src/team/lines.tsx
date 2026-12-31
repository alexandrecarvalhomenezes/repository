import { LifeBuoy, Wrench } from 'lucide-react'
import { fmtDate } from '../lib/br'
import { CATEGORIES, brl, fmtKm, serviceTitle } from '../lib/services'
import type { Shop } from '../lib/supabase'
import { StatusSeals } from '../owner/ServiceRow'
import { PlateTag, Row, Seal } from '../ui'
import { stamp } from './kit'
import type { ServiceLine, TicketRow } from './types'

export const ShopSeal = ({ status }: { status: Shop['status'] }) => status === 'aprovada' ? <Seal kind="ok">Aprovada</Seal> : status === 'em_analise' ? <Seal kind="analise">Em análise</Seal> : <Seal kind="contestado">Suspensa</Seal>
export const TicketSeal = ({ status }: { status: TicketRow['status'] }) => status === 'aberto' ? <Seal kind="pendente">Aguarda a equipe</Seal> : status === 'respondido' ? <Seal kind="confirmado">Respondido</Seal> : <Seal kind="ok">Resolvido</Seal>

export function ServiceLines({ list, hide }: { list: ServiceLine[]; hide?: 'carro' | 'oficina' }) {
  if (!list.length) return <p className="mut">Nenhum serviço.</p>
  return <>{list.map((s) => (
    <Row key={s.id} icon={Wrench} to={`/equipe/servico/${s.id}`} title={serviceTitle(s)} end={<b className="small">{brl(s.total)}</b>}
      sub={<>{hide !== 'carro' && <><PlateTag>{s.plate}</PlateTag> {s.car} · </>}{fmtDate(s.service_date)} · {CATEGORIES[s.category]}{s.odometer_km != null && ` · ${fmtKm(s.odometer_km)}`}{hide !== 'oficina' && s.shop && ` · ${s.shop}`}{s.owner && ` · Dono: ${s.owner}`}<StatusSeals status={s.status} invoice={s.invoice_status} /></>} />
  ))}{list.length >= 100 && <p className="mut small">Mostrando os 100 mais recentes.</p>}</>
}
export function TicketLines({ list }: { list: TicketRow[] }) {
  if (!list.length) return <p className="mut">Nenhum atendimento.</p>
  return <>{list.map((t) => <Row key={t.id} icon={LifeBuoy} to={`/equipe/atendimento/${t.id}`} title={t.subject} sub={`nº ${t.number} · ${stamp(t.updated_at)}${t.plate ? ` · ${t.plate}` : ''}`} end={<TicketSeal status={t.status} />} />)}</>
}
