import { Camera, Gauge, Trash2 } from 'lucide-react'
import { useState } from 'react'
import { useParams } from 'react-router-dom'
import { fmtDate } from '../lib/br'
import { kmPerMonth, type KmRow } from '../lib/data'
import { fmtKm, openServiceDoc } from '../lib/services'
import { rpc } from '../lib/supabase'
import Shell from '../pages/Shell'
import { Empty, Load, PlateTag, Seal, ask, toast, useLoad } from '../ui'
import AtualizarKm from './AtualizarKm'
import { NoCar, useCar } from './Veiculo'

export default function Km() {
  const { plate = '' } = useParams()
  const q = useLoad(() => rpc<KmRow[]>('km_history', { p_plate: plate }), [plate])
  const cq = useCar(plate)
  const reload = () => Promise.all([q.reload(), cq.reload()])
  async function remove(r: KmRow) {
    if (!(await ask({ title: `Apagar ${fmtKm(r.km)}?`, text: 'Use para corrigir um número digitado errado. Volta a valer o registro anterior.', ok: 'Apagar', danger: true }))) return
    try { await rpc('remove_owner_km', { p_id: r.id }); toast('Registro apagado.'); await reload() } catch (e) { toast((e as Error).message, 'bad') }
  }
  return (
    <Shell title="Histórico de km">
      <Load q={cq}>{(car) => !car ? <NoCar /> : <Load q={q}>{(list) => {
        if (!list.length) return <Empty icon={Gauge} title="Nenhum registro ainda" action={<AtualizarKm car={car} onSaved={reload} className="btn primary" />}>Informe a km do painel para receber os lembretes na hora certa. A oficina também registra em cada serviço.</Empty>
        const avg = kmPerMonth(list)
        return (
          <>
            <p className="center-text"><PlateTag>{plate}</PlateTag></p>
            <section className="card">
              <span className="mut small">Média mensal</span>
              <p className="big">{avg ? `≈ ${fmtKm(avg)}` : 'Aparece com mais registros'}</p>
              {list.length > 1 && <Chart rows={[...list].reverse()} />}
            </section>
            <AtualizarKm car={car} onSaved={reload} />
            <section className="card list">
              {list.map((r) => (
                <div className="row" key={r.id}>
                  <span className="ico"><Gauge size={20} /></span>
                  <span className="row-main"><b>{fmtKm(r.km)}</b><span className="mut small">{fmtDate(r.read_on)}{r.shop_name && ` · ${r.shop_name}`}</span>
                    {r.note && <span className="small">Explicação: {r.note}</span>}
                    <span className="pills">{r.by_owner ? <Seal kind="km_dono">Adicionado pelo proprietário</Seal> : r.photo_path ? <Seal kind="km">Com foto</Seal> : <Seal kind="km_sem">Sem foto, não verificado</Seal>}{r.flagged && <Seal kind="pendente">Redução em revisão</Seal>}{r.mismatch && <Seal kind="pendente">Maior que a da oficina</Seal>}</span></span>
                  {r.can_remove && <button className="icon-btn" aria-label={`Apagar ${fmtKm(r.km)}`} onClick={() => remove(r)}><Trash2 size={20} /></button>}
                  {r.photo_path && <button className="icon-btn blue-ink" aria-label={`Ver foto de ${fmtKm(r.km)}`} onClick={async () => { if (!(await openServiceDoc(r.photo_path!))) toast('Não conseguimos abrir a foto.', 'bad') }}><Camera size={22} /></button>}
                </div>
              ))}
            </section>
            <p className="mut small">Só a km da oficina com foto do painel conta como prova. A que você adiciona ajuda nos lembretes e aparece com o seu selo.</p>
          </>
        )
      }}</Load>}</Load>
    </Shell>
  )
}

/** One line over time. Tap or focus a point to read it; the list below has every value. */
function Chart({ rows }: { rows: KmRow[] }) {
  const [at, setAt] = useState(rows.length - 1)
  const W = 340, H = 170, L = 46, R = 14, T = 34, B = 24
  const t = rows.map((r) => Date.parse(r.read_on))
  const t0 = Math.min(...t), t1 = Math.max(...t)
  const lo = Math.min(...rows.map((r) => r.km)), hi = Math.max(...rows.map((r) => r.km))
  const pad = Math.max((hi - lo) * 0.1, 100)
  const x = (i: number) => (t1 === t0 ? L + ((W - L - R) * i) / (rows.length - 1) : L + ((W - L - R) * (t[i] - t0)) / (t1 - t0))
  const y = (km: number) => H - B - ((H - T - B) * (km - lo + pad)) / (hi - lo + 2 * pad)
  const short = (n: number) => `${(n / 1000).toLocaleString('pt-BR', { maximumFractionDigits: hi - lo < 3000 ? 1 : 0 })} mil`
  const cur = rows[at]
  return (
    <svg className="chart" viewBox={`0 0 ${W} ${H}`} role="group" aria-label="Evolução da quilometragem">
      {[lo, (lo + hi) / 2, hi].filter((v, i, a) => a.indexOf(v) === i).map((v) => <g key={v}><line x1={L} x2={W - R} y1={y(v)} y2={y(v)} stroke="var(--line)" /><text x={L - 6} y={y(v) + 4} textAnchor="end">{short(v)}</text></g>)}
      <line x1={x(at)} x2={x(at)} y1={T - 8} y2={H - B} stroke="var(--mut)" strokeDasharray="3 3" />
      <polyline points={rows.map((r, i) => `${x(i)},${y(r.km)}`).join(' ')} fill="none" stroke="var(--blue)" strokeWidth="2" strokeLinejoin="round" />
      {rows.map((r, i) => (
        <g key={r.id} role="button" tabIndex={0} aria-label={`${fmtDate(r.read_on)}: ${fmtKm(r.km)}`} onClick={() => setAt(i)} onFocus={() => setAt(i)} onPointerEnter={() => setAt(i)}>
          <circle cx={x(i)} cy={y(r.km)} r="16" fill="transparent" />
          <circle cx={x(i)} cy={y(r.km)} r={i === at ? 6 : 4.5} fill={r.photo_path ? 'var(--blue)' : 'var(--bg)'} stroke={r.photo_path ? 'var(--bg)' : 'var(--blue)'} strokeWidth="2" />
        </g>
      ))}
      <text className="tip" x={Math.min(Math.max(x(at), 90), W - 90)} y={14} textAnchor="middle">{fmtKm(cur.km)} · {fmtDate(cur.read_on)}</text>
      <text x={L} y={H - 6}>{fmtDate(rows[0].read_on)}</text><text x={W - R} y={H - 6} textAnchor="end">{fmtDate(rows[rows.length - 1].read_on)}</text>
    </svg>
  )
}
