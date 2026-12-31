import { useCallback, useEffect, useState, type FormEvent } from 'react'
import { useAuth } from '../auth'
import { daysBetween, fmtDate, fmtMonth, monthISO, todayISO } from '../lib/br'
import { COVERAGE_KIND, supabase, uploadPrivate, type Coverage, type CoverageKind, type Vehicle } from '../lib/supabase'
import { ShieldCheck, Users } from 'lucide-react'
import { Alert, Field, ask } from '../ui'

const BUCKET = 'coverage-docs'
const ACCEPT = 'application/pdf,image/jpeg,image/png,image/webp,image/heic'
const MAX = 10 * 1024 * 1024

type Seal = { tone: 'ok' | 'wait' | 'bad' | 'mut'; title: string; text: string }

// What the current owner's coverage means today.
function sealOf(c: Coverage, today = todayISO()): Seal {
  if (c.status === 'recusada') return { tone: 'bad', title: 'Documento recusado', text: c.review_note || 'Envie o documento de novo.' }
  if (c.kind === 'seguro') {
    if (c.ends_on && c.ends_on.slice(0, 10) < today) return { tone: 'bad', title: 'Seguro vencido', text: `Venceu em ${fmtDate(c.ends_on)}.` }
    if (c.starts_on.slice(0, 10) > today) return { tone: 'mut', title: 'Seguro a partir de ' + fmtDate(c.starts_on), text: c.provider_name }
    const left = c.ends_on ? daysBetween(today, c.ends_on) : 999
    const proof = c.status === 'verificada' ? 'verificado pela equipe' : c.status === 'em_analise' ? 'documento em análise' : 'informado pelo dono, sem documento'
    const warn = left <= 30 ? ` Vence em ${left} ${left === 1 ? 'dia' : 'dias'}.` : ''
    return { tone: c.status === 'verificada' ? (left <= 30 ? 'wait' : 'ok') : 'wait', title: `Segurado · ${proof}`, text: `${c.provider_name}, até ${fmtDate(c.ends_on)}.${warn}` }
  }
  const month = monthISO(today)
  if (c.confirmed_month && c.confirmed_month.slice(0, 10) >= month) {
    return { tone: 'ok', title: 'Protegido por associação · confirmado', text: `${c.provider_name}, mensalidade confirmada em ${fmtMonth(c.confirmed_month)}.` }
  }
  if (c.last_proof_status === 'em_analise') return { tone: 'wait', title: 'Protegido por associação · comprovante em análise', text: c.provider_name }
  return {
    tone: 'wait',
    title: c.confirmed_month ? `Protegido por associação · não confirmado desde ${fmtMonth(c.confirmed_month)}` : 'Protegido por associação · informado pelo dono',
    text: `${c.provider_name}. Envie o comprovante da mensalidade de ${fmtMonth(month)} para confirmar.`,
  }
}

// Months of continuous coverage up to today (any coverage not refused).
function coveredSince(list: Coverage[], today = todayISO()) {
  const spans = list
    .map((c) => ({ s: c.starts_on.slice(0, 10), e: (c.ends_on ?? (c.confirmed_month ? today : c.starts_on)).slice(0, 10) }))
    .sort((a, b) => (a.e < b.e ? 1 : -1))
  let start: string | null = null
  let cursor = today
  for (const sp of spans) {
    if (sp.e >= cursor || daysBetween(sp.e, cursor) <= 1) {
      if (sp.s <= cursor) { start = sp.s; cursor = sp.s }
    }
  }
  return start && start < today ? start : null
}

export default function Cobertura({ car }: { car: Vehicle }) {
  const [list, setList] = useState<Coverage[]>([])
  const [adding, setAdding] = useState(false)
  const [msg, setMsg] = useState<{ kind: 'ok' | 'bad'; text: string } | null>(null)

  const load = useCallback(async () => {
    const { data } = await supabase.rpc('vehicle_coverage', { p_plate: car.plate })
    setList((data as Coverage[]) ?? [])
  }, [car.plate])
  useEffect(() => { load() }, [load])

  const today = todayISO()
  const mine = list.filter((c) => c.is_mine && (c.kind === 'protecao_veicular' || !c.ends_on || c.ends_on.slice(0, 10) >= daysAgo(60)))
  const since = coveredSince(list.filter((c) => c.status !== 'recusada'))
  const history = list.filter((c) => !mine.includes(c))

  return (
    <section className="card">
      <h2>Seguro e proteção</h2>
      {msg && <Alert kind={msg.kind}>{msg.text}</Alert>}
      {since && <p className="seal-line">Com cobertura sem interrupção desde <b>{fmtDate(since)}</b>.</p>}
      {mine.length === 0 && !adding && (
        <p className="mut">Cadastre o seguro ou a proteção veicular do carro. Com o documento conferido, o carro ganha o selo, e isso aparece no relatório de venda.</p>
      )}
      {mine.map((c) => (
        <CoverageItem key={c.id} c={c} car={car} today={today} onChanged={(t) => { setMsg(t); load() }} />
      ))}
      {adding
        ? <NovaCobertura car={car} onDone={() => { setAdding(false); setMsg({ kind: 'ok', text: 'Cobertura cadastrada.' }); load() }} onCancel={() => setAdding(false)} />
        : <button className="btn ghost sm" onClick={() => { setMsg(null); setAdding(true) }}>+ Cadastrar seguro ou proteção</button>}
      {history.length > 0 && (
        <>
          <h3 className="h3">Histórico</h3>
          <ul className="cov-history">
            {history.map((c) => (
              <li key={c.id}>
                <b>{c.provider_name}</b> <span className="mut small">· {COVERAGE_KIND[c.kind].toLowerCase()}</span>
                <span className="mut small">
                  {fmtDate(c.starts_on)} a {c.ends_on ? fmtDate(c.ends_on) : c.confirmed_month ? `confirmado até ${fmtMonth(c.confirmed_month)}` : '—'}
                  {c.status === 'verificada' || c.confirmed_month ? ' · verificado' : ' · informado pelo dono'}
                  {!c.is_mine ? ' · dono anterior' : ''}
                </span>
              </li>
            ))}
          </ul>
        </>
      )}
    </section>
  )
}

