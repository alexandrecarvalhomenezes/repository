import { useEffect, useId, useState } from 'react'
import { BODIES, carPhotos, colorHex, findPhoto, guessBody, photoUrl, type Body, type CarLike, type CarPhoto } from './lib/carphotos'

/** Side view of each kind of vehicle, facing right, on a 400 x 170 board with the ground at 150. */
type Shape = { body: string; glass: string; wheels: [number, number][]; lines?: string; trim?: string; lights?: string; tail?: string; under?: string }
const CARS: Record<Exclude<Body, 'moto'>, Shape> = {
  hatch: {
    body: 'M44 128 Q34 126 33 112 Q32 92 40 78 L70 46 Q84 33 112 31 Q162 27 200 32 Q222 35 240 47 L274 70 Q326 74 350 86 Q368 95 369 112 Q369 126 358 128 Z',
    glass: 'M76 66 L92 48 Q98 42 112 41 L148 39 L150 69 L80 71 Q73 71 76 66 Z M157 39 L196 41 Q214 43 228 53 L250 69 L160 69 Z',
    lines: 'M153 70 L153 122 M256 72 Q252 100 244 122 M88 74 Q92 100 128 122 M164 83 L180 83 M104 83 L118 83',
    trim: 'M126 121 L268 121 L268 129 L126 129 Z', lights: 'M326 83 Q350 88 360 100 L340 99 Q328 95 326 83 Z', tail: 'M38 82 L52 84 Q56 98 48 102 L34 100 Q34 90 38 82 Z', wheels: [[95, 27], [303, 27]],
  },
  seda: {
    body: 'M38 126 Q24 124 24 108 Q23 88 34 80 Q56 74 84 72 L116 48 Q132 36 160 34 Q196 31 220 37 Q236 41 250 51 L280 72 Q334 76 358 88 Q374 96 375 112 Q375 125 364 127 Z',
    glass: 'M102 70 L124 53 Q134 45 152 43 L170 42 L172 71 L106 73 Q97 74 102 70 Z M179 42 L206 43 Q222 45 234 54 L256 71 L182 71 Z',
    lines: 'M176 72 L176 121 M262 74 Q258 100 250 121 M110 75 Q112 102 136 121 M188 84 L204 84 M126 84 L142 84 M36 82 Q66 78 88 76',
    trim: 'M126 120 L272 120 L272 128 L126 128 Z', lights: 'M332 84 Q356 90 366 101 L346 100 Q334 96 332 84 Z', tail: 'M27 86 L52 84 Q56 94 48 99 L24 98 Z', wheels: [[94, 26], [309, 26]],
  },
  suv: {
    body: 'M44 126 Q32 124 32 108 L34 78 Q38 66 48 56 L62 38 Q70 27 92 25 Q160 20 214 26 Q232 28 246 42 L272 66 Q326 69 350 80 Q368 88 369 106 L369 118 Q368 126 358 126 Z',
    glass: 'M58 60 L72 42 Q78 35 94 34 L144 32 L146 64 L62 66 Q54 66 58 60 Z M153 32 L206 34 Q222 36 232 47 L248 64 L155 64 Z',
    lines: 'M149 65 L149 120 M254 67 Q250 96 244 120 M82 68 Q86 98 124 120 M160 79 L178 79 M98 79 L114 79 M74 22 L206 20',
    trim: 'M36 110 L66 110 Q70 90 96 88 Q122 90 126 116 L270 116 Q274 90 302 88 Q330 90 334 110 L368 110 L368 126 L40 126 Z', lights: 'M322 76 L358 86 Q364 92 364 97 L340 94 Q326 90 322 76 Z', tail: 'M35 74 L50 74 L50 94 L33 94 Z', wheels: [[96, 31], [302, 31]],
  },
  picape: {
    body: 'M30 118 Q22 117 22 106 L23 74 Q24 70 30 70 L140 70 L144 42 Q146 32 158 30 Q200 26 226 31 Q240 34 250 46 L268 68 Q328 71 354 82 Q370 90 371 106 L371 116 Q370 124 360 124 L40 124 Z',
    glass: 'M152 66 L155 44 Q157 38 166 38 L192 37 L194 66 Z M201 37 L218 38 Q230 40 238 50 L250 66 L203 66 Z',
    lines: 'M140 70 L140 118 M198 67 L198 118 M256 69 Q254 96 248 118 M208 80 L224 80 M154 80 L168 80 M24 80 L138 80',
    trim: 'M126 116 L276 116 L276 125 L126 125 Z', lights: 'M326 78 L360 88 Q366 94 366 99 L342 96 Q330 92 326 78 Z', tail: 'M22 76 L31 76 L31 100 L22 100 Z', wheels: [[88, 31], [310, 31]],
  },
  van: {
    body: 'M36 126 Q26 125 26 112 L27 34 Q28 18 44 17 L240 17 Q262 18 276 34 L304 72 Q346 78 362 92 Q371 100 371 114 Q371 126 360 126 Z',
    glass: 'M206 34 L238 33 Q252 33 262 44 L284 72 L206 72 Z',
    lines: 'M112 24 L112 118 M196 24 L196 118 M288 76 Q284 100 278 118 M116 62 L192 62 M124 74 L136 74 M208 84 L224 84',
    trim: 'M118 116 L276 116 L276 127 L118 127 Z', lights: 'M336 80 Q356 86 364 98 L346 98 Q336 92 336 80 Z', tail: 'M27 66 L35 66 L35 98 L27 98 Z', wheels: [[88, 28], [308, 28]],
  },
  caminhao: {
    body: 'M270 124 L270 26 Q271 18 280 18 L330 18 Q342 19 346 30 L360 72 Q366 78 366 90 L366 124 Z',
    glass: 'M296 34 L328 33 Q334 33 336 40 L345 70 L296 70 Z',
    lines: 'M290 28 L290 118 M298 82 L312 82', lights: 'M352 94 L366 94 L366 106 L352 106 Z', tail: 'M24 104 L34 104 L34 114 L24 114 Z',
    under: 'M20 14 L262 14 L262 100 L20 100 Z', trim: 'M24 102 L272 102 L272 116 L24 116 Z', wheels: [[72, 26], [130, 26], [318, 26]],
  },
  onibus: {
    body: 'M26 128 Q18 127 18 116 L18 34 Q19 16 38 15 L352 15 Q372 16 374 34 L380 88 L380 116 Q379 128 368 128 Z',
    glass: 'M30 34 L78 34 L78 72 L30 72 Z M84 34 L132 34 L132 72 L84 72 Z M138 34 L186 34 L186 72 L138 72 Z M192 34 L240 34 L240 72 L192 72 Z M246 34 L290 34 L290 72 L246 72 Z M340 30 L362 30 Q368 31 369 38 L374 78 L340 78 Z',
    lines: 'M20 86 L336 86 M298 30 L298 122 M334 30 L334 122 M316 30 L316 122 M298 30 L334 30', trim: 'M18 116 L380 116 L380 128 L18 128 Z', lights: 'M366 96 L380 96 L380 108 L366 108 Z', tail: 'M18 92 L26 92 L26 108 L18 108 Z', wheels: [[86, 26], [262, 26]],
  },
}

