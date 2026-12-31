import { AlertTriangle, Bell, CalendarClock, Camera, Check, ChevronRight, Clock, Loader2, ShieldCheck, Star, UserRound, X, XCircle, type LucideIcon } from 'lucide-react'
import { useCallback, useEffect, useRef, useState, type ReactNode } from 'react'
import { Link } from 'react-router-dom'

// Official artwork from the brand manual: below 48 px only the simplified plate may be used.
export function Logo({ light, tagline }: { light?: boolean; tagline?: string }) {
  return (
    <Link to="/" className={light ? 'logo light' : 'logo'} aria-label="O Meu Mecânico, início">
      <img src="/logo-app.svg" alt="" width="42" height="28" />
      <span>O Meu Mecânico{tagline && <small>{tagline}</small>}</span>
    </Link>
  )
}

export function AuthShell({ title, subtitle, children, footer }: { title: string; subtitle?: string; children: ReactNode; footer?: ReactNode }) {
  return (
    <div className="shell">
      <header className="top"><Logo light /></header>
      <main className="page sheet">
        <div className="center-text"><h1>{title}</h1>{subtitle && <p className="mut">{subtitle}</p>}</div>
        <section className="card">{children}</section>
        {footer && <div className="auth-foot">{footer}</div>}
      </main>
    </div>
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

export function Alert({ kind = 'bad', title, children }: { kind?: 'bad' | 'ok' | 'wait' | 'info'; title?: string; children?: ReactNode }) {
  const Icon = kind === 'ok' ? Check : kind === 'info' ? ShieldCheck : AlertTriangle
  return (
    <div className={`alert ${kind}`} role={kind === 'bad' ? 'alert' : 'status'}>
      <Icon size={20} aria-hidden="true" />
      <div>{title && <b>{title}</b>}{children}</div>
    </div>
  )
}

/** Grey outline of the page while the data arrives. */
export function Spinner() {
  return <div className="skeleton" role="status" aria-label="Carregando">{[0, 1, 2, 3].map((i) => <div className="sk" key={i}><i /><span><b /><b /></span></div>)}</div>
}

// ---------- loading data ----------
export type Loaded<T> = { data: T | undefined; error: string; reload: () => Promise<void> }
/** Loads on mount and again when the connection comes back. Keeps the last data on screen if a reload fails. */
export function useLoad<T>(load: () => Promise<T>, deps: unknown[]): Loaded<T> {
  const [data, setData] = useState<T>()
  const [error, setError] = useState('')
  const last = useRef(0)
  // oxlint-disable-next-line react-hooks/exhaustive-deps -- the caller lists the dependencies
  const run = useCallback(async () => {
    const turn = ++last.current
    try {
      const d = await load()
      if (turn === last.current) { setData(d); setError('') }
    } catch (e) {
      if (turn === last.current) setError((e as Error).message)
    }
  }, deps)
  const first = useRef(true)
  useEffect(() => {
    // Another day, month or car: the old answer must not stay on screen as if it were the new one.
    if (!first.current) setData(undefined)
    first.current = false
    run()
    window.addEventListener('online', run)
    return () => { last.current++; window.removeEventListener('online', run) }
  }, [run])
  return { data, error, reload: run }
}
export function Load<T>({ q, children }: { q: Loaded<T>; children: (data: T) => ReactNode }) {
  if (q.data !== undefined) return <>{children(q.data)}</>
  if (!q.error) return <Spinner />
  return (
    <div className="empty-state">
      <span className="round bad"><AlertTriangle size={30} /></span>
      <h2>Não conseguimos carregar</h2>
      <p className="mut">{q.error}</p>
      <button className="btn primary" onClick={q.reload}>Tentar novamente</button>
    </div>
  )
}
export function Empty({ icon: Icon, title, children, action }: { icon: LucideIcon; title: string; children?: ReactNode; action?: ReactNode }) {
  return <div className="empty-state"><span className="round"><Icon size={30} /></span><h2>{title}</h2>{children && <p className="mut">{children}</p>}{action}</div>
}

// ---------- status seals: always icon + text, never only colour ----------
const SEALS = {
  verificado: ['ok', ShieldCheck], confirmado: ['blue', Check], analise: ['wait', Clock], pendente: ['wait', Clock],
  contestado: ['bad', XCircle], km: ['grey', Camera], km_dono: ['blue', UserRound], km_sem: ['bad', AlertTriangle], previsto: ['blue', CalendarClock], neutro: ['grey', Clock], ok: ['ok', Check],
} as const
export type SealKind = keyof typeof SEALS
export function Seal({ kind, children }: { kind: SealKind; children: ReactNode }) {
  const [tone, Icon] = SEALS[kind]
  return <span className={`pill ${tone}`}><Icon size={13} strokeWidth={2.5} aria-hidden="true" />{children}</span>
}

export function Stars({ value, n, size = 16 }: { value: number | null; n?: number; size?: number }) {
  if (value == null) return <span className="stars mut small">Ainda sem avaliações</span>
  const v = Number(value)
  return (
    <span className="stars" aria-label={`Nota ${v.toFixed(1).replace('.', ',')} de 5${n != null ? `, ${n} avaliações` : ''}`}>
      <Star size={size} className="on" fill="currentColor" aria-hidden="true" /><b>{v.toFixed(1).replace('.', ',')}</b>{n != null && <span className="mut"> ({n})</span>}
    </span>
  )
}
export function RateRow({ label, value, onChange }: { label: string; value: number; onChange: (n: number) => void }) {
  return (
    <div className="rate" role="radiogroup" aria-label={label}>
      <span className="label">{label}</span>
      <span>{[1, 2, 3, 4, 5].map((n) => (
        <button type="button" key={n} role="radio" aria-checked={value === n} aria-label={`${label}: ${n} de 5`} className={n <= value ? 'on' : ''} onClick={() => onChange(n)}>
          <Star size={28} fill={n <= value ? 'currentColor' : 'none'} />
        </button>
      ))}</span>
    </div>
  )
}

/** The Mercosul plate from the brand manual. */
export function Plate({ children }: { children: string }) {
  return <span className="plate-big" aria-label={`Placa ${children}`}><i>BRASIL</i><b>{children}</b></span>
}
export const PlateTag = ({ children }: { children: string }) => <span className="plate-tag">{children}</span>

export function Row({ icon: Icon, title, sub, to, onClick, end, tone }: { icon?: LucideIcon; title: ReactNode; sub?: ReactNode; to?: string; onClick?: () => void; end?: ReactNode; tone?: 'orange' }) {
  const body = (
    <>
      {Icon && <span className={tone ? `ico ${tone}` : 'ico'}><Icon size={20} aria-hidden="true" /></span>}
      <span className="row-main"><b>{title}</b>{sub && <span className="mut small">{sub}</span>}</span>
      {end}{(to || onClick) && <ChevronRight size={20} className="mut" aria-hidden="true" />}
    </>
  )
  if (to) return <Link className="row" to={to}>{body}</Link>
  if (onClick) return <button type="button" className="row" onClick={onClick}>{body}</button>
  return <div className="row">{body}</div>
}
/** Label over value, as in the detail screens. */
export function Info({ icon: Icon, label, children, strong }: { icon: LucideIcon; label: string; children: ReactNode; strong?: boolean }) {
  return <div className="row info"><span className="ico"><Icon size={20} aria-hidden="true" /></span><span className="row-main"><span className="mut small">{label}</span><b className={strong ? 'money' : ''}>{children}</b></span></div>
}
export function Avatar({ name }: { name: string }) {
  const p = name.trim().split(/\s+/)
  return <span className="avatar" aria-hidden="true">{((p[0]?.[0] ?? '') + (p.length > 1 ? p[p.length - 1][0] : '')).toUpperCase()}</span>
}
export function Tabs<T extends string>({ value, onChange, options, label }: { value: T; onChange: (v: T) => void; options: [T, string][]; label: string }) {
  return (
    <div className="tabs" role="tablist" aria-label={label}>
      {options.map(([k, t]) => <button type="button" key={k} role="tab" aria-selected={value === k} className={value === k ? 'on' : ''} onClick={() => onChange(k)}>{t}</button>)}
    </div>
  )
}
export function Chips<T extends string>({ value, onChange, options, label }: { value: T; onChange: (v: T) => void; options: [T, string][]; label: string }) {
  return (
    <div className="tags scroll" role="radiogroup" aria-label={label}>
      {options.map(([k, t]) => <button type="button" key={k} role="radio" aria-checked={value === k} className={value === k ? 'tag on' : 'tag'} onClick={() => onChange(k)}>{t}</button>)}
    </div>
  )
}
export function Steps({ now, names }: { now: number; names: string[] }) {
  return (
    <ol className="steps" aria-label={`Passo ${now + 1} de ${names.length}: ${names[now]}`}>
      {names.map((n, i) => <li key={n} className={i < now ? 'done' : i === now ? 'on' : ''}><span>{i < now ? <Check size={14} strokeWidth={3} /> : i + 1}</span>{n}</li>)}
    </ol>
  )
}
export function Success({ title, children }: { title: string; children?: ReactNode }) {
  return <div className="success"><span><Check size={44} strokeWidth={3} /></span><h1>{title}</h1>{children && <p className="mut">{children}</p>}</div>
}

/** Button that shows progress and never fires twice. An error becomes a toast. */
export function Action({ onRun, children, className = 'btn primary', icon: Icon, disabled }: { onRun: () => Promise<unknown>; children: ReactNode; className?: string; icon?: LucideIcon; disabled?: boolean }) {
  const [busy, setBusy] = useState(false)
  const alive = useRef(true)
  useEffect(() => { alive.current = true; return () => { alive.current = false } }, [])
  async function run() {
    setBusy(true)
    try { await onRun() } catch (e) { toast((e as Error).message, 'bad') }
    if (alive.current) setBusy(false)
  }
  return <button type="button" className={className} disabled={busy || disabled} onClick={run}>{busy ? <Loader2 size={20} className="turn" aria-label="Aguarde" /> : Icon && <Icon size={20} aria-hidden="true" />}{children}</button>
}

// ---------- toast, confirmation and offline notice (one host for the whole app) ----------
type Ask = { title: string; text?: string; ok: string; danger?: boolean; typed?: string; done: (yes: boolean) => void }
let push: (t: { text: string; kind: 'ok' | 'bad' }) => void = () => {}
let open: (a: Ask) => void = () => {}
export const toast = (text: string, kind: 'ok' | 'bad' = 'ok') => push({ text, kind })
/** Modal question. "typed" asks the person to type a word before going on. */
export const ask = (a: Omit<Ask, 'done'>) => new Promise<boolean>((done) => open({ ...a, done }))

export function Overlays() {
  const [t, setT] = useState<{ text: string; kind: 'ok' | 'bad'; id: number } | null>(null)
  const [a, setA] = useState<Ask | null>(null)
  const [word, setWord] = useState('')
  const [online, setOnline] = useState(navigator.onLine)
  const dlg = useRef<HTMLDialogElement>(null)
  useEffect(() => {
    push = (x) => setT({ ...x, id: Date.now() })
    open = (x) => { setWord(''); setA(x) }
    const on = () => setOnline(navigator.onLine)
    window.addEventListener('online', on)
    window.addEventListener('offline', on)
    return () => { window.removeEventListener('online', on); window.removeEventListener('offline', on) }
  }, [])
  useEffect(() => {
    if (!t) return
    const x = setTimeout(() => setT(null), t.kind === 'bad' ? 7000 : 4000)
    return () => clearTimeout(x)
  }, [t])
  useEffect(() => { if (a) dlg.current?.showModal() }, [a])
  const close = (yes: boolean) => { dlg.current?.close(); a?.done(yes); setA(null) }
  return (
    <>
      {!online && <div className="offline" role="status"><AlertTriangle size={18} /> Você está sem internet. Os dados atualizam quando a conexão voltar.</div>}
      {t && <div className={`toast ${t.kind}`} role={t.kind === 'bad' ? 'alert' : 'status'} key={t.id}>{t.kind === 'ok' ? <Check size={20} /> : <AlertTriangle size={20} />}<span>{t.text}</span><button aria-label="Fechar aviso" onClick={() => setT(null)}><X size={18} /></button></div>}
      {a && (
        <dialog ref={dlg} className="modal" aria-labelledby="ask-title" onCancel={(e) => { e.preventDefault(); close(false) }}>
          <h2 id="ask-title">{a.title}</h2>
          {a.text && <p className="mut">{a.text}</p>}
          {a.typed && <Field label={`Digite ${a.typed} para confirmar`}><input value={word} onChange={(e) => setWord(e.target.value.toUpperCase())} autoComplete="off" /></Field>}
          <button className={a.danger ? 'btn danger-solid block' : 'btn primary block'} disabled={!!a.typed && word.trim() !== a.typed} onClick={() => close(true)}>{a.ok}</button>
          <button className="btn plain block" onClick={() => close(false)}>Voltar</button>
        </dialog>
      )}
    </>
  )
}
/** Choices that slide up from the bottom. */
export function Sheet({ title, onClose, children }: { title: string; onClose: () => void; children: ReactNode }) {
  const dlg = useRef<HTMLDialogElement>(null)
  useEffect(() => { dlg.current?.showModal() }, [])
  return (
    <dialog ref={dlg} className="modal bottom" aria-label={title} onCancel={(e) => { e.preventDefault(); onClose() }} onClick={(e) => { if (e.target === dlg.current) onClose() }}>
      <div className="row-between"><h2>{title}</h2><button className="icon-btn" aria-label="Fechar" onClick={onClose}><X size={22} /></button></div>
      {children}
    </dialog>
  )
}
export const BellIcon = Bell
