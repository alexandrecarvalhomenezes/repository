import { Wrench } from 'lucide-react'
import { fmtDate } from '../lib/br'
import { fmtKm, serviceTitle, type InvoiceStatus, type ServiceStatus, type Service } from '../lib/services'
import { Row, Seal } from '../ui'

/** Verified only with the invoice checked by the team; the owner's confirmation alone is never enough. */
export function StatusSeals({ status, invoice, photo, km, lower }: { status: ServiceStatus; invoice: InvoiceStatus; photo?: boolean; km?: boolean; lower?: boolean }) {
  return (
    <span className="pills">
      {status === 'anulado' ? <Seal kind="neutro">Anulado pela equipe</Seal>
        : status === 'contestado' ? <Seal kind="contestado">Contestado</Seal>
        : invoice === 'verificada' ? <Seal kind="verificado">Verificado</Seal>
        : status === 'aguardando' ? <Seal kind="pendente">Pendente</Seal>
        : status === 'declarado' ? <Seal kind="neutro">Declarado pelo dono</Seal> : <Seal kind="confirmado">Confirmado</Seal>}
      {invoice === 'analise' && status !== 'contestado' && status !== 'anulado' && <Seal kind="analise">NF em análise</Seal>}
      {km && (photo ? <Seal kind="km">Km com foto</Seal> : <Seal kind="km_sem">Km sem foto, não verificado</Seal>)}
      {lower && <Seal kind="pendente">Menor que a anterior</Seal>}
    </span>
  )
}

export function ServiceRow({ s, showPlate }: { s: Service; showPlate?: boolean }) {
  return (
    <Row icon={Wrench} to={`/servico/${s.id}`} title={serviceTitle(s)}
      sub={<>{fmtDate(s.service_date)}{s.odometer_km != null && ` · ${fmtKm(s.odometer_km)}`}{showPlate && ` · ${s.plate}`}
        <StatusSeals status={s.status} invoice={s.invoice_status} km={s.odometer_km != null} photo={!!s.odometer_photo_path} lower={s.odometer_flagged} /></>} />
  )
}
