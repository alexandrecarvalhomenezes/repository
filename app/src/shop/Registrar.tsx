import { Camera as CameraIcon, FileUp, Plus, Trash2 } from 'lucide-react'
import { useEffect, useMemo, useRef, useState } from 'react'
import { fmtDate, todayISO } from '../lib/br'
import { CATEGORIES, brl, fmtKm, maskKm, maskMoney, moneyValue, sha256, type Category } from '../lib/services'
import { rows, rpc, supabase, uploadPrivate } from '../lib/supabase'
import Camera from '../pages/Camera'
import { Action, Alert, Field, Info, PlateTag, Seal, Steps, toast } from '../ui'
import type { PlateStatus } from './Placa'
import { PASSOS } from './Servicos'
import { useMechanics, useShop } from './useShop'

type Part = { key: number; name: string; qty: string; value: string }
type Detailing = { id: string; emoji: string; name: string }
const FIRST: Record<string, Category> = { 'Estética automotiva': 'estetica', 'Funilaria e pintura': 'funilaria', Vidros: 'vidros', Elétrica: 'eletrica', 'Pneus e rodas': 'pneus', Acessórios: 'acessorios' }
const PARTS: Record<Category, string[]> = {
  mecanica: ['Óleo do motor', 'Filtro de óleo', 'Filtro de ar', 'Filtro de combustível', 'Filtro de cabine', 'Pastilha de freio', 'Disco de freio', 'Fluido de freio', 'Amortecedor', 'Bieleta', 'Bandeja', 'Correia dentada', 'Tensor', 'Vela de ignição', 'Bomba de água', 'Aditivo do radiador', 'Kit de embreagem', 'Coxim do motor'],
  estetica: ['Vitrificador', 'Cera', 'Composto polidor', 'Shampoo automotivo', 'Hidratante de couro'],
  funilaria: ['Para-choque', 'Para-lama', 'Capô', 'Porta', 'Tinta', 'Verniz', 'Grampos de fixação'],
  vidros: ['Para-brisa', 'Vidro de porta', 'Vidro traseiro', 'Película', 'Borracha de vedação', 'Palheta'],
  eletrica: ['Bateria', 'Alternador', 'Motor de partida', 'Lâmpada', 'Fusível', 'Sensor', 'Chicote', 'Relé'],
  pneus: ['Pneu', 'Roda', 'Válvula', 'Peso de balanceamento', 'Câmara de ar'],
  acessorios: ['Central multimídia', 'Câmera de ré', 'Sensor de estacionamento', 'Alarme', 'Rastreador', 'Tapete', 'Engate'],
}

