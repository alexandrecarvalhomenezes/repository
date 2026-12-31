import { CalendarDays, Camera, Car, FileText, Gauge, Store, UserRound, Wallet, Wrench } from 'lucide-react'
import { useState } from 'react'
import { Link, useParams } from 'react-router-dom'
import { fmtDate } from '../lib/br'
import { CATEGORIES, CONTEST, INVOICE_STATUS, brl, fmtKm, maskMoney, moneyValue, openServiceDoc, serviceTitle, serviceTotal, type ContestReason, type Service } from '../lib/services'
import { rpc } from '../lib/supabase'
import Shell from '../pages/Shell'
import { Action, Alert, Empty, Field, Info, Load, RateRow, Stars, Success, toast, useLoad } from '../ui'
import { StatusSeals } from './ServiceRow'

export default function Servico() {
  const { id = '' } = useParams()
  const q = useLoad(async () => (await rpc<Service[]>('owner_services', { p_id: id }))[0] ?? null, [id])
  const [mode, setMode] = useState<'ver' | 'contestar' | 'confirmado' | 'avaliar'>('ver')
  const s = q.data
  const title = mode === 'contestar' ? 'Contestar serviço' : mode === 'avaliar' ? 'Avaliar oficina' : s?.status === 'aguardando' && s.mine ? 'Confirmar serviço' : 'Detalhe do serviço'
  return (
    <Shell title={title}>
      <Load q={q}>{(s) => !s ? <Empty icon={Wrench} title="Serviço não encontrado" action={<Link className="btn primary" to="/historico">Ver histórico</Link>} />
        : mode === 'contestar' ? <Contestar s={s} onBack={() => setMode('ver')} onDone={async () => { await q.reload(); setMode('ver') }} />
        : mode === 'avaliar' ? <Avaliar s={s} onDone={async () => { await q.reload(); setMode('ver') }} />
        : mode === 'confirmado' ? (
          <>
            <Success title="Serviço confirmado!">A oficina recebeu sua confirmação. O serviço está no histórico do {s.plate}.</Success>
            <section className="card list"><Info icon={Wrench} label="Serviço">{serviceTitle(s)}</Info><Info icon={Car} label="Veículo">{s.plate}</Info><Info icon={CalendarDays} label="Data">{fmtDate(s.service_date)}</Info></section>
            <div className="foot">
              {s.shop_id && <button className="btn primary block" onClick={() => setMode('avaliar')}>Avaliar oficina</button>}
              <button className="btn ghost block" onClick={() => setMode('ver')}>Ver o serviço</button>
            </div>
          </>
        ) : <Detalhe s={s} onConfirm={async () => { await rpc('confirm_service', { p_service: s.id }); await q.reload(); setMode('confirmado') }} onContest={() => setMode('contestar')} onRate={() => setMode('avaliar')} reload={q.reload} />
      }</Load>
    </Shell>
  )
}

const open = async (path: string) => { if (!(await openServiceDoc(path))) toast('Não conseguimos abrir o arquivo. Tente de novo.', 'bad') }

