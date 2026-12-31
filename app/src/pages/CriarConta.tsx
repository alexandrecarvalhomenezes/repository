import { useState, type FormEvent } from 'react'
import { Link, useSearchParams } from 'react-router-dom'
import { maskPhone, validPhone } from '../lib/br'
import { authMessage, supabase } from '../lib/supabase'
import { Escolhas, type Choices } from '../shared/Escolhas'
import { Alert, AuthShell, Field } from '../ui'
import Google from './Google'

type Kind = 'owner' | 'shop'

export default function CriarConta() {
  const [params] = useSearchParams()
  const [kind, setKind] = useState<Kind>(params.get('tipo') === 'oficina' ? 'shop' : 'owner')
  const [name, setName] = useState('')
  const [phone, setPhone] = useState('')
  const [email, setEmail] = useState('')
  const [password, setPassword] = useState('')
  const [choices, setChoices] = useState<Choices>({ wants_quote: null, wants_tracking: null })
  const [accept, setAccept] = useState(false)
  const [errors, setErrors] = useState<Record<string, string>>({})
  const [error, setError] = useState('')
  const [busy, setBusy] = useState(false)
  const [sentTo, setSentTo] = useState('')

  function validate() {
    const e: Record<string, string> = {}
    if (name.trim().length < 3) e.name = kind === 'shop' ? 'Informe o nome do responsável.' : 'Informe seu nome.'
    if (kind === 'shop' && !validPhone(phone)) e.phone = 'Informe o telefone com DDD.'
    if (!/^\S+@\S+\.\S+$/.test(email.trim())) e.email = 'E-mail inválido.'
    if (password.length < 8) e.password = 'Use pelo menos 8 caracteres.'
    if (kind === 'owner' && choices.wants_quote === null) e.wants_quote = 'Escolha uma opção.'
    if (kind === 'owner' && choices.wants_tracking === null) e.wants_tracking = 'Escolha uma opção.'
    if (!accept) e.accept = 'Para criar a conta, aceite os termos.'
    setErrors(e)
    return Object.keys(e).length === 0
  }

  async function submit(ev: FormEvent) {
    ev.preventDefault()
    setError('')
    if (!validate()) return
    setBusy(true)
    const { error } = await supabase.auth.signUp({
      email: email.trim(),
      password,
      options: {
        emailRedirectTo: window.location.origin,
        data: { kind, full_name: name.trim(), ...(kind === 'shop' ? { phone: phone.replace(/\D/g, '') } : choices) },
      },
    })
    setBusy(false)
    if (error) return setError(authMessage(error.message))
    setSentTo(email.trim())
  }

  if (sentTo) {
    return (
      <AuthShell title="Confirme seu e-mail" footer={<Link to="/entrar">Voltar para entrar</Link>}>
        <p>Enviamos um link de confirmação para <b>{sentTo}</b>.</p>
        <p className="mut">Abra o e-mail e toque no link para ativar a conta. Se não encontrar, olhe a pasta de spam ou promoções.</p>
      </AuthShell>
    )
  }

  return (
    <AuthShell title="Criar conta" footer={<>Já tem conta? <Link to="/entrar">Entrar</Link></>}>
      <form onSubmit={submit} noValidate>
        <div className="seg" role="radiogroup" aria-label="Tipo de conta">
          <button type="button" role="radio" aria-checked={kind === 'owner'} className={kind === 'owner' ? 'on' : ''} onClick={() => setKind('owner')}>
            <b>Tenho um carro</b><span>Guardo o histórico e avalio as oficinas</span>
          </button>
          <button type="button" role="radio" aria-checked={kind === 'shop'} className={kind === 'shop' ? 'on' : ''} onClick={() => setKind('shop')}>
            <b>Tenho uma empresa</b><span>Oficina, estética automotiva e outros serviços</span>
          </button>
        </div>
        {error && <Alert>{error}</Alert>}
        <Field label={kind === 'shop' ? 'Nome do responsável' : 'Seu nome'} error={errors.name}>
          <input autoComplete="name" value={name} onChange={(e) => setName(e.target.value)} />
        </Field>
        {kind === 'shop' && <Field label="Celular com DDD" hint="Usamos para avisos importantes. Nada de spam." error={errors.phone}>
          <input type="tel" inputMode="tel" autoComplete="tel" value={phone} onChange={(e) => setPhone(maskPhone(e.target.value))} placeholder="(11) 91234-5678" />
        </Field>}
        <Field label="E-mail" error={errors.email}>
          <input type="email" inputMode="email" autoComplete="email" value={email} onChange={(e) => setEmail(e.target.value)} />
        </Field>
        <Field label="Senha" hint="Pelo menos 8 caracteres." error={errors.password}>
          <input type="password" autoComplete="new-password" value={password} onChange={(e) => setPassword(e.target.value)} />
        </Field>
        {kind === 'owner' && <><h2>Como você quer ser atendido?</h2><Escolhas value={choices} onChange={setChoices} errors={errors} /><p className="mut small">Você pode mudar depois no seu perfil.</p></>}
        <label className={errors.accept ? 'check has-error' : 'check'}>
          <input type="checkbox" checked={accept} onChange={(e) => setAccept(e.target.checked)} />
          <span>Li e aceito os termos de uso e a política de privacidade.</span>
        </label>
        {errors.accept && <span className="err">{errors.accept}</span>}
        <button className="btn primary block" disabled={busy}>{busy ? 'Criando conta…' : 'Criar conta'}</button>
        {kind === 'owner' && <Google />}
        {kind === 'shop' && <p className="mut small">Depois de confirmar o e-mail, você cadastra os dados da empresa. O perfil aparece nas buscas quando a equipe confere o CNPJ.</p>}
      </form>
    </AuthShell>
  )
}
