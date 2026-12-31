import { FileUp, Send } from 'lucide-react'
import { useState } from 'react'
import { useParams } from 'react-router-dom'
import { useAuth } from '../auth'
import { digits, fmtDate, maskPhone, todayISO } from '../lib/br'
import { codeUrl, whatsUrl } from '../lib/services'
import { REASONS, rows, rpc, supabase, uploadPrivate, type OwnerRow, type Transfer, type TransferReason, type Vehicle } from '../lib/supabase'
import Shell from '../pages/Shell'
import { Action, Alert, Chips, Field, Load, PlateTag, Tabs, ask, toast, useLoad } from '../ui'
import { NoCar, useCar } from './Veiculo'

export default function Transferir() {
  const { plate = '' } = useParams()
  const { session } = useAuth()
  const car = useCar(plate)
  const q = useLoad(async () => {
    const [t, o] = await Promise.all([
      rows<Transfer[]>(supabase.from('vehicle_transfers').select('*').eq('plate', plate).eq('from_owner', session!.user.id).eq('status', 'pendente')),
      rpc<OwnerRow[]>('vehicle_owners', { p_plate: plate }),
    ])
    return { pending: t[0] ?? null, start: o.find((x) => x.is_you)?.started_at }
  }, [plate])
  return (
    <Shell title="Transferir veículo">
      <Load q={car}>{(c) => !c ? <NoCar /> : <Load q={q}>{({ pending, start }) => pending ? <Pendente t={pending} car={c} reload={q.reload} /> : <Novo car={c} start={start} reload={q.reload} />}</Load>}</Load>
    </Shell>
  )
}

function Pendente({ t, car, reload }: { t: Transfer; car: Vehicle; reload: () => Promise<void> }) {
  const mail = t.to_contact.includes('@')
  const text = `Olá! Transferi o ${car.brand} ${car.model} (placa ${car.plate}) para você no O Meu Mecânico. Abra o link para aceitar e receber o histórico do carro: ${codeUrl(t.code)}`
  async function cancel() {
    if (!(await ask({ title: 'Cancelar a transferência?', text: 'O link enviado deixa de funcionar e o carro continua com você.', ok: 'Cancelar transferência', danger: true }))) return
    await rpc('cancel_transfer', { p_id: t.id })
    toast('Transferência cancelada.')
    await reload()
  }
  return (
    <>
      <Alert kind="wait" title="Aguardando o novo dono">{REASONS[t.reason]} em {fmtDate(t.transfer_date)} para {mail ? t.to_contact : maskPhone(t.to_contact)}. O carro continua com você até o aceite.</Alert>
      <section className="card">
        <h2>Envie o link de aceite</h2>
        <p>Código: <b className="code">{t.code}</b></p>
        <p className="mut small">Quem tiver o link ou o código fica com o carro. Envie só para o novo dono.</p>
      </section>
      <div className="foot">
        <a className="btn primary block" target="_blank" rel="noreferrer" href={mail ? `mailto:${t.to_contact}?subject=${encodeURIComponent(`Transferência do ${car.plate}`)}&body=${encodeURIComponent(text)}` : whatsUrl(text, t.to_contact)}><Send size={20} />{mail ? 'Enviar por e-mail' : 'Enviar pelo WhatsApp'}</a>
        <Action className="btn ghost danger block" onRun={cancel}>Cancelar transferência</Action>
      </div>
    </>
  )
}

function Novo({ car, start, reload }: { car: Vehicle; start?: string; reload: () => Promise<void> }) {
  const { session } = useAuth()
  const [reason, setReason] = useState<TransferReason>('venda')
  const [note, setNote] = useState('')
  const [date, setDate] = useState(todayISO())
  const [mode, setMode] = useState<'email' | 'whats'>('email')
  const [contact, setContact] = useState('')
  const [file, setFile] = useState<File | null>(null)
  const [agree, setAgree] = useState(false)
  const [error, setError] = useState('')
  async function send() {
    const bad = mode === 'whats' && digits(contact).length < 10 ? 'Informe o WhatsApp do novo dono com DDD.'
      : mode === 'email' && !/^\S+@\S+\.\S+$/.test(contact.trim()) ? 'Informe um e-mail válido.'
      : reason === 'outro' && !note.trim() ? 'Explique o motivo da transferência.'
      : !date ? 'Informe a data.'
      : !file ? 'Anexe o CRLV atualizado do carro.'
      : file.size > 10485760 ? 'O CRLV passa de 10 MB. Envie um PDF ou uma foto menor.'
      : !agree ? 'Confirme que entendeu o que acontece depois.' : ''
    setError(bad)
    if (bad) return window.scrollTo(0, 0)
    const crlv = await uploadPrivate('user-docs', session!.user.id, car.plate, file!).catch(() => { throw new Error('Não foi possível enviar o CRLV. Verifique a conexão; o arquivo continua escolhido.') })
    await rpc('request_transfer', { p_plate: car.plate, p_contact: mode === 'whats' ? digits(contact) : contact.trim(), p_reason: reason, p_date: date, p_note: note.trim() || null, p_crlv: crlv })
    window.scrollTo(0, 0)
    await reload()
  }
  return (
    <>
      <p className="center-text">{car.brand} {car.model} <PlateTag>{car.plate}</PlateTag></p>
      {error && <Alert>{error}</Alert>}
      <section className="card">
        <h2>Para quem você vai passar o carro?</h2>
        <Tabs label="Contato" value={mode} onChange={(m) => { setMode(m); setContact('') }} options={[['email', 'E-mail'], ['whats', 'WhatsApp']]} />
        <Field label={mode === 'email' ? 'E-mail do novo dono' : 'Celular do novo dono, com DDD'}>
          {mode === 'email' ? <input type="email" inputMode="email" value={contact} onChange={(e) => setContact(e.target.value)} placeholder="comprador@email.com" />
            : <input type="tel" inputMode="tel" value={contact} onChange={(e) => setContact(maskPhone(e.target.value))} placeholder="(11) 91234-5678" />}
        </Field>
        <span className="label">Motivo</span>
        <Chips label="Motivo" value={reason} onChange={setReason} options={(Object.keys(REASONS) as TransferReason[]).map((r) => [r, REASONS[r]])} />
        {reason === 'outro' && <Field label="Explique o motivo"><input value={note} maxLength={300} onChange={(e) => setNote(e.target.value)} /></Field>}
        <Field label="Data"><input type="date" value={date} max={todayISO()} min={start?.slice(0, 10)} onChange={(e) => setDate(e.target.value)} /></Field>
      </section>
      <section className="card">
        <h2>Anexar CRLV atualizado</h2>
        <p className="mut small">Comprova a transferência. PDF, JPG ou PNG, até 10 MB. Só a nossa equipe vê o documento.</p>
        <label className="btn ghost block file-btn"><FileUp size={20} />{file ? file.name : 'Escolher arquivo'}<input type="file" hidden accept="application/pdf,image/jpeg,image/png,image/webp,image/heic" onChange={(e) => { setFile(e.target.files?.[0] ?? null); setError('') }} /></label>
      </section>
      <Alert kind="info" title="O histórico vai junto">Serviços e km seguem a placa. Os valores pagos não aparecem para o novo dono, e as oficinas com acesso são desvinculadas.</Alert>
      <label className="check"><input type="checkbox" checked={agree} onChange={(e) => setAgree(e.target.checked)} /><span>Entendo que, depois do aceite, eu deixo de ver este carro.</span></label>
      <div className="foot"><Action className="btn primary block" onRun={send}>Criar transferência</Action></div>
    </>
  )
}
