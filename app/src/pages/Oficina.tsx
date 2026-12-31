import { useState, type FormEvent } from 'react'
import { useNavigate } from 'react-router-dom'
import { useAuth } from '../auth'
import { UFS, digits, lookupCep, maskCep, maskCnpj, maskPhone, validCnpj, validPhone } from '../lib/br'
import { supabase, type Shop } from '../lib/supabase'
import type { Point } from '../lib/geo'
import PontoNoMapa from '../shop/PontoNoMapa'
import { ServingPicker, servingErrors, servingRow, type Serving } from '../Brands'
import { Alert, Field, toast } from '../ui'
import Shell from './Shell'

export const SPECIALTIES = ['Mecânica', 'Estética automotiva', 'Funilaria e pintura', 'Vidros', 'Elétrica', 'Pneus e rodas', 'Acessórios']

/** Company registration (first access) and company data. */
export default function Oficina() {
  const { shop, refreshShop } = useAuth()
  const nav = useNavigate()
  return (
    <Shell title={shop ? 'Dados da empresa' : undefined}>
      {!shop && <><h1>Cadastre sua empresa</h1><p className="mut">O perfil aparece nas buscas depois que a equipe confere o CNPJ.</p></>}
      <ShopForm shop={shop} onSaved={async () => { await refreshShop(); if (shop) { toast('Dados salvos.'); nav(-1) } }} />
    </Shell>
  )
}

type Form = Pick<Shop, 'legal_name' | 'trade_name' | 'cnpj' | 'phone' | 'email' | 'cep' | 'street' | 'number' | 'district' | 'city' | 'state' | 'specialties'> & Serving & { state_registration: string }

function ShopForm({ shop, onSaved }: { shop: Shop | null; onSaved: () => Promise<void> }) {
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
    vehicle_types: shop?.vehicle_types ?? [],
    brands: shop?.brands ?? [],
    allBrands: shop ? !shop.brands.length : null,
  })
  const [point, setPoint] = useState<Point | null>(shop?.lat != null && shop.lng != null ? { lat: shop.lat, lng: shop.lng } : null)
  const [errors, setErrors] = useState<Record<string, string>>({})
  const [error, setError] = useState('')
  const [busy, setBusy] = useState(false)
  const [cepBusy, setCepBusy] = useState(false)
  const set = <K extends keyof Form>(k: K, v: Form[K]) => { setF((p) => ({ ...p, [k]: v })); setErrors((e) => ({ ...e, [k]: '' })) }

  async function onCep(v: string) {
    const masked = maskCep(v)
    set('cep', masked)
    if (digits(masked).length === 8) {
      setCepBusy(true)
      const r = await lookupCep(masked)
      setCepBusy(false)
      if (r) {
        setF((p) => ({ ...p, street: r.street || p.street, district: r.district || p.district, city: r.city, state: r.state }))
        setErrors((e) => ({ ...e, street: r.street ? '' : e.street, district: r.district ? '' : e.district, city: '', state: '' }))
      } else setErrors((e) => ({ ...e, cep: 'CEP não encontrado. Preencha o endereço à mão.' }))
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
    if (!/^\S+@\S+\.\S+$/.test(f.email.trim())) e.email = 'E-mail inválido.'
    if (digits(f.cep).length !== 8) e.cep = 'CEP com 8 números.'
    if (!f.street.trim()) e.street = 'Informe a rua.'
    if (!f.number.trim()) e.number = 'Informe o número.'
    if (!f.district.trim()) e.district = 'Informe o bairro.'
    if (!f.city.trim()) e.city = 'Informe a cidade.'
    if (!UFS.includes(f.state)) e.state = 'Escolha o estado.'
    if (!point) e.point = 'Confirme o ponto da empresa no mapa.'
    if (f.specialties.length === 0) e.specialties = 'Escolha pelo menos uma especialidade.'
    Object.assign(e, servingErrors(f))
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
      lat: point!.lat,
      lng: point!.lng,
      ...servingRow(f),
    }
    const { error } = shop
      ? await supabase.from('shops').update(row).eq('id', shop.id)
      : await supabase.from('shops').insert({ ...row, account_id: session!.user.id })
    setBusy(false)
    if (error) {
      window.scrollTo(0, 0)
      if (error.code === '23505') return setError('Este CNPJ já está cadastrado. Se a empresa é sua, fale com o suporte.')
      return setError(error.message.includes('Só') ? error.message : 'Não foi possível salvar. Tente de novo.')
    }
    await onSaved()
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
        <Field label="E-mail da empresa" error={errors.email}>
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

      <h2>Ponto no mapa</h2>
      <PontoNoMapa address={f} value={point} onChange={setPoint} error={errors.point} />

      <h2>Serviços</h2>
      <div className={errors.specialties ? 'tags has-error' : 'tags'} role="group" aria-label="Especialidades">
        {SPECIALTIES.map((s) => (
          <button type="button" key={s} className={f.specialties.includes(s) ? 'tag on' : 'tag'} aria-pressed={f.specialties.includes(s)} onClick={() => toggle(s)}>{s}</button>
        ))}
      </div>
      {errors.specialties && <span className="err">{errors.specialties}</span>}
      <ServingPicker value={f} errors={errors} onChange={(v) => { setF((p) => ({ ...p, ...v })); setErrors((e) => ({ ...e, vehicle_types: '', brands: '' })) }} />

      <div className="actions">
        <button className="btn primary block" disabled={busy}>{busy ? 'Salvando…' : shop ? 'Salvar alterações' : 'Enviar para análise'}</button>
      </div>
    </form>
  )
}
