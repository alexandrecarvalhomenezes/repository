import { MessageCircle, Send } from 'lucide-react'
import { useEffect, useRef, useState, type FormEvent } from 'react'
import { Link, useParams } from 'react-router-dom'
import { useAuth } from '../auth'
import { fmtDay, fmtTime, isoDay } from '../lib/br'
import type { Conversation } from '../lib/data'
import { rows, rpc, supabase } from '../lib/supabase'
import Shell from '../pages/Shell'
import { Avatar, Empty, Load, toast, useLoad } from '../ui'

type Msg = { id: number; sender_id: string; body: string; created_at: string; read_at: string | null }

export default function Mensagens() {
  const { profile } = useAuth()
  const owner = profile?.kind === 'owner'
  const q = useLoad(() => rpc<Conversation[]>('my_conversations'), [])
  const body = (
    <Load q={q}>{(list) => !list.length
      ? <Empty icon={MessageCircle} title="Nenhuma conversa" action={owner && <Link className="btn primary" to="/oficinas">Buscar oficinas</Link>}>{owner ? 'Abra o perfil de uma oficina e toque em Mensagem.' : 'Quando um cliente mandar mensagem, ela aparece aqui.'}</Empty>
      : <section className="card list">{list.map((c) => (
        <Link className="row" key={c.id} to={`/mensagens/${c.id}`}><Avatar name={c.title} /><span className="row-main"><b>{c.title}</b><span className="mut small one-line">{c.last_body ?? 'Conversa aberta'}</span></span>
          <span className="msg-end"><span className="mut small">{fmtDay(c.last_message_at) === 'Hoje' ? fmtTime(c.last_message_at) : fmtDay(c.last_message_at)}</span>{c.unread > 0 && <span className="count" aria-label={`${c.unread} não lidas`}>{c.unread}</span>}</span></Link>
      ))}</section>}</Load>
  )
  return owner ? <Shell><h1>Mensagens</h1>{body}</Shell> : <Shell title="Mensagens">{body}</Shell>
}

export function Conversa() {
  const { id = '' } = useParams()
  const { session } = useAuth()
  const me = session!.user.id
  const draftKey = `omm-msg-${id}`
  const [text, setText] = useState(() => localStorage.getItem(draftKey) ?? '')
  const [busy, setBusy] = useState(false)
  const end = useRef<HTMLDivElement>(null)
  const head = useLoad(async () => (await rpc<Conversation[]>('my_conversations')).find((c) => c.id === id) ?? null, [id])
  const q = useLoad(async () => {
    const list = (await rows<Msg[]>(supabase.from('messages').select('id, sender_id, body, created_at, read_at').eq('conversation_id', id).order('created_at', { ascending: false }).limit(200))).reverse()
    if (list.some((m) => m.sender_id !== me && !m.read_at)) {
      const now = new Date().toISOString()
      await supabase.from('messages').update({ read_at: now }).eq('conversation_id', id).neq('sender_id', me).is('read_at', null)
      await supabase.from('notifications').update({ read_at: now }).eq('kind', 'mensagem').eq('ref_id', id).is('read_at', null)
    }
    return list
  }, [id, me])
  const { reload } = q
  useEffect(() => { const t = setInterval(() => { if (!document.hidden) reload() }, 6000); return () => clearInterval(t) }, [reload])
  const last = q.data?.at(-1)?.id
  useEffect(() => { end.current?.scrollIntoView({ block: 'end' }) }, [last])
  const type = (v: string) => { setText(v); localStorage.setItem(draftKey, v) }

  async function send(e: FormEvent) {
    e.preventDefault()
    const body = text.trim()
    if (!body || busy) return
    setBusy(true)
    try { await rows(supabase.from('messages').insert({ conversation_id: id, sender_id: me, body })); type(''); await reload() } catch (x) { toast((x as Error).message, 'bad') }   // the text stays in the field
    setBusy(false)
  }
  return (
    <Shell title={head.data?.title ?? 'Conversa'}>
      <Load q={q}>{(list) => (
        <div className="chat" aria-live="polite">
          {head.data?.plate && <p className="day">Sobre o {head.data.plate}</p>}
          {!list.length && <p className="mut center-text">Escreva a primeira mensagem.</p>}
          {list.map((m, i) => (
            <div className="contents" key={m.id}>
              {(i === 0 || isoDay(new Date(list[i - 1].created_at)) !== isoDay(new Date(m.created_at))) && <span className="day">{fmtDay(m.created_at)}</span>}
              <p className={m.sender_id === me ? 'bubble me-msg' : 'bubble'}>{m.body}<small>{fmtTime(m.created_at)}{m.sender_id === me && m.read_at && ' · lida'}</small></p>
            </div>
          ))}
          <div ref={end} />
        </div>
      )}</Load>
      <div className="composer"><form onSubmit={send}>
        <textarea rows={1} aria-label="Mensagem" placeholder="Digite uma mensagem…" maxLength={2000} value={text} onChange={(e) => type(e.target.value)} onKeyDown={(e) => { if (e.key === 'Enter' && !e.shiftKey && matchMedia('(pointer: fine)').matches) send(e) }} />
        <button className="btn primary" aria-label="Enviar" disabled={!text.trim() || busy}><Send size={20} /></button>
      </form></div>
    </Shell>
  )
}
