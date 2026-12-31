import { useState, type FormEvent } from 'react'
import { Link, useNavigate } from 'react-router-dom'
import { authMessage, supabase } from '../lib/supabase'
import { Alert, AuthShell, Field } from '../ui'
import Google from './Google'

export default function Entrar() {
  const nav = useNavigate()
  const [email, setEmail] = useState('')
  const [password, setPassword] = useState('')
  const [error, setError] = useState('')
  const [busy, setBusy] = useState(false)

  async function submit(e: FormEvent) {
    e.preventDefault()
    setError('')
    setBusy(true)
    const { error } = await supabase.auth.signInWithPassword({ email: email.trim(), password })
    setBusy(false)
    if (error) return setError(authMessage(error.message))
    nav('/', { replace: true })
  }

  return (
    <AuthShell
      title="Entrar"
      subtitle="O histórico do seu carro na sua mão."
      footer={<>Ainda não tem conta? <Link to="/criar-conta">Criar conta</Link></>}
    >
      <form onSubmit={submit} noValidate>
        {error && <Alert>{error}</Alert>}
        <Field label="E-mail">
          <input type="email" autoComplete="email" inputMode="email" value={email} onChange={(e) => setEmail(e.target.value)} required />
        </Field>
        <Field label="Senha">
          <input type="password" autoComplete="current-password" value={password} onChange={(e) => setPassword(e.target.value)} required />
        </Field>
        <button className="btn primary block" disabled={busy || !email || !password}>{busy ? 'Entrando…' : 'Entrar'}</button>
        <Google />
        <p className="center-text"><Link to="/esqueci-senha">Esqueci minha senha</Link></p>
      </form>
    </AuthShell>
  )
}