function Wheel({ x, r }: { x: number; r: number }) {
  const y = 150 - r
  return (
    <g>
      <circle cx={x} cy={y} r={r + 5} fill="#15181c" />
      <circle cx={x} cy={y} r={r} fill="#2a2e34" />
      <circle cx={x} cy={y} r={r * 0.66} fill="#c9ced5" />
      {[0, 72, 144, 216, 288].map((a) => <path key={a} d={`M${x} ${y} L${x - r * 0.16} ${y - r * 0.6} L${x + r * 0.16} ${y - r * 0.6} Z`} transform={`rotate(${a + 36} ${x} ${y})`} fill="#545b65" />)}
      <circle cx={x} cy={y} r={r * 0.17} fill="#f1f3f5" />
    </g>
  )
}

export function Drawing({ body, color }: { body: Body; color?: string | null }) {
  const id = useId()
  const paint = colorHex(color)
  if (body === 'moto') return <Moto paint={paint} />
  const s = CARS[body]
  return (
    <svg viewBox="0 0 400 170" aria-hidden="true">
      <defs>
        <linearGradient id={id} x1="0" x2="0" y1="0" y2="1"><stop offset="0" stopColor="#fff" stopOpacity=".45" /><stop offset=".38" stopColor="#fff" stopOpacity=".08" /><stop offset=".55" stopColor="#000" stopOpacity="0" /><stop offset="1" stopColor="#000" stopOpacity=".34" /></linearGradient>
        <linearGradient id={`${id}g`} x1="0" x2="1" y1="0" y2="1"><stop offset="0" stopColor="#5b6b7e" /><stop offset=".5" stopColor="#27313d" /><stop offset="1" stopColor="#161c24" /></linearGradient>
      </defs>
      <ellipse cx="200" cy="151" rx="180" ry="7" fill="#101215" opacity=".16" />
      {s.under && <path d={s.under} fill="#eef1f5" stroke="#9aa7b8" strokeWidth="1.5" />}
      <path d={s.body} fill={paint} stroke="#101215" strokeOpacity=".35" strokeWidth="1.5" strokeLinejoin="round" />
      <path d={s.body} fill={`url(#${id})`} />
      {s.trim && <path d={s.trim} fill="#1b1f25" opacity=".88" />}
      <path d={s.glass} fill={`url(#${id}g)`} stroke="#0f1318" strokeWidth="1.5" strokeLinejoin="round" />
      {s.lines && <path d={s.lines} fill="none" stroke="#101215" strokeOpacity=".42" strokeWidth="1.8" strokeLinecap="round" />}
      {s.lights && <path d={s.lights} fill="#fdf6dc" stroke="#6d7580" strokeWidth="1" />}
      {s.tail && <path d={s.tail} fill="#c5202c" />}
      {s.wheels.map(([x, r]) => <Wheel key={x} x={x} r={r} />)}
    </svg>
  )
}
function Moto({ paint }: { paint: string }) {
  const line = { fill: 'none', strokeLinecap: 'round', strokeLinejoin: 'round' } as const
  return (
    <svg viewBox="0 0 400 170" aria-hidden="true">
      <ellipse cx="200" cy="151" rx="130" ry="6" fill="#101215" opacity=".16" />
      {[112, 290].map((x) => <g key={x}><circle cx={x} cy="116" r="31" fill="none" stroke="#23272d" strokeWidth="9" /><circle cx={x} cy="116" r="24" fill="none" stroke="#aab2bd" strokeWidth="3" />{[0, 45, 90, 135].map((a) => <path key={a} d={`M${x - 23} 116 L${x + 23} 116`} stroke="#aab2bd" strokeWidth="1.8" transform={`rotate(${a} ${x} 116)`} />)}<circle cx={x} cy="116" r="7" fill="#535b64" /></g>)}
      <path d="M112 116 L176 104 L206 112" {...line} stroke="#3a4048" strokeWidth="7" />
      <path d="M290 116 L256 40" {...line} stroke="#8a929d" strokeWidth="7" />
      <path d="M176 74 L236 74 L244 104 L212 122 L172 118 Z" fill="#535b64" />
      <path d="M182 82 L232 82 M182 90 L236 90 M182 98 L238 98" {...line} stroke="#23272d" strokeWidth="2.5" />
      <path d="M212 120 L130 132 L98 128" {...line} stroke="#c2c8cf" strokeWidth="8" />
      <path d="M176 66 Q186 44 214 42 Q242 42 254 58 L240 74 L182 76 Z" fill={paint} stroke="#101215" strokeOpacity=".4" strokeWidth="1.5" />
      <path d="M182 60 Q194 48 214 47 Q234 47 244 56" {...line} stroke="#fff" strokeOpacity=".55" strokeWidth="3" />
      <path d="M96 58 Q132 54 182 62 L184 76 Q140 76 118 70 Z" fill="#1b1f25" />
      <path d="M84 60 L108 60 L122 72 L150 78 L176 78 L170 92 L128 86 Z" fill={paint} stroke="#101215" strokeOpacity=".4" strokeWidth="1.5" />
      <path d="M80 58 L96 58 L98 66 L82 66 Z" fill="#c5202c" />
      <path d="M256 82 Q282 66 318 86 L312 92 Q286 78 262 92 Z" fill={paint} stroke="#101215" strokeOpacity=".4" strokeWidth="1.5" />
      <path d="M254 42 L236 32 L226 34" {...line} stroke="#23272d" strokeWidth="6" />
      <path d="M254 40 Q272 36 278 50 Q276 62 262 62 Z" fill="#fdf6dc" stroke="#535b64" strokeWidth="2.5" />
    </svg>
  )
}

