import { Gauge } from 'lucide-react'
import { useState } from 'react'
import { fmtKm, maskKm } from '../lib/services'
import { rpc, type Vehicle } from '../lib/supabase'
import { Action, Alert, Field, Sheet, ask, toast } from '../ui'

/** Every owner reading is permanent, so the number is repeated before saving. */
export const confirmKm = (km: number, last: number | null = null) => ask({
  title: `Registrar ${fmtKm(km)}?`,
  text: `${last != null && km > last + 50000 ? `São ${fmtKm(km - last)} a mais que a atual. ` : ''}Confira com o painel. Depois de salvo, este registro não pode ser apagado nem diminuído por você.`,
  ok: 'Conferi, registrar',
})

/** The owner keeps the km up to date for the reminders. It never counts as verified. */
export default function AtualizarKm({ car, onSaved, className = 'btn ghost block km-btn' }: { car: Pick<Vehicle, 'plate' | 'odometer_km'>; onSaved: () => Promise<unknown>; className?: string }) {
  const [open, setOpen] = useState(false)
  const [text, setText] = useState('')
  const [error, setError] = useState('')
  const last = car.odometer_km
  const km = Number(text.replace(/\D/g, ''))

  async function save() {
    setError('')
    if (!km) return setError('Informe a quilometragem do painel.')
    if (last != null && km < last) return setError(`Não pode ser menor que a atual (${fmtKm(last)}). Se o painel foi trocado, a oficina registra com explicação.`)
    if (km > 2000000) return setError('Confira a quilometragem.')
    if (!(await confirmKm(km, last))) return
    try { await rpc('add_owner_km', { p_plate: car.plate, p_km: km }) } catch (e) { return setError((e as Error).message) }
    setOpen(false)
    toast('Quilometragem atualizada.')
    await onSaved()
  }
  return (
    <>
      <button className={className} onClick={() => { setText(''); setError(''); setOpen(true) }}><Gauge size={20} />Atualizar quilometragem</button>
      {open && (
        <Sheet title="Atualizar quilometragem" onClose={() => setOpen(false)}>
          {error && <Alert>{error}</Alert>}
          <Field label="Km do painel hoje" hint={last != null ? `Atual: ${fmtKm(last)}.` : undefined}>
            <input inputMode="numeric" autoFocus value={text} placeholder="Ex.: 48.250" onChange={(e) => { setText(maskKm(e.target.value)); setError('') }} />
          </Field>
          <Alert kind="wait" title="Este registro não pode ser apagado">Confira o número antes de salvar. Se errar, só a nossa equipe corrige, depois de analisar a sua justificativa.</Alert>
          <p className="mut small">Aparece com o selo “Adicionado pelo proprietário”.</p>
          <Action className="btn primary block" onRun={save}>Salvar</Action>
        </Sheet>
      )}
    </>
  )
}
