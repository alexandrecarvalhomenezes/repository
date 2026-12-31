import { useState, type FormEvent } from 'react'
import { Link, useNavigate } from 'react-router-dom'
import { useAuth } from '../auth'
import { normalizePlate, validPlate } from '../lib/br'
import { fmtKm, maskKm } from '../lib/services'
import { confirmKm } from './AtualizarKm'
import { rpc, supabase } from '../lib/supabase'
import Shell from '../pages/Shell'
import { Alert, Field, Plate, PlateTag, Steps, Success } from '../ui'
import CarImage from '../CarImage'
import { VehiclePicker, type Picked } from '../VehiclePicker'

const STEPS = ['Placa', 'Confirmar', 'Pronto']

export default function NovoVeiculo() {
  const { session } = useAuth()
  const nav = useNavigate()
  const [step, setStep] = useState(0)
  const [f, setF] = useState({ plate: '', version: '', model_year: '', color: '', km: '' })
  const [v, setV] = useState<Picked>({ type: 'carro', brand: '', model: '' })
  const [errors, setErrors] = useState<Record<string, string>>({})
  const [error, setError] = useState('')
  const [taken, setTaken] = useState(false)
  const [kmError, setKmError] = useState('')
  const [busy, setBusy] = useState(false)
  const set = (k: keyof typeof f, val: string) => { setF((p) => ({ ...p, [k]: val })); setErrors({}) }
  const plate = normalizePlate(f.plate)
  const year = new Date().getFullYear()

  function next(e: FormEvent) {
    e.preventDefault()
    if (!validPlate(plate)) return setErrors({ plate: 'Placa inválida. Ex.: ABC1D34 ou ABC1234.' })
    setTaken(false)
    setStep(1)
  }

  async function save(e: FormEvent) {
    e.preventDefault()
    const er: Record<string, string> = {}
    if (!v.brand.trim()) er.brand = 'Informe a marca.'
    if (!v.model.trim()) er.model = 'Informe o modelo.'
    const y = Number(f.model_year)
    if (f.model_year && (!Number.isInteger(y) || y < 1950 || y > year + 1)) er.model_year = 'Ano inválido.'
    const km = Number(f.km.replace(/\D/g, ''))
    if (km > 2000000) er.km = 'Confira a quilometragem.'
    setErrors(er)
    if (Object.keys(er).length) return
    if (km && !(await confirmKm(km))) return
    setBusy(true)
    setError('')
    const { error } = await supabase.from('vehicles').insert({
      plate, owner_id: session!.user.id, vehicle_type: v.type, brand: v.brand.trim(), model: v.model.trim(),
      version: f.version.trim() || null, model_year: f.model_year ? y : null, color: f.color.trim() || null, lookup_source: 'manual',
    })
    if (!error && km) await rpc('add_owner_km', { p_plate: plate, p_km: km }).catch(() => setKmError(`Não conseguimos salvar ${fmtKm(km)}. Atualize a quilometragem na tela do carro.`))
    setBusy(false)
    if (error) {
      if (error.code === '23505' || error.code === '42501') return setTaken(true)
      return setError('Não foi possível cadastrar. O que você digitou continua aqui; tente de novo.')
    }
    localStorage.setItem('omm-car', plate)
    rpc('start_maintenance', { p_plate: plate }).catch(() => {})   // tried again on the home screen
    setStep(2)
  }

  if (taken) {
    return (
      <Shell title="Placa já cadastrada" back="/">
        <Plate>{plate}</Plate>
        <Alert kind="wait" title="Esta placa já está no app">Cada placa tem um único dono ativo. O histórico passa para você pela transferência.</Alert>
        <section className="card">
          <h2>Como receber o carro</h2>
          <p><b>Comprou de alguém?</b> Peça ao antigo dono para abrir o carro no app, tocar em “Transferir veículo”, informar o seu contato e anexar o CRLV atualizado.</p>
          <p><b>Uma oficina atendeu o carro?</b> Ela enviou um link pelo WhatsApp. Abra o link para receber o carro com o serviço.</p>
        </section>
        <div className="foot"><button className="btn ghost block" onClick={() => { setTaken(false); setStep(0) }}>Digitar outra placa</button></div>
      </Shell>
    )
  }
  return (
    <Shell title="Adicionar veículo">
      <Steps now={step} names={STEPS} />
      {step === 0 && (
        <form onSubmit={next} noValidate>
          <h1 className="center-text">Digite a placa do veículo</h1>
          <label className="plate-big"><i>BRASIL</i>
            <input aria-label="Placa" value={f.plate} onChange={(e) => set('plate', normalizePlate(e.target.value))} placeholder="ABC1D34" autoCapitalize="characters" autoComplete="off" autoFocus />
          </label>
          {errors.plate && <Alert>{errors.plate}</Alert>}
          <p className="mut small center-text">Vale a placa Mercosul e a antiga, sem hífen. Carro, moto, van, caminhão ou ônibus.</p>
          <div className="foot"><button className="btn primary block">Continuar</button></div>
        </form>
      )}
      {step === 1 && (
        <form onSubmit={save} noValidate>
          <Plate>{plate}</Plate>
          {v.model.trim() && <CarImage car={{ vehicle_type: v.type, brand: v.brand, model: v.model, model_year: Number(f.model_year) > 1949 ? Number(f.model_year) : null, color: f.color }} />}
          <section className="card">
            <h2>Dados do veículo</h2>
            {error && <Alert>{error}</Alert>}
            <div className="grid2">
              <VehiclePicker value={v} onChange={(x) => { setV(x); setErrors({}) }} errors={errors} />
              <Field label="Versão (opcional)"><input value={f.version} onChange={(e) => set('version', e.target.value)} placeholder="Ex.: EXL 2.0" /></Field>
              <Field label="Ano do modelo (opcional)" error={errors.model_year}><input inputMode="numeric" value={f.model_year} onChange={(e) => set('model_year', e.target.value.replace(/\D/g, '').slice(0, 4))} /></Field>
              <Field label="Cor (opcional)"><input value={f.color} onChange={(e) => set('color', e.target.value)} /></Field>
              <Field label="Km do painel (opcional)" error={errors.km}><input inputMode="numeric" value={f.km} onChange={(e) => set('km', maskKm(e.target.value))} placeholder="Ex.: 48.250" /></Field>
            </div>
            <p className="mut small">A km que você informa aparece com o selo “Adicionado pelo proprietário” e não pode ser apagada depois. Confira o painel antes de digitar.</p>
          </section>
          <div className="foot two">
            <button type="button" className="btn ghost" onClick={() => setStep(0)}>Trocar placa</button>
            <button className="btn primary" disabled={busy}>{busy ? 'Salvando…' : 'Confirmar veículo'}</button>
          </div>
        </form>
      )}
      {step === 2 && (
        <>
          <CarImage car={{ vehicle_type: v.type, brand: v.brand, model: v.model, model_year: Number(f.model_year) || null, color: f.color }} />
          <Success title="Veículo cadastrado!">{v.brand} {v.model} <PlateTag>{plate}</PlateTag> já está na sua garagem.</Success>
          {kmError && <Alert kind="wait">{kmError}</Alert>}
          <div className="foot">
            <button className="btn primary block" onClick={() => nav('/', { replace: true })}>Ir para o início</button>
            <Link className="btn ghost block" to="/oficinas">Buscar oficinas</Link>
          </div>
        </>
      )}
    </Shell>
  )
}
