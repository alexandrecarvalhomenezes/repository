import { FileText, Plus, Send, Trash2 } from 'lucide-react'
import { useRef, useState } from 'react'
import { Link, useNavigate, useSearchParams } from 'react-router-dom'
import { addDays, fmtDate, todayISO } from '../lib/br'
import { ITEM_KIND, type Quote } from '../lib/data'
import { brl, maskMoney, moneyValue } from '../lib/services'
import { rpc } from '../lib/supabase'
import Shell from '../pages/Shell'
import { Action, Alert, Empty, Field, Load, Row, Seal, Tabs, toast, useLoad } from '../ui'
import { ProOnly } from './ProOnly'
import { isPro, useShop } from './useShop'

type Item = { key: number; description: string; kind: keyof typeof ITEM_KIND; value: string; need: 'nec' | 'rec' }

export default function NovoOrcamento() {
  const shop = useShop()
  const nav = useNavigate()
  const [params] = useSearchParams()
  const plate = params.get('placa')
  const appointment = params.get('agendamento')
  const key = useRef(2)
  const [title, setTitle] = useState('')
  const [lead, setLead] = useState('')
  const [valid, setValid] = useState(addDays(todayISO(), 7))
  const [note, setNote] = useState('')
  const [items, setItems] = useState<Item[]>([{ key: 1, description: '', kind: 'peca', value: '', need: 'nec' }])
  const [error, setError] = useState('')
  const edit = (k: number, v: Partial<Item>) => { setItems((l) => l.map((i) => (i.key === k ? { ...i, ...v } : i))); setError('') }
  const total = (need?: 'nec' | 'rec') => items.filter((i) => !need || i.need === need).reduce((t, i) => t + moneyValue(i.value), 0)

  async function send() {
    if (!title.trim()) return setError('Dê um nome para o orçamento.')
    if (!items.length || items.some((i) => !i.description.trim() || !moneyValue(i.value))) return setError('Preencha o nome e o valor de cada item, ou remova a linha.')
    const id = await rpc<string>('send_quote', {
      p_plate: plate, p_appointment: appointment, p_title: title, p_note: note || null, p_lead: lead || null, p_valid: valid,
      p_items: items.map((i) => ({ description: i.description.trim(), kind: i.kind, value: moneyValue(i.value), need: i.need })),
    })
    toast('Orçamento enviado para aprovação.')
    nav(`/orcamento/${id}`, { replace: true })
  }
  if (!isPro(shop.plan)) return <Shell title="Novo orçamento"><ProOnly>Envie o orçamento item por item e receba a aprovação do dono pelo app.</ProOnly></Shell>
  if (!plate && !appointment) return <Shell title="Novo orçamento"><Empty icon={FileText} title="Escolha o carro" action={<Link className="btn primary" to="/servicos?aba=veiculos">Ver veículos</Link>}>Abra o carro ou o agendamento e toque em Montar orçamento.</Empty></Shell>
  return (
    <Shell title="Novo orçamento">
      {error && <Alert>{error}</Alert>}
      <section className="card">
        <Field label="Nome do orçamento"><input value={title} maxLength={120} onChange={(e) => setTitle(e.target.value)} placeholder="Ex.: revisão de freios" /></Field>
        <div className="pair">
          <Field label="Prazo do serviço"><input value={lead} maxLength={80} onChange={(e) => setLead(e.target.value)} placeholder="Ex.: 1 dia" /></Field>
          <Field label="Vale até"><input type="date" min={todayISO()} max={addDays(todayISO(), 90)} value={valid} onChange={(e) => setValid(e.target.value)} /></Field>
        </div>
      </section>
      <h2>Itens</h2>
      {items.map((i, n) => (
        <section className="card" key={i.key} aria-label={`Item ${n + 1}`}>
          <Tabs label="Importância" value={i.need} onChange={(need) => edit(i.key, { need })} options={[['nec', 'Necessário'], ['rec', 'Recomendado']]} />
          <Field label={`Item ${n + 1}`}><input value={i.description} maxLength={200} onChange={(e) => edit(i.key, { description: e.target.value })} placeholder="Ex.: pastilhas de freio" /></Field>
          <div className="pair">
            <Field label="Tipo"><select value={i.kind} onChange={(e) => edit(i.key, { kind: e.target.value as Item['kind'] })}>{Object.entries(ITEM_KIND).map(([k, t]) => <option key={k} value={k}>{t}</option>)}</select></Field>
            <Field label="Valor (R$)"><input inputMode="numeric" value={i.value} onChange={(e) => edit(i.key, { value: maskMoney(e.target.value) })} placeholder="0,00" /></Field>
          </div>
          {items.length > 1 && <button className="btn danger sm" onClick={() => setItems((l) => l.filter((x) => x.key !== i.key))}><Trash2 size={18} />Remover item</button>}
        </section>
      ))}
      {items.length < 60 && <button className="btn ghost block gap" onClick={() => setItems((l) => [...l, { key: key.current++, description: '', kind: 'peca', value: '', need: 'nec' }])}><Plus size={20} />Adicionar item</button>}
      <section className="card">
        <Field label="Recado para o dono (opcional)"><textarea rows={2} maxLength={1000} value={note} onChange={(e) => setNote(e.target.value)} /></Field>
        <p className="total"><span>Valor total</span><b>{brl(total())}</b></p>
        <p className="mut small">Necessários {brl(total('nec'))} · recomendados {brl(total('rec'))}. O dono escolhe item por item.</p>
      </section>
      <div className="foot"><Action className="btn primary block" icon={Send} onRun={send}>Enviar para aprovação</Action></div>
    </Shell>
  )
}

export function Orcamentos() {
  const q = useLoad(() => rpc<Quote[]>('my_quotes'), [])
  return (
    <Shell title="Orçamentos">
      <Load q={q}>{(l) => !l.length ? <Empty icon={FileText} title="Nenhum orçamento">Monte um orçamento pela ordem de serviço ou pela página do carro.</Empty> : (
        <section className="card list">{l.map((x) => {
          const ok = x.items.filter((i) => i.approved)
          const late = x.status === 'enviado' && x.valid_until < todayISO()
          return <Row key={x.id} icon={FileText} to={`/orcamento/${x.id}`} title={x.title} sub={`${x.client ?? 'Cliente'}${x.plate ? ` · ${x.plate}` : ''} · ${brl((x.status === 'respondido' ? ok : x.items).reduce((t, i) => t + Number(i.value), 0))} · ${fmtDate(x.created_at)}`}
            end={x.status === 'respondido' ? <Seal kind={ok.length ? 'confirmado' : 'contestado'}>{ok.length ? 'Aprovado' : 'Recusado'}</Seal> : <Seal kind={late ? 'contestado' : 'pendente'}>{late ? 'Vencido' : 'Aguardando'}</Seal>} />
        })}</section>
      )}</Load>
    </Shell>
  )
}
