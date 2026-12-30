import { useCallback, useEffect, useState, type FormEvent } from 'react'
import { useAuth } from '../auth'
import { UFS, digits, lookupCep, maskCep, maskCnpj, maskPhone, validCnpj, validPhone } from '../lib/br'
import { supabase, type Shop } from '../lib/supabase'
import { Alert, Field, Spinner } from '../ui'
import OficinaCarros from './OficinaCarros'
import Shell from './Shell'

export const SPECIALTIES = ['Mecânica', 'Estética automotiva', 'Funilaria e pintura', 'Vidros', 'Elétrica', 'Pneus e rodas', 'Acessórios']

const STATUS: Record<Shop['status'], { label: string; kind: 'wait' | 'ok' | 'bad'; text: string }> = {
  em_analise: { label: 'Em análise', kind: 'wait', text: 'Nossa equipe está conferindo o CNPJ. Quando aprovar, você já pode lançar serviços.' },
  aprovada: { label: 'Aprovada', kind: 'ok', text: 'A empresa aparece nas buscas e no ranking.' },
  suspensa: { label: 'Suspensa', kind: 'bad', text: 'O perfil está fora das buscas. Fale com o suporte para entender o motivo.' },
}

export default function Oficina() {
  const { session } = useAuth()
  const [shop, setShop] = useState<Shop | null>(null)
  const [loading, setLoading] = useState(true)
  const [editing, setEditing] = useState(false)

  const load = useCallback(async () => {
    const { data } = await supabase.rpc('my_shop')   // my own shop row, with the private columns
    setShop((data as Shop[] | null)?.[0] ?? null)
    setLoading(false)
  }, [session])

  useEffect(() => { load() }, [load])

  if (loading) return <Shell><Spinner /></Shell>

  if (!shop || editing) {
    return (
      <Shell>
        <h1>{shop ? 'Editar dados da empresa' : 'Cadastre sua empresa'}</h1>
        {!shop && <p className="mut">Preencha os dados da empresa. O perfil aparece nas buscas depois que a equipe confere o CNPJ.</p>}
        <ShopForm shop={shop} onSaved={async () => { setEditing(false); await load() }} onCancel={shop ? () => setEditing(false) : undefined} />
      </Shell>
    )
  }

  const st = STATUS[shop.status]
  return (
    <Shell>
      <h1>{shop.trade_name}</h1>
      {shop.status === 'aprovada' ? <OficinaCarros /> : <div className={`alert ${st.kind}`} role="status"><b>Situação: {st.label}.</b> {st.text}</div>}
      <section className="card">
        <div className="row-between">
          <h2>Dados da empresa</h2>
          <button className="btn ghost sm" onClick={() => setEditing(true)}>Editar</button>
        </div>
        <dl className="kv">
          <dt>Razão social</dt><dd>{shop.legal_name}</dd>
          <dt>CNPJ</dt><dd>{maskCnpj(shop.cnpj)}</dd>
          <dt>Telefone</dt><dd>{maskPhone(shop.phone)}</dd>
          <dt>Email</dt><dd>{shop.email}</dd>
          <dt>Endereço</dt><dd>{shop.street}, {shop.number} · {shop.district} · {shop.city}/{shop.state} · {maskCep(shop.cep)}</dd>
          <dt>Especialidades</dt><dd>{shop.specialties.join(', ') || '—'}</dd>
          {shop.opening_hours && (<><dt>Horário</dt><dd>{shop.opening_hours}</dd></>)}
        </dl>
      </section>
      <section className="card empty">
        <h2>Próximos passos</h2>
        <p className="mut">Em breve: fotos e vídeo da empresa, agenda e chat com clientes.</p>
      </section>
    </Shell>
  )
}

type Form = Omit<Shop, 'id' | 'account_id' | 'status' | 'state_registration' | 'opening_hours'> & { state_registration: string; opening_hours: string }

