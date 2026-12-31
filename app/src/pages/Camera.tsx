import { useEffect, useRef, useState } from 'react'
import { Alert } from '../ui'

// Photos are taken here, never picked from the gallery, so an old or edited image can't be sent.
export default function Camera({ onPhoto, onClose, label = 'Tirar foto do painel' }: { label?: string; onPhoto: (photo: Blob) => void; onClose: () => void }) {
  const video = useRef<HTMLVideoElement>(null)
  const [ready, setReady] = useState(false)
  const [error, setError] = useState('')

  useEffect(() => {
    let stream: MediaStream | undefined
    let closed = false
    const start = async () => {
      try {
        const s = await navigator.mediaDevices.getUserMedia({ video: { facingMode: 'environment', width: { ideal: 1600 } }, audio: false })
        if (closed) return s.getTracks().forEach((t) => t.stop())
        stream = s
        if (video.current) video.current.srcObject = s
      } catch {
        if (!closed) setError('Não conseguimos abrir a câmera. Permita o uso da câmera no navegador ou siga sem a foto.')
      }
    }
    start()
    return () => {
      closed = true
      stream?.getTracks().forEach((t) => t.stop())
    }
  }, [])

  function shoot() {
    const v = video.current!
    const canvas = document.createElement('canvas')
    canvas.width = v.videoWidth
    canvas.height = v.videoHeight
    canvas.getContext('2d')!.drawImage(v, 0, 0)
    canvas.toBlob((b) => (b ? onPhoto(b) : setError('A foto falhou. Tente de novo.')), 'image/jpeg', 0.85)
  }

  return (
    <div className="camera">
      {error ? <Alert>{error}</Alert> : (
        <video ref={video} autoPlay playsInline muted onLoadedData={() => setReady(true)} aria-label="Imagem da câmera" />
      )}
      <div className="actions">
        <button type="button" className="btn ghost" onClick={onClose}>Fechar</button>
        {!error && <button type="button" className="btn primary" disabled={!ready} onClick={shoot}>{label}</button>}
      </div>
    </div>
  )
}
