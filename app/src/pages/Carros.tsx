import { useCallback, useEffect, useState, type FormEvent } from 'react'
import { Link } from 'react-router-dom'
import { useAuth } from '../auth'
import { fmtDate, normalizePlate, showPlate, validPlate } from '../lib/br'
import { REASONS, dbMessage, supabase, type TransferReason, type Vehicle } from '../lib/supabase'
import { Alert, Field, Spinner } from '../ui'

type Incoming = { id: string; plate: string; brand: string; model: string; model_year: number | null; color: string | null; reason: TransferReason; transfer_date: string; from_name: string | null }

export default function Carros() {
  const { session } = useAuth()
  const [cars, setCars] = useState<Vehicle[] | null>(null)
  const [incoming, setIncoming] = useState<Incoming[]>([])
  const [adding, setAdding] = useState(false)
  const [msg, setMsg] = useState<{ kind: 'ok' | 'bad'; text: string } | null>(null)

  const load = useCallback(async () => {
    const [{ data: v }, { data: inc }] = await Promise.all([
      supabase.from('vehicles').select('*').eq('owner_id', session!.user.id).order('created_at'),
      supabase.rpc('my_incoming_transfers'),
    ])
    setCars((v as Vehicle[]) ?? [])
    setIncoming((inc as Incoming[]) ?? [])
  }, [session])

  useEffect(() => { load() }, [load])

  async function answer(id: string, accept: boolean) {
    setMsg(null)
    const { error } = await supabase.rpc(accept ? 'accept_transfer' : 'decline_transfer', { p_id: id })
    if (error) return setMsg({ kind: 'bad', text: dbMessage(error.message) })
    setMsg({ kind: 'ok', text: accept ? 'Pronto! O carro agora está na sua conta, com todo o histórico.' : 'Transferência recusada.' })
    load()
  }

  if (!cars) return <Spinner />

  return (
    <section>
      {msg && <Alert kind={msg.kind}>{msg.text}</Alert>}
      {incoming.map((t) => (
        <div className="card incoming" key={t.id}>
          <p className="eyebrow">Transferência para você</p>
          <h2>{t.brand} {t.model}{t.model_year ? ` ${t.model_year}` : ''} · <span className="plate-tag">{showPlate(t.plate)}</span></h2>
          <p className="mut">
            {t.from_name ?? 'O dono atual'} quer passar este carro para você. Motivo: {REASONS[t.reason].toLowerCase()}, em {fmtDate(t.transfer_date)}.
          </p>
          <p className="small mut">Ao aceitar, o carro e todo o histórico de serviços e quilometragem passam para a sua conta. O antigo dono deixa de ver o carro.</p>
          <div className="actions">
            <button className="btn ghost" onClick={() => answer(t.id, false)}>Recusar</button>
            <button className="btn primary" onClick={() => answer(t.id, true)}>Aceitar o carro</button>
          </div>
        </div>
      ))}

      <div className="row-between">
        <h2>Meus carros</h2>
        {!adding && cars.length > 0 && <button className="btn ghost sm" onClick={() => setAdding(true)}>+ Adicionar carro</button>}
      </div>

      {cars.length === 0 && !adding && (
        <div className="card empty">
          <p>Você ainda não cadastrou nenhum carro.</p>
          <p className="mut small">Cadastre pela placa. As oficinas que você aprovar lançam os serviços, e o histórico fica guardado aqui.</p>
          <button className="btn primary" onClick={() => setAdding(true)}>Cadastrar meu carro</button>
        </div>
      )}

      {adding && <NovoCarro onDone={() => { setAdding(false); load() }} onCancel={() => setAdding(false)} />}

      <div className="cars">
        {cars.map((c) => (
          <Link to={`/carro/${c.plate}`} className="card car" key={c.plate}>
            <span className="plate-tag">{showPlate(c.plate)}</span>
            <b>{c.brand} {c.model}</b>
            <span className="mut small">{[c.version, c.model_year, c.color].filter(Boolean).join(' · ')}</span>
            <span className="small">{c.odometer_km != null ? `${c.odometer_km.toLocaleString('pt-BR')} km` : 'Sem quilometragem registrada'}</span>
          </Link>
        ))}
      </div>
    </section>
  )
}

