import { Building2, Car, Plus, Trash2, UserRound, Wrench, X, type LucideIcon } from 'lucide-react'
import { useEffect, useRef, useState, type FormEvent, type ReactNode } from 'react'
import { Link, useLocation, useNavigate } from 'react-router-dom'
import { fmtDay, fmtTime, maskPhone } from '../lib/br'
import { brl, fmtKm, maskKm, maskMoney, moneyValue } from '../lib/services'
import { rpc, supabase } from '../lib/supabase'
import { Action, Alert, Field, PlateTag, toast } from '../ui'
import type { LogRow, PersonRef, QueueItem, SearchResult } from './types'

// ---------- who or what this is: the same colour, icon and unique code on every screen ----------
export type What = 'carro' | 'pessoa' | 'oficina' | 'servico'
export const WHAT: Record<What, [string, LucideIcon]> = { carro: ['Carro', Car], pessoa: ['Pessoa', UserRound], oficina: ['Empresa', Building2], servico: ['Serviço', Wrench] }
/** Identity band. "code" is what never repeats: the plate, the e-mail, the CNPJ or the service number. */
export function Ident({ what, title, code, sub, to, children }: { what: What; title: ReactNode; code?: ReactNode; sub?: ReactNode; to?: string; children?: ReactNode }) {
  const [label, Icon] = WHAT[what]
  const body = (
    <>
      <span className="ident-tag"><Icon size={20} aria-hidden="true" />{label}</span>
      <span className="ident-main"><b>{title}</b>{code && <span className="ident-code">{code}</span>}{sub && <span className="mut small">{sub}</span>}</span>
      {children}
    </>
  )
  return to ? <Link className={`ident ${what}`} to={to}>{body}</Link> : <div className={`ident ${what}`}>{body}</div>
}
export const personSub = (p: PersonRef) => [p.phone && maskPhone(p.phone), p.kind === 'shop' ? 'Conta de empresa' : p.kind === 'staff' ? 'Equipe' : 'Proprietário'].filter(Boolean).join(' · ')
export const PersonIdent = ({ p, empty = 'Sem dono no app', link = true }: { p: PersonRef | null; empty?: string; link?: boolean }) =>
  p ? <Ident what="pessoa" title={p.name} code={p.email} sub={personSub(p)} to={link ? `/equipe/pessoa/${p.id}` : undefined} /> : <Ident what="pessoa" title={empty} />
export const CarIdent = ({ c, link = true }: { c: { plate: string; brand: string; model: string; model_year?: number | null; color?: string | null }; link?: boolean }) =>
  <Ident what="carro" title={`${c.brand} ${c.model}`} code={<PlateTag>{c.plate}</PlateTag>} sub={[c.model_year, c.color].filter(Boolean).join(' · ')} to={link ? `/equipe/carro/${c.plate}` : undefined} />
export const serviceNo = (id: string) => `nº ${id.slice(0, 8).toUpperCase()}`

export function Block({ title, action, children, className = '' }: { title: string; action?: ReactNode; children: ReactNode; className?: string }) {
  return <section className={`card ${className}`}><div className="row-between"><h2>{title}</h2>{action}</div>{children}</section>
}
export const Kv = ({ rows }: { rows: [string, ReactNode][] }) => <dl className="kv">{rows.map(([k, v]) => <div className="contents" key={k}><dt>{k}</dt><dd>{v || v === 0 ? v : <span className="mut">Não informado</span>}</dd></div>)}</dl>
export const stamp = (t: string | null | undefined) => (t ? `${fmtDay(t)}, ${fmtTime(t)}` : '')
export function ago(t: string) {
  const h = Math.floor((Date.now() - Date.parse(t)) / 3600000)
  return h < 1 ? 'agora há pouco' : h < 24 ? `há ${h} h` : h < 48 ? 'há 1 dia' : `há ${Math.floor(h / 24)} dias`
}

