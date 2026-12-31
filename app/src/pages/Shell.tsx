import { ArrowLeft, Bell, CalendarDays, ClipboardList, History, Home, Inbox, LayoutGrid, LifeBuoy, MapPin, Menu, MessageCircle, Search, User, Users, Wrench } from 'lucide-react'
import { lazy, Suspense, useEffect, useState, type ReactNode } from 'react'
import { Link, NavLink, useLocation, useNavigate } from 'react-router-dom'
import { useAuth } from '../auth'
import { rpc } from '../lib/supabase'
import { Logo } from '../ui'

const Changes = lazy(async () => ({ default: (await import('../team/kit')).Changes }))

const OWNER = [['/', 'Início', Home], ['/oficinas', 'Oficinas', MapPin], ['/historico', 'Histórico', History], ['/mensagens', 'Mensagens', MessageCircle], ['/perfil', 'Perfil', User]] as const
const SHOP = [['/', 'Painel', LayoutGrid], ['/agenda', 'Agenda', CalendarDays], ['/servicos', 'Serviços', Wrench], ['/clientes', 'Clientes', Users], ['/perfil', 'Perfil', User]] as const
const STAFF = [['/', 'Pendências', Inbox], ['/equipe/buscar', 'Buscar', Search], ['/equipe/atendimento', 'Atendimento', LifeBuoy], ['/equipe/registro', 'Registro', ClipboardList], ['/equipe/mais', 'Mais', Menu]] as const

export type Badges = { notifications: number; messages: number }
let cached: Badges = { notifications: 0, messages: 0 }

/** Page frame. Without a title it is a main screen with the brand; with a title it has a back arrow. */
export default function Shell({ title, back, nav: wanted, children }: { title?: string; back?: string; nav?: boolean; children: ReactNode }) {
  const { profile, shop } = useAuth()
  const team = profile?.kind === 'staff'
  const nav = wanted ?? (team || !title)   // the team always sees its menu
  const go = useNavigate()
  const { pathname, key } = useLocation()
  const [badges, setBadges] = useState(cached)
  const tabs = profile?.kind === 'owner' ? OWNER : profile?.kind === 'shop' && shop ? SHOP : team ? STAFF : null
  const has = !!profile

  useEffect(() => {
    if (!has) return
    let on = true
    const load = () => { (team ? rpc<{ pending: number }>('staff_totals').then((t) => ({ notifications: 0, messages: t.pending })) : rpc<Badges>('my_badges')).then((b) => { cached = b; if (on) setBadges(b) }).catch(() => {}) }
    load()
    const t = setInterval(() => { if (!document.hidden) load() }, 60000)
    return () => { on = false; clearInterval(t) }
  }, [pathname, has, team])
  useEffect(() => { window.scrollTo(0, 0) }, [pathname])

  // The first page of the visit has nothing behind it: the arrow then goes to the start.
  const goBack = () => (back ? go(back) : key === 'default' ? go('/') : go(-1))
  return (
    <div className={`shell${nav && tabs ? ' with-nav' : ''}${team ? ' team' : ''}`}>
      <header className="top">
        {title
          ? <><button className="icon-btn" aria-label="Voltar" onClick={goBack}><ArrowLeft size={24} /></button><span className="title">{title}</span></>
          : <Logo light tagline={profile?.kind === 'shop' ? 'Oficina' : team ? 'Equipe' : undefined} />}
        {has && !title && !team && (
          <Link className="icon-btn" to="/notificacoes" aria-label={badges.notifications ? `Notificações, ${badges.notifications} novas` : 'Notificações'}>
            <Bell size={24} />{badges.notifications > 0 && <span className="dot">{badges.notifications > 99 ? '99+' : badges.notifications}</span>}
          </Link>
        )}
      </header>
      <main className="page">{children}</main>
      {nav && tabs && (
        <nav className="nav" aria-label="Menu principal">
          {tabs.map(([to, label, Icon]) => (
            <NavLink key={to} to={to} end={to === '/'} className={({ isActive }) => (isActive || (team && to === '/equipe/buscar' && /^\/equipe\/(carro|pessoa|oficina|servico)\//.test(pathname)) || (team && to === '/equipe/mais' && /^\/equipe\/(time|imagens)/.test(pathname)) ? 'active' : '')}>
              <Icon size={23} aria-hidden="true" />{label}
              {(to === '/mensagens' || (team && to === '/')) && badges.messages > 0 && <span className="dot">{badges.messages}</span>}
            </NavLink>
          ))}
        </nav>
      )}
      {team && <Suspense><Changes /></Suspense>}
    </div>
  )
}
