import { CalendarDays, CheckCircle2, Clock, FileText, FileWarning, Images, MapPin, MessageCircle, Plus, Wrench, XCircle } from 'lucide-react'
import { Link } from 'react-router-dom'
import { fmtTime, isoDay, todayISO } from '../lib/br'
import { osLabel, type Appointment } from '../lib/data'
import { brl } from '../lib/services'
import { rows, rpc, supabase } from '../lib/supabase'
import { ApSeal } from '../owner/PerfilOficina'
import Shell from '../pages/Shell'
import { Alert, Load, Row, Seal, useLoad } from '../ui'
import { useShop } from './useShop'

type Dash = { active: number; ready: number; today: number; requests: number; quotes: number; to_confirm: number; contested: number; no_invoice: number; done_month: number; value_month: number | null; unread: number }

export default function Painel() {
  const shop = useShop()
  const q = useLoad(async () => {
    const from = new Date(`${todayISO()}T00:00`).toISOString()
    const [d, list, media] = await Promise.all([rpc<Dash>('shop_dashboard'), rpc<Appointment[]>('my_appointments', { p_from: from }), rows<{ id: string }[]>(supabase.from('shop_media').select('id').eq('shop_id', shop.id).limit(1))])
    return { d, list, photos: media.length > 0 }
  }, [shop.id])
  const ok = shop.status === 'aprovada'
  return (
    <Shell>
      <h1>{shop.trade_name}</h1>
      <p className="mut">Visão geral da operação</p>
      {shop.review_note && shop.status === 'em_analise' ? <Alert kind="wait" title="Corrija os dados da empresa"><p>{shop.review_note}</p><Link to="/empresa/dados">Corrigir agora</Link></Alert> : shop.status === 'em_analise' && <Alert kind="wait" title="Empresa em análise">A equipe está conferindo o CNPJ. Quando aprovar, você registra serviços e aparece nas buscas. Enquanto isso, complete o perfil.</Alert>}
      {shop.status === 'suspensa' && <Alert title="Empresa suspensa">O perfil está fora das buscas. {shop.review_note ? ` Motivo: ${shop.review_note}` : ''} <Link to="/ajuda">Falar com a equipe</Link></Alert>}
      <Load q={q}>{({ d, list, photos }) => {
        const today = list.filter((a) => isoDay(new Date(a.starts_at)) === todayISO() && (a.status === 'pedido' || a.status === 'confirmado'))
        const pending = d.requests + d.quotes + d.to_confirm + d.contested + d.no_invoice + d.unread
        const setup = [
          { ok: Object.keys(shop.hours).length > 0, t: 'Informe os horários', s: 'Eles abrem a agenda para os clientes', i: Clock },
          { ok: shop.lat != null, t: 'Marque o ponto no mapa', s: 'Para aparecer em “Mais perto”', i: MapPin },
          { ok: photos, t: 'Coloque fotos', s: 'Perfil completo sobe no ranking', i: Images },
        ].filter((x) => !x.ok)
        return (
          <>
            <div className="kpis">
              <Link to="/agenda"><Wrench size={20} /><b>{d.active}</b>Serviços ativos</Link>
              <Link to="/agenda"><CalendarDays size={20} /><b>{d.today}</b>Na agenda hoje</Link>
              <a href="#pendencias"><Clock size={20} /><b>{pending}</b>Pendências</a>
              <Link to="/servicos"><CheckCircle2 size={20} /><b>{d.done_month}</b>Concluídos no mês</Link>
            </div>
            {ok && <Link className="btn primary block gap" to="/servicos/novo"><Plus size={20} />Novo serviço</Link>}
            {setup.length > 0 && <section className="card"><h2>Complete seu perfil</h2>{setup.map((x) => <Row key={x.t} icon={x.i} title={x.t} sub={x.s} to="/empresa/perfil" />)}</section>}

            <div className="row-between"><h2>Agenda de hoje</h2><Link to="/agenda">Ver agenda</Link></div>
            <section className="card list">
              {today.length === 0 && <p className="mut pad">Nada marcado para hoje.</p>}
              {today.map((a) => <Row key={a.id} icon={CalendarDays} to={`/agendamento/${a.id}`} title={`${fmtTime(a.starts_at)} · ${a.service}`} sub={[a.client, a.plate].filter(Boolean).join(' · ')} end={<ApSeal a={a} />} />)}
            </section>

            <h2 id="pendencias">Pendências</h2>
            <section className="card list">
              {pending === 0 && <p className="mut pad">Tudo em dia.</p>}
              {d.requests > 0 && <Row tone="orange" icon={CalendarDays} title={`Pedidos de agendamento · ${d.requests}`} sub="Confirme ou remarque" to="/agenda?ver=pedidos" />}
              {d.unread > 0 && <Row tone="orange" icon={MessageCircle} title={`Mensagens não lidas · ${d.unread}`} to="/mensagens" />}
              {d.contested > 0 && <Row tone="orange" icon={XCircle} title={`Serviços contestados · ${d.contested}`} to="/servicos?filtro=contestado" />}
              {d.quotes > 0 && <Row tone="orange" icon={FileText} title={`Orçamentos aguardando aprovação · ${d.quotes}`} to="/orcamentos" />}
              {d.to_confirm > 0 && <Row tone="orange" icon={Clock} title={`Aguardando o dono confirmar · ${d.to_confirm}`} to="/servicos?filtro=aguardando" />}
              {d.no_invoice > 0 && <Row tone="orange" icon={FileWarning} title={`Aguardando nota fiscal · ${d.no_invoice}`} to="/servicos?filtro=nota" />}
            </section>

            <h2>Serviços do dia</h2>
            <section className="card list">
              {d.active === 0 && <p className="mut pad">Nenhum carro na oficina agora.</p>}
              {d.active > 0 && <p className="pad"><b>{d.active - d.ready}</b> em andamento · <b>{d.ready}</b> {d.ready === 1 ? 'pronto' : 'prontos'} para retirada</p>}
              {list.filter((a) => a.status === 'confirmado' && a.os_status && a.os_status !== 'entregue').map((a) => (
                <Row key={a.id} icon={Wrench} to={`/agendamento/${a.id}`} title={a.service} sub={[a.client, a.plate, a.mechanic].filter(Boolean).join(' · ')} end={<Seal kind={a.os_status === 'pronto' ? 'ok' : 'previsto'}>{osLabel(a.os_status!)}</Seal>} />
              ))}
            </section>
            {d.value_month != null && <section className="card"><span className="mut small">Serviços registrados neste mês</span><p className="big">{brl(d.value_month)}</p></section>}
          </>
        )
      }}</Load>
    </Shell>
  )
}
