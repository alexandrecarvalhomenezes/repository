import { Gauge } from 'lucide-react'
import { useState } from 'react'
import { fmtKm, maskKm } from '../lib/services'
import { rpc, type Vehicle } from '../lib/supabase'
import { Action, Alert, Field, Sheet, toast } from '../ui'

/** The owner keeps the km up to date for the reminders. It never counts as verified. */
export default function AtualizarKm({ car, onSaved, className = 'btn ghost block km-btn' }: { car: Pick<Vehicle, 'plate' | 'odometer_km'>; onSaved: () => Promise<unknown>; className?: string }) {
  const [open, setOpen] = useState(false)
  const [text, setText] = useState('')
  const [sure, setSure] = useState(false)
  const [error, setError] = useState('')
  const last = car.odometer_km
  const km = Number(text.replace(/\D/g, ''))
  const jump = last != null && km > last + 50000

  async function save() {
    setError('')
    if (!km) return setError('Informe a quilometragem do painel.')
    if (last != null && km < last) return setError(`Não pode ser menor que a atual (${fmtKm(last)}). Se o painel foi trocado, a oficina registra com explicação.`)
    if (jump && !sure) return setError('Confira o número e marque a confirmação.')
    try { await rpc('add_owner_km', { p_plate: car.plate, p_km: km }) } catch (e) { return setError((e as Error).message) }
    setOpen(false)
    toast('Quilometragem atualizada.')
    await onSaved()
  }
  return (
    <>
      <button className={className} onClick={() => { setText(''); setSure(false); setError(''); setOpen(true) }}><Gauge size={20} />Atualizar quilometragem</button>
      {open && (
        <Sheet title="Atualizar quilometragem" onClose={() => setOpen(false)}>
          {error && <Alert>{error}</Alert>}
          <Field label="Km do painel hoje" hint={last != null ? `Atual: ${fmtKm(last)}.` : undefined}>
            <input inputMode="numeric" autoFocus value={text} placeholder="Ex.: 48.250" onChange={(e) => { setText(maskKm(e.target.value)); setSure(false); setError('') }} />
          </Field>
          {jump && <label className="check"><input type="checkbox" checked={sure} onChange={(e) => setSure(e.target.checked)} /><span>São {fmtKm(km - last!)} a mais que a atual. Conferi o painel e o número está certo.</span></label>}
          <p className="mut small">Aparece com o selo “Adicionado pelo proprietário”. O registro da oficina, no próximo serviço, passa a valer.</p>
          <Action className="btn primary block" onRun={save}>Salvar</Action>
        </Sheet>
      )}
    </>
  )
}
