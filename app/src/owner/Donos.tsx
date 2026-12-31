import { useState, type FormEvent } from 'react'
import { fmtDate } from '../lib/br'
import { REASONS, rows, supabase, type OwnerRow, type Vehicle } from '../lib/supabase'
import { Field, toast } from '../ui'

export function Donos({ car, owners, onSaved }: { car: Vehicle; owners: OwnerRow[]; onSaved: () => Promise<void> }) {
  const [editing, setEditing] = useState(false)
  const [declared, setDeclared] = useState(car.previous_owners_declared?.toString() ?? '')
  async function save(e: FormEvent) {
    e.preventDefault()
    try {
      await rows(supabase.from('vehicles').update({ previous_owners_declared: declared === '' ? null : Math.min(30, Number(declared)) }).eq('plate', car.plate))
      setEditing(false)
      await onSaved()
    } catch (x) { toast((x as Error).message, 'bad') }
  }
  const n = owners.length
  return (
    <section className="card">
      <h2>Donos</h2>
      <p><b>{n} {n === 1 ? 'dono' : 'donos'}</b> desde que o carro entrou no app{car.previous_owners_declared ? <> · mais <b>{car.previous_owners_declared}</b> antes disso, informado pelo dono</> : null}.</p>
      <ol className="owners">
        {owners.map((o) => (
          <li key={o.owner_number} className={o.is_you ? 'you' : ''}>
            <span className="num">{o.owner_number}º dono</span>
            <span className="who-name">{o.is_you ? 'Você' : o.display_name ?? 'Dono anterior'}</span>
            <span className="mut small">{o.ended_at ? `${fmtDate(o.started_at)} a ${fmtDate(o.ended_at)}` : `desde ${fmtDate(o.started_at)}`}{o.end_reason ? ` · ${REASONS[o.end_reason].toLowerCase()}` : ''}</span>
          </li>
        ))}
      </ol>
      {editing ? (
        <form onSubmit={save}>
          <Field label="Quantos donos o carro teve antes do app?" hint="Deixe em branco se não sabe.">
            <input inputMode="numeric" value={declared} onChange={(e) => setDeclared(e.target.value.replace(/\D/g, '').slice(0, 2))} />
          </Field>
          <div className="actions"><button type="button" className="btn ghost sm" onClick={() => setEditing(false)}>Cancelar</button><button className="btn primary sm">Salvar</button></div>
        </form>
      ) : <button className="btn ghost sm" onClick={() => setEditing(true)}>Informar donos anteriores ao app</button>}
    </section>
  )
}
