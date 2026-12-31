import { Store } from 'lucide-react'
import { useState } from 'react'
import { Link } from 'react-router-dom'
import { useAuth } from '../auth'
import { digits, maskPhone, validPhone } from '../lib/br'
import { rows, supabase, uploadPrivate } from '../lib/supabase'
import Shell from '../pages/Shell'
import { Action, Alert, Field, Success } from '../ui'

export default function Indicar() {
  const { session } = useAuth()
  const [f, setF] = useState({ name: '', phone: '', city: '' })
  const [file, setFile] = useState<File | null>(null)
  const [error, setError] = useState('')
  const [done, setDone] = useState(false)
  async function send() {
    if (f.name.trim().length < 2) return setError('Informe o nome da oficina.')
    if (!validPhone(f.phone)) return setError('Informe o telefone com DDD.')
    if (file && file.size > 10485760) return setError('A foto passa de 10 MB.')
    setError('')
    const photo_path = file ? await uploadPrivate('user-docs', session!.user.id, 'indicacao', file) : null
    await rows(supabase.from('shop_suggestions').insert({ name: f.name.trim(), phone: digits(f.phone), city: f.city.trim() || null, photo_path }))
    setDone(true)
  }
  if (done) return <Shell title="Indicar oficina"><Success title="Obrigado pela indicação!">Nossa equipe entra em contato com a {f.name.trim()}.</Success><div className="foot"><Link className="btn primary block" to="/oficinas">Voltar para as oficinas</Link></div></Shell>
  return (
    <Shell title="Indicar oficina">
      <h1>Conhece uma boa oficina?</h1>
      <p className="mut">Conte para a gente. A equipe convida a oficina para o app.</p>
      {error && <Alert>{error}</Alert>}
      <section className="card">
        <Field label="Nome da oficina"><input value={f.name} maxLength={120} onChange={(e) => setF({ ...f, name: e.target.value })} /></Field>
        <Field label="Telefone ou WhatsApp"><input type="tel" inputMode="tel" value={f.phone} onChange={(e) => setF({ ...f, phone: maskPhone(e.target.value) })} /></Field>
        <Field label="Cidade ou bairro (opcional)"><input value={f.city} maxLength={120} onChange={(e) => setF({ ...f, city: e.target.value })} /></Field>
        <Field label="Foto da fachada (opcional)"><input type="file" accept="image/jpeg,image/png,image/webp" onChange={(e) => setFile(e.target.files?.[0] ?? null)} /></Field>
      </section>
      <div className="foot"><Action className="btn primary block" icon={Store} onRun={send}>Enviar indicação</Action></div>
    </Shell>
  )
}
