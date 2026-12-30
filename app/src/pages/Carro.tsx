import { useCallback, useEffect, useState, type FormEvent } from 'react'
import { Link, useParams } from 'react-router-dom'
import { useAuth } from '../auth'
import { digits, fmtDate, maskPhone, showPlate, todayISO } from '../lib/br'
import { REASONS, dbMessage, supabase, type OwnerRow, type Transfer, type TransferReason, type Vehicle } from '../lib/supabase'
import { Alert, Field, Spinner } from '../ui'
import { codeUrl, whatsUrl } from '../lib/services'
import Cobertura from './Cobertura'
import Servicos from './Servicos'
import Shell from './Shell'

const ordinal = (n: number) => `${n}º dono`

export default function Carro() {
  const { plate = '' } = useParams()
  const { session } = useAuth()
  const [car, setCar] = useState<Vehicle | null | undefined>(undefined)
  const [owners, setOwners] = useState<OwnerRow[]>([])
  const [pending, setPending] = useState<Transfer | null>(null)
  const [transferring, setTransferring] = useState(false)
  const [msg, setMsg] = useState<{ kind: 'ok' | 'bad'; text: string } | null>(null)

  const load = useCallback(async () => {
    const [{ data: v }, { data: o }, { data: t }] = await Promise.all([
      supabase.from('vehicles').select('*').eq('plate', plate).eq('owner_id', session!.user.id).maybeSingle(),
      supabase.rpc('vehicle_owners', { p_plate: plate }),
      supabase.from('vehicle_transfers').select('*').eq('plate', plate).eq('from_owner', session!.user.id).eq('status', 'pendente').maybeSingle(),
    ])
    setCar((v as Vehicle) ?? null)
    setOwners((o as OwnerRow[]) ?? [])
    setPending((t as Transfer) ?? null)
  }, [plate, session])

  useEffect(() => { load() }, [load])

  async function cancel() {
    if (!pending) return
    const { error } = await supabase.rpc('cancel_transfer', { p_id: pending.id })
    if (error) return setMsg({ kind: 'bad', text: dbMessage(error.message) })
    setMsg({ kind: 'ok', text: 'Transferência cancelada. O carro continua com você.' })
    load()
  }

  if (car === undefined) return <Shell><Spinner /></Shell>
  if (car === null) {
    return (
      <Shell>
        <Alert>Carro não encontrado ou não está mais na sua conta.</Alert>
        <Link to="/">Voltar para meus carros</Link>
      </Shell>
    )
  }

  return (
    <Shell>
      <Link to="/" className="back">← Meus carros</Link>
      <h1>{car.brand} {car.model} <span className="plate-tag">{showPlate(car.plate)}</span></h1>
      <p className="mut">{[car.version, car.model_year, car.color].filter(Boolean).join(' · ')}</p>
      {msg && <Alert kind={msg.kind}>{msg.text}</Alert>}

      <section className="card">
        <h2>Quilometragem</h2>
        <p className="big">{car.odometer_km != null ? `${car.odometer_km.toLocaleString('pt-BR')} km` : '—'}</p>
        <p className="mut small">Registrada pelas empresas a cada serviço.</p>
      </section>

      <Servicos plate={car.plate} />

      <Cobertura car={car} />

      <Donos car={car} owners={owners} onSaved={load} />

      {pending ? (
        <section className="card pending">
          <p className="eyebrow">Transferência aguardando resposta</p>
          <p>
            {REASONS[pending.reason]} em {fmtDate(pending.transfer_date)} para <b>{pending.to_contact.includes('@') ? pending.to_contact : maskPhone(pending.to_contact)}</b>.
          </p>
          <p className="mut small">O carro continua com você até o novo dono aceitar. Ele aceita pelo link abaixo ou pelo código <b className="code">{pending.code}</b>. Quem tiver o código fica com o carro; envie só para o novo dono.</p>
          <div className="actions">
            <a className="btn primary" target="_blank" rel="noreferrer" href={transferLink(pending, car)}>Enviar pelo WhatsApp</a>
            <button className="btn ghost danger" onClick={cancel}>Cancelar transferência</button>
          </div>
        </section>
      ) : transferring ? (
        <Transferir car={car} start={owners.find((o) => o.is_you)?.started_at} onDone={(text) => { setTransferring(false); setMsg({ kind: 'ok', text }); load() }} onCancel={() => setTransferring(false)} />
      ) : (
        <section className="card">
          <h2>Vendeu, doou ou trocou o carro?</h2>
          <p className="mut">Transfira o carro para o novo dono. O histórico vai junto e fica registrado quando e por que o carro mudou de dono.</p>
          <button className="btn ghost" onClick={() => setTransferring(true)}>Transferir carro</button>
        </section>
      )}
    </Shell>
  )
}