const daysAgo = (n: number) => {
  const d = new Date(Date.now() - n * 86400000)
  return new Date(d.getTime() - d.getTimezoneOffset() * 60000).toISOString().slice(0, 10)
}

function CoverageItem({ c, car, today, onChanged }: { c: Coverage; car: Vehicle; today: string; onChanged: (m: { kind: 'ok' | 'bad'; text: string }) => void }) {
  const { session } = useAuth()
  const seal = sealOf(c, today)
  const [busy, setBusy] = useState(false)

  async function attach(file: File | undefined, proof: boolean) {
    if (!file) return
    if (file.size > MAX) return onChanged({ kind: 'bad', text: 'O arquivo passa de 10 MB. Envie um PDF ou uma foto menor.' })
    setBusy(true)
    try {
      const path = await uploadPrivate(BUCKET, session!.user.id, car.plate, file)
      const { error } = proof
        ? await supabase.from('coverage_payments').insert({ coverage_id: c.id, ref_month: monthISO(today), document_path: path })
        : await supabase.from('vehicle_coverages').update({ document_path: path }).eq('id', c.id)
      if (error) throw error
      onChanged({ kind: 'ok', text: proof ? 'Comprovante enviado. A equipe confere e o selo é atualizado.' : 'Documento enviado. A equipe confere e o carro ganha o selo.' })
    } catch (e) {
      const m = (e as { code?: string; message?: string })
      onChanged({ kind: 'bad', text: m.code === '23505' ? 'O comprovante deste mês já foi enviado.' : 'Não foi possível enviar o arquivo. Tente de novo.' })
    }
    setBusy(false)
  }

  async function openDoc() {
    if (!c.document_path) return
    const { data } = await supabase.storage.from(BUCKET).createSignedUrl(c.document_path, 60)
    if (data?.signedUrl) window.open(data.signedUrl, '_blank', 'noopener')
  }

  async function cancel() {
    if (!(await ask({ title: 'Remover esta cobertura?', text: 'O selo sai do carro e do relatório de venda.', ok: 'Remover cobertura', danger: true }))) return
    const { error } = await supabase.from('vehicle_coverages').update({ status: 'cancelada' }).eq('id', c.id)
    onChanged(error ? { kind: 'bad', text: 'Não foi possível remover.' } : { kind: 'ok', text: 'Cobertura removida.' })
  }

  const needsProof = c.kind === 'protecao_veicular' && !(c.confirmed_month && c.confirmed_month.slice(0, 10) >= monthISO(today)) && c.last_proof_status !== 'em_analise'

  return (
    <div className={`seal ${seal.tone}`}>
      <div className="seal-head">
        <span className="ico" aria-hidden="true">{c.kind === 'seguro' ? <ShieldCheck size={20} /> : <Users size={20} />}</span>
        <div>
          <b>{seal.title}</b>
          <p className="small">{seal.text}</p>
          <p className="mut small">
            {COVERAGE_KIND[c.kind]} desde {fmtDate(c.starts_on)}{c.policy_number ? ` · nº ${c.policy_number}` : ''}
          </p>
        </div>
      </div>
      <div className="seal-actions">
        {needsProof && (
          <label className="btn primary sm file-btn">
            {busy ? 'Enviando…' : `Enviar comprovante de ${fmtMonth(monthISO(today)).split('/')[0]}`}
            <input type="file" accept={ACCEPT} hidden disabled={busy} onChange={(e) => attach(e.target.files?.[0], true)} />
          </label>
        )}
        {!c.document_path || c.status === 'recusada' ? (
          <label className="btn ghost sm file-btn">
            {busy ? 'Enviando…' : c.kind === 'seguro' ? 'Anexar apólice' : 'Anexar termo de adesão'}
            <input type="file" accept={ACCEPT} hidden disabled={busy} onChange={(e) => attach(e.target.files?.[0], false)} />
          </label>
        ) : (
          <button className="btn ghost sm" onClick={openDoc}>Ver documento</button>
        )}
        <button className="btn ghost sm danger" onClick={cancel}>Remover</button>
      </div>
    </div>
  )
}

