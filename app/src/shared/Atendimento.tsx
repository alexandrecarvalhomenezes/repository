import { LifeBuoy, Send } from 'lucide-react'
import { useEffect, useRef, useState } from 'react'
import { useNavigate, useParams } from 'react-router-dom'
import { useAuth } from '../auth'
import { fmtDay, fmtTime, isoDay } from '../lib/br'
import { rows, rpc, supabase } from '../lib/supabase'
import Shell from '../pages/Shell'
import { Action, Alert, Field, Load, Row, Seal, useLoad } from '../ui'

type Ticket = { id: string; number: number; subject: string; status: 'aberto' | 'respondido' | 'resolvido'; plate: string | null; updated_at: string }
type Msg = { id: number; from_team: boolean; body: string; created_at: string }
const seal = (s: Ticket['status']) => s === 'aberto' ? <Seal kind="pendente">Enviado</Seal> : s === 'respondido' ? <Seal kind="confirmado">Respondido</Seal> : <Seal kind="ok">Resolvido</Seal>

const TOPICS = { owner: ['Quilometragem', 'Serviço registrado', 'Troca de dono', 'Seguro ou proteção', 'Minha conta', 'Outro assunto'], shop: ['Cadastro da empresa', 'Serviço registrado', 'Nota fiscal', 'Plano e pagamento', 'Minha conta', 'Outro assunto'] }
/** "Talk to the team": opens a request and lists the person's own. */
export function FaleComAEquipe() {
  const { profile, session } = useAuth()
  const shop = profile?.kind === 'shop'
  const go = useNavigate()
  const q = useLoad(async () => {
    const [list, cars] = await Promise.all([
      rows<Ticket[]>(supabase.from('support_tickets').select('id, number, subject, status, plate, updated_at').order('updated_at', { ascending: false }).limit(20)),
      shop ? [] : rows<{ plate: string; brand: string; model: string }[]>(supabase.from('vehicles').select('plate, brand, model').eq('owner_id', session!.user.id).order('created_at')),
    ])
    return { list, cars }
  }, [shop])
  const [f, setF] = useState({ subject: '', plate: '', body: '' })
  const [error, setError] = useState('')
  async function send() {
    if (!f.subject || f.body.trim().length < 5) return setError('Escolha o assunto e escreva o que aconteceu.')
    go(`/atendimento/${await rpc<string>('open_ticket', { p_subject: f.subject, p_body: f.body, p_plate: f.plate || null })}`)
  }
  return (
    <>
      <section className="card">
        <h2>Fale com a equipe</h2>
        <p className="mut">Respondemos aqui no app e você recebe um aviso.</p>
        {error && <Alert>{error}</Alert>}
        <Field label="Assunto"><select value={f.subject} onChange={(e) => { setF({ ...f, subject: e.target.value }); setError('') }}><option value="">Escolha</option>{TOPICS[shop ? 'shop' : 'owner'].map((t) => <option key={t}>{t}</option>)}</select></Field>
        {!!q.data?.cars.length && <Field label="Sobre qual carro (opcional)"><select value={f.plate} onChange={(e) => setF({ ...f, plate: e.target.value })}><option value="">Nenhum</option>{q.data.cars.map((c) => <option key={c.plate} value={c.plate}>{c.plate} · {c.brand} {c.model}</option>)}</select></Field>}
        <Field label="O que aconteceu?"><textarea rows={4} maxLength={4000} value={f.body} onChange={(e) => { setF({ ...f, body: e.target.value }); setError('') }} /></Field>
        <Action className="btn primary block" icon={Send} onRun={send}>Enviar para a equipe</Action>
      </section>
      {!!q.data?.list.length && <><h2>Meus atendimentos</h2><section className="card list">{q.data.list.map((t) => <Row key={t.id} icon={LifeBuoy} to={`/atendimento/${t.id}`} title={t.subject} sub={`nº ${t.number} · ${fmtDay(t.updated_at)}${t.plate ? ` · ${t.plate}` : ''}`} end={seal(t.status)} />)}</section></>}
    </>
  )
}

export default function Atendimento() {
  const { id = '' } = useParams()
  const [text, setText] = useState('')
  const end = useRef<HTMLDivElement>(null)
  const q = useLoad(async () => {
    const [t, list] = await Promise.all([
      rows<Ticket[]>(supabase.from('support_tickets').select('id, number, subject, status, plate, updated_at').eq('id', id)),
      rows<Msg[]>(supabase.from('support_messages').select('id, from_team, body, created_at').eq('ticket_id', id).order('id')),
      supabase.from('notifications').update({ read_at: new Date().toISOString() }).eq('kind', 'suporte').eq('ref_id', id).is('read_at', null),
    ])
    return { t: t[0] ?? null, list }
  }, [id])
  const { reload } = q
  useEffect(() => { const t = setInterval(() => { if (!document.hidden) reload() }, 20000); return () => clearInterval(t) }, [reload])
  const last = q.data?.list.at(-1)?.id
  useEffect(() => { end.current?.scrollIntoView({ block: 'end' }) }, [last])
  async function send() { await rpc('reply_ticket', { p_id: id, p_body: text }); setText(''); await reload() }
  return (
    <Shell title="Atendimento" back="/ajuda">
      <Load q={q}>{({ t, list }) => !t ? <Alert>Este atendimento não está na sua conta.</Alert> : (
        <>
          <div className="row-between"><div><h1>{t.subject}</h1><p className="mut small">nº {t.number}{t.plate && ` · ${t.plate}`}</p></div>{seal(t.status)}</div>
          <div className="chat" aria-live="polite">
            {list.map((m, i) => (
              <div className="contents" key={m.id}>
                {(i === 0 || isoDay(new Date(list[i - 1].created_at)) !== isoDay(new Date(m.created_at))) && <span className="day">{fmtDay(m.created_at)}</span>}
                <p className={m.from_team ? 'bubble' : 'bubble me-msg'}>{m.from_team && <b className="small blue-ink block">Equipe O Meu Mecânico</b>}{m.body}<small>{fmtTime(m.created_at)}</small></p>
              </div>
            ))}
            {t.status === 'resolvido' && <p className="mut small center-text">Atendimento resolvido. Escreva para abrir de novo.</p>}
            <div ref={end} />
          </div>
          <div className="composer"><form onSubmit={(e) => e.preventDefault()}>
            <textarea rows={1} aria-label="Mensagem" placeholder="Escreva para a equipe…" maxLength={4000} value={text} onChange={(e) => setText(e.target.value)} />
            <Action className="btn primary" disabled={!text.trim()} onRun={send}><Send size={20} aria-label="Enviar" /></Action>
          </form></div>
        </>
      )}</Load>
    </Shell>
  )
}