function Detalhe({ s, onConfirm, onContest, onRate, reload }: { s: Service; onConfirm: () => Promise<void>; onContest: () => void; onRate: () => void; reload: () => Promise<void> }) {
  const waiting = s.status === 'aguardando' && s.mine
  const after = s.rating && s.rating.after_two_days == null && s.confirmed_at && Date.now() - Date.parse(s.confirmed_at) > 2 * 86400000
  return (
    <>
      <h1>{serviceTitle(s)}</h1>
      <p className="mut">{s.declared ? s.declared_shop_name : s.shop_name} · {CATEGORIES[s.category]}</p>
      <StatusSeals status={s.status} invoice={s.invoice_status} km={s.odometer_km != null} photo={!!s.odometer_photo_path} lower={s.odometer_flagged} />
      {waiting && <Alert kind="wait" title="Confira antes de confirmar">Veja as peças, a mão de obra e o total. Se algo estiver diferente, conteste.</Alert>}
      {s.status === 'anulado' && <Alert kind="wait" title="Serviço anulado pela equipe">Ele não aparece no relatório de venda e não conta no histórico do carro.</Alert>}
      {s.status === 'contestado' && <Alert kind="bad" title="Serviço contestado">{s.contest_reason ? CONTEST[s.contest_reason] : ''}{s.contest_paid != null && ` · você pagou ${brl(s.contest_paid)}`}{s.contest_note && `. ${s.contest_note}`}. A equipe analisa, e a avaliação da oficina fica pausada até a decisão.</Alert>}
      <section className="card list">
        <Info icon={CalendarDays} label="Data">{fmtDate(s.service_date)}</Info>
        {s.odometer_km != null && <Info icon={Gauge} label="Quilometragem">{fmtKm(s.odometer_km)}</Info>}
        {s.mine && <Info icon={Wallet} label={waiting ? 'Total' : 'Valor pago'} strong>{brl(serviceTotal(s))}</Info>}
        {s.mechanic && <Info icon={UserRound} label="Mecânico">{s.mechanic}</Info>}
        <Info icon={Store} label="Problema relatado">{s.problem}</Info>
        <Info icon={Wrench} label="O que foi feito">{s.work_done}</Info>
      </section>
      {s.odometer_flagged && <Alert kind="wait" title="Quilometragem menor que a anterior">Explicação da oficina: {s.odometer_note}</Alert>}
      {(s.parts.length > 0 || s.mine || s.detailing.length > 0) && (
        <section className="card">
          <h2>Itens do serviço</h2>
          <ul className="parts">
            {s.parts.map((p) => <li key={p.id}><span>{p.quantity}× {p.name}</span>{p.unit_value != null && <b>{brl(p.unit_value * p.quantity)}</b>}</li>)}
            {s.detailing.map((d) => <li key={d}><span>{d}</span></li>)}
            {s.mine && Number(s.detailing_value) > 0 && <li><span>Serviços de estética</span><b>{brl(s.detailing_value!)}</b></li>}
            {s.mine && <li><span>Mão de obra</span><b>{brl(s.labor_value ?? 0)}</b></li>}
          </ul>
          {s.mine ? <p className="total"><span>{waiting ? 'Total' : 'Total pago'}</span><b>{brl(serviceTotal(s))}</b></p> : <p className="mut small">Os valores ficam só com quem pagou o serviço.</p>}
        </section>
      )}
      {(s.odometer_photo_path || s.mine) && !s.declared && (
        <section className="card">
          <h2>Comprovantes</h2>
          <div className="stack">
            {s.odometer_photo_path && <button className="btn ghost" onClick={() => open(s.odometer_photo_path!)}><Camera size={20} />Ver foto do painel</button>}
            {s.invoice_path ? <button className="btn ghost" onClick={() => open(s.invoice_path!)}><FileText size={20} />Ver nota fiscal</button> : null}
          </div>
          {s.mine && <p className="mut small">{INVOICE_STATUS[s.invoice_status]}.</p>}
        </section>
      )}
      {s.rating && (
        <section className="card">
          <h2>Sua avaliação</h2>
          <Stars value={(s.rating.attendance + s.rating.service + s.rating.proactivity + s.rating.punctuality) / 4} />
          {s.rating.comment && <p>{s.rating.comment}</p>}
          {s.rating.shop_reply && <p className="reply"><b>Resposta da oficina:</b> {s.rating.shop_reply}</p>}
          {after && <DoisDias s={s} reload={reload} />}
        </section>
      )}
      {waiting ? (
        <div className="foot">
          <Action className="btn primary block" onRun={onConfirm}>Confirmo que paguei</Action>
          <button className="btn ghost danger block" onClick={onContest}>Contestar serviço</button>
        </div>
      ) : s.mine && s.status === 'confirmado' && s.shop_id && (
        <div className="foot"><button className={s.rating ? 'btn ghost block' : 'btn primary block'} onClick={onRate}>{s.rating ? 'Editar avaliação' : 'Avaliar oficina'}</button></div>
      )}
    </>
  )
}

