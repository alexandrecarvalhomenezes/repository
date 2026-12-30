import { useEffect, useState } from 'react'
import { Link, useNavigate, useParams } from 'react-router-dom'
import { useAuth } from '../auth'
import { fmtDate, showPlate } from '../lib/br'
import { pendingCode } from '../lib/services'
import { REASONS, dbMessage, supabase, type TransferReason } from '../lib/supabase'
import { Alert, AuthShell, Spinner } from '../ui'
import Shell from './Shell'

type Preview = {
  kind: 'transferencia' | 'convite'; plate: string; brand: string; model: string; model_year: number | null; color: string | null
  reason: TransferReason | null; transfer_date: string | null; from_name: string | null
}

// Opened from the WhatsApp link: receives a transferred car, or a car a shop registered for its owner.
export default function Receber() {
  const { code = '' } = useParams()
  const { session, loading } = useAuth()
  const nav = useNavigate()
  const [car, setCar] = useState<Preview | null | undefined>(undefined)
  const [error, setError] = useState('')
  const [busy, setBusy] = useState(false)
  const userId = session?.user.id

  useEffect(() => {
    if (loading) return
    if (!userId) return pendingCode.set(code)
    pendingCode.clear()
    supabase.rpc('preview_code', { p_code: code }).then(({ data, error }) => {
      if (error) setError('Não conseguimos abrir o link. Verifique a internet e tente de novo.')
      setCar((data as Preview[] | null)?.[0] ?? null)
    })
  }, [code, userId, loading])

  async function run(fn: 'accept_code' | 'decline_code') {
    setBusy(true)
    setError('')
    const { data, error } = await supabase.rpc(fn, { p_code: code })
    setBusy(false)
    if (error) return setError(dbMessage(error.message))
    nav(fn === 'accept_code' ? `/carro/${data}` : '/', { replace: true })
  }

  if (loading) return <Spinner />
  if (!session) {
    return (
      <AuthShell title="Tem um carro esperando você" subtitle="Entre ou crie sua conta grátis para receber o carro com o histórico.">
        <div className="stack">
          <Link className="btn primary block" to="/criar-conta">Criar conta</Link>
          <Link className="btn ghost block" to="/entrar">Já tenho conta</Link>
        </div>
        <p className="mut small">Depois de entrar, voltamos para cá. Se não voltar, abra o link do WhatsApp de novo.</p>
      </AuthShell>
    )
  }
  if (car === undefined) return <Shell><Spinner /></Shell>
  return (
    <Shell>
      <Link to="/" className="back">← Início</Link>
      {error && <Alert>{error}</Alert>}
      {car === null ? !error && <Alert>Este link já foi usado, foi cancelado ou está incompleto. Peça outro a quem enviou.</Alert> : (
        <section className="card">
          <h1>{car.brand} {car.model} <span className="plate-tag">{showPlate(car.plate)}</span></h1>
          <p className="mut">{[car.model_year, car.color].filter(Boolean).join(' · ')}</p>
          <p>
            {car.kind === 'convite'
              ? <><b>{car.from_name}</b> atendeu este carro e registrou o serviço. Se o carro é seu, aceite para guardar o histórico e conferir o que foi feito.</>
              : <><b>{car.from_name ?? 'O dono atual'}</b> quer passar este carro para você. Motivo: {REASONS[car.reason!].toLowerCase()}, em {fmtDate(car.transfer_date)}. O histórico vem junto.</>}
          </p>
          <div className="actions">
            {car.kind === 'convite'
              ? <Link className="btn ghost" to="/">Não é meu carro</Link>
              : <button className="btn ghost" disabled={busy} onClick={() => run('decline_code')}>Recusar</button>}
            <button className="btn primary" disabled={busy} onClick={() => run('accept_code')}>{car.kind === 'convite' ? 'É meu carro' : 'Aceitar o carro'}</button>
          </div>
        </section>
      )}
    </Shell>
  )
}