function NovoCarro({ onDone, onCancel }: { onDone: () => void; onCancel: () => void }) {
  const { session } = useAuth()
  const [f, setF] = useState({ plate: '', brand: '', model: '', version: '', model_year: '', color: '' })
  const [errors, setErrors] = useState<Record<string, string>>({})
  const [error, setError] = useState('')
  const [busy, setBusy] = useState(false)
  const set = (k: keyof typeof f, v: string) => setF((p) => ({ ...p, [k]: v }))
  const year = new Date().getFullYear()

  async function submit(e: FormEvent) {
    e.preventDefault()
    const er: Record<string, string> = {}
    if (!validPlate(f.plate)) er.plate = 'Placa inválida. Ex.: ABC1D23 ou ABC-1234.'
    if (!f.brand.trim()) er.brand = 'Informe a marca.'
    if (!f.model.trim()) er.model = 'Informe o modelo.'
    const y = Number(f.model_year)
    if (f.model_year && (!Number.isInteger(y) || y < 1950 || y > year + 1)) er.model_year = 'Ano inválido.'
    setErrors(er)
    if (Object.keys(er).length) return
    setBusy(true)
    setError('')
    const { error } = await supabase.from('vehicles').insert({
      plate: normalizePlate(f.plate),
      owner_id: session!.user.id,
      brand: f.brand.trim(),
      model: f.model.trim(),
      version: f.version.trim() || null,
      model_year: f.model_year ? y : null,
      color: f.color.trim() || null,
      lookup_source: 'manual',
    })
    setBusy(false)
    if (error) {
      if (error.code === '23505' || error.code === '42501') {
        return setError('Esta placa já está cadastrada. Se uma oficina ou o dono atual enviou um link para você, abra o link para receber o carro. Se não, peça ao dono atual para transferir pelo app.')
      }
      return setError('Não foi possível cadastrar. Tente de novo.')
    }
    onDone()
  }

  return (
    <form className="card" onSubmit={submit} noValidate>
      <h2>Cadastrar carro</h2>
      {error && <Alert>{error}</Alert>}
      <div className="grid2">
        <Field label="Placa" error={errors.plate}>
          <input value={f.plate} onChange={(e) => set('plate', normalizePlate(e.target.value))} placeholder="ABC1D23" autoCapitalize="characters" className="plate-input" />
        </Field>
        <Field label="Marca" error={errors.brand}>
          <input value={f.brand} onChange={(e) => set('brand', e.target.value)} placeholder="Ex.: Fiat" />
        </Field>
        <Field label="Modelo" error={errors.model}>
          <input value={f.model} onChange={(e) => set('model', e.target.value)} placeholder="Ex.: Argo" />
        </Field>
        <Field label="Versão (opcional)">
          <input value={f.version} onChange={(e) => set('version', e.target.value)} placeholder="Ex.: Drive 1.0" />
        </Field>
        <Field label="Ano do modelo (opcional)" error={errors.model_year}>
          <input inputMode="numeric" value={f.model_year} onChange={(e) => set('model_year', e.target.value.replace(/\D/g, '').slice(0, 4))} />
        </Field>
        <Field label="Cor (opcional)">
          <input value={f.color} onChange={(e) => set('color', e.target.value)} />
        </Field>
      </div>
      <p className="mut small">A quilometragem não é informada pelo dono: ela é registrada pela empresa a cada serviço.</p>
      <div className="actions">
        <button type="button" className="btn ghost" onClick={onCancel}>Cancelar</button>
        <button className="btn primary" disabled={busy}>{busy ? 'Salvando…' : 'Cadastrar'}</button>
      </div>
    </form>
  )
}
