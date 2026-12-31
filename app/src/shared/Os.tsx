import { Camera, Car, Check, ClipboardCheck, Fuel, Package } from 'lucide-react'
import { fmtDate, fmtTime, isoDay } from '../lib/br'
import { OS_STEPS, type Appointment } from '../lib/data'
import { openServiceDoc } from '../lib/services'
import { Action, Info, Seal, toast } from '../ui'

/** Steps with the date each one started. "Waiting for part" appears only when it happened, and so does the approval when the customer approves in person. */
export function Track({ a }: { a: Appointment }) {
  const now = OS_STEPS.findIndex((s) => s[0] === a.os_status)
  const at = (k: string) => [...a.events].reverse().find((e) => e.os_status === k)?.at
  return (
    <ol className="track">
      {OS_STEPS.map(([k, label, text], i) => {
        const when = at(k)
        const done = i < now || a.os_status === 'entregue'
        if ((k === 'peca' || (k === 'orcamento' && !a.wants_quote)) && !when) return null
        return (
          <li key={k} className={done ? 'done' : i === now ? 'on' : ''} aria-current={i === now ? 'step' : undefined}>
            <span>{(done || i === now) && <Check size={16} strokeWidth={3} />}</span>
            <div><b>{label}</b><span className="mut small">{i <= now && when ? `${fmtDate(isoDay(new Date(when)))}, ${fmtTime(when)}` : text}</span></div>
          </li>
        )
      })}
    </ol>
  )
}

export function CheckinCard({ c, onConfirm }: { c: NonNullable<Appointment['checkin']>; onConfirm?: () => Promise<void> }) {
  return (
    <section className="card">
      <div className="row-between"><h2>Checklist de entrada</h2>{c.owner_confirmed_at ? <Seal kind="confirmado">Conferido pelo dono</Seal> : <Seal kind="pendente">Aguarda o dono</Seal>}</div>
      <Info icon={Car} label="Avarias">{c.damages.join(', ') || 'Nenhuma anotada'}</Info>
      <Info icon={Fuel} label="Combustível">{c.fuel || 'Não informado'}</Info>
      <Info icon={Package} label="Objetos no veículo">{c.objects || 'Nenhum informado'}</Info>
      {c.notes && <Info icon={ClipboardCheck} label="Observações">{c.notes}</Info>}
      <p className="mut small">Fotos de {fmtDate(c.created_at)}, {fmtTime(c.created_at)}</p>
      <div className="tags">{c.photo_paths.map((p, i) => <button key={p} className="tag" onClick={async () => { if (!(await openServiceDoc(p))) toast('Não conseguimos abrir a foto.', 'bad') }}><Camera size={16} />Foto {i + 1}</button>)}</div>
      {onConfirm && <Action className="btn primary block" onRun={onConfirm}>Conferi, está certo</Action>}
    </section>
  )
}