// ---------- log ----------
const FIELD: Record<string, string> = {
  brand: 'Marca', model: 'Modelo', version: 'Versão', model_year: 'Ano do modelo', manufacture_year: 'Ano de fabricação', color: 'Cor', engine: 'Motor', power: 'Potência', fuel: 'Combustível', transmission: 'Transmissão', usage: 'Uso', vehicle_type: 'Tipo', previous_owners_declared: 'Donos anteriores',
  plate: 'Placa', owner: 'Dono', km: 'Km', full_name: 'Nome', phone: 'Telefone', legal_name: 'Razão social', trade_name: 'Nome fantasia', cnpj: 'CNPJ', state_registration: 'Inscrição estadual', email: 'E-mail', cep: 'CEP', street: 'Rua', number: 'Número', district: 'Bairro', city: 'Cidade', state: 'UF', lat: 'Latitude', lng: 'Longitude',
  specialties: 'Especialidades', brands: 'Marcas', vehicle_types: 'Veículos', about: 'Sobre', status: 'Situação', plan: 'Plano', founder: 'Parceiro fundador', category: 'Tipo', service_date: 'Data', odometer_km: 'Km', problem: 'Problema', work_done: 'O que foi feito', labor_hours: 'Horas', labor_value: 'Mão de obra', parts_value: 'Total de peças', detailing_value: 'Estética', mechanic_name: 'Mecânico', parts: 'Peças', invoice_status: 'Nota fiscal', confirmed_at: 'Confirmado em', contest_answer: 'Resposta', contest_decided_at: 'Decidido em',
  body: 'Formato', path: 'Foto', credit: 'Autor', license: 'Licença', source_url: 'Link', year_from: 'Ano inicial', year_to: 'Ano final',
}
const HIDE = new Set(['confirmed_at', 'contest_decided_at'])
function show(k: string, v: unknown): string {
  if (v == null || v === '') return 'vazio'
  if (typeof v === 'boolean') return v ? 'sim' : 'não'
  if (Array.isArray(v)) return v.length ? v.map((x) => (typeof x === 'object' && x ? `${(x as { quantity?: number }).quantity ?? ''}x ${(x as { name?: string }).name ?? ''}` : String(x))).join(', ') : 'vazio'
  if (typeof v === 'object') return 'dados guardados no registro'
  if (/_value$|total/.test(k) && !Number.isNaN(Number(v))) return brl(Number(v))
  if (k === 'km' || k === 'odometer_km') return fmtKm(Number(v))
  return String(v)
}
export function LogList({ rows, empty = 'Nenhuma alteração da equipe.' }: { rows: LogRow[]; empty?: string }) {
  if (!rows.length) return <p className="mut">{empty}</p>
  return (
    <ol className="log">
      {rows.map((l) => (
        <li key={l.id}>
          <b>{l.action}</b><span className="mut small">{l.label}</span>
          {l.reason && <span className="small">Motivo: {l.reason}</span>}
          {l.changes && Object.entries(l.changes).filter(([k]) => !HIDE.has(k)).map(([k, [a, b]]) => <span className="small" key={k}>{FIELD[k] ?? k}: <s>{show(k, a)}</s> para <b>{show(k, b)}</b></span>)}
          <span className="mut small">{l.staff_name ?? 'Equipe'} · {stamp(l.at)}</span>
        </li>
      ))}
    </ol>
  )
}

// ---------- files ----------
/** Private file: an image shows in place, a PDF opens in another tab. */
export function Doc({ bucket, path, label }: { bucket: string; path: string; label: string }) {
  const [url, setUrl] = useState<string | null>()
  useEffect(() => {
    let on = true
    supabase.storage.from(bucket).createSignedUrl(path, 900).then(({ data }) => { if (on) setUrl(data?.signedUrl ?? null) })
    return () => { on = false }
  }, [bucket, path])
  if (url === undefined) return <p className="mut small">Abrindo {label.toLowerCase()}…</p>
  if (!url) return <Alert>Não conseguimos abrir {label.toLowerCase()}. O arquivo pode ter sido apagado.</Alert>
  const image = /\.(jpe?g|png|webp|gif|heic)$/i.test(path)
  return <a className="doc" href={url} target="_blank" rel="noreferrer">{image && <img src={url} alt={label} />}<span>{image ? `Ampliar ${label.toLowerCase()}` : `Abrir ${label.toLowerCase()}`}</span></a>
}

