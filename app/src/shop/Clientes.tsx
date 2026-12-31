import { CalendarPlus, Car, MessageCircle, Phone, Plus, Search, Users } from 'lucide-react'
import { useState } from 'react'
import { Link, useParams } from 'react-router-dom'
import { digits, fmtDate, maskPhone, validPhone } from '../lib/br'
import { rows, supabase } from '../lib/supabase'
import Shell from '../pages/Shell'
import { Action, Alert, Avatar, Chips, Empty, Field, Load, Row, Sheet, toast } from '../ui'
import { ProCard } from './ProOnly'
import { STAGES, isPro, useClients, useShop, type Client, type Stage } from './useShop'

const KEYS = Object.keys(STAGES) as Stage[]
export const StagePill = ({ s }: { s: Stage }) => <span className={`pill ${STAGES[s].tone}`}>{STAGES[s].label}</span>

export default function Clientes() {
  const shop = useShop()
  const q = useClients()
  const [text, setText] = useState('')
  const [stage, setStage] = useState<Stage | 'todos'>('todos')
  const [adding, setAdding] = useState(false)
  const t = text.trim().toLowerCase()
  return (
    <Shell>
      <div className="row-between"><h1>Clientes</h1>{isPro(shop.plan) && <button className="btn primary sm" onClick={() => setAdding(true)}><Plus size={18} />Contato</button>}</div>
      <div className="search"><Search size={20} /><input type="search" aria-label="Buscar contato, veículo ou lead" placeholder="Contato, veículo ou lead" value={text} onChange={(e) => setText(e.target.value)} /></div>
      <Load q={q}>{(all) => {
        const list = all.filter((c) => (stage === 'todos' || c.stage === stage) && `${c.name} ${c.plate ?? ''} ${c.car ?? ''} ${STAGES[c.stage].label}`.toLowerCase().includes(t))
        return (
          <>
            <Chips<Stage | 'todos'> label="Etapa" value={stage} onChange={setStage} options={[['todos', `Todos · ${all.length}`], ...KEYS.map((k) => [k, `${STAGES[k].label} · ${all.filter((c) => c.stage === k).length}`] as [Stage, string])]} />
            {list.length ? <section className="card list">{list.map((c) => <Link className="row" key={c.id} to={`/clientes/${c.id}`}><Avatar name={c.name} /><span className="row-main"><b>{c.name}</b><span className="mut small">{c.car ? `${c.car} · ${c.plate}` : c.phone ? maskPhone(c.phone) : 'Sem carro liberado'}</span></span><StagePill s={c.stage} /></Link>)}</section>
              : <Empty icon={Users} title={all.length ? 'Ninguém neste filtro' : 'Nenhum cliente ainda'}>{all.length ? 'Mude a etapa ou a busca.' : 'Quem mandar mensagem, agendar ou liberar o carro aparece aqui sozinho.'}</Empty>}
          </>
        )
      }}</Load>
      {!isPro(shop.plan) && <ProCard>Anotações, contatos próprios e orçamento pelo app.</ProCard>}
      {adding && <Novo onClose={() => setAdding(false)} onSaved={async () => { setAdding(false); await q.reload() }} />}
    </Shell>
  )
}

function Novo({ onClose, onSaved }: { onClose: () => void; onSaved: () => Promise<void> }) {
  const shop = useShop()
  const [name, setName] = useState('')
  const [phone, setPhone] = useState('')
  const [error, setError] = useState('')
  return (
    <Sheet title="Novo contato" onClose={onClose}>
      {error && <Alert>{error}</Alert>}
      <Field label="Nome"><input value={name} maxLength={120} onChange={(e) => setName(e.target.value)} /></Field>
      <Field label="Telefone (opcional)"><input type="tel" inputMode="tel" value={phone} onChange={(e) => setPhone(maskPhone(e.target.value))} /></Field>
      <Action className="btn primary block" onRun={async () => {
        if (name.trim().length < 2) return setError('Informe o nome.')
        if (phone && !validPhone(phone)) return setError('Informe o telefone com DDD.')
        await rows(supabase.from('crm_contacts').insert({ shop_id: shop.id, name: name.trim(), phone: digits(phone) || null, source: 'manual' }))
        toast('Contato salvo.')
        await onSaved()
      }}>Salvar contato</Action>
    </Sheet>
  )
}

export function Cliente() {
  const { id = '' } = useParams()
  const q = useClients()
  return <Shell title="Cliente"><Load q={q}>{(all) => { const c = all.find((x) => x.id === id); return c ? <Ver key={c.id} c={c} reload={q.reload} /> : <Empty icon={Users} title="Cliente não encontrado" action={<Link className="btn primary" to="/clientes">Ver clientes</Link>} /> }}</Load></Shell>
}
function Ver({ c, reload }: { c: Client; reload: () => Promise<void> }) {
  const shop = useShop()
  const pro = isPro(shop.plan)
  const [notes, setNotes] = useState(c.notes ?? '')
  const save = async (row: Record<string, unknown>, text: string) => { await rows(supabase.from('crm_contacts').update(row).eq('id', c.id)); toast(text); await reload() }
  return (
    <>
      <section className="card row plain-row"><Avatar name={c.name} /><span className="row-main"><b className="big-name">{c.name}</b><span className="mut small">{c.last_service ? `Último serviço em ${fmtDate(c.last_service)}` : 'Ainda sem serviço'}</span></span><StagePill s={c.stage} /></section>
      <h2>Etapa</h2>
      <Chips label="Etapa" value={c.stage} onChange={(stage) => save({ stage }, 'Etapa alterada.').catch((e) => toast(e.message, 'bad'))} options={KEYS.map((k) => [k, STAGES[k].label])} />
      <section className="card list">
        {c.plate && <Row icon={Car} title={c.car} sub={c.plate} to={`/placa/${c.plate}`} />}
        {c.conversation_id && <Row icon={MessageCircle} title="Abrir conversa" to={`/mensagens/${c.conversation_id}`} />}
        {c.phone && <a className="row" href={`tel:${digits(c.phone)}`}><span className="ico"><Phone size={20} /></span><span className="row-main"><b>{maskPhone(c.phone)}</b><span className="mut small">Ligar</span></span></a>}
        <Row icon={CalendarPlus} title="Agendar serviço" to={`/agenda/novo?cliente=${c.id}`} />
      </section>
      {pro ? <section className="card"><Field label="Anotações" hint="Só a sua empresa vê."><textarea rows={4} maxLength={2000} value={notes} onChange={(e) => setNotes(e.target.value)} /></Field><Action className="btn ghost block" disabled={notes === (c.notes ?? '')} onRun={() => save({ notes: notes.trim() || null }, 'Anotação salva.')}>Salvar anotação</Action></section>
        : <ProCard>Guarde anotações sobre cada cliente.</ProCard>}
    </>
  )
}
