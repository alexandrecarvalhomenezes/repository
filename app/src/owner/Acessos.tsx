import { Car, ShieldCheck, Store } from 'lucide-react'
import { Link, useNavigate, useParams } from 'react-router-dom'
import { fmtDate } from '../lib/br'
import type { OwnerLink } from '../lib/data'
import { rpc } from '../lib/supabase'
import Shell from '../pages/Shell'
import { Action, Alert, Empty, Info, Load, Row, Seal, Stars, ask, toast, useLoad } from '../ui'

export default function Acessos() {
  const q = useLoad(() => rpc<OwnerLink[]>('my_links'), [])
  async function remove(l: OwnerLink) {
    if (!(await ask({ title: `Remover o acesso da ${l.shop_name}?`, text: `Ela deixa de ver o histórico do ${l.plate} e não registra mais serviços. O que já foi registrado continua no seu histórico.`, ok: 'Remover acesso', danger: true }))) return
    await rpc('decide_link', { p_plate: l.plate, p_shop: l.shop_id, p_accept: false })
    toast('Acesso removido.')
    await q.reload()
  }
  return (
    <Shell title="Oficinas com acesso">
      <Load q={q}>{(all) => {
        const wait = all.filter((l) => l.status === 'pendente'), on = all.filter((l) => l.status === 'ativo')
        if (!all.length) return <Empty icon={Store} title="Nenhuma oficina com acesso" action={<Link className="btn primary" to="/oficinas">Buscar oficinas</Link>}>Quando uma oficina pedir para ver o histórico do seu carro, você decide aqui.</Empty>
        return (
          <>
            {wait.length > 0 && <section className="card list">{wait.map((l) => <Row key={l.shop_id + l.plate} tone="orange" icon={Store} to={`/acessos/${l.shop_id}/${l.plate}`} title={l.shop_name} sub={`Pede acesso ao ${l.plate}`} end={<Seal kind="pendente">Pendente</Seal>} />)}</section>}
            {on.map((l) => (
              <section className="card" key={l.shop_id + l.plate}>
                <Row icon={Store} title={l.shop_name} sub={`${l.brand} ${l.model} · ${l.plate} · desde ${fmtDate(l.since)}`} end={<Seal kind="ok">Vínculo ativo</Seal>} />
                <p className="mut small">Pode consultar o histórico e lançar serviços.</p>
                <Action className="btn ghost danger block" onRun={() => remove(l)}>Remover acesso</Action>
              </section>
            ))}
            <Alert kind="info" title="Privacidade">A oficina não vê nomes nem valores de outras empresas.</Alert>
          </>
        )
      }}</Load>
    </Shell>
  )
}

export function Solicitacao() {
  const { shop = '', plate = '' } = useParams()
  const nav = useNavigate()
  const q = useLoad(async () => (await rpc<OwnerLink[]>('my_links')).find((l) => l.shop_id === shop && l.plate === plate && l.status === 'pendente') ?? null, [shop, plate])
  const decide = async (yes: boolean) => {
    await rpc('decide_link', { p_plate: plate, p_shop: shop, p_accept: yes })
    toast(yes ? 'Acesso autorizado.' : 'Pedido recusado.')
    nav('/acessos', { replace: true })
  }
  return (
    <Shell title="Solicitação de vínculo">
      <Load q={q}>{(l) => !l ? <Empty icon={Store} title="Este pedido já foi respondido" action={<Link className="btn primary" to="/acessos">Ver oficinas com acesso</Link>} /> : (
        <>
          <section className="card"><Row icon={Store} to={`/oficina/${l.shop_id}`} title={l.shop_name} sub={<><Stars value={l.stars} n={l.n} /><br />{l.city}, {l.state}</>} /></section>
          <h2>Esta oficina pede permissão para:</h2>
          <section className="card list">
            <Info icon={Car} label="Veículo">{l.plate} · {l.brand} {l.model}</Info>
            <Info icon={ShieldCheck} label="Permissão">Consultar o histórico e lançar serviços</Info>
            <Info icon={Store} label="Controle">Você pode remover o acesso quando quiser</Info>
          </section>
          <p className="mut small">Nomes e valores de outras oficinas não aparecem para ela.</p>
          <div className="foot"><Action className="btn primary block" onRun={() => decide(true)}>Autorizar vínculo</Action><Action className="btn ghost danger block" onRun={() => decide(false)}>Recusar</Action></div>
        </>
      )}</Load>
    </Shell>
  )
}
