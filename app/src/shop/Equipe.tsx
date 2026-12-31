import { Check, Crown, Plus, UserRound } from 'lucide-react'
import { useState } from 'react'
import { Link } from 'react-router-dom'
import { isoDay, todayISO } from '../lib/br'
import type { Appointment, PublicShop, Review } from '../lib/data'
import { rows, rpc, supabase, type Plan } from '../lib/supabase'
import { Bars, ReviewItem } from '../owner/PerfilOficina'
import Shell from '../pages/Shell'
import { Action, Alert, Avatar, Empty, Field, Load, Seal, Sheet, toast, useLoad } from '../ui'
import { useMechanics, useShop, type Mechanic } from './useShop'

export function Mecanicos() {
  const shop = useShop()
  const q = useMechanics()
  const jobs = useLoad(() => rpc<Appointment[]>('my_appointments', { p_from: new Date(`${todayISO()}T00:00`).toISOString() }), [])
  const [edit, setEdit] = useState<Mechanic | 'novo' | null>(null)
  const today = (id: string) => (jobs.data ?? []).filter((a) => a.mechanic_id === id && a.status !== 'cancelado' && a.status !== 'recusado' && isoDay(new Date(a.starts_at)) === todayISO()).length
  const busy = (id: string) => (jobs.data ?? []).some((a) => a.mechanic_id === id && a.status === 'confirmado' && (a.os_status === 'diagnostico' || a.os_status === 'execucao'))
  return (
    <Shell title="Mecânicos">
      <Load q={q}>{(all) => {
        const full = shop.plan !== 'plus' && all.filter((m) => m.active).length >= 1
        return (
          <>
            {!all.length && <Empty icon={UserRound} title="Nenhum mecânico">Cadastre quem faz o serviço. O nome aparece na ordem de serviço e no histórico do dono.</Empty>}
            {all.length > 0 && <section className="card list">{all.map((m) => (
              <button className="row" key={m.id} onClick={() => setEdit(m)}><Avatar name={m.name} /><span className="row-main"><b>{m.name}</b><span className="mut small">{[m.specialty, m.active && `${today(m.id)} ${today(m.id) === 1 ? 'serviço' : 'serviços'} hoje`].filter(Boolean).join(' · ')}</span></span>
                {!m.active ? <Seal kind="neutro">Fora da equipe</Seal> : busy(m.id) ? <Seal kind="pendente">Ocupado</Seal> : <Seal kind="ok">Disponível</Seal>}</button>
            ))}</section>}
            {full ? <Link className="card row plain-row" to="/planos"><span className="ico orange"><Crown size={20} /></span><span className="row-main"><b>Mais mecânicos no plano Plus</b><span className="mut small">Agenda por profissional e mais de um carro no mesmo horário.</span></span></Link>
              : <div className="foot"><button className="btn primary block" onClick={() => setEdit('novo')}><Plus size={20} />Adicionar mecânico</button></div>}
          </>
        )
      }}</Load>
      {edit && <Editar m={edit === 'novo' ? null : edit} onClose={() => setEdit(null)} onSaved={async () => { setEdit(null); await q.reload() }} />}
    </Shell>
  )
}
function Editar({ m, onClose, onSaved }: { m: Mechanic | null; onClose: () => void; onSaved: () => Promise<void> }) {
  const shop = useShop()
  const [name, setName] = useState(m?.name ?? '')
  const [specialty, setSpecialty] = useState(m?.specialty ?? '')
  const save = async (extra: Record<string, unknown> = {}) => {
    if (name.trim().length < 2) throw new Error('Informe o nome.')
    const row = { name: name.trim(), specialty: specialty.trim() || null, ...extra }
    await rows(m ? supabase.from('mechanics').update(row).eq('id', m.id) : supabase.from('mechanics').insert({ ...row, shop_id: shop.id }))
    toast('Equipe atualizada.')
    await onSaved()
  }
  return (
    <Sheet title={m ? m.name : 'Novo mecânico'} onClose={onClose}>
      <Field label="Nome"><input value={name} maxLength={80} onChange={(e) => setName(e.target.value)} /></Field>
      <Field label="Especialidade (opcional)"><input value={specialty} maxLength={80} onChange={(e) => setSpecialty(e.target.value)} placeholder="Ex.: freios e suspensão" /></Field>
      <Action className="btn primary block" onRun={() => save()}>Salvar</Action>
      {m && <Action className={m.active ? 'btn danger block' : 'btn ghost block'} onRun={() => save({ active: !m.active })}>{m.active ? 'Tirar da equipe' : 'Voltar para a equipe'}</Action>}
    </Sheet>
  )
}

