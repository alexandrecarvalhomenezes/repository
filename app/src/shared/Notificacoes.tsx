import { BellOff, Settings } from 'lucide-react'
import { useState } from 'react'
import { Link, useNavigate } from 'react-router-dom'
import { useAuth } from '../auth'
import { fmtDay, fmtTime } from '../lib/br'
import { view, type Notice } from '../lib/notices'
import { rows, supabase } from '../lib/supabase'
import Shell from '../pages/Shell'
import { EscolhasForm } from './Escolhas'
import { Action, Alert, Empty, Load, Tabs, toast, useLoad } from '../ui'

export default function Notificacoes() {
  const nav = useNavigate()
  const [tab, setTab] = useState<'todas' | 'servicos' | 'lembretes'>('todas')
  const q = useLoad(() => rows<Notice[]>(supabase.from('notifications').select('id, kind, ref_id, due_at, read_at, data').lte('due_at', new Date().toISOString()).order('due_at', { ascending: false }).limit(150)), [])
  const mark = (ids: string[]) => rows(supabase.from('notifications').update({ read_at: new Date().toISOString() }).in('id', ids))
  return (
    <Shell title="Notificações">
      <Tabs label="Filtro" value={tab} onChange={setTab} options={[['todas', 'Todas'], ['servicos', 'Serviços'], ['lembretes', 'Lembretes']]} />
      <Load q={q}>{(all) => {
        const list = all.map((n) => ({ n, v: view(n) })).filter(({ v }) => tab === 'todas' || (tab === 'lembretes') === !!v.reminder)
        const unread = all.filter((n) => !n.read_at)
        const days = [...new Set(list.map(({ n }) => fmtDay(n.due_at)))]
        return (
          <>
            {unread.length > 0 && <Action className="btn plain sm" onRun={async () => { await mark(unread.map((n) => n.id)); await q.reload() }}>Marcar todas como lidas</Action>}
            {!list.length && <Empty icon={BellOff} title="Nenhum aviso">As novidades do {tab === 'lembretes' ? 'plano de manutenção' : 'app'} aparecem aqui.</Empty>}
            {days.map((d) => (
              <section key={d}><h2>{d}</h2><div className="card list">
                {list.filter(({ n }) => fmtDay(n.due_at) === d).map(({ n, v }) => (
                  <button key={n.id} className={n.read_at ? 'row' : 'row unread'} onClick={() => { if (!n.read_at) mark([n.id]).catch(() => {}); nav(v.to) }}>
                    <span className={n.read_at ? 'ico' : 'ico orange'}><v.icon size={20} aria-hidden="true" /></span>
                    <span className="row-main"><b>{v.title}{!n.read_at && <span className="sr"> (nova)</span>}</b><span className="small">{v.text}</span></span><span className="mut small">{fmtTime(n.due_at)}</span>
                  </button>
                ))}</div></section>
            ))}
            <Link className="btn ghost block" to="/preferencias"><Settings size={20} />Escolher avisos</Link>
          </>
        )
      }}</Load>
    </Shell>
  )
}

const OPTIONS = [
  ['manutencao', 'Lembretes de manutenção', 'Revisões e trocas previstas', 'owner'],
  ['orcamentos', 'Orçamentos', 'Novos orçamentos e respostas', 'all'],
  ['status', 'Status do carro', 'Diagnóstico, pronto, retirada', 'owner'],
  ['mensagens', 'Mensagens', 'Novas mensagens no chat', 'all'],
  ['novidades', 'Novidades e ofertas', 'Conteúdo opcional', 'all'],
] as const

export function Preferencias() {
  const { profile, session, refreshProfile } = useAuth()
  const [prefs, setPrefs] = useState(profile?.notify_prefs ?? {})
  async function set(key: string, on: boolean) {
    const before = prefs
    const next = { ...prefs, [key]: on }
    setPrefs(next)
    try { await rows(supabase.from('profiles').update({ notify_prefs: next }).eq('id', session!.user.id)); await refreshProfile() } catch (e) { setPrefs(before); toast((e as Error).message, 'bad') }
  }
  return (
    <Shell title="Preferências de aviso">
      {profile?.kind === 'owner' && <EscolhasForm />}
      <h1>Escolha o que quer receber</h1>
      <section className="card list">
        {OPTIONS.filter((o) => o[3] === 'all' || profile?.kind === o[3]).map(([k, t, d]) => (
          <label className="row" key={k}><span className="row-main"><b>{t}</b><span className="mut small">{d}</span></span>
            <input type="checkbox" role="switch" className="switch" checked={k === 'novidades' ? prefs[k] === true : prefs[k] !== false} onChange={(e) => set(k, e.target.checked)} /></label>
        ))}
      </section>
      <Alert kind="info" title="Você no controle">Pedidos de acesso, serviços para confirmar, agendamentos e transferências chegam sempre. Os avisos aparecem dentro do app, e lembretes não chegam de madrugada.</Alert>
    </Shell>
  )
}