function NovaCobertura({ car, onDone, onCancel }: { car: Vehicle; onDone: () => void; onCancel: () => void }) {
  const { session } = useAuth()
  const [kind, setKind] = useState<CoverageKind>('seguro')
  const [providers, setProviders] = useState<{ kind: CoverageKind; name: string }[]>([])
  const [name, setName] = useState('')
  const [number, setNumber] = useState('')
  const [starts, setStarts] = useState('')
  const [ends, setEnds] = useState('')
  const [file, setFile] = useState<File | null>(null)
  const [error, setError] = useState('')
  const [busy, setBusy] = useState(false)

  useEffect(() => {
    supabase.from('coverage_providers').select('kind, name').eq('active', true).order('name').then(({ data }) => setProviders(data ?? []))
  }, [])

  async function submit(e: FormEvent) {
    e.preventDefault()
    setError('')
    if (name.trim().length < 2) return setError(kind === 'seguro' ? 'Informe a seguradora.' : 'Informe a associação ou cooperativa.')
    if (!starts) return setError('Informe a data de início.')
    if (kind === 'seguro' && !ends) return setError('Informe a data de fim da vigência da apólice.')
    if (ends && ends < starts) return setError('A data de fim não pode ser antes do início.')
    if (file && file.size > MAX) return setError('O arquivo passa de 10 MB. Envie um PDF ou uma foto menor.')
    setBusy(true)
    try {
      const document_path = file ? await uploadPrivate(BUCKET, session!.user.id, car.plate, file) : null
      const { error } = await supabase.from('vehicle_coverages').insert({
        plate: car.plate,
        owner_id: session!.user.id,
        kind,
        provider_name: name.trim(),
        policy_number: number.trim() || null,
        starts_on: starts,
        ends_on: kind === 'seguro' ? ends : null,
        document_path,
      })
      if (error) throw error
      onDone()
    } catch {
      setError('Não foi possível salvar. Tente de novo.')
    }
    setBusy(false)
  }

  const isSeguro = kind === 'seguro'
  return (
    <form className="sub-form" onSubmit={submit} noValidate>
      {error && <Alert>{error}</Alert>}
      <div className="seg small-seg" role="radiogroup" aria-label="Tipo de cobertura">
        <button type="button" role="radio" aria-checked={isSeguro} className={isSeguro ? 'on' : ''} onClick={() => setKind('seguro')}><b>Seguro</b><span>Seguradora, com apólice</span></button>
        <button type="button" role="radio" aria-checked={!isSeguro} className={!isSeguro ? 'on' : ''} onClick={() => setKind('protecao_veicular')}><b>Proteção veicular</b><span>Associação ou cooperativa</span></button>
      </div>
      <Field label={isSeguro ? 'Seguradora' : 'Associação ou cooperativa'} hint="Escolha da lista ou digite o nome.">
        <input list="providers" value={name} onChange={(e) => setName(e.target.value)} />
        <datalist id="providers">{providers.filter((p) => p.kind === kind).map((p) => <option key={p.name} value={p.name} />)}</datalist>
      </Field>
      <Field label={isSeguro ? 'Número da apólice (opcional)' : 'Número de associado (opcional)'} hint="Só você vê este número.">
        <input value={number} onChange={(e) => setNumber(e.target.value)} />
      </Field>
      <div className="grid2">
        <Field label={isSeguro ? 'Início da vigência' : 'Data de adesão'}>
          <input type="date" value={starts} max={todayISO()} onChange={(e) => setStarts(e.target.value)} />
        </Field>
        {isSeguro && (
          <Field label="Fim da vigência">
            <input type="date" value={ends} min={starts || undefined} onChange={(e) => setEnds(e.target.value)} />
          </Field>
        )}
      </div>
      <Field label={isSeguro ? 'Apólice (PDF ou foto)' : 'Termo de adesão (PDF ou foto)'} hint="Com o documento, a equipe confere e o carro ganha o selo. Sem ele, aparece como “informado pelo dono”.">
        <input type="file" accept={ACCEPT} onChange={(e) => setFile(e.target.files?.[0] ?? null)} />
      </Field>
      {!isSeguro && <p className="mut small">Na proteção veicular, a cobertura depende da mensalidade em dia. Todo mês você envia o comprovante e o selo fica confirmado.</p>}
      <div className="actions">
        <button type="button" className="btn ghost" onClick={onCancel}>Cancelar</button>
        <button className="btn primary" disabled={busy}>{busy ? 'Salvando…' : 'Salvar'}</button>
      </div>
    </form>
  )
}