const PLANS: { id: Plan; name: string; price: string; items: string[] }[] = [
  { id: 'gratis', name: 'Grátis', price: 'R$ 0 por mês', items: ['Perfil no mapa e no ranking', 'Chat com clientes', 'Agenda de 1 mecânico', 'Registro de serviços'] },
  { id: 'pro', name: 'Pro', price: 'Valor a definir', items: ['Tudo do Grátis', 'Clientes com anotações', 'Checklist de entrada e ordem de serviço', 'Orçamento com aprovação no app', 'Resultado do mês'] },
  { id: 'plus', name: 'Plus', price: 'Valor a definir', items: ['Tudo do Pro', 'Vários mecânicos', 'Agenda por profissional'] },
]
export function Planos() {
  const shop = useShop()
  const q = useLoad(() => rows<{ plan: Plan }[]>(supabase.from('plan_requests').select('plan').eq('shop_id', shop.id).order('created_at', { ascending: false }).limit(1)), [shop.id])
  const asked = q.data?.[0]?.plan
  return (
    <Shell title="Planos">
      {PLANS.map((p) => (
        <section className={p.id === shop.plan ? 'card plan now' : 'card plan'} key={p.id}>
          <div className="row-between"><h2>{p.name}</h2>{p.id === shop.plan && <Seal kind="ok">Plano atual</Seal>}</div>
          <p className="mut">{p.price}</p>
          <ul className="ticks">{p.items.map((i) => <li key={i}><Check size={18} aria-hidden="true" />{i}</li>)}</ul>
          {p.id !== shop.plan && (asked === p.id ? <Alert kind="wait">Pedido enviado. A equipe entra em contato.</Alert>
            : <Action className={p.id === 'gratis' ? 'btn ghost block' : 'btn primary block'} onRun={async () => { await rows(supabase.from('plan_requests').insert({ shop_id: shop.id, plan: p.id })); toast('Pedido enviado.'); await q.reload() }}>{p.id === 'gratis' ? 'Voltar para o Grátis' : `Quero o ${p.name}`}</Action>)}
        </section>
      ))}
      <p className="mut small">A troca vale a partir do próximo ciclo. Ao diminuir o plano, nada é apagado: os recursos só ficam bloqueados.</p>
    </Shell>
  )
}

export function MinhasAvaliacoes() {
  const shop = useShop()
  const q = useLoad(async () => {
    const [list, me] = await Promise.all([rpc<Review[]>('shop_reviews', { p_shop: shop.id }), rpc<PublicShop[]>('shops_public', { p_id: shop.id })])
    return { list, me: me[0] }
  }, [shop.id])
  return (
    <Shell title="Avaliações">
      <Load q={q}>{({ list, me }) => (
        <>
          {me && me.n > 0 && <section className="card"><p className="big center-text">{Number(me.stars).toFixed(1).replace('.', ',')}</p><p className="center-text mut">{me.n} {me.n === 1 ? 'avaliação' : 'avaliações'}</p><Bars s={me} /></section>}
          {!list.length && <Empty icon={UserRound} title="Ainda sem avaliações">O app convida o dono a avaliar depois que ele confirma o serviço.</Empty>}
          {list.map((r) => <section className="card" key={r.service_id}><ReviewItem r={r} />{!r.shop_reply && <Responder id={r.service_id} onDone={q.reload} />}</section>)}
        </>
      )}</Load>
    </Shell>
  )
}
function Responder({ id, onDone }: { id: string; onDone: () => Promise<void> }) {
  const [open, setOpen] = useState(false)
  const [text, setText] = useState('')
  if (!open) return <button className="btn ghost sm" onClick={() => setOpen(true)}>Responder</button>
  return <div className="sub-form"><Field label="Sua resposta" hint="Aparece para todos no perfil da empresa."><textarea rows={3} maxLength={1000} value={text} onChange={(e) => setText(e.target.value)} /></Field><Action className="btn primary block" disabled={!text.trim()} onRun={async () => { await rpc('reply_rating', { p_service: id, p_reply: text }); toast('Resposta publicada.'); await onDone() }}>Publicar resposta</Action></div>
}