/** Photo of the model when there is one; otherwise the drawing with the right shape and colour. */
export default function CarImage({ car, credit, className = '' }: { car: CarLike; credit?: boolean; className?: string }) {
  const [list, setList] = useState<CarPhoto[] | null>(null)
  const [broken, setBroken] = useState('')
  useEffect(() => { let on = true; carPhotos().then((l) => { if (on) setList(l) }).catch(() => { if (on) setList([]) }); return () => { on = false } }, [])
  if (!list) return <div className={`car-img ${className}`} />
  const photo = findPhoto(list, car, 'path')
  const body = findPhoto(list, car, 'body')?.body ?? guessBody(car)
  const show = photo?.path && photo.path !== broken ? photo : null
  return (
    <figure className={`car-img ${className}`}>
      {show
        ? <img src={photoUrl(show.path!)} alt={`${car.brand} ${car.model}`} loading="lazy" onError={() => setBroken(show.path!)} />
        : <div role="img" aria-label={`Desenho de ${BODIES[body].toLowerCase()}${car.color ? `, cor ${car.color}` : ''}`}><Drawing body={body} color={car.color} /></div>}
      {credit && <figcaption>{show ? <>Imagem ilustrativa.{show.credit && <> Foto original: {show.source_url ? <a href={show.source_url} target="_blank" rel="noreferrer">{show.credit}</a> : show.credit}{show.license ? `, ${show.license}, com alterações` : ''}.</>}</> : 'Desenho ilustrativo'}</figcaption>}
    </figure>
  )
}