function DoisDias({ s, reload }: { s: Service; reload: () => Promise<void> }) {
  const [n, setN] = useState(0)
  return (
    <div className="sub-form">
      <p><b>Dois dias depois, o serviço resolveu?</b></p>
      <RateRow label="Resultado" value={n} onChange={setN} />
      <Action disabled={!n} onRun={async () => { await rpc('rate_after', { p_service: s.id, p_stars: n }); toast('Obrigado! Sua opinião ajuda outros motoristas.'); await reload() }}>Enviar</Action>
    </div>
  )
}

function Contestar({ s, onBack, onDone }: { s: Service; onBack: () => void; onDone: () => Promise<void> }) {
  const [reason, setReason] = useState<ContestReason | ''>('')
  const [paid, setPaid] = useState('')
  const [note, setNote] = useState('')
  const [error, setError] = useState('')
  async function send() {
    if (!reason) return setError('Escolha o problema.')
    if (reason === 'valor_diferente' && !paid) return setError('Informe quanto foi combinado ou pago.')
    await rpc('contest_service', { p_service: s.id, p_reason: reason, p_paid: reason === 'valor_diferente' ? moneyValue(paid) : null, p_note: note || null })
    toast('Contestação enviada. A equipe vai analisar.')
    await onDone()
  }
  return (
    <>
      <h1>Qual é o problema?</h1>
      <p className="mut">{serviceTitle(s)} · {s.shop_name} · {s.plate}</p>
      {error && <Alert>{error}</Alert>}
      <section className="card list" role="radiogroup" aria-label="Problema">
        {(Object.keys(CONTEST) as ContestReason[]).map((r) => (
          <label className="row" key={r}><input type="radio" className="radio" name="motivo" checked={reason === r} onChange={() => { setReason(r); setError('') }} /><span className="row-main"><b>{CONTEST[r]}</b></span></label>
        ))}
      </section>
      <section className="card">
        {reason === 'valor_diferente' && <Field label="Quanto você pagou? (R$)"><input inputMode="numeric" value={paid} onChange={(e) => { setPaid(maskMoney(e.target.value)); setError('') }} placeholder="0,00" /></Field>}
        <Field label="Conte o que aconteceu"><textarea rows={3} maxLength={500} value={note} onChange={(e) => setNote(e.target.value)} placeholder="Ex.: o combinado foi R$ 450,00." /></Field>
      </section>
      <Alert kind="info" title="Avaliação suspensa">Enquanto a contestação estiver aberta, a avaliação da oficina fica pausada.</Alert>
      <div className="foot">
        <Action className="btn danger-solid block" onRun={send}>Enviar contestação</Action>
        <button className="btn plain block" onClick={onBack}>Voltar</button>
      </div>
    </>
  )
}

function Avaliar({ s, onDone }: { s: Service; onDone: () => Promise<void> }) {
  const r = s.rating
  const [v, setV] = useState({ a: r?.attendance ?? 0, s: r?.service ?? 0, g: r?.proactivity ?? 0, p: r?.punctuality ?? 0 })
  const [comment, setComment] = useState(r?.comment ?? '')
  return (
    <>
      <h1>Como foi o atendimento?</h1>
      <p className="mut">{s.shop_name} · {serviceTitle(s)}</p>
      <section className="card">
        <RateRow label="Atendimento" value={v.a} onChange={(n) => setV({ ...v, a: n })} />
        <RateRow label="Serviço" value={v.s} onChange={(n) => setV({ ...v, s: n })} />
        <RateRow label="Agilidade" value={v.g} onChange={(n) => setV({ ...v, g: n })} />
        <RateRow label="Pontualidade" value={v.p} onChange={(n) => setV({ ...v, p: n })} />
        <Field label="Comentário (opcional)" hint="Aparece no perfil da oficina com o seu primeiro nome."><textarea rows={3} maxLength={1000} value={comment} onChange={(e) => setComment(e.target.value)} /></Field>
      </section>
      <div className="foot"><Action className="btn primary block" disabled={!v.a || !v.s || !v.g || !v.p} onRun={async () => {
        await rpc('rate_service', { p_service_id: s.id, p_attendance: v.a, p_service_q: v.s, p_proactivity: v.g, p_punctuality: v.p, p_comment: comment || null })
        toast('Avaliação enviada. Obrigado!')
        await onDone()
      }}>Enviar avaliação</Action></div>
    </>
  )
}