/** Three steps: car and mileage, the job, and a review before sending. */
export default function Registrar({ car, onDone, onCancel }: { car: PlateStatus; onDone: () => Promise<void>; onCancel: () => void }) {
  const shop = useShop()
  const mechanics = useMechanics()
  const [step, setStep] = useState(0)
  const [category, setCategory] = useState<Category>(shop.specialties.includes('Mecânica') ? 'mecanica' : FIRST[shop.specialties[0]] ?? 'mecanica')
  const [f, setF] = useState({ date: todayISO(), km: '', kmNote: '', problem: '', work: '', hours: '', labor: '', detailing: '', mechanic: '' })
  const [jumpOk, setJumpOk] = useState(false)
  const [parts, setParts] = useState<Part[]>([])
  const [catalog, setCatalog] = useState<Detailing[]>([])
  const [chosen, setChosen] = useState<string[]>([])
  const [camera, setCamera] = useState(false)
  const [photo, setPhoto] = useState<Blob | null>(null)
  const [invoice, setInvoice] = useState<File | null>(null)
  const [errors, setErrors] = useState<Record<string, string>>({})
  const [error, setError] = useState('')
  const nextKey = useRef(1)
  const sent = useRef(new Map<Blob, string>())   // files already uploaded, so a retry does not send them twice
  const set = (k: keyof typeof f, v: string) => { setF((p) => ({ ...p, [k]: v })); setErrors((e) => ({ ...e, [k]: '' })); setError('') }
  const setPart = (key: number, v: Partial<Part>) => setParts((ps) => ps.map((p) => (p.key === key ? { ...p, ...v } : p)))

  useEffect(() => { rows<Detailing[]>(supabase.from('detailing_services').select('id, emoji, name').order('name')).then(setCatalog).catch(() => {}) }, [])
  const photoUrl = useMemo(() => (photo ? URL.createObjectURL(photo) : ''), [photo])
  useEffect(() => () => { if (photoUrl) URL.revokeObjectURL(photoUrl) }, [photoUrl])

  const detailing = category === 'estetica'
  const km = f.km ? Number(f.km.replace(/\D/g, '')) : null
  const last = car.shop_km   // only shop readings ask for an explanation
  const owner = car.odometer_source === 'proprietario' ? car.odometer_km : null
  const top = car.odometer_km
  const lower = km != null && last != null && km < last
  const jump = km != null && top != null && km > top + 50000
  const partsTotal = parts.reduce((t, p) => t + moneyValue(p.value) * (Number(p.qty) || 0), 0)
  const total = partsTotal + moneyValue(f.labor) + (detailing ? moneyValue(f.detailing) : 0)
  const team = (mechanics.data ?? []).filter((m) => m.active)

  function next() {
    const er: Record<string, string> = {}
    if (step === 0) {
      if (!f.date || f.date > todayISO()) er.date = 'A data não pode ser no futuro.'
      if (km == null && !detailing) er.km = 'Informe a quilometragem do painel.'
      if (km == null && photo) er.km = 'Informe a quilometragem que aparece na foto.'
      if (lower && !f.kmNote.trim()) er.kmNote = 'Explique por que a quilometragem é menor.'
      if (jump && !jumpOk) er.jump = 'Confira o número e marque a confirmação.'
    } else {
      if (!f.problem.trim()) er.problem = 'Conte o que o cliente pediu ou o problema.'
      if (!f.work.trim()) er.work = 'Conte o que foi feito.'
      if (parts.some((p) => !p.name.trim() || !Number(p.qty))) er.parts = 'Preencha o nome e a quantidade de cada peça, ou remova a linha.'
    }
    setErrors(er)
    if (Object.keys(er).length) return setError(Object.values(er)[0])
    setError('')
    setStep(step + 1)
    window.scrollTo(0, 0)
  }
  const back = () => { setError(''); if (step === 0) onCancel(); else setStep(step - 1); window.scrollTo(0, 0) }

  async function upload(blob: Blob, name: string) {
    const known = sent.current.get(blob)
    if (known) return known
    const path = await uploadPrivate('service-docs', shop.id, car.plate, blob instanceof File ? blob : new File([blob], name, { type: blob.type }))
    sent.current.set(blob, path)
    return path
  }
  async function send() {
    setError('')
    let photoPath: string | null, invoicePath: string | null
    try {
      photoPath = photo ? await upload(photo, 'painel.jpg') : null
      invoicePath = invoice ? await upload(invoice, invoice.name) : null
    } catch { return setError('Não foi possível enviar os arquivos. Verifique a internet e tente de novo; o que você digitou continua aqui.') }
    const id = await rpc<string>('launch_service', {
      p_plate: car.plate, p_category: category, p_date: f.date, p_problem: f.problem, p_work: f.work,
      p_km: km, p_km_note: lower ? f.kmNote : null, p_km_photo: photoPath, p_km_photo_sha: photo ? await sha256(photo) : null,
      p_hours: Number(f.hours.replace(',', '.')) || 0, p_labor: moneyValue(f.labor), p_detailing_value: detailing ? moneyValue(f.detailing) : 0,
      p_parts: parts.map((p) => ({ name: p.name.trim(), quantity: Number(p.qty), unit_value: moneyValue(p.value) })), p_detailing: detailing ? chosen : [], p_invoice: invoicePath,
    })
    // The service is already saved: a failure here must not make the person send it again.
    if (f.mechanic) await rpc('set_service_mechanic', { p_service: id, p_mechanic: f.mechanic }).catch(() => toast('Serviço registrado, mas sem o nome do mecânico.', 'bad'))
    await onDone()
  }

  return (
    <>
      <Steps now={step} names={PASSOS} />
      <p className="center-text"><b>{car.brand} {car.model}</b> <PlateTag>{car.plate}</PlateTag></p>
      {error && <Alert>{error}</Alert>}

      {step === 0 && (
        <>
          <section className="card">
            <span className="label">Tipo de serviço</span>
            <div className="tags" role="radiogroup" aria-label="Tipo de serviço">{(Object.keys(CATEGORIES) as Category[]).map((c) => <button key={c} role="radio" aria-checked={category === c} className={category === c ? 'tag on' : 'tag'} onClick={() => setCategory(c)}>{CATEGORIES[c]}</button>)}</div>
            <Field label="Data do serviço" error={errors.date}><input type="date" value={f.date} max={todayISO()} onChange={(e) => set('date', e.target.value)} /></Field>
          </section>
          <section className="card">
            <h2>Quilometragem</h2>
            <Field label={detailing ? 'Km do painel (opcional na estética)' : 'Km do painel'} error={errors.km} hint={[last != null && `Último registro de oficina: ${fmtKm(last)}.`, owner != null && `O dono informou ${fmtKm(owner)}.`].filter(Boolean).join(' ') || undefined}>
              <input inputMode="numeric" value={f.km} onChange={(e) => { set('km', maskKm(e.target.value)); setJumpOk(false) }} placeholder="Ex.: 48.250" />
            </Field>
            {lower && <Field label="Por que a quilometragem é menor?" error={errors.kmNote} hint="O dono vê esta explicação e a equipe revisa. Ex.: painel trocado."><input value={f.kmNote} onChange={(e) => set('kmNote', e.target.value)} maxLength={300} /></Field>}
            {!lower && km != null && owner != null && km < owner && <Alert kind="wait" title="Menor que a km informada pelo dono">Confira o painel. Se o número está certo, a sua leitura passa a valer.</Alert>}
            {jump && <label className={errors.jump ? 'check has-error' : 'check'}><input type="checkbox" checked={jumpOk} onChange={(e) => setJumpOk(e.target.checked)} /><span>São {fmtKm(km! - top!)} a mais que o último registro. Conferi o painel e o número está certo.</span></label>}
            {camera ? <Camera onClose={() => setCamera(false)} onPhoto={(b) => { setPhoto(b); setCamera(false) }} /> : photo ? (
              <div className="photo-row"><img src={photoUrl} alt="Foto do painel" /><div className="actions"><button className="btn ghost sm" onClick={() => setCamera(true)}>Tirar outra</button><button className="btn danger sm" onClick={() => setPhoto(null)}>Remover</button></div></div>
            ) : (
              <><button className="btn ghost block" onClick={() => setCamera(true)}><CameraIcon size={20} />Fotografar o painel</button><p className="mut small after-btn">Opcional. Com a foto, o dono vê que a km tem prova. Sem ela, aparece como não verificada.</p></>
            )}
          </section>
        </>
      )}

      {step === 1 && (
        <>
          <section className="card">
            <Field label="Pedido do cliente ou problema" error={errors.problem}><textarea rows={2} value={f.problem} onChange={(e) => set('problem', e.target.value)} maxLength={1000} placeholder={detailing ? 'Ex.: pintura opaca e com riscos' : 'Ex.: barulho na frente ao passar em buraco'} /></Field>
            {detailing && <><span className="label">Serviços de estética</span><div className="tags" role="group" aria-label="Serviços de estética">{catalog.map((d) => <button key={d.id} aria-pressed={chosen.includes(d.id)} className={chosen.includes(d.id) ? 'tag on' : 'tag'} onClick={() => setChosen((x) => (x.includes(d.id) ? x.filter((i) => i !== d.id) : [...x, d.id]))}>{d.emoji} {d.name}</button>)}</div></>}
            <Field label="O que foi feito" error={errors.work} hint="A primeira frase vira o título no histórico do dono."><textarea rows={3} value={f.work} onChange={(e) => set('work', e.target.value)} maxLength={2000} placeholder={detailing ? 'Ex.: polimento técnico em 3 etapas' : 'Ex.: Revisão periódica. Troca de óleo e filtros'} /></Field>
            {team.length > 0 && <Field label="Mecânico responsável (opcional)"><select value={f.mechanic} onChange={(e) => set('mechanic', e.target.value)}><option value="">Não informar</option>{team.map((m) => <option key={m.id} value={m.id}>{m.name}</option>)}</select></Field>}
          </section>
          <section className="card">
            <h2>{detailing ? 'Produtos e peças' : 'Peças'}</h2>
            <datalist id="parts">{PARTS[category].map((p) => <option key={p} value={p} />)}</datalist>
            {parts.map((p, i) => (
              <div className="part" key={p.key}>
                <Field label={`Peça ${i + 1}`}><input list="parts" value={p.name} maxLength={120} onChange={(e) => setPart(p.key, { name: e.target.value })} placeholder="Ex.: filtro de óleo" /></Field>
                <Field label="Qtd."><input inputMode="numeric" value={p.qty} onChange={(e) => setPart(p.key, { qty: e.target.value.replace(/\D/g, '').slice(0, 3) })} /></Field>
                <Field label="Valor unitário (R$)"><input inputMode="numeric" value={p.value} onChange={(e) => setPart(p.key, { value: maskMoney(e.target.value) })} placeholder="0,00" /></Field>
                <button className="btn danger sm" aria-label={`Remover peça ${i + 1}`} onClick={() => setParts((ps) => ps.filter((x) => x.key !== p.key))}><Trash2 size={18} />Remover</button>
              </div>
            ))}
            <button className="btn ghost sm" onClick={() => setParts((ps) => [...ps, { key: nextKey.current++, name: '', qty: '1', value: '' }])}><Plus size={18} />Adicionar peça</button>
          </section>
          <section className="card">
            <h2>Valores</h2>
            <div className="grid2">
              {detailing && <Field label="Serviços de estética (R$)"><input inputMode="numeric" value={f.detailing} onChange={(e) => set('detailing', maskMoney(e.target.value))} placeholder="0,00" /></Field>}
              <Field label="Mão de obra (R$)"><input inputMode="numeric" value={f.labor} onChange={(e) => set('labor', maskMoney(e.target.value))} placeholder="0,00" /></Field>
              <Field label="Horas de trabalho (opcional)"><input inputMode="decimal" value={f.hours} onChange={(e) => set('hours', e.target.value.replace(/[^\d,.]/g, '').slice(0, 5))} placeholder="Ex.: 1,5" /></Field>
            </div>
            <p className="total"><span>Total</span><b>{brl(total)}</b></p>
          </section>
        </>
      )}

      {step === 2 && (
        <>
          <section className="card">
            <h2>Confira antes de enviar</h2>
            <dl className="kv">
              <dt>Serviço</dt><dd>{CATEGORIES[category]} · {fmtDate(f.date)}</dd>
              <dt>Problema</dt><dd>{f.problem}</dd><dt>Feito</dt><dd>{f.work}</dd>
              {f.mechanic && <><dt>Mecânico</dt><dd>{team.find((m) => m.id === f.mechanic)?.name}</dd></>}
              {km != null && <><dt>Quilometragem</dt><dd>{fmtKm(km)} {photo ? <Seal kind="km">Com foto</Seal> : <Seal kind="km_sem">Sem foto</Seal>}</dd></>}
            </dl>
            <ul className="parts">{parts.map((p) => <li key={p.key}><span>{p.qty}× {p.name}</span><b>{brl(moneyValue(p.value) * Number(p.qty))}</b></li>)}</ul>
            <p className="mut small">Peças {brl(partsTotal)} · mão de obra {brl(moneyValue(f.labor))}{detailing && ` · estética ${brl(moneyValue(f.detailing))}`}</p>
            <p className="total"><span>Total</span><b>{brl(total)}</b></p>
          </section>
          <section className="card">
            <h2>Nota fiscal (opcional)</h2>
            <p className="mut small">A equipe confere e o serviço ganha o selo Verificado. Você também pode anexar depois.</p>
            {invoice ? <div className="row-between"><Info icon={FileUp} label="Arquivo">{invoice.name}</Info><button className="btn danger sm" onClick={() => setInvoice(null)}>Remover</button></div> : (
              <label className="btn ghost block file-btn"><FileUp size={20} />Escolher PDF ou foto<input type="file" hidden accept="application/pdf,image/jpeg,image/png,image/webp,image/heic" onChange={(e) => { const file = e.target.files?.[0]; if (file && file.size > 10485760) return setError('O arquivo passa de 10 MB.'); setError(''); setInvoice(file ?? null) }} /></label>
            )}
          </section>
          <Alert kind="info">Depois de enviar, o serviço não pode ser alterado. {car.has_owner ? 'O dono confere e confirma.' : 'O dono confere quando receber o convite.'} Só você, o dono e a nossa equipe veem os valores.</Alert>
        </>
      )}
      <div className="foot two">
        <button className="btn ghost" onClick={back}>Voltar</button>
        {step < 2 ? <button className="btn primary" disabled={camera} onClick={next}>Avançar</button> : <Action onRun={send}>Registrar serviço</Action>}
      </div>
    </>
  )
}