function transferLink(t: Transfer, car: Vehicle) {
  const text = `Olá! Transferi o ${car.brand} ${car.model} (placa ${showPlate(car.plate)}) para você no O Meu Mecânico. Abra o link para aceitar e receber todo o histórico do carro: ${codeUrl(t.code)}`
  return whatsUrl(text, t.to_contact.includes('@') ? '' : t.to_contact)
}

function Donos({ car, owners, onSaved }: { car: Vehicle; owners: OwnerRow[]; onSaved: () => void }) {
  const [editing, setEditing] = useState(false)
  const [declared, setDeclared] = useState(car.previous_owners_declared?.toString() ?? '')
  const [busy, setBusy] = useState(false)

  async function save(e: FormEvent) {
    e.preventDefault()
    setBusy(true)
    const n = declared === '' ? null : Math.min(30, Number(declared))
    await supabase.from('vehicles').update({ previous_owners_declared: n }).eq('plate', car.plate)
    setBusy(false)
    setEditing(false)
    onSaved()
  }

  const n = owners.length
  return (
    <section className="card">
      <h2>Donos</h2>
      <p>
        <b>{n} {n === 1 ? 'dono' : 'donos'}</b> desde que o carro entrou no O Meu Mecânico
        {car.previous_owners_declared ? <> · mais <b>{car.previous_owners_declared}</b> antes disso, informado pelo dono</> : null}.
      </p>
      <ol className="owners">
        {owners.map((o) => (
          <li key={o.owner_number} className={o.is_you ? 'you' : ''}>
            <span className="num">{ordinal(o.owner_number)}</span>
            <span className="who-name">{o.is_you ? 'Você' : o.display_name ?? 'Dono anterior'}</span>
            <span className="mut small">
              {o.ended_at ? `${fmtDate(o.started_at)} a ${fmtDate(o.ended_at)}` : `desde ${fmtDate(o.started_at)}`}
              {o.end_reason ? ` · ${REASONS[o.end_reason].toLowerCase()}` : ''}
            </span>
          </li>
        ))}
      </ol>
      {editing ? (
        <form onSubmit={save} className="inline-form">
          <Field label="Antes de entrar no app, quantos donos o carro já teve?" hint="Deixe em branco se não sabe. Aparece como “informado pelo dono”.">
            <input inputMode="numeric" value={declared} onChange={(e) => setDeclared(e.target.value.replace(/\D/g, '').slice(0, 2))} />
          </Field>
          <div className="actions">
            <button type="button" className="btn ghost sm" onClick={() => setEditing(false)}>Cancelar</button>
            <button className="btn primary sm" disabled={busy}>Salvar</button>
          </div>
        </form>
      ) : (
        <button className="btn ghost sm" onClick={() => setEditing(true)}>Informar donos anteriores ao app</button>
      )}
    </section>
  )
}

