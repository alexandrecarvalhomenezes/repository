import { Check, Crosshair } from 'lucide-react'
import { lazy, Suspense, useEffect, useRef, useState } from 'react'
import { addressKey, addressReady, askPosition, farFrom, findAddress, fmtDistance, type Address, type Found, type Point } from '../lib/geo'
import { Action, Alert } from '../ui'

const PinPicker = lazy(() => import('../Map').then((m) => ({ default: m.PinPicker })))

/**
 * The company's point on the map. The address puts the pin; the company moves it to its door.
 * When the search is not exact, the pin is only a suggestion ("draft") until the company confirms or moves it.
 */
export default function PontoNoMapa({ address, value, onChange, error }: { address: Address; value: Point | null; onChange: (p: Point | null) => void; error?: string }) {
  const [found, setFound] = useState<Found | null>(null)
  const [draft, setDraft] = useState<Point | null>(null)
  const [note, setNote] = useState('')
  const [busy, setBusy] = useState(false)
  const [moved, setMoved] = useState(false)
  const key = addressKey(address)
  const ready = addressReady(address)
  const [saved, setSaved] = useState(value ? key : '')   // address the current point belongs to
  const latest = useRef({ address, onChange, value })
  useEffect(() => { latest.current = { address, onChange, value } })

  const same = saved === key
  useEffect(() => {
    if (!ready || (same && !moved)) return
    if (!same && latest.current.value) latest.current.onChange(null)   // the old point is not at the new address
    let off = false
    // Waits until the person stops typing: one search per address.
    const t = setTimeout(async () => {
      setBusy(true)
      try {
        const f = await findAddress(latest.current.address)
        if (off) return
        setFound(f)
        if (same) return                          // the address did not change: only compare
        const exact = f?.level === 'numero'
        latest.current.onChange(exact ? { lat: f.lat, lng: f.lng } : null)
        setDraft(f && f.level === 'rua' ? { lat: f.lat, lng: f.lng } : null)
        setNote(!f ? 'Não achamos este endereço. Toque no mapa onde fica a porta da empresa.'
          : exact ? 'Achamos o endereço. Confira se o ponto está na porta da empresa.'
          : f.level === 'rua' ? 'Achamos a rua, mas não o número. Arraste o ponto até a porta da empresa.'
          : 'Achamos só a cidade. Aproxime o mapa e toque onde fica a porta da empresa.')
        setSaved(key)
      } catch {
        if (!off) setNote('A busca do endereço não respondeu. Toque no mapa onde fica a porta da empresa.')
      } finally { if (!off) setBusy(false) }
    }, 900)
    return () => { off = true; clearTimeout(t); setBusy(false) }
  }, [key, ready, same, moved])

  const place = (p: Point) => { setSaved(key); setMoved(true); setDraft(null); setNote(''); onChange({ lat: p.lat, lng: p.lng }) }
  async function here() {
    const p = await askPosition(true)
    if (p.accuracy <= 100) return place(p)
    onChange(null)
    setDraft({ lat: p.lat, lng: p.lng })
    setNote(`O GPS está com erro de até ${fmtDistance(p.accuracy / 1000)}. Arraste o ponto até a porta da empresa.`)
  }
  const far = value && found ? farFrom(value, found) : null
  return (
    <>
      <p className="mut small">{busy ? 'Procurando o endereço no mapa…' : ready || value ? 'Toque no mapa ou arraste o ponto até a porta da empresa. É por ele que o cliente acha você em “Mais perto”.' : 'Preencha o endereço e o ponto aparece sozinho.'}</p>
      {note && !busy && <Alert kind={value ? 'ok' : 'wait'}>{note}</Alert>}
      <Suspense fallback={<div className="map small-map" />}><PinPicker value={value ?? draft} center={found?.level === 'cidade' ? found : null} onChange={place} /></Suspense>
      {far && <Alert kind="wait" title={`O ponto está a ${fmtDistance(far)} do endereço`}>Confira os dois. A equipe compara antes de aprovar.</Alert>}
      <div className="stack">
      {draft && !value && <button type="button" className="btn ghost block" onClick={() => place(draft)}><Check size={20} />O ponto já está na porta</button>}
      <Action className="btn ghost block" icon={Crosshair} onRun={here}>Estou na empresa agora</Action>
      </div>
      {error && !value && <span className="err" role="alert">{error}</span>}
    </>
  )
}
