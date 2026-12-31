import { Crosshair, List, Map as MapIcon, MapPin, Search, SearchX, Store } from 'lucide-react'
import { lazy, Suspense, useMemo, useState } from 'react'
import { Link, useSearchParams } from 'react-router-dom'
import { BrandLine, typesText } from '../Brands'
import { brandInfo, brandName, serves } from '../lib/brands'
import { useCars } from '../lib/cars'
import type { PublicShop } from '../lib/data'
import { askPosition, distanceKm, fmtDistance, type Point } from '../lib/geo'
import { rpc, supabase } from '../lib/supabase'
import Shell from '../pages/Shell'
import { Alert, Empty, Load, Stars, useLoad } from '../ui'

const ShopMap = lazy(() => import('../Map').then((m) => ({ default: m.ShopMap })))   // the map code loads only here
const norm = (s: string) => s.normalize('NFD').replace(/[\u0300-\u036f]/g, '').toLowerCase().trim()
export const photoUrl = (path: string) => supabase.storage.from('shop-photos').getPublicUrl(path).data.publicUrl

let lastPosition: Point | null = null   // kept only while the app is open

export default function Oficinas() {
  const [params, setParams] = useSearchParams()
  const { car } = useCars()
  const [text, setText] = useState('')
  const [me, setMe] = useState<Point | null>(lastPosition)
  const [order, setOrder] = useState<'perto' | 'nota'>(lastPosition ? 'perto' : 'nota')
  const [all, setAll] = useState(false)
  const [selected, setSelected] = useState<string>()
  const [notice, setNotice] = useState('')
  const [locating, setLocating] = useState(false)
  const mine = car ? `${car.vehicle_type === 'moto' ? 'moto ' : ''}${brandName(car.brand)}` : ''
  const list = params.get('ver') === 'lista'
  const service = params.get('servico') ?? ''
  const q = useLoad(() => rpc<PublicShop[]>('shops_public'), [])

  const found = useMemo(() => {
    const words = norm(text).split(/\s+/).filter(Boolean)
    const rowsOut = (q.data ?? [])
      .filter((s) => (all || serves(s, car)) && words.every((w) => (!s.brands.length && !!brandInfo(w)) || norm(`${s.trade_name} ${s.district} ${s.city} ${s.state} ${s.specialties.join(' ')} ${s.brands.join(' ')}`).includes(w)))
      .map((s) => ({ s, km: me && s.lat != null && s.lng != null ? distanceKm(me, { lat: s.lat, lng: s.lng }) : null }))
    // "Closest" without a known distance goes to the end; the score already ranks the rest.
    return order === 'perto' && me ? rowsOut.sort((a, b) => (a.km ?? 1e9) - (b.km ?? 1e9)) : rowsOut.sort((a, b) => b.s.score - a.s.score)
  }, [q.data, text, all, car, me, order])
  const pins = useMemo(() => found.filter(({ s }) => s.lat != null && s.lng != null).map(({ s }) => ({ id: s.id, name: s.trade_name, lat: s.lat!, lng: s.lng! })), [found])
  const current = selected && found.some((x) => x.s.id === selected) ? selected : pins[0]?.id

  async function near() {
    setNotice('')
    setLocating(true)
    try { lastPosition = await askPosition(); setMe(lastPosition); setOrder('perto') } catch (e) { setNotice((e as Error).message) }
    setLocating(false)
  }
  const show = (v: 'mapa' | 'lista') => setParams((p) => { p.set('ver', v); return p }, { replace: true })
  const to = (s: PublicShop) => `/oficina/${s.id}${service ? `?servico=${encodeURIComponent(service)}` : ''}`

  return (
    <Shell>
      <div className="row-between"><h1>Buscar oficinas</h1>
        <button className="btn ghost sm" onClick={() => show(list ? 'mapa' : 'lista')}>{list ? <><MapIcon size={18} />Mapa</> : <><List size={18} />Lista</>}</button></div>
      <div className="search"><Search size={20} /><input type="search" aria-label="Buscar por cidade, bairro ou nome" placeholder="Cidade, bairro, nome ou marca" value={text} onChange={(e) => setText(e.target.value)} /></div>
      <div className="tags" role="radiogroup" aria-label="Ordenar">
        <button role="radio" aria-checked={order === 'perto'} className={order === 'perto' ? 'tag on' : 'tag'} disabled={locating} onClick={near}><Crosshair size={16} />{locating ? 'Localizando…' : 'Mais perto'}</button>
        <button role="radio" aria-checked={order === 'nota'} className={order === 'nota' ? 'tag on' : 'tag'} onClick={() => setOrder('nota')}>Melhor avaliadas</button>
      </div>
      {!me && !notice && <p className="mut small">Em “Mais perto”, pedimos sua localização só para calcular a distância. Ela não é guardada nem enviada para as oficinas.</p>}
      {notice && <Alert kind="wait">{notice}</Alert>}
      {service && <Alert kind="info">Escolha a oficina para agendar: {service}.</Alert>}
      <Load q={q}>{() => (
        <>
          {!list && <Suspense fallback={<div className="map" />}><ShopMap pins={pins} selected={current} me={me} onSelect={setSelected} /></Suspense>}
          <div className="row-between"><p className="mut small" role="status">{found.length} {found.length === 1 ? 'oficina encontrada' : 'oficinas encontradas'}{car && !all ? ` que ${found.length === 1 ? 'atende' : 'atendem'} ${mine}` : ''}</p>
            {car && <button className="linkish small" style={{ whiteSpace: 'nowrap', flexShrink: 0 }} onClick={() => setAll(!all)}>{all ? `Só ${mine}` : 'Todas as marcas'}</button>}</div>
          {found.length === 0 ? (
            <Empty icon={SearchX} title="Nenhuma oficina aqui ainda" action={<div className="stack">
              {(text || (car && !all)) && <button className="btn primary" onClick={() => { setText(''); setAll(true) }}>Ampliar a busca</button>}
              <Link className="btn ghost" to="/indicar">Indicar uma oficina</Link></div>}>
              {car && !all ? `Nenhuma empresa daqui informou que atende ${mine}. Tente outra cidade ou veja as outras marcas.` : 'Tente outra cidade ou bairro.'}
            </Empty>
          ) : (
            <>
              {found.map(({ s, km }, i) => {
                const sel = !list && s.id === current
                return (
                  <article key={s.id} className={sel ? 'card shop sel' : 'card shop'} style={sel ? { order: -1 } : undefined}>
                    {s.photos[0] ? <img className="thumb" src={photoUrl(s.photos[0])} alt="" loading="lazy" /> : <span className="thumb"><Store size={28} /></span>}
                    <div className="row-main">
                      <span><span className="rank">{i + 1}º</span> <b>{s.trade_name}</b></span>
                      <span className="small"><Stars value={s.stars} n={s.n} />{km != null && <> · {fmtDistance(km)}</>}</span>
                      <span className="mut small">{s.district}, {s.city}{s.lat == null && ' · sem ponto no mapa'}</span>
                      <span className="pills">{s.specialties.slice(0, 3).map((x) => <span className="tag static" key={x}>{x}</span>)}</span>
                      <span className="small mut">{s.vehicle_types.length ? `Atende ${typesText(s.vehicle_types).toLowerCase()}` : 'Marcas que atende'}</span>
                      <BrandLine brands={s.brands} first={car?.brand} max={4} />
                      <span className="pair-btn">
                        <Link className="btn ghost sm" to={to(s)}>Ver perfil</Link>
                        {!list && s.lat != null && !sel && <button className="btn plain sm" onClick={() => { setSelected(s.id); window.scrollTo({ top: 0, behavior: 'smooth' }) }}><MapPin size={16} />No mapa</button>}
                      </span>
                    </div>
                  </article>
                )
              })}
              <Link className="btn ghost block" to="/indicar">Não achou? Indique uma oficina</Link>
            </>
          )}
        </>
      )}</Load>
    </Shell>
  )
}
