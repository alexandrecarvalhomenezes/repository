import { useEffect, useMemo, useRef, useState, type FormEvent } from 'react'
import { showPlate, todayISO } from '../lib/br'
import { CATEGORIES, brl, fmtKm, maskKm, maskMoney, moneyValue, sha256, type Category } from '../lib/services'
import { dbMessage, supabase, uploadPrivate, type Shop } from '../lib/supabase'
import { Alert, Field } from '../ui'
import Camera from './Camera'
import type { PlateStatus } from './Placa'

type Part = { key: number; name: string; qty: string; value: string }
type Detailing = { id: string; emoji: string; name: string }

const FIRST: Record<string, Category> = { 'Estética automotiva': 'estetica', 'Funilaria e pintura': 'funilaria', Vidros: 'vidros', Elétrica: 'eletrica', 'Pneus e rodas': 'pneus', Acessórios: 'acessorios' }

export default function LancarServico({ car, shop, onDone, onCancel }: { car: PlateStatus; shop: Shop; onDone: () => void; onCancel: () => void }) {
  const [category, setCategory] = useState<Category>(shop.specialties.includes('Mecânica') ? 'mecanica' : FIRST[shop.specialties[0]] ?? 'mecanica')
  const [f, setF] = useState({ date: todayISO(), km: '', kmNote: '', problem: '', work: '', hours: '', labor: '', detailing: '' })
  const [jumpOk, setJumpOk] = useState(false)
  const [parts, setParts] = useState<Part[]>([])
  const [catalog, setCatalog] = useState<Detailing[]>([])
  const [chosen, setChosen] = useState<string[]>([])
  const [camera, setCamera] = useState(false)
  const [photo, setPhoto] = useState<Blob | null>(null)
  const [invoice, setInvoice] = useState<File | null>(null)
  const [errors, setErrors] = useState<Record<string, string>>({})
  const [error, setError] = useState('')
  const [busy, setBusy] = useState(false)
  const nextKey = useRef(1)
  const sent = useRef(new Map<Blob, string>())   // files already uploaded, so a retry does not send them twice
  const set = (k: keyof typeof f, v: string) => {
    setF((p) => ({ ...p, [k]: v }))
    setErrors((e) => ({ ...e, [k]: '' }))
    setError('')
  }
  const setPart = (key: number, v: Partial<Part>) => setParts((ps) => ps.map((p) => (p.key === key ? { ...p, ...v } : p)))

  useEffect(() => {
    supabase.from('detailing_services').select('id, emoji, name').order('name').then(({ data }) => setCatalog((data as Detailing[]) ?? []))
  }, [])
  const photoUrl = useMemo(() => (photo ? URL.createObjectURL(photo) : ''), [photo])
  useEffect(() => () => { if (photoUrl) URL.revokeObjectURL(photoUrl) }, [photoUrl])

  const detailing = category === 'estetica'
  const km = f.km ? Number(f.km.replace(/\D/g, '')) : null
  const last = car.odometer_km
  const lower = km != null && last != null && km < last
  const jump = km != null && last != null && km > last + 50000
  const partsTotal = parts.reduce((t, p) => t + moneyValue(p.value) * (Number(p.qty) || 0), 0)
  const total = partsTotal + moneyValue(f.labor) + (detailing ? moneyValue(f.detailing) : 0)

  async function upload(blob: Blob, name: string) {
    const done = sent.current.get(blob)
    if (done) return done
    const path = await uploadPrivate('service-docs', shop.id, car.plate, blob instanceof File ? blob : new File([blob], name, { type: blob.type }))
    sent.current.set(blob, path)
    return path
  }

  async function submit(e: FormEvent) {
    e.preventDefault()
    const er: Record<string, string> = {}
    if (!f.date || f.date > todayISO()) er.date = 'A data não pode ser no futuro.'
    if (km == null && !detailing) er.km = 'Informe a quilometragem do painel.'
    if (km == null && photo) er.km = 'Informe a quilometragem que aparece na foto.'
    if (lower && !f.kmNote.trim()) er.kmNote = 'Explique por que a quilometragem é menor.'
    if (jump && !jumpOk) er.jump = 'Confira o número e marque a confirmação.'
    if (!f.problem.trim()) er.problem = 'Conte o que o cliente pediu ou o problema.'
    if (!f.work.trim()) er.work = 'Conte o que foi feito.'
    if (parts.some((p) => !p.name.trim() || !Number(p.qty))) er.parts = 'Preencha o nome e a quantidade de cada peça, ou remova a linha.'
    setErrors(er)
    if (Object.keys(er).length) return setError('Confira os campos marcados.')
    setError('')
    setBusy(true)
    try {
      const photoPath = photo ? await upload(photo, 'painel.jpg') : null
      const invoicePath = invoice ? await upload(invoice, invoice.name) : null
      const { error } = await supabase.rpc('launch_service', {
        p_plate: car.plate, p_category: category, p_date: f.date, p_problem: f.problem, p_work: f.work,
        p_km: km, p_km_note: lower ? f.kmNote : null, p_km_photo: photoPath, p_km_photo_sha: photo ? await sha256(photo) : null,
        p_hours: Number(f.hours.replace(',', '.')) || 0, p_labor: moneyValue(f.labor),
        p_detailing_value: detailing ? moneyValue(f.detailing) : 0,
        p_parts: parts.map((p) => ({ name: p.name.trim(), quantity: Number(p.qty), unit_value: moneyValue(p.value) })),
        p_detailing: detailing ? chosen : [], p_invoice: invoicePath,
      })
      if (error) setError(dbMessage(error.message, 'Não foi possível lançar o serviço. Tente de novo.'))
      else return onDone()
    } catch {
      setError('Não foi possível enviar os arquivos. Verifique a internet e tente de novo.')
    }
    setBusy(false)
  }

  return (
    <form onSubmit={submit} noValidate>
      <button type="button" className="linkish back" onClick={onCancel}>← Voltar para o carro</button>
      <h1>Lançar serviço</h1>
      <p className="mut">{car.brand} {car.model} <span className="plate-tag">{showPlate(car.plate)}</span></p>

      <section className="card">
        <span className="label">Tipo de serviço</span>
        <div className="tags" role="radiogroup" aria-label="Tipo de serviço">
          {(Object.keys(CATEGORIES) as Category[]).map((c) => (
            <button type="button" key={c} role="radio" aria-checked={category === c} className={category === c ? 'tag on' : 'tag'} onClick={() => setCategory(c)}>{CATEGORIES[c]}</button>
          ))}
        </div>
        <Field label="Data do serviço" error={errors.date}>
          <input type="date" value={f.date} max={todayISO()} onChange={(e) => set('date', e.target.value)} />
        </Field>
      </section>

      <section className="card">
        <h2>Quilometragem</h2>
        <Field label={detailing ? 'Km do painel (opcional na estética)' : 'Km do painel'} error={errors.km} hint={last != null ? `Último registro: ${fmtKm(last)}.` : undefined}>
          <input inputMode="numeric" value={f.km} onChange={(e) => { set('km', maskKm(e.target.value)); setJumpOk(false) }} placeholder="Ex.: 48.250" />
        </Field>
        {lower && (
          <Field label="Por que a quilometragem é menor?" error={errors.kmNote} hint="O dono vê esta explicação. Ex.: painel trocado.">
            <input value={f.kmNote} onChange={(e) => set('kmNote', e.target.value)} maxLength={300} />
          </Field>
        )}
        {jump && (
          <label className={errors.jump ? 'check has-error' : 'check'}>
            <input type="checkbox" checked={jumpOk} onChange={(e) => setJumpOk(e.target.checked)} />
            <span>São {fmtKm(km! - last!)} a mais que o último registro. Conferi o painel e o número está certo.</span>
          </label>
        )}
        {camera ? <Camera onClose={() => setCamera(false)} onPhoto={(b) => { setPhoto(b); setCamera(false) }} /> : photo ? (
          <div className="photo-row">
            <img src={photoUrl} alt="Foto do painel" />
            <div className="actions">
              <button type="button" className="btn ghost sm" onClick={() => setCamera(true)}>Tirar outra</button>
              <button type="button" className="btn ghost sm danger" onClick={() => setPhoto(null)}>Remover</button>
            </div>
          </div>
        ) : (
          <>
            <button type="button" className="btn ghost" onClick={() => setCamera(true)}>Fotografar o painel</button>
            <p className="mut small after-btn">Opcional. Com a foto, o dono vê que a quilometragem tem prova. Sem ela, aparece como não verificada.</p>
          </>
        )}
      </section>

      <section className="card">
        <h2>O serviço</h2>
        <Field label="Pedido do cliente ou problema" error={errors.problem}>
          <textarea rows={2} value={f.problem} onChange={(e) => set('problem', e.target.value)} maxLength={1000} placeholder={detailing ? 'Ex.: pintura opaca e com riscos' : 'Ex.: barulho na frente ao passar em buraco'} />
        </Field>
        {detailing && (
          <>
            <span className="label">Serviços de estética</span>
            <div className="tags" role="group" aria-label="Serviços de estética">
              {catalog.map((d) => (
                <button type="button" key={d.id} aria-pressed={chosen.includes(d.id)} className={chosen.includes(d.id) ? 'tag on' : 'tag'}
                  onClick={() => setChosen((x) => (x.includes(d.id) ? x.filter((i) => i !== d.id) : [...x, d.id]))}>{d.emoji} {d.name}</button>
              ))}
            </div>
          </>
        )}
        <Field label="O que foi feito" error={errors.work}>
          <textarea rows={3} value={f.work} onChange={(e) => set('work', e.target.value)} maxLength={2000} placeholder={detailing ? 'Ex.: polimento técnico em 3 etapas' : 'Ex.: troca dos dois amortecedores dianteiros'} />
        </Field>
      </section>

      <section className="card">
        <h2>{detailing ? 'Produtos e peças' : 'Peças'}</h2>
        {parts.map((p, i) => (
          <div className="part" key={p.key}>
            <Field label={`Peça ${i + 1}`}><input value={p.name} maxLength={120} onChange={(e) => setPart(p.key, { name: e.target.value })} placeholder="Ex.: filtro de óleo" /></Field>
            <Field label="Qtd."><input inputMode="numeric" value={p.qty} onChange={(e) => setPart(p.key, { qty: e.target.value.replace(/\D/g, '').slice(0, 3) })} /></Field>
            <Field label="Valor unitário (R$)"><input inputMode="numeric" value={p.value} onChange={(e) => setPart(p.key, { value: maskMoney(e.target.value) })} placeholder="0,00" /></Field>
            <button type="button" className="btn ghost sm danger" aria-label={`Remover peça ${i + 1}`} onClick={() => setParts((ps) => ps.filter((x) => x.key !== p.key))}>Remover</button>
          </div>
        ))}
        {errors.parts && <p className="err" role="alert">{errors.parts}</p>}
        <button type="button" className="btn ghost sm" onClick={() => setParts((ps) => [...ps, { key: nextKey.current++, name: '', qty: '1', value: '' }])}>+ Adicionar peça</button>
      </section>

      <section className="card">
        <h2>Valores</h2>
        <div className="grid2">
          {detailing && <Field label="Serviços de estética (R$)"><input inputMode="numeric" value={f.detailing} onChange={(e) => set('detailing', maskMoney(e.target.value))} placeholder="0,00" /></Field>}
          <Field label="Mão de obra (R$)"><input inputMode="numeric" value={f.labor} onChange={(e) => set('labor', maskMoney(e.target.value))} placeholder="0,00" /></Field>
          <Field label="Horas de trabalho (opcional)"><input inputMode="decimal" value={f.hours} onChange={(e) => set('hours', e.target.value.replace(/[^\d,.]/g, '').slice(0, 5))} placeholder="Ex.: 1,5" /></Field>
        </div>
        <p className="total"><span>Total{parts.length > 0 && <span className="mut small"> · peças {brl(partsTotal)}</span>}</span> <b>{brl(total)}</b></p>
        <p className="mut small">Só você, o dono do carro e a nossa equipe veem os valores.</p>
      </section>

      <section className="card">
        <h2>Nota fiscal (opcional)</h2>
        <p className="mut small">A equipe confere e o serviço ganha o selo de nota verificada. Você também pode anexar depois.</p>
        {invoice ? (
          <div className="row-between"><span>{invoice.name}</span><button type="button" className="btn ghost sm danger" onClick={() => setInvoice(null)}>Remover</button></div>
        ) : (
          <label className="btn ghost file-btn">Escolher PDF ou foto
            <input type="file" hidden accept="application/pdf,image/*" onChange={(e) => {
              const file = e.target.files?.[0]
              if (file && file.size > 10485760) return setErrors((x) => ({ ...x, invoice: 'O arquivo passa de 10 MB.' }))
              setErrors((x) => ({ ...x, invoice: '' }))
              setInvoice(file ?? null)
            }} />
          </label>
        )}
        {errors.invoice && <p className="err" role="alert">{errors.invoice}</p>}
      </section>

      {error && <Alert>{error}</Alert>}
      <button className="btn primary block" disabled={busy || camera}>{busy ? 'Enviando…' : `Lançar serviço de ${brl(total)}`}</button>
    </form>
  )
}
