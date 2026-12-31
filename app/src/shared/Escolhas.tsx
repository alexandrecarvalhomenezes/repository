import { useState } from 'react'
import { useAuth } from '../auth'
import { rows, supabase } from '../lib/supabase'
import { Action, toast } from '../ui'

export type Choices = { wants_quote: boolean | null; wants_tracking: boolean | null }

const QUESTIONS = [
  ['wants_quote', 'Orçamento antes do serviço', ['Quero no app', 'Recebo e aprovo item por item'], ['Aprovo pessoalmente', 'A oficina só registra o serviço']],
  ['wants_tracking', 'Andamento do serviço', ['Quero acompanhar', 'Recebo um aviso a cada etapa'], ['Não preciso', 'Só aviso quando ficar pronto']],
] as const

/** How the customer wants to be served. No answer comes marked. */
export function Escolhas({ value, onChange, errors = {} }: { value: Choices; onChange: (v: Choices) => void; errors?: Record<string, string> }) {
  return QUESTIONS.map(([key, title, yes, no]) => (
    <div className={errors[key] && value[key] === null ? 'field has-error' : 'field'} key={key}>
      <span className="label">{title}</span>
      <div className="seg" role="radiogroup" aria-label={title}>
        {([[true, yes], [false, no]] as const).map(([v, [t, d]]) => (
          <button type="button" role="radio" key={t} aria-checked={value[key] === v} className={value[key] === v ? 'on' : ''} onClick={() => onChange({ ...value, [key]: v })}><b>{t}</b><span>{d}</span></button>
        ))}
      </div>
      {errors[key] && value[key] === null && <span className="err" role="alert">{errors[key]}</span>}
    </div>
  ))
}

/** Saves the answers of an account that already exists. */
export function EscolhasForm() {
  const { profile, session, refreshProfile } = useAuth()
  const [v, setV] = useState<Choices>({ wants_quote: profile?.wants_quote ?? null, wants_tracking: profile?.wants_tracking ?? null })
  const same = v.wants_quote === profile?.wants_quote && v.wants_tracking === profile?.wants_tracking
  async function save() {
    await rows(supabase.from('profiles').update(v).eq('id', session!.user.id))
    toast('Escolhas salvas.')
    await refreshProfile()
  }
  return (
    <section className="card">
      <h2>Como você quer ser atendido?</h2>
      <Escolhas value={v} onChange={setV} />
      <p className="mut small">Vale para todas as oficinas. Você pode mudar quando quiser em Perfil, Notificações.</p>
      <Action className="btn primary block" disabled={same || v.wants_quote === null || v.wants_tracking === null} onRun={save}>Salvar escolhas</Action>
    </section>
  )
}
