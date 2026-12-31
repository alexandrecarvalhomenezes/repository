import { useState, type FormEvent } from 'react'
import { Link } from 'react-router-dom'
import { useAuth } from '../auth'
import { authMessage, supabase } from '../lib/supabase'
import { Alert, AuthShell, Field } from '../ui'

export function EsqueciSenha() {
  const [email, setEmail] = useState('')
  const [sent, setSent] = useState(false)
  const [error, setError] = useState('')
  const [busy, setBusy] = useState(false)

  async function submit(e: FormEvent) {
    e.preventDefault()
    setError('')
    setBusy(true)
    const { error } = await supabase.auth.resetPasswordForEmail(email.trim(), { redirectTo: `${window.location.origin}/nova-senha` })
    setBusy(false)
    if (error) return setError(authMessage(error.message))
    setSent(true)
  }

  return (
    <AuthShell title="Recuperar senha" footer={<Link to="/entrar">Voltar para entrar</Link>}>
      {sent ? (
        <p>Se existir uma conta com <b>{email.trim()}</b>, você vai receber um link para criar uma senha nova.</p>
      ) : (
        <form onSubmit={submit} noValidate>
          <p className="mut">Informe o e-mail da sua conta. Enviaremos um link para criar uma senha nova.</p>
          {error && <Alert>{error}</Alert>}
          <Field label="E-mail">
            <input type="email" inputMode="email" autoComplete="email" value={email} onChange={(e) => setEmail(e.target.value)} />
          </Field>
          <button className="btn primary block" disabled={busy || !email}>{busy ? 'Enviando…' : 'Enviar link'}</button>
        </form>
      )}
    </AuthShell>
  )
}

export function NovaSenha() {
  const { session } = useAuth()
  const [password, setPassword] = useState('')
  const [error, setError] = useState('')
  const [busy, setBusy] = useState(false)

  async function submit(e: FormEvent) {
    e.preventDefault()
    if (password.length < 8) return setError('Use pelo menos 8 caracteres.')
    setError('')
    setBusy(true)
    const { error } = await supabase.auth.updateUser({ password })
    setBusy(false)
    if (error) return setError(authMessage(error.message))
    window.location.replace('/')
  }

  if (!session) {
    return (
      <AuthShell title="Link expirado" footer={<Link to="/esqueci-senha">Pedir um link novo</Link>}>
        <p className="mut">Este link de recuperação não é mais válido. Peça um novo.</p>
      </AuthShell>
    )
  }

  return (
    <AuthShell title="Criar senha nova">
      <form onSubmit={submit} noValidate>
        {error && <Alert>{error}</Alert>}
        <Field label="Senha nova" hint="Pelo menos 8 caracteres.">
          <input type="password" autoComplete="new-password" value={password} onChange={(e) => setPassword(e.target.value)} />
        </Field>
        <button className="btn primary block" disabled={busy || !password}>{busy ? 'Salvando…' : 'Salvar senha'}</button>
      </form>
    </AuthShell>
  )
}
