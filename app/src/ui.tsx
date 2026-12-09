import type { ReactNode } from 'react'
import { Link } from 'react-router-dom'

export function Logo({ small }: { small?: boolean }) {
  return (
    <Link to="/" className={small ? 'logo small' : 'logo'} aria-label="O Meu Mecânico, início">
      <span className="plate" aria-hidden="true">
        <svg viewBox="0 0 24 24" width="18" height="18"><path d="M5 12.5l4.2 4.2L19 7" fill="none" stroke="currentColor" strokeWidth="3" strokeLinecap="round" strokeLinejoin="round" /></svg>
      </span>
      <span>O Meu Mecânico</span>
    </Link>
  )
}

export function AuthShell({ title, subtitle, children, footer }: { title: string; subtitle?: string; children: ReactNode; footer?: ReactNode }) {
  return (
    <main className="auth">
      <Logo />
      <section className="card">
        <h1>{title}</h1>
        {subtitle && <p className="mut">{subtitle}</p>}
        {children}
      </section>
      {footer && <div className="auth-foot">{footer}</div>}
    </main>
  )
}

export function Field({ label, hint, error, children }: { label: string; hint?: string; error?: string; children: ReactNode }) {
  return (
    <label className={error ? 'field has-error' : 'field'}>
      <span className="label">{label}</span>
      {children}
      {error ? <span className="err" role="alert">{error}</span> : hint ? <span className="hint">{hint}</span> : null}
    </label>
  )
}

export function Alert({ kind = 'bad', children }: { kind?: 'bad' | 'ok' | 'wait'; children: ReactNode }) {
  return <div className={`alert ${kind}`} role={kind === 'bad' ? 'alert' : 'status'}>{children}</div>
}

export function Spinner() {
  return <div className="center"><div className="spin" aria-label="Carregando" /></div>
}