function Transferir({ car, start, onDone, onCancel }: { car: Vehicle; start?: string; onDone: (text: string) => void; onCancel: () => void }) {
  const [reason, setReason] = useState<TransferReason>('venda')
  const [note, setNote] = useState('')
  const [date, setDate] = useState(todayISO())
  const [mode, setMode] = useState<'whats' | 'email'>('whats')
  const [contact, setContact] = useState('')
  const [agree, setAgree] = useState(false)
  const [error, setError] = useState('')
  const [busy, setBusy] = useState(false)

  async function submit(e: FormEvent) {
    e.preventDefault()
    setError('')
    if (mode === 'whats' && digits(contact).length < 10) return setError('Informe o WhatsApp do novo dono com DDD.')
    if (mode === 'email' && !/^\S+@\S+\.\S+$/.test(contact.trim())) return setError('Informe um email válido.')
    if (reason === 'outro' && !note.trim()) return setError('Explique o motivo da transferência.')
    if (!date) return setError('Informe a data.')
    if (!agree) return setError('Confirme que entendeu o que acontece depois da transferência.')
    setBusy(true)
    const { error } = await supabase.rpc('request_transfer', {
      p_plate: car.plate,
      p_contact: mode === 'whats' ? digits(contact) : contact.trim(),
      p_reason: reason,
      p_date: date,
      p_note: note.trim() || null,
    })
    setBusy(false)
    if (error) return setError(dbMessage(error.message))
    onDone('Transferência criada. Agora envie o link para o novo dono aceitar.')
  }

  return (
    <form className="card" onSubmit={submit} noValidate>
      <h2>Transferir {car.brand} {car.model}</h2>
      {error && <Alert>{error}</Alert>}
      <span className="label">Motivo</span>
      <div className="tags" role="radiogroup" aria-label="Motivo">
        {(Object.keys(REASONS) as TransferReason[]).map((r) => (
          <button type="button" key={r} role="radio" aria-checked={reason === r} className={reason === r ? 'tag on' : 'tag'} onClick={() => setReason(r)}>{REASONS[r]}</button>
        ))}
      </div>
      <Field label={reason === 'outro' ? 'Explique o motivo' : 'Observação (opcional)'} hint="Fica registrada, mas não aparece no relatório público.">
        <input value={note} onChange={(e) => setNote(e.target.value)} maxLength={300} />
      </Field>
      <Field label={`Data da ${REASONS[reason].toLowerCase()}`} hint={start ? `Desde ${fmtDate(start)}, quando o carro passou a ser seu.` : undefined}>
        <input type="date" value={date} max={todayISO()} min={start?.slice(0, 10)} onChange={(e) => setDate(e.target.value)} />
      </Field>
      <span className="label">Contato do novo dono</span>
      <div className="seg small-seg" role="radiogroup">
        <button type="button" role="radio" aria-checked={mode === 'whats'} className={mode === 'whats' ? 'on' : ''} onClick={() => { setMode('whats'); setContact('') }}><b>WhatsApp</b></button>
        <button type="button" role="radio" aria-checked={mode === 'email'} className={mode === 'email' ? 'on' : ''} onClick={() => { setMode('email'); setContact('') }}><b>Email</b></button>
      </div>
      <Field label={mode === 'whats' ? 'Celular com DDD' : 'Email'} hint="Você envia o link de aceite para este contato no próximo passo.">
        {mode === 'whats'
          ? <input type="tel" inputMode="tel" value={contact} onChange={(e) => setContact(maskPhone(e.target.value))} placeholder="(11) 91234-5678" />
          : <input type="email" inputMode="email" value={contact} onChange={(e) => setContact(e.target.value)} />}
      </Field>
      <label className="check">
        <input type="checkbox" checked={agree} onChange={(e) => setAgree(e.target.checked)} />
        <span>Entendo que, quando o novo dono aceitar, o carro e todo o histórico saem da minha conta e eu deixo de ver os dados dele.</span>
      </label>
      <div className="actions">
        <button type="button" className="btn ghost" onClick={onCancel}>Cancelar</button>
        <button className="btn primary" disabled={busy}>{busy ? 'Enviando…' : 'Criar transferência'}</button>
      </div>
    </form>
  )
}
