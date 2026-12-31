import { Search } from 'lucide-react'
import { useEffect, useState, type ReactNode } from 'react'
import { useSearchParams } from 'react-router-dom'
import CarImage from '../CarImage'
import { maskCnpj, maskPhone } from '../lib/br'
import { rpc } from '../lib/supabase'
import Shell from '../pages/Shell'
import { Chips, Load, PlateTag, useLoad } from '../ui'
import { Ident } from './kit'
import { ShopSeal } from './lines'
import type { SearchResult } from './types'

type See = 'tudo' | 'vehicles' | 'people' | 'shops'
/** One field, three separate lists: a car, a person and a company with similar names never mix. */
export default function Buscar() {
  const [params, setParams] = useSearchParams()
  const see = (params.get('ver') as See) || 'tudo'
  const term = params.get('q') ?? ''
  const [text, setText] = useState(term)
  useEffect(() => {
    if (text === term) return
    const t = setTimeout(() => setParams((p) => { if (text) p.set('q', text); else p.delete('q'); return p }, { replace: true }), 350)
    return () => clearTimeout(t)
  }, [text, term, setParams])
  const q = useLoad(() => rpc<SearchResult>('staff_search', { p_q: term }), [term])
  return (
    <Shell>
      <h1>Buscar</h1>
      <div className="search"><Search size={20} /><input type="search" autoFocus aria-label="Buscar" placeholder="Placa, nome, e-mail, telefone ou CNPJ" value={text} onChange={(e) => setText(e.target.value)} /></div>
      <Load q={q}>{(r) => (
        <>
          <Chips label="Mostrar" value={see} onChange={(v) => setParams((p) => { p.set('ver', v); return p }, { replace: true })} options={[['tudo', 'Tudo'], ['vehicles', `Carros · ${r.vehicles.length}`], ['people', `Pessoas · ${r.people.length}`], ['shops', `Empresas · ${r.shops.length}`]]} />
          {!term && <p className="mut small">Mostrando os cadastros mais recentes.</p>}
          <div className={see === 'tudo' ? 'cols3' : ''}>
            {(see === 'tudo' || see === 'vehicles') && <Group title="Carros" n={r.vehicles.length}>{r.vehicles.map((v) => (
              <Ident key={v.plate} what="carro" to={`/equipe/carro/${v.plate}`} title={`${v.brand} ${v.model}`} code={<PlateTag>{v.plate}</PlateTag>} sub={[v.model_year, v.color, v.owner ? `Dono: ${v.owner}` : 'Sem dono no app'].filter(Boolean).join(' · ')}><CarImage car={v} className="mini" /></Ident>
            ))}</Group>}
            {(see === 'tudo' || see === 'people') && <Group title="Pessoas" n={r.people.length}>{r.people.map((p) => (
              <Ident key={p.id} what="pessoa" to={`/equipe/pessoa/${p.id}`} title={p.name ?? 'Sem nome'} code={p.email} sub={[p.phone && maskPhone(p.phone), p.kind === 'shop' ? `Responde pela ${p.shop ?? 'empresa não cadastrada'}` : p.kind === 'staff' ? 'Equipe' : `${p.cars} ${p.cars === 1 ? 'carro' : 'carros'}`].filter(Boolean).join(' · ')} />
            ))}</Group>}
            {(see === 'tudo' || see === 'shops') && <Group title="Empresas" n={r.shops.length}>{r.shops.map((s) => (
              <Ident key={s.id} what="oficina" to={`/equipe/oficina/${s.id}`} title={s.trade_name} code={s.cnpj.startsWith('excluida') ? 'Conta excluída' : maskCnpj(s.cnpj)} sub={`${s.city}, ${s.state}`}><ShopSeal status={s.status} /></Ident>
            ))}</Group>}
          </div>
        </>
      )}</Load>
    </Shell>
  )
}
const Group = ({ title, n, children }: { title: string; n: number; children: ReactNode }) => <section><h2>{title}</h2>{n ? children : <p className="mut">Nenhum resultado.</p>}{n >= 25 && <p className="mut small">Mostrando os 25 primeiros. Escreva mais para filtrar.</p>}</section>
