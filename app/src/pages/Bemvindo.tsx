import { MapPin, ShieldCheck, Wrench } from 'lucide-react'
import { useState } from 'react'
import { Link } from 'react-router-dom'
import { Logo } from '../ui'

const SEEN = 'omm:boas-vindas'
/** Shown once per device; afterwards the app opens at the sign-in screen. */
export const welcomeSeen = () => { try { return !!localStorage.getItem(SEEN) } catch { return false } }
const markSeen = () => { try { localStorage.setItem(SEEN, '1') } catch { /* private window */ } }

const PAGES = [
  { icon: Wrench, title: 'Todo o histórico do seu carro', text: 'Serviços, peças, quilometragem e documentos guardados em um só lugar.' },
  { icon: ShieldCheck, title: 'Serviços com prova', text: 'A oficina registra, você confirma. Com nota fiscal conferida, o serviço ganha o selo Verificado.' },
  { icon: MapPin, title: 'Oficinas perto de você', text: 'Veja no mapa, compare avaliações de clientes de verdade e agende pelo app.' },
]

export default function Bemvindo() {
  const [page, setPage] = useState(0)
  const last = page === PAGES.length
  const go = (n: number) => { if (n === PAGES.length) markSeen(); setPage(n) }
  const p = PAGES[page]
  return (
    <div className="shell">
      <header className="top"><Logo light /></header>
      <main className="page welcome">
        {last ? (
          <>
            <div className="art"><img src="/logo-app.svg" alt="O Meu Mecânico" /><h1>Bem-vindo</h1><p className="mut">O histórico do seu carro na sua mão.</p></div>
            <div className="stack">
              <Link className="btn primary block" to="/criar-conta">Criar conta</Link>
              <Link className="btn ghost block" to="/entrar">Já tenho conta</Link>
              <Link className="btn plain block" to="/criar-conta?tipo=oficina">Tenho uma oficina</Link>
            </div>
          </>
        ) : (
          <>
            <div className="art" aria-live="polite"><span className="round"><p.icon size={60} aria-hidden="true" /></span><h1>{p.title}</h1><p className="mut">{p.text}</p></div>
            <div className="dots" role="img" aria-label={`Página ${page + 1} de ${PAGES.length}`}>{PAGES.map((x, i) => <i key={x.title} className={i === page ? 'on' : ''} />)}</div>
            <div className="stack">
              <button className="btn primary block" onClick={() => go(page + 1)}>{page === PAGES.length - 1 ? 'Começar' : 'Avançar'}</button>
              <button className="btn plain block" onClick={() => go(PAGES.length)}>Pular</button>
            </div>
          </>
        )}
      </main>
    </div>
  )
}
