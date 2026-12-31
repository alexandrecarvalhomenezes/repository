import { useState, type FormEvent } from 'react'
import { useAuth } from '../auth'
import { digits, maskPhone, validPhone } from '../lib/br'
import { supabase } from '../lib/supabase'
import { Alert, Field } from '../ui'

export default function MeusDados() {
  const { profile, session, refreshProfile } = useAuth()
  const [name, setName] = useState(profile?.full_name ?? '')
  const [phone, setPhone] = useState(maskPhone(profile?.phone ?? ''))
  const [optIn, setOptIn] = useState(profile?.whatsapp_opt_in ?? false)
  const [msg, setMsg] = useState<{ kind: 'ok' | 'bad'; text: string } | null>(null)
  const [busy, setBusy] = useState(false)

  async function submit(e: FormEvent) {
    e.preventDefault()
    if (name.trim().length < 3) return setMsg({ kind: 'bad', text: 'Informe seu nome.' })
    if ((phone || optIn || profile?.kind === 'shop') && !validPhone(phone)) return setMsg({ kind: 'bad', text: 'Informe o celular com DDD.' })
    setBusy(true)
    const { error } = await supabase
      .from('profiles')
      .update({ full_name: name.trim(), phone: digits(phone) || null, whatsapp: optIn ? digits(phone) : null, whatsapp_opt_in: optIn })
      .eq('id', session!.user.id)
    setBusy(false)
    if (error) return setMsg({ kind: 'bad', text: 'Não foi possível salvar. Tente de novo.' })
    await refreshProfile()
    setMsg({ kind: 'ok', text: 'Dados salvos.' })
  }

  return (
    <form className="card" onSubmit={submit} noValidate>
      <h2>Meus dados</h2>
      {msg && <Alert kind={msg.kind}>{msg.text}</Alert>}
      <Field label="Nome">
        <input autoComplete="name" value={name} onChange={(e) => setName(e.target.value)} />
      </Field>
      <Field label={profile?.kind === 'shop' ? 'Celular com DDD' : 'Celular com DDD (opcional)'}>
        <input type="tel" inputMode="tel" value={phone} onChange={(e) => setPhone(maskPhone(e.target.value))} />
      </Field>
      <Field label="E-mail" hint="Para trocar o e-mail, fale com o suporte.">
        <input value={session?.user.email ?? ''} disabled />
      </Field>
      <label className="check">
        <input type="checkbox" checked={optIn} onChange={(e) => setOptIn(e.target.checked)} />
        <span>Quero receber lembretes e avisos pelo WhatsApp neste número.</span>
      </label>
      <button className="btn primary block" disabled={busy}>{busy ? 'Salvando…' : 'Salvar'}</button>
    </form>
  )
}
