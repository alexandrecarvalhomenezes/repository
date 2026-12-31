import { lazy, Suspense, useEffect, useState } from 'react'
import { fmtDate, maskCep } from '../lib/br'
import { distanceKm, farFrom, findAddress, fmtDistance, type Address, type Found } from '../lib/geo'
import { rpc } from '../lib/supabase'
import { Alert } from '../ui'
import { Block, change } from './kit'
import type { ShopFile } from './types'

const ShopMap = lazy(() => import('../Map').then((m) => ({ default: m.ShopMap })))
const line = (a: Address) => `${a.street}, ${a.number}, ${a.district}, ${a.city} ${a.state}, ${maskCep(a.cep)}`

/** Compares the point the company marked with its address. The search runs on the team's side, so the company cannot fake it. */
export default function Local({ s, target, reload }: { s: ShopFile; target: React.ReactNode; reload: () => Promise<unknown> }) {
  const [found, setFound] = useState<Found | null>()
  const [failed, setFailed] = useState(false)
  const { cep, street, number, district, city, state } = s
  useEffect(() => {
    let off = false
    findAddress({ cep, street, number, district, city, state }).then((f) => !off && setFound(f), () => !off && setFailed(true))
    return () => { off = true }
  }, [cep, street, number, district, city, state])
  const point = s.lat != null && s.lng != null ? { lat: s.lat, lng: s.lng } : null
  const far = point && found ? farFrom(point, found) : null
  const before = s.checked_location
  const pins = [...(point ? [{ id: 'ponto', name: 'Ponto marcado pela empresa', ...point }] : []), ...(found ? [{ id: 'endereco', name: 'Endereço no mapa', lat: found.lat, lng: found.lng }] : [])]
  const decide = (ok: boolean) => change({
    title: ok ? 'Aceitar o novo local' : 'Voltar ao local anterior', target, ok: ok ? 'Aceitar' : 'Voltar ao anterior', danger: !ok, reason: ok ? 'opcional' : 'sim',
    text: ok ? 'O endereço e o ponto atuais passam a ser os conferidos.' : 'O endereço e o ponto voltam ao último local conferido. A empresa recebe um aviso.',
    presets: ok ? undefined : ['O ponto não fica no endereço da empresa.', 'O endereço novo não confere com o CNPJ.'],
    run: async (_, r) => { await rpc('staff_check_location', { p_id: s.id, p_ok: ok, p_reason: r }); await reload() },
  })
  const useFound = () => change({
    title: 'Usar o ponto do endereço', target, ok: 'Usar este ponto', text: found!.level === 'rua' ? 'O mapa achou a rua, mas não o número. O ponto pode ficar longe da porta.' : 'O ponto da empresa passa a ser o do endereço.', presets: ['A empresa não marcou o ponto.', 'O ponto estava longe do endereço.'],
    run: async (_, r) => { await rpc('staff_edit_shop', { p_id: s.id, p_changes: { lat: found!.lat, lng: found!.lng }, p_reason: r }); await reload() },
  })
  return (
    <Block title={s.location_changed_at ? 'Decidir: mudança de endereço' : 'Ponto no mapa'} className={s.location_changed_at ? 'decide' : undefined}>
      {s.location_changed_at && before && (
        <p>Mudou em {fmtDate(s.location_changed_at.slice(0, 10))}. Antes: {line(before)}.{point && before.lat != null && <> O ponto andou {fmtDistance(distanceKm(point, { lat: before.lat, lng: before.lng! }))}.</>}</p>
      )}
      <p><b>Endereço atual:</b> {line(s)}</p>
      {!point && <Alert kind="wait" title="Sem ponto no mapa">A empresa só pode ser aprovada com o ponto marcado.</Alert>}
      {failed && <Alert kind="wait">A busca do endereço não respondeu. Confira o ponto pelo mapa.</Alert>}
      {found === null && <Alert kind="wait">O mapa não achou este endereço. Confira com a empresa.</Alert>}
      {far ? <Alert title={`O ponto está a ${fmtDistance(far)} do endereço`}>Confira com a empresa antes de aprovar.</Alert>
        : point && found && <Alert kind={found.level === 'numero' ? 'ok' : 'wait'}>{found.level === 'numero' ? 'O ponto fica no endereço informado.' : found.level === 'rua' ? 'O ponto fica perto da rua informada. O mapa não achou o número.' : 'O mapa achou só a cidade. Confira a rua com a empresa.'}</Alert>}
      {pins.length > 0 && <><Suspense fallback={<div className="map small-map" />}><ShopMap pins={pins} selected="ponto" me={null} onSelect={() => {}} /></Suspense>
        <p className="mut small">{point && 'Laranja: ponto da empresa. '}{found && 'Azul: endereço achado no mapa.'}</p></>}
      <div className="pair-btn">
        {s.location_changed_at && <><button className="btn primary" onClick={() => decide(true)}>Aceitar</button><button className="btn ghost danger" onClick={() => decide(false)}>Voltar ao anterior</button></>}
        {found && found.level !== 'cidade' && (!point || far) && <button className="btn ghost" onClick={useFound}>Usar o ponto do endereço</button>}
      </div>
    </Block>
  )
}
