import { ExternalLink, PencilLine, X } from 'lucide-react'
import { Link, useParams } from 'react-router-dom'
import { fmtDate, maskCep, maskCnpj, maskPhone, UFS, validCnpj } from '../lib/br'
import { whatsUrl } from '../lib/services'
import { typesText } from '../Brands'
import { BRANDS } from '../lib/brands'
import { VEHICLE_TYPES } from '../VehiclePicker'
import { rpc, supabase, type Plan } from '../lib/supabase'
import { photoUrl } from '../owner/Oficinas'
import { SPECIALTIES } from '../pages/Oficina'
import Shell from '../pages/Shell'
import { Alert, Load, PlateTag, Seal, Stars, useLoad } from '../ui'
import { Block, Ident, Kv, LogList, NextInQueue, PersonIdent, change, stamp } from './kit'
import Local from './Local'
import { ServiceLines, ShopSeal, TicketLines } from './lines'
import type { ShopFile } from './types'

const PLAN: Record<Plan, string> = { gratis: 'Grátis', pro: 'Pro', plus: 'Plus' }
const digits = (v: string) => v.replace(/\D/g, '')

export default function Empresa() {
  const { id = '' } = useParams()
  const q = useLoad(() => rpc<ShopFile>('staff_shop', { p_id: id }), [id])
  return (
    <Shell title="Ficha da empresa">
      <Load q={q}>{(s) => {
        const cnpj = s.cnpj.startsWith('excluida') ? 'Conta excluída' : maskCnpj(s.cnpj)
        const target = <Ident what="oficina" title={s.trade_name} code={cnpj} sub={`${s.city}, ${s.state}`} />
        const act = async (fn: string, args: Record<string, unknown>) => { await rpc(fn, args); await q.reload() }
        const status = (st: string, title: string, ok: string, text: string, presets?: string[], label = 'O que a empresa precisa saber') =>
          change({ title, target, text, ok, danger: st === 'suspensa', reason: st === 'aprovada' ? 'opcional' : 'sim', reasonLabel: st === 'aprovada' ? undefined : label, presets, run: (_, r) => act('staff_set_shop_status', { p_id: id, p_status: st, p_note: r }) })
        const approve = () => status('aprovada', 'Aprovar a empresa', 'Aprovar', 'Ela aparece nas buscas e pode registrar serviços. A empresa recebe um aviso.')
        const fix = () => status('em_analise', 'Pedir correção', 'Enviar para a empresa', 'A empresa recebe o aviso e volta para a fila quando corrigir os dados.', ['Falta marcar o ponto no mapa.', 'O ponto no mapa não fica no endereço.', 'O CNPJ não confere com a razão social.', 'O CNPJ está baixado ou inapto na Receita.', 'O endereço está incompleto.', 'A atividade da empresa não é ligada a veículos.'])
        const plan = (to?: Plan) => change({ title: 'Mudar o plano', target, text: `Plano atual: ${PLAN[s.plan]}.`, fields: [{ k: 'plan', label: 'Plano', type: 'select', value: to ?? s.plan, options: Object.entries(PLAN) }, { k: 'founder', label: 'Parceiro fundador', type: 'check', value: s.founder, hint: 'Mostra o selo e a condição especial.' }], presets: ['Pagamento confirmado.', 'Período de teste combinado.', 'Parceiro fundador da cidade.'], ok: 'Salvar plano', run: (v, r) => act('staff_set_plan', { p_id: id, p_plan: v.plan, p_founder: v.founder, p_reason: r }) })
        return (
          <>
            <NextInQueue />
            <header className="file-head oficina"><div><h1>{s.trade_name}</h1><p className="ident-code">{cnpj}</p><p className="mut">{s.legal_name} · {s.city}, {s.state}</p></div><span className="pills"><ShopSeal status={s.status} /><Seal kind="confirmado">Plano {PLAN[s.plan]}</Seal>{s.founder && <Seal kind="ok">Parceiro fundador</Seal>}</span></header>

            {s.status === 'em_analise' && s.account && (
              <Block title="Decidir: cadastro da empresa" className="decide">
                <Kv rows={[['CNPJ', cnpj], ['Razão social', s.legal_name], ['Endereço', `${s.street}, ${s.number}, ${s.district}, ${s.city} ${s.state}, ${maskCep(s.cep)}`], ['Especialidades', s.specialties.join(', ')], ['Veículos', typesText(s.vehicle_types)], ['Marcas', s.brands.join(', ') || 'Todas as marcas']]} />
                {!validCnpj(s.cnpj) && <Alert title="CNPJ inválido">Os números não formam um CNPJ válido.</Alert>}
                {s.review_note && <Alert kind="wait" title="Correção já pedida">{s.review_note}</Alert>}
                <p><a href="https://solucoes.receita.fazenda.gov.br/servicos/cnpjreva/cnpjreva_solicitacao.asp" target="_blank" rel="noreferrer">Consultar o CNPJ na Receita <ExternalLink size={15} /></a></p>
                {s.lat == null && <p className="mut small">Para aprovar, falta o ponto no mapa. Veja abaixo.</p>}
                <div className="pair-btn"><button className="btn primary" disabled={s.lat == null} onClick={approve}>Aprovar</button><button className="btn ghost" onClick={fix}>Pedir correção</button><button className="btn ghost danger" onClick={() => status('suspensa', 'Recusar a empresa', 'Recusar', 'A empresa fica fora das buscas e não registra serviços.', ['Não é uma empresa do ramo automotivo.', 'O CNPJ não existe.'])}>Recusar</button></div>
              </Block>
            )}
            {s.account && (s.status === 'em_analise' || s.location_changed_at) && <Local s={s} target={target} reload={q.reload} />}
            {s.plan_request && (
              <Block title={`Decidir: pedido do plano ${PLAN[s.plan_request.plan]}`} className="decide">
                <p>A empresa quer sair do {PLAN[s.plan]} para o {PLAN[s.plan_request.plan]}. Combine o pagamento antes de mudar.</p>
                <div className="pair-btn"><button className="btn primary" onClick={() => plan(s.plan_request!.plan)}>Mudar o plano</button><a className="btn ghost" target="_blank" rel="noreferrer" href={whatsUrl(`Olá! Aqui é da equipe O Meu Mecânico. Recebemos o pedido do plano ${PLAN[s.plan_request.plan]} para a ${s.trade_name}.`, s.phone)}>WhatsApp</a>
                  <button className="btn ghost danger" onClick={() => change({ title: 'Encerrar o pedido', target, ok: 'Encerrar', presets: ['A empresa desistiu.'], run: (_, r) => act('staff_close_request', { p_kind: 'plano', p_id: s.plan_request!.id, p_note: r }) })}>Encerrar sem mudar</button></div>
              </Block>
            )}
            {s.status === 'suspensa' && s.review_note && <Alert title="Empresa suspensa">{s.review_note}</Alert>}

            <div className="cols2">
              <Block title="Quem responde pela empresa"><PersonIdent p={s.account} empty="Conta excluída" /><h3 className="h3">Atendimentos</h3><TicketLines list={s.tickets} /></Block>
              <Block title="Dados da empresa" action={<button className="btn ghost sm" onClick={() => change({
                title: 'Corrigir dados da empresa', target, ok: 'Salvar correção', presets: ['Conforme o cartão do CNPJ.', 'Pedido da empresa no atendimento.'],
                fields: [{ k: 'trade_name', label: 'Nome fantasia', value: s.trade_name }, { k: 'legal_name', label: 'Razão social', value: s.legal_name }, { k: 'cnpj', label: 'CNPJ', value: s.cnpj, mask: maskCnpj, clean: digits }, { k: 'state_registration', label: 'Inscrição estadual', value: s.state_registration }, { k: 'phone', label: 'Telefone', value: s.phone, mask: maskPhone, clean: digits }, { k: 'email', label: 'E-mail', value: s.email },
                  { k: 'cep', label: 'CEP', value: s.cep, mask: maskCep, clean: digits }, { k: 'street', label: 'Rua', value: s.street }, { k: 'number', label: 'Número', value: s.number }, { k: 'district', label: 'Bairro', value: s.district }, { k: 'city', label: 'Cidade', value: s.city }, { k: 'state', label: 'UF', type: 'select', value: s.state, options: UFS.map((u) => [u, u]) },
                  { k: 'lat', label: 'Latitude no mapa', type: 'number', value: s.lat }, { k: 'lng', label: 'Longitude no mapa', type: 'number', value: s.lng }, { k: 'specialties', label: 'Especialidades', type: 'tags', value: s.specialties, options: SPECIALTIES.map((x) => [x, x]) }, { k: 'vehicle_types', label: 'Veículos que atende', type: 'tags', value: s.vehicle_types, options: VEHICLE_TYPES.map((t) => [t.id, t.label]) }, { k: 'brands', label: 'Marcas que atende (nenhuma marcada = todas)', type: 'tags', value: s.brands, options: [...new Set([...BRANDS.map((b) => b.name), ...s.brands])].map((b) => [b, b]) }, { k: 'about', label: 'Sobre a empresa', type: 'textarea', value: s.about, max: 1000 }],
                run: async (_, r, d) => { if (d.cnpj && !validCnpj(String(d.cnpj))) throw new Error('Confira o CNPJ.'); await act('staff_edit_shop', { p_id: id, p_changes: d, p_reason: r }) },
              })}><PencilLine size={18} />Corrigir</button>}>
                <Kv rows={[['Telefone', s.phone && maskPhone(s.phone)], ['E-mail', s.email], ['Endereço', s.street && `${s.street}, ${s.number}, ${s.district}, ${s.city} ${s.state}, ${maskCep(s.cep)}`], ['Ponto no mapa', s.lat != null ? <a href={`https://www.openstreetmap.org/?mlat=${s.lat}&mlon=${s.lng}#map=18/${s.lat}/${s.lng}`} target="_blank" rel="noreferrer">Ver no mapa</a> : 'Não marcado'], ['Inscrição estadual', s.state_registration], ['Especialidades', s.specialties.join(', ')], ['Veículos', typesText(s.vehicle_types)], ['Marcas', s.brands.join(', ') || 'Todas as marcas'], ['Sobre', s.about], ['Carros com acesso', String(s.cars)], ['Cadastro', stamp(s.created_at)]]} />
              </Block>
              {s.account && (
                <Block title="Situação e plano">
                  <div className="pair-btn">
                    <button className="btn ghost sm" onClick={() => plan()}>Mudar o plano</button>
                    {s.status !== 'aprovada' && s.status !== 'em_analise' && <button className="btn ghost sm" onClick={approve}>Reativar a empresa</button>}
                    {s.status === 'aprovada' && <button className="btn ghost danger sm" onClick={() => status('suspensa', 'Suspender a empresa', 'Suspender', 'Ela sai das buscas e não registra serviços até ser reativada. O histórico dos carros continua.', ['Denúncias de clientes em análise.', 'Km ou serviço falso.', 'Pagamento do plano em aberto.'])}>Suspender</button>}
                    <Link className="btn ghost sm" to={`/oficina/${s.id}`}>Ver como o cliente vê</Link>
                  </div>
                </Block>
              )}
              <Block title="Fotos do perfil">{s.photos.length ? <div className="photos">{s.photos.map((m) => <figure key={m.id}><img src={photoUrl(m.path)} alt="" loading="lazy" /><button aria-label="Remover foto" onClick={() => change({ title: 'Remover a foto', target, presets: ['Foto sem relação com a empresa.', 'Foto de outra empresa.', 'Mostra placa ou rosto de cliente.'], ok: 'Remover', danger: true, run: async (_, r) => { const path = await rpc<string>('staff_remove_shop_photo', { p_media: m.id, p_reason: r }); await supabase.storage.from('shop-photos').remove([path]); await q.reload() } })}><X size={18} /></button></figure>)}</div> : <p className="mut">Nenhuma foto.</p>}</Block>
              <Block title="Mecânicos">{s.mechanics.length ? s.mechanics.map((m) => <p key={m.id}>{m.name}{m.specialty && <span className="mut"> · {m.specialty}</span>}{!m.active && <span className="mut"> · inativo</span>}</p>) : <p className="mut">Nenhum cadastrado.</p>}</Block>
              <Block title="Avaliações">{s.reviews.length ? s.reviews.map((r) => (
                <div className="review" key={r.service_id}><div className="row-between"><Stars value={r.stars} /><span className="mut small">{fmtDate(r.rated_at)}</span></div><p className="mut small"><Link to={`/equipe/servico/${r.service_id}`}><PlateTag>{r.plate}</PlateTag></Link> {r.author ?? 'Conta excluída'}</p>{r.comment && <p>{r.comment}</p>}{r.shop_reply && <p className="reply"><b>Resposta:</b> {r.shop_reply}</p>}</div>
              )) : <p className="mut">Nenhuma avaliação.</p>}<p className="mut small">Para remover uma avaliação, abra o serviço pela placa.</p></Block>
              <Block title="Serviços registrados"><ServiceLines list={s.services} hide="oficina" /></Block>
              <Block title="O que a equipe fez nesta empresa"><LogList rows={s.log} /></Block>
            </div>
          </>
        )
      }}</Load>
    </Shell>
  )
}
