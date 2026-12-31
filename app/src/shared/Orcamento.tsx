import { CalendarDays, Clock, FileText, MessageCircle } from 'lucide-react'
import { useState } from 'react'
import { Link, useNavigate, useParams } from 'react-router-dom'
import { useAuth } from '../auth'
import { fmtDate, todayISO } from '../lib/br'
import { ITEM_KIND, type Quote, type QuoteItem } from '../lib/data'
import { brl } from '../lib/services'
import { rpc } from '../lib/supabase'
import Shell from '../pages/Shell'
import { Action, Alert, Empty, Info, Load, PlateTag, Seal, ask, toast, useLoad } from '../ui'

const sum = (l: QuoteItem[]) => l.reduce((t, i) => t + Number(i.value), 0)

export default function Orcamento() {
  const { id = '' } = useParams()
  const { profile } = useAuth()
  const q = useLoad(async () => (await rpc<Quote[]>('my_quotes', { p_id: id }))[0] ?? null, [id])
  return <Shell title="Orçamento"><Load q={q}>{(x) => !x ? <Empty icon={FileText} title="Orçamento não encontrado" action={<Link className="btn primary" to="/">Ir para o início</Link>} /> : <Ver key={x.status} x={x} owner={profile?.kind === 'owner'} reload={q.reload} />}</Load></Shell>
}

function Ver({ x, owner, reload }: { x: Quote; owner: boolean; reload: () => Promise<void> }) {
  const nav = useNavigate()
  const expired = x.status === 'enviado' && x.valid_until < todayISO()
  const canAnswer = owner && x.status === 'enviado' && !expired
  const [on, setOn] = useState(() => new Set(x.items.filter((i) => (x.status === 'respondido' ? i.approved : i.need === 'nec')).map((i) => i.id)))   // recommended items start off
  const picked = x.items.filter((i) => on.has(i.id))
  const toggle = (i: string) => setOn((s) => { const n = new Set(s); if (!n.delete(i)) n.add(i); return n })
  async function answer(items: string[]) {
    await rpc('answer_quote', { p_quote: x.id, p_items: items })
    toast(items.length ? 'Itens aprovados. A oficina já foi avisada.' : 'Orçamento recusado. A oficina foi avisada.')
    await reload()
  }
  async function refuse() {
    if (await ask({ title: 'Recusar o orçamento inteiro?', text: 'Nenhum item será feito. Se mudar de ideia, a oficina precisa enviar outro orçamento.', ok: 'Recusar orçamento', danger: true })) await answer([])
  }
  const group = (need: 'nec' | 'rec', title: string) => {
    const list = x.items.filter((i) => i.need === need)
    return list.length > 0 && (
      <section className="card">
        <h2>{title} ({list.length})</h2>
        {list.map((i) => (
          <label className="quote-item" key={i.id}>
            {(canAnswer || x.status === 'respondido') && <input type="checkbox" checked={on.has(i.id)} disabled={!canAnswer} onChange={() => toggle(i.id)} />}
            <span className="row-main"><b>{i.description}</b><span className="mut small">{ITEM_KIND[i.kind]}</span></span><b>{brl(i.value)}</b>
          </label>
        ))}
      </section>
    )
  }
  return (
    <>
      <h1>{x.title}</h1>
      <p className="mut">{owner ? x.shop_name : x.client ?? 'Cliente'}{x.plate && <> · {x.brand} {x.model} <PlateTag>{x.plate}</PlateTag></>}</p>
      <div className="pills">{x.status === 'respondido' ? (picked.length ? <Seal kind="confirmado">Aprovado</Seal> : <Seal kind="contestado">Recusado</Seal>) : expired ? <Seal kind="contestado">Vencido</Seal> : <Seal kind="pendente">Aguardando aprovação</Seal>}</div>
      {canAnswer && <p>Escolha o que deseja aprovar. Só o que você marcar será feito.</p>}
      {expired && owner && <Alert kind="wait">Este orçamento venceu. Peça um novo à oficina.</Alert>}
      {group('nec', 'Necessários')}
      {group('rec', 'Recomendados')}
      {x.note && <p className="reply">{x.note}</p>}
      <section className="card">
        <p className="total" aria-live="polite"><span>{canAnswer ? 'Total a aprovar' : x.status === 'respondido' ? 'Total aprovado' : 'Valor total'}</span><b>{brl(sum(canAnswer || x.status === 'respondido' ? picked : x.items))}</b></p>
        {canAnswer && picked.length < x.items.length && <p className="mut small">Orçamento completo: {brl(sum(x.items))}</p>}
      </section>
      <section className="card list">
        <Info icon={CalendarDays} label={x.answered_at ? 'Respondido em' : 'Vale até'}>{fmtDate(x.answered_at ?? x.valid_until)}</Info>
        {x.lead_time && <Info icon={Clock} label="Prazo do serviço">{x.lead_time}</Info>}
      </section>
      {canAnswer ? (
        <div className="foot">
          <Action className="btn primary block" disabled={!picked.length} onRun={() => answer([...on])}>Aprovar itens selecionados</Action>
          <Action className="btn ghost danger block" onRun={refuse}>Recusar orçamento</Action>
        </div>
      ) : (
        <div className="foot">
          {x.appointment_id && <Link className="btn primary block" to={`/agendamento/${x.appointment_id}`}>Ver ordem de serviço</Link>}
          {owner && <Action className="btn ghost block" icon={MessageCircle} onRun={async () => nav(`/mensagens/${await rpc<string>('open_conversation', { p_shop: x.shop_id, p_plate: x.plate })}`)}>Falar com a oficina</Action>}
        </div>
      )}
    </>
  )
}
