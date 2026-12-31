import { LifeBuoy } from 'lucide-react'
import { useState } from 'react'
import { Link, useParams, useSearchParams } from 'react-router-dom'
import { fmtDay, fmtTime, isoDay } from '../lib/br'
import { rpc } from '../lib/supabase'
import Shell from '../pages/Shell'
import { Action, Chips, Empty, Load, Row, toast, useLoad } from '../ui'
import { CarIdent, Ident, NextInQueue, PersonIdent, ago } from './kit'
import { ShopSeal, TicketSeal } from './lines'
import type { TicketFile, TicketRow } from './types'

type Item = TicketRow & { person: string | null; kind: string; shop: string | null; last_body: string | null }
type Filter = TicketRow['status'] | 'todos'

export default function Atendimento() {
  const [params, setParams] = useSearchParams()
  const f = (params.get('ver') as Filter) || 'aberto'
  const q = useLoad(() => rpc<Item[]>('staff_tickets', { p_status: f === 'todos' ? null : f }), [f])
  return (
    <Shell>
      <h1>Atendimento</h1>
      <Chips<Filter> label="Situação" value={f} onChange={(v) => setParams({ ver: v }, { replace: true })} options={[['aberto', 'Aguardam a equipe'], ['respondido', 'Respondidos'], ['resolvido', 'Resolvidos'], ['todos', 'Todos']]} />
      <Load q={q}>{(l) => l.length ? <section className="card list">{l.map((t) => (
        <Row key={t.id} icon={LifeBuoy} to={`/equipe/atendimento/${t.id}`} title={t.subject} end={<TicketSeal status={t.status} />}
          sub={<>{t.person}{t.shop && ` · ${t.shop}`}{t.plate && ` · ${t.plate}`} · {ago(t.updated_at)}<span className="block one-line">{t.last_body}</span></>} />
      ))}</section> : <Empty icon={LifeBuoy} title="Nenhum atendimento aqui">As pessoas falam com a equipe em Perfil, Ajuda e suporte.</Empty>}</Load>
    </Shell>
  )
}

const READY: [string, string][] = [
  ['Recebi, vou ver', 'Recebemos a sua mensagem. Vamos analisar e respondemos por aqui.'],
  ['Pedir foto do painel', 'Mande, por favor, a km que aparece no painel hoje e conte quando foi digitada a errada. No histórico de km, toque no lápis ao lado do registro para fazer o pedido.'],
  ['Pedir CRLV', 'Para mudar o dono do carro, precisamos do CRLV atualizado. Abra o carro, toque em Transferir veículo e anexe o documento.'],
  ['Corrigido', 'Pronto, corrigimos. Abra o app de novo para ver a mudança.'],
]
export function Ticket() {
  const { id = '' } = useParams()
  const key = `omm-team-${id}`
  const [text, setText] = useState(() => localStorage.getItem(key) ?? '')
  const type = (v: string) => { setText(v); if (v) localStorage.setItem(key, v); else localStorage.removeItem(key) }
  const q = useLoad(() => rpc<TicketFile>('staff_ticket', { p_id: id }), [id])
  async function send(done: boolean) {
    await rpc('staff_reply_ticket', { p_id: id, p_body: text, p_done: done })
    type('')
    toast(done ? 'Atendimento resolvido.' : 'Resposta enviada.')
    await q.reload()
  }
  return (
    <Shell title="Atendimento">
      <Load q={q}>{(t) => (
        <>
          <NextInQueue />
          <div className="row-between"><div><h1>{t.subject}</h1><p className="mut small">Atendimento nº {t.number}</p></div><TicketSeal status={t.status} /></div>
          <div className="cols-chat">
            <div>
              <div className="chat plain-chat">{t.messages.map((m, i) => (
                <div className="contents" key={m.id}>
                  {(i === 0 || isoDay(new Date(t.messages[i - 1].created_at)) !== isoDay(new Date(m.created_at))) && <span className="day">{fmtDay(m.created_at)}</span>}
                  <p className={m.from_team ? 'bubble me-msg' : 'bubble'}>{m.body}<small>{m.from_team ? `${m.author ?? 'Equipe'} · ` : ''}{fmtTime(m.created_at)}</small></p>
                </div>
              ))}</div>
              <section className="card">
                <div className="tags">{READY.map(([k, v]) => <button type="button" className="tag" key={k} onClick={() => type(v)}>{k}</button>)}</div>
                <textarea rows={4} aria-label="Resposta" placeholder={`Escreva para ${t.person.name.split(' ')[0]}…`} maxLength={4000} value={text} onChange={(e) => type(e.target.value)} />
                <div className="pair-btn"><Action disabled={!text.trim()} onRun={() => send(false)}>Responder</Action><Action className="btn ghost" disabled={t.status === 'resolvido' && !text.trim()} onRun={() => send(true)}>{text.trim() ? 'Responder e resolver' : 'Marcar como resolvido'}</Action></div>
                <p className="mut small">A pessoa vê “Equipe O Meu Mecânico”, sem o seu nome.</p>
              </section>
            </div>
            <aside>
              <h2>Quem escreveu</h2>
              <PersonIdent p={t.person} />
              {t.shop && <Ident what="oficina" title={t.shop.trade_name} to={`/equipe/oficina/${t.shop.id}`}><ShopSeal status={t.shop.status} /></Ident>}
              {t.cars.length > 0 && <><h2>{t.plate ? 'Carro do assunto' : 'Carros da pessoa'}</h2>{t.cars.filter((c) => !t.plate || c.plate === t.plate).map((c) => <CarIdent key={c.plate} c={c} />)}</>}
              {t.plate && !t.cars.some((c) => c.plate === t.plate) && <p><Link to={`/equipe/carro/${t.plate}`}>Abrir o carro {t.plate}</Link></p>}
              {t.service_id && <p><Link to={`/equipe/servico/${t.service_id}`}>Abrir o serviço do assunto</Link></p>}
            </aside>
          </div>
        </>
      )}</Load>
    </Shell>
  )
}
