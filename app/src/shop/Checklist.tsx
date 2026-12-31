import { Camera as CameraIcon, X } from 'lucide-react'
import { useEffect, useRef, useState } from 'react'
import { useNavigate, useParams } from 'react-router-dom'
import { rpc, uploadPrivate } from '../lib/supabase'
import Camera from '../pages/Camera'
import Shell from '../pages/Shell'
import { Action, Alert, Chips, Field, Load, PlateTag, toast } from '../ui'
import { NoAppointment, useAppointment } from './Ordem'
import { ProOnly } from './ProOnly'
import { isPro, useShop } from './useShop'

const DAMAGES = ['Risco', 'Amassado', 'Vidro trincado', 'Farol ou lanterna', 'Roda ou pneu', 'Retrovisor', 'Interior']
const FUEL = ['Reserva', '1/4', '1/2', '3/4', 'Cheio']
const SHOTS = ['frente', 'traseira', 'lado esquerdo', 'lado direito']

export default function Checklist() {
  const { id = '' } = useParams()
  const shop = useShop()
  const nav = useNavigate()
  const q = useAppointment(id)
  const [damages, setDamages] = useState<string[]>([])
  const [detail, setDetail] = useState('')
  const [fuel, setFuel] = useState('')
  const [objects, setObjects] = useState('')
  const [notes, setNotes] = useState('')
  const [shots, setShots] = useState<{ blob: Blob; url: string }[]>([])
  const [camera, setCamera] = useState(false)
  const [error, setError] = useState('')
  const sent = useRef(new Map<Blob, string>())   // a retry does not send the same photo twice
  const urls = useRef<string[]>([])
  useEffect(() => () => urls.current.forEach((u) => URL.revokeObjectURL(u)), [])

  async function save(folder: string) {
    setError('')
    if (shots.length < 4) return setError('Tire pelo menos 4 fotos: frente, traseira e os dois lados.')
    if (!fuel) return setError('Informe o combustível.')
    try {
      for (const s of shots) if (!sent.current.has(s.blob)) sent.current.set(s.blob, await uploadPrivate('service-docs', shop.id, folder, new File([s.blob], 'entrada.jpg', { type: 'image/jpeg' })))
    } catch { return setError('Não foi possível enviar as fotos. Verifique a internet e tente de novo; nada foi perdido.') }
    await rpc('save_checkin', { p_id: id, p_damages: [...damages, ...(detail.trim() ? [detail.trim()] : [])], p_fuel: fuel, p_objects: objects || null, p_notes: notes || null, p_photos: shots.map((s) => sent.current.get(s.blob)!) })
    toast('Checklist salvo.')
    nav(`/agendamento/${id}`, { replace: true })
  }
  if (!isPro(shop.plan)) return <Shell title="Checklist de entrada"><ProOnly>O checklist com fotos protege a oficina e o dono do carro.</ProOnly></Shell>
  return (
    <Shell title="Checklist de entrada">
      <Load q={q}>{(a) => !a ? <NoAppointment /> : a.checkin ? <Alert kind="ok">O checklist deste carro já foi feito.</Alert> : (
        <>
          <h1>{a.brand ? `${a.brand} ${a.model}` : a.service} {a.plate && <PlateTag>{a.plate}</PlateTag>}</h1>
          <p className="mut">Condição do veículo no recebimento.</p>
          <section className="card">
            <h2>Fotos ({shots.length})</h2>
            {camera ? <Camera label={`Fotografar ${SHOTS[shots.length] ?? 'detalhe'}`} onClose={() => setCamera(false)} onPhoto={(blob) => { const url = URL.createObjectURL(blob); urls.current.push(url); setShots((s) => [...s, { blob, url }]); setCamera(shots.length + 1 < 4) }} /> : (
              <div className="photos">
                {shots.map((s, i) => <figure key={s.url}><img src={s.url} alt={`Foto ${i + 1}`} /><button aria-label={`Remover foto ${i + 1}`} onClick={() => setShots((x) => x.filter((y) => y !== s))}><X size={16} /></button></figure>)}
                {shots.length < 20 && <button className="add" onClick={() => setCamera(true)} aria-label="Tirar foto"><CameraIcon size={26} /></button>}
              </div>
            )}
            <p className="mut small">Frente, traseira e os dois lados. Depois, fotografe cada avaria.</p>
          </section>
          <section className="card">
            <h2>Avarias</h2>
            <div className="tags">{DAMAGES.map((d) => <button key={d} className={damages.includes(d) ? 'tag on' : 'tag'} aria-pressed={damages.includes(d)} onClick={() => setDamages((x) => (x.includes(d) ? x.filter((y) => y !== d) : [...x, d]))}>{d}</button>)}</div>
            <Field label="Onde? (opcional)"><input value={detail} maxLength={200} onChange={(e) => setDetail(e.target.value)} placeholder="Ex.: risco na porta traseira direita" /></Field>
            <span className="label">Combustível</span>
            <Chips label="Combustível" value={fuel} onChange={setFuel} options={FUEL.map((x) => [x, x])} />
            <Field label="Objetos no veículo (opcional)"><input value={objects} maxLength={500} onChange={(e) => setObjects(e.target.value)} placeholder="Ex.: caixa de som no porta-malas" /></Field>
            <Field label="Observações (opcional)"><textarea rows={2} maxLength={1000} value={notes} onChange={(e) => setNotes(e.target.value)} /></Field>
          </section>
          {error && <Alert>{error}</Alert>}
          <div className="foot"><Action className="btn primary block" disabled={camera} onRun={() => save(a.plate ?? 'entrada')}>Confirmar checklist</Action></div>
        </>
      )}</Load>
    </Shell>
  )
}