function ShopForm({ shop, onSaved, onCancel }: { shop: Shop | null; onSaved: () => void; onCancel?: () => void }) {
  const { session, profile } = useAuth()
  const [f, setF] = useState<Form>({
    legal_name: shop?.legal_name ?? '',
    trade_name: shop?.trade_name ?? '',
    cnpj: maskCnpj(shop?.cnpj ?? ''),
    state_registration: shop?.state_registration ?? '',
    phone: maskPhone(shop?.phone ?? profile?.phone ?? ''),
    email: shop?.email ?? session?.user.email ?? '',
    cep: maskCep(shop?.cep ?? ''),
    street: shop?.street ?? '',
    number: shop?.number ?? '',
    district: shop?.district ?? '',
    city: shop?.city ?? '',
    state: shop?.state ?? '',
    specialties: shop?.specialties ?? [],
    opening_hours: shop?.opening_hours ?? '',
  })
  const [errors, setErrors] = useState<Record<string, string>>({})
  const [error, setError] = useState('')
  const [busy, setBusy] = useState(false)
  const [cepBusy, setCepBusy] = useState(false)
  const set = <K extends keyof Form>(k: K, v: Form[K]) => setF((p) => ({ ...p, [k]: v }))

  async function onCep(v: string) {
    const masked = maskCep(v)
    set('cep', masked)
    if (digits(masked).length === 8) {
      setCepBusy(true)
      const r = await lookupCep(masked)
      setCepBusy(false)
      if (r) setF((p) => ({ ...p, street: r.street || p.street, district: r.district || p.district, city: r.city, state: r.state }))
      else setErrors((e) => ({ ...e, cep: 'CEP não encontrado. Preencha o endereço à mão.' }))
    }
  }

  function toggle(s: string) {
    set('specialties', f.specialties.includes(s) ? f.specialties.filter((x) => x !== s) : [...f.specialties, s])
  }

  function validate() {
    const e: Record<string, string> = {}
    if (f.legal_name.trim().length < 3) e.legal_name = 'Informe a razão social.'
    if (f.trade_name.trim().length < 2) e.trade_name = 'Informe o nome fantasia.'
    if (!validCnpj(f.cnpj)) e.cnpj = 'CNPJ inválido. Confira os números.'
    if (!validPhone(f.phone)) e.phone = 'Informe o telefone com DDD.'
    if (!/^\S+@\S+\.\S+$/.test(f.email.trim())) e.email = 'Email inválido.'
    if (digits(f.cep).length !== 8) e.cep = 'CEP com 8 números.'
    if (!f.street.trim()) e.street = 'Informe a rua.'
    if (!f.number.trim()) e.number = 'Informe o número.'
    if (!f.district.trim()) e.district = 'Informe o bairro.'
    if (!f.city.trim()) e.city = 'Informe a cidade.'
    if (!UFS.includes(f.state)) e.state = 'Escolha o estado.'
    if (f.specialties.length === 0) e.specialties = 'Escolha pelo menos uma especialidade.'
    setErrors(e)
    return Object.keys(e).length === 0
  }

  async function submit(ev: FormEvent) {
    ev.preventDefault()
    setError('')
    if (!validate()) {
      setError('Confira os campos marcados.')
      return
    }
    setBusy(true)
    const row = {
      legal_name: f.legal_name.trim(),
      trade_name: f.trade_name.trim(),
      cnpj: digits(f.cnpj),
      state_registration: f.state_registration.trim() || null,
      phone: digits(f.phone),
      email: f.email.trim(),
      cep: digits(f.cep),
      street: f.street.trim(),
      number: f.number.trim(),
      district: f.district.trim(),
      city: f.city.trim(),
      state: f.state,
      specialties: f.specialties,
      opening_hours: f.opening_hours.trim() || null,
    }
    const { error } = shop
      ? await supabase.from('shops').update(row).eq('id', shop.id)
      : await supabase.from('shops').insert({ ...row, account_id: session!.user.id })
    setBusy(false)
    if (error) {
      if (error.code === '23505') return setError('Este CNPJ já está cadastrado. Se a empresa é sua, fale com o suporte.')
      return setError(error.message.includes('Só') ? error.message : 'Não foi possível salvar. Tente de novo.')
    }
    onSaved()
  }

  return (
    <form className="card" onSubmit={submit} noValidate>
      {error && <Alert>{error}</Alert>}
      <h2>Empresa</h2>
      <div className="grid2">
        <Field label="Nome fantasia" hint="Como os clientes conhecem a empresa." error={errors.trade_name}>
          <input value={f.trade_name} onChange={(e) => set('trade_name', e.target.value)} />
        </Field>
        <Field label="Razão social" error={errors.legal_name}>
          <input value={f.legal_name} onChange={(e) => set('legal_name', e.target.value)} />
        </Field>
        <Field label="CNPJ" error={errors.cnpj}>
          <input inputMode="numeric" value={f.cnpj} onChange={(e) => set('cnpj', maskCnpj(e.target.value))} placeholder="00.000.000/0000-00" disabled={!!shop} />
        </Field>
        <Field label="Inscrição estadual (opcional)">
          <input value={f.state_registration} onChange={(e) => set('state_registration', e.target.value)} />
        </Field>
        <Field label="Telefone ou WhatsApp" error={errors.phone}>
          <input type="tel" inputMode="tel" value={f.phone} onChange={(e) => set('phone', maskPhone(e.target.value))} />
        </Field>
        <Field label="Email da empresa" error={errors.email}>
          <input type="email" inputMode="email" value={f.email} onChange={(e) => set('email', e.target.value)} />
        </Field>
      </div>

      <h2>Endereço</h2>
      <div className="grid2">
        <Field label="CEP" hint={cepBusy ? 'Buscando endereço…' : 'Preenchemos a rua e a cidade pelo CEP.'} error={errors.cep}>
          <input inputMode="numeric" value={f.cep} onChange={(e) => { setErrors((x) => ({ ...x, cep: '' })); onCep(e.target.value) }} placeholder="00000-000" />
        </Field>
        <Field label="Rua" error={errors.street}>
          <input value={f.street} onChange={(e) => set('street', e.target.value)} />
        </Field>
        <Field label="Número" error={errors.number}>
          <input value={f.number} onChange={(e) => set('number', e.target.value)} />
        </Field>
        <Field label="Bairro" error={errors.district}>
          <input value={f.district} onChange={(e) => set('district', e.target.value)} />
        </Field>
        <Field label="Cidade" error={errors.city}>
          <input value={f.city} onChange={(e) => set('city', e.target.value)} />
        </Field>
        <Field label="Estado" error={errors.state}>
          <select value={f.state} onChange={(e) => set('state', e.target.value)}>
            <option value="">Escolha</option>
            {UFS.map((u) => <option key={u}>{u}</option>)}
          </select>
        </Field>
      </div>

      <h2>Serviços</h2>
      <div className={errors.specialties ? 'tags has-error' : 'tags'} role="group" aria-label="Especialidades">
        {SPECIALTIES.map((s) => (
          <button type="button" key={s} className={f.specialties.includes(s) ? 'tag on' : 'tag'} aria-pressed={f.specialties.includes(s)} onClick={() => toggle(s)}>{s}</button>
        ))}
      </div>
      {errors.specialties && <span className="err">{errors.specialties}</span>}
      <Field label="Horário de funcionamento (opcional)" hint="Ex.: seg a sex 8h–18h, sáb 8h–12h">
        <input value={f.opening_hours} onChange={(e) => set('opening_hours', e.target.value)} />
      </Field>

      <div className="actions">
        {onCancel && <button type="button" className="btn ghost" onClick={onCancel}>Cancelar</button>}
        <button className="btn primary" disabled={busy}>{busy ? 'Salvando…' : shop ? 'Salvar alterações' : 'Enviar para análise'}</button>
      </div>
    </form>
  )
}