// ---------- one form for every change: shows the target, asks for the reason, writes to the log ----------
export type Part = { name: string; quantity: number; unit_value: number }
type Kind = 'text' | 'textarea' | 'number' | 'km' | 'money' | 'date' | 'select' | 'tags' | 'parts' | 'person' | 'file' | 'check'
export type FieldDef = { k: string; label: string; type?: Kind; value?: unknown; options?: [string, string][]; hint?: string; mask?: (v: string) => string; clean?: (v: string) => string; max?: number; wide?: boolean }
export type Values = Record<string, unknown>
export type Change = {
  title: string; target?: ReactNode; text?: string; fields?: FieldDef[]
  reason?: 'sim' | 'opcional' | 'nao'; reasonLabel?: string; presets?: string[]
  ok: string; danger?: boolean; typed?: string; done?: string
  /** "changes" has only what the person altered. */
  run: (v: Values, reason: string, changes: Values) => Promise<unknown>
}
let open: (c: Change) => void = () => {}
export const change = (c: Change) => open(c)

const start = (f: FieldDef): unknown =>
  f.type === 'money' ? maskMoney(String(Math.round(Number(f.value ?? 0) * 100))) : f.type === 'km' ? maskKm(String(f.value ?? '')) : f.type === 'tags' || f.type === 'parts' ? (f.value ?? []) : f.type === 'check' ? !!f.value : f.type === 'file' ? null : f.mask ? f.mask(String(f.value ?? '')) : String(f.value ?? '')
const out = (f: FieldDef, v: unknown): unknown => {
  if (f.type === 'money') return moneyValue(String(v))
  if (f.type === 'km' || f.type === 'number') { const d = f.type === 'km' ? String(v).replace(/\D/g, '') : String(v).replace(',', '.').trim(); return d ? Number(d) : null }
  if (typeof v !== 'string') return v
  return (f.clean ? f.clean(v) : v.trim()) || null
}

export function Changes() {
  const [c, setC] = useState<Change | null>(null)
  useEffect(() => { open = setC; return () => { open = () => {} } }, [])
  return c && <Dialog c={c} onClose={() => setC(null)} key={c.title} />
}
function Dialog({ c, onClose }: { c: Change; onClose: () => void }) {
  const dlg = useRef<HTMLDialogElement>(null)
  const [v, setV] = useState<Values>(() => Object.fromEntries((c.fields ?? []).map((f) => [f.k, start(f)])))
  const [reason, setReason] = useState('')
  const [word, setWord] = useState('')
  const [error, setError] = useState('')
  useEffect(() => { dlg.current?.showModal() }, [])
  const need = c.reason ?? 'sim'
  async function save() {
    setError('')
    if (need === 'sim' && reason.trim().length < 5) return setError('Escreva o motivo, com pelo menos 5 letras.')
    const values = Object.fromEntries((c.fields ?? []).map((f) => [f.k, out(f, v[f.k])]))
    const changes = Object.fromEntries((c.fields ?? []).filter((f) => JSON.stringify(v[f.k]) !== JSON.stringify(start(f))).map((f) => [f.k, values[f.k]]))
    try { await c.run(values, reason.trim(), changes); toast(c.done ?? 'Pronto. Ficou no registro.'); onClose() } catch (e) { setError((e as Error).message) }
  }
  return (
    <dialog ref={dlg} className="modal change" aria-labelledby="ch-t" onCancel={(e) => { e.preventDefault(); onClose() }}>
      <form onSubmit={(e: FormEvent) => e.preventDefault()} noValidate>
        <div className="row-between"><h2 id="ch-t">{c.title}</h2><button type="button" className="icon-btn" aria-label="Fechar" onClick={onClose}><X size={22} /></button></div>
        {c.target}
        {c.text && <p className="mut">{c.text}</p>}
        <div className="grid2">{c.fields?.map((f) => <div key={f.k} className={f.wide || ['textarea', 'tags', 'parts', 'person', 'file', 'check'].includes(f.type ?? '') ? 'wide' : ''}><Input f={f} value={v[f.k]} set={(x) => setV((p) => ({ ...p, [f.k]: x }))} /></div>)}</div>
        {need !== 'nao' && (
          <>
            {c.presets && <div className="tags">{c.presets.map((p) => <button type="button" key={p} className={reason === p ? 'tag on' : 'tag'} onClick={() => setReason(p)}>{p}</button>)}</div>}
            <Field label={c.reasonLabel ?? (need === 'opcional' ? 'Observação (opcional)' : 'Motivo da alteração')} hint={need === 'sim' && !c.reasonLabel ? 'Fica no registro da equipe com o seu nome.' : undefined}><textarea rows={2} maxLength={500} value={reason} onChange={(e) => setReason(e.target.value)} /></Field>
          </>
        )}
        {c.typed && <Field label={`Digite ${c.typed} para confirmar`}><input value={word} onChange={(e) => setWord(e.target.value.toUpperCase())} autoComplete="off" /></Field>}
        {error && <Alert>{error}</Alert>}
        <Action className={c.danger ? 'btn danger-solid block' : 'btn primary block'} disabled={!!c.typed && word.trim() !== c.typed} onRun={save}>{c.ok}</Action>
      </form>
    </dialog>
  )
}

