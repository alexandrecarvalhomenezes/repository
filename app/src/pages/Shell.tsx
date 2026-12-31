import { ArrowLeft, Bell, CalendarDays, History, Home, LayoutGrid, MapPin, MessageCircle, User, Users, Wrench } from 'lucide-react'
import { useEffect, useState, type ReactNode } from 'react'
import { Link, NavLink, useLocation, useNavigate } from 'react-router-dom'
import { useAuth } from '../auth'
import { rpc } from '../lib/supabase'
import { Logo } from '../ui'

const OWNER = [['/', 'Início', Home], ['/oficinas', 'Oficinas', MapPin], ['/historico', 'Histórico', History], ['/mensagens', 'Mensagens', MessageCircle], ['/perfil', 'Perfil', User]] as const
const SHOP = [['/', 'Painel', LayoutGrid], ['/agenda', 'Agenda', CalendarDays], ['/servicos', 'Serviços', Wrench], ['/clientes', 'Clientes', Users], ['/perfil', 'Perfil', User]] as const

export type Badges = { notifications: number; messages: number }
let cached: Badges = { notifications: 0, messages: 0 }

/** Page frame. Without a title it is a main screen with the brand; with a title it has a back arrow. */
export default function Shell({ title, back, nav = !title, children }: { title?: string; back?: string; nav?: boolean; children: ReactNode }) {
  const { profile, shop } = useAuth()
  const go = useNavigate()
  const { pathname, key } = useLocation()
  const [badges, setBadges] = useState(cached)
  const tabs = profile?.kind === 'owner' ? OWNER : profile?.kind === 'shop' && shop ? SHOP : null
  const has = !!profile

  useEffect(() => {
    if (!has) return
    let on = true
    const load = () => { rpc<Badges>('my_badges').then((b) => { cached = b; if (on) setBadges(b) }).catch(() => {}) }
    load()
    const t = setInterval(() => { if (!document.hidden) load() }, 60000)
    return () => { on = false; clearInterval(t) }
  }, [pathname, has])
  useEffect(() => { window.scrollTo(0, 0) }, [pathname])

  // The first page of the visit has nothing behind it: the arrow then goes to the start.
  const goBack = () => (back ? go(back) : key === 'default' ? go('/') : go(-1))
  return (
    <div className={nav && tabs ? 'shell with-nav' : 'shell'}>
      <header className="top">
        {title
          ? <><button className="icon-btn" aria-label="Voltar" onClick={goBack}><ArrowLeft size={24} /></button><span className="title">{title}</span></>
          : <Logo light tagline={profile?.kind === 'shop' ? 'Oficina' : undefined} />}
        {has && !title && (
          <Link className="icon-btn" to="/notificacoes" aria-label={badges.notifications ? `Notificações, ${badges.notifications} novas` : 'Notificações'}>
            <Bell size={24} />{badges.notifications > 0 && <span className="dot">{badges.notifications > 99 ? '99+' : badges.notifications}</span>}
          </Link>
        )}
      </header>
      <main className="page">{children}</main>
      {nav && tabs && (
        <nav className="nav" aria-label="Menu principal">
          {tabs.map(([to, label, Icon]) => (
            <NavLink key={to} to={to} end={to === '/'}>
              <Icon size={23} aria-hidden="true" />{label}
              {to === '/mensagens' && badges.messages > 0 && <span className="dot">{badges.messages}</span>}
            </NavLink>
          ))}
        </nav>
      )}
    </div>
  )
}