function Input({ f, value, set }: { f: FieldDef; value: unknown; set: (v: unknown) => void }) {
  if (f.type === 'check') return <label className="check"><input type="checkbox" checked={!!value} onChange={(e) => set(e.target.checked)} /><span>{f.label}{f.hint && <span className="hint block">{f.hint}</span>}</span></label>
  if (f.type === 'person') return <PersonPicker label={f.label} value={value as string} set={set} />
  if (f.type === 'parts') return <Parts label={f.label} list={value as Part[]} set={set} />
  if (f.type === 'tags') {
    const on = value as string[]
    return <><span className="label">{f.label}</span><div className="tags spaced-sm">{f.options!.map(([k, t]) => <button type="button" key={k} aria-pressed={on.includes(k)} className={on.includes(k) ? 'tag on' : 'tag'} onClick={() => set(on.includes(k) ? on.filter((x) => x !== k) : [...on, k])}>{t}</button>)}</div></>
  }
  if (f.type === 'file') return <Field label={f.label} hint={f.hint}><input type="file" accept="image/png,image/webp,image/jpeg" onChange={(e) => set(e.target.files?.[0] ?? null)} /></Field>
  const s = String(value ?? '')
  const type = (x: string) => set(f.type === 'money' ? maskMoney(x) : f.type === 'km' ? maskKm(x) : f.type === 'number' ? x.replace(/[^\d.,-]/g, '') : f.mask ? f.mask(x) : x)
  return (
    <Field label={f.label} hint={f.hint}>
      {f.type === 'select' ? <select value={s} onChange={(e) => set(e.target.value)}>{f.options!.map(([k, t]) => <option key={k} value={k}>{t}</option>)}</select>
        : f.type === 'textarea' ? <textarea rows={3} maxLength={f.max ?? 2000} value={s} onChange={(e) => set(e.target.value)} />
        : <input type={f.type === 'date' ? 'date' : 'text'} inputMode={['money', 'km', 'number'].includes(f.type ?? '') ? 'decimal' : undefined} maxLength={f.max ?? 200} value={s} onChange={(e) => type(e.target.value)} autoComplete="off" />}
    </Field>
  )
}
function Parts({ label, list, set }: { label: string; list: Part[]; set: (v: Part[]) => void }) {
  const edit = (i: number, p: Partial<Part>) => set(list.map((x, n) => (n === i ? { ...x, ...p } : x)))
  return (
    <fieldset className="parts-edit"><legend className="label">{label}</legend>
      {list.map((p, i) => (
        <div className="part" key={i}>
          <Field label="Peça"><input value={p.name} maxLength={120} onChange={(e) => edit(i, { name: e.target.value })} /></Field>
          <Field label="Qtd."><input inputMode="numeric" value={p.quantity || ''} onChange={(e) => edit(i, { quantity: Number(e.target.value.replace(/\D/g, '').slice(0, 3)) })} /></Field>
          <Field label="Valor unitário"><input inputMode="decimal" value={maskMoney(String(Math.round(p.unit_value * 100)))} onChange={(e) => edit(i, { unit_value: moneyValue(e.target.value) })} /></Field>
          <button type="button" className="icon-btn km-bad" aria-label={`Tirar ${p.name || 'peça'}`} onClick={() => set(list.filter((_, n) => n !== i))}><Trash2 size={20} /></button>
        </div>
      ))}
      <button type="button" className="btn ghost sm" onClick={() => set([...list, { name: '', quantity: 1, unit_value: 0 }])}><Plus size={18} />Adicionar peça</button>
    </fieldset>
  )
}
/** The person is chosen from the search, never typed blindly: name, e-mail and phone are on screen. */
function PersonPicker({ label, value, set }: { label: string; value: string; set: (id: string) => void }) {
  const [q, setQ] = useState('')
  const [list, setList] = useState<SearchResult['people'] | null>(null)
  useEffect(() => {
    if (q.trim().length < 3) return setList(null)
    let on = true
    const t = setTimeout(() => { rpc<SearchResult>('staff_search', { p_q: q }).then((r) => { if (on) setList(r.people.filter((p) => p.kind === 'owner')) }).catch(() => {}) }, 350)
    return () => { on = false; clearTimeout(t) }
  }, [q])
  return (
    <>
      <Field label={label} hint="A pessoa precisa ter conta de proprietário no app."><input value={q} placeholder="Nome, e-mail ou telefone" onChange={(e) => { setQ(e.target.value); set('') }} autoComplete="off" /></Field>
      {list?.length === 0 && <p className="mut small">Ninguém encontrado.</p>}
      {list?.map((p) => <label className="row" key={p.id}><input type="radio" className="radio" name="person" checked={value === p.id} onChange={() => set(p.id)} /><span className="row-main"><b>{p.name ?? 'Sem nome'}</b><span className="mut small">{p.email}{p.phone && ` · ${maskPhone(p.phone)}`}</span></span></label>)}
    </>
  )
}

// ---------- queue ----------
export function queueLink(i: QueueItem) {
  switch (i.kind) {
    case 'suporte': return `/equipe/atendimento/${i.id}`
    case 'empresa': case 'plano': case 'ponto': return `/equipe/oficina/${i.shop_id}`
    case 'km': return `/equipe/carro/${i.plate}?ver=km`
    case 'cobertura': case 'comprovante': return `/equipe/carro/${i.plate}?ver=cobertura`
    case 'indicacao': return '/?tipo=indicacao'
    default: return `/equipe/servico/${i.service_id}`
  }
}
/** Shown only when the page was opened from the queue. */
export function NextInQueue() {
  const go = useNavigate()
  const { pathname, search, state } = useLocation()
  const from = (state as { fila?: string } | null)?.fila
  if (!from) return null
  async function next() {
    const list = (await rpc<QueueItem[]>('staff_queue')).filter((i) => i.kind !== 'indicacao' && !queueLink(i).startsWith(pathname))
    const item = list.find((i) => i.kind === from) ?? list[0]
    if (!item) { toast('Não há outra pendência. Tudo respondido!'); return go('/') }
    go(queueLink(item), { state: { fila: from }, replace: true })
  }
  return <div className="next-bar" data-from={search}><Link className="btn ghost sm" to={from ? `/?tipo=${from}` : '/'}>Voltar à fila</Link><Action className="btn primary sm" onRun={next}>Próxima pendência</Action></div>
}
