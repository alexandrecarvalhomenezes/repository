import { Gauge, PencilLine, Store, Trash2, UserMinus, UserPlus } from 'lucide-react'
import { Link, useNavigate, useParams, useSearchParams } from 'react-router-dom'
import CarImage from '../CarImage'
import { fmtDate, fmtMonth, maskPhone, normalizePlate, validPlate } from '../lib/br'
import { fmtKm } from '../lib/services'
import { COVERAGE_KIND, REASONS, rpc, type TransferReason } from '../lib/supabase'
import Shell from '../pages/Shell'
import { VEHICLE_TYPES } from '../VehiclePicker'
import { Chips, Load, Plate, Row, Seal, useLoad } from '../ui'
import { Block, CarIdent, Doc, Kv, LogList, NextInQueue, PersonIdent, change, stamp } from './kit'
import { ServiceLines, TicketLines } from './lines'
import type { CarFile, KmLine } from './types'

type Tab = 'resumo' | 'km' | 'servicos' | 'cobertura' | 'acessos' | 'registro'
const USAGE: [string, string][] = [['particular', 'Particular'], ['app', 'Aplicativo ou táxi'], ['frota', 'Frota ou empresa']]
const list = (l: string[]): [string, string][] => [['', 'Não informado'], ...l.map((x) => [x, x] as [string, string])]
const COVER = { informada: ['neutro', 'Só informada'], em_analise: ['analise', 'Em análise'], verificada: ['verificado', 'Verificada'], recusada: ['contestado', 'Recusada'], cancelada: ['neutro', 'Encerrada'] } as const
const LINK = { ativo: 'Com acesso', pendente: 'Pediu acesso', convite: 'Convite enviado', recusado: 'Recusado', removido: 'Removido' }

export default function Carro() {
  const { plate = '' } = useParams()
  const [params, setParams] = useSearchParams()
  const tab = (params.get('ver') as Tab) || 'resumo'
  const go = useNavigate()
  const q = useLoad(() => rpc<CarFile>('staff_vehicle', { p_plate: plate }), [plate])
  return (
    <Shell title="Ficha do carro">
      <Load q={q}>{(c) => {
        const target = <CarIdent c={c} link={false} />
        const act = async (fn: string, args: Record<string, unknown>) => { await rpc(fn, args); await q.reload() }
        const asks = c.km.filter((k) => k.request?.status === 'pendente')
        const covs = c.coverages.filter((x) => x.status === 'em_analise')
        const pays = c.coverages.flatMap((x) => (x.status === 'cancelada' ? [] : x.payments.filter((p) => p.status === 'em_analise').map((p) => ({ x, p }))))
        return (
          <>
            <NextInQueue />
            <header className="file-head carro"><CarImage car={c} /><div><Plate>{c.plate}</Plate><h1>{c.brand} {c.model}</h1><p className="mut">{[c.version, c.model_year, c.color].filter(Boolean).join(' · ')}</p><p><b>{c.odometer_km != null ? fmtKm(c.odometer_km) : 'Sem km'}</b>{c.odometer_source && <span className="mut"> · {c.odometer_source === 'oficina' ? 'registrada por oficina' : 'informada pelo dono'}</span>}</p></div></header>

            {asks.map((k) => (
              <Block key={k.id} title="Decidir: correção de km" className="decide">
                <p>O dono quer anular <b>{fmtKm(k.km)}</b>, informada em {fmtDate(k.read_on)}.</p>
                <p className="reply">“{k.request!.reason}”</p>
                <p className="mut small">Compare com as outras leituras na aba Km. Anular tira o registro da conta, mas ele continua no histórico, riscado.</p>
                <div className="pair-btn">
                  <button className="btn primary" onClick={() => change({ title: 'Anular a km', target, text: `O registro de ${fmtKm(k.km)} deixa de valer e o dono recebe a sua resposta.`, reasonLabel: 'Resposta para o dono', presets: ['A km das oficinas confirma o erro de digitação.', 'A explicação faz sentido com o histórico.'], ok: 'Anular a km', run: (_, r) => act('decide_km_correction', { p_id: k.request!.id, p_accept: true, p_answer: r }) })}>Aceitar e anular</button>
                  <button className="btn ghost danger" onClick={() => change({ title: 'Manter a km', target, text: `O registro de ${fmtKm(k.km)} continua valendo.`, reasonLabel: 'Resposta para o dono', presets: ['O histórico não mostra erro de digitação.', 'Mande uma foto do painel pelo atendimento.'], ok: 'Recusar o pedido', danger: true, run: (_, r) => act('decide_km_correction', { p_id: k.request!.id, p_accept: false, p_answer: r }) })}>Recusar</button>
                </div>
              </Block>
            ))}
            {covs.map((x) => (
              <Block key={x.id} title={`Decidir: ${COVERAGE_KIND[x.kind].toLowerCase()}`} className="decide">
                <Kv rows={[['Empresa', x.provider_name], ['Apólice ou contrato', x.policy_number], ['Vigência', `${fmtDate(x.starts_on)}${x.ends_on ? ` até ${fmtDate(x.ends_on)}` : ''}`]]} />
                {x.document_path && <Doc bucket="coverage-docs" path={x.document_path} label="Documento" />}
                <p className="mut small">Confira se a placa é {c.plate} e se o nome é o do dono.</p>
                <div className="pair-btn">
                  <button className="btn primary" onClick={() => change({ title: 'Verificar cobertura', target, reason: 'opcional', ok: 'Verificar', run: (_, r) => act('staff_decide_coverage', { p_id: x.id, p_status: 'verificada', p_note: r }) })}>Verificar</button>
                  <button className="btn ghost danger" onClick={() => change({ title: 'Recusar documento', target, reasonLabel: 'O que o dono precisa corrigir', presets: ['O documento é de outro carro.', 'O documento está ilegível.', 'A vigência não confere.'], ok: 'Recusar', danger: true, run: (_, r) => act('staff_decide_coverage', { p_id: x.id, p_status: 'recusada', p_note: r }) })}>Recusar</button>
                </div>
              </Block>
            ))}
            {pays.map(({ x, p }) => (
              <Block key={p.id} title={`Decidir: pagamento de ${fmtMonth(p.ref_month)}`} className="decide">
                <p>{COVERAGE_KIND[x.kind]} · {x.provider_name}</p>
                <Doc bucket="coverage-docs" path={p.document_path} label="Comprovante" />
                <div className="pair-btn">
                  <button className="btn primary" onClick={() => change({ title: 'Confirmar pagamento', target, reason: 'opcional', ok: 'Confirmar', run: (_, r) => act('staff_decide_payment', { p_id: p.id, p_accept: true, p_note: r }) })}>Confirmar</button>
                  <button className="btn ghost danger" onClick={() => change({ title: 'Recusar comprovante', target, reasonLabel: 'O que o dono precisa corrigir', presets: ['O comprovante é de outro mês.', 'O comprovante está ilegível.', 'O pagamento é de outra empresa.'], ok: 'Recusar', danger: true, run: (_, r) => act('staff_decide_payment', { p_id: p.id, p_accept: false, p_note: r }) })}>Recusar</button>
                </div>
              </Block>
            ))}

            <Chips<Tab> label="Seções" value={tab} onChange={(t) => setParams({ ver: t }, { replace: true })} options={[['resumo', 'Resumo'], ['km', `Km · ${c.km.length}`], ['servicos', `Serviços · ${c.services.length}`], ['cobertura', 'Cobertura'], ['acessos', 'Oficinas e transferência'], ['registro', 'Registro']]} />

            {tab === 'resumo' && (
              <div className="cols2">
                <Block title="Dono atual">
                  <PersonIdent p={c.owner} />
                  <div className="pair-btn">
                    <button className="btn ghost sm" onClick={() => change({
                      title: c.owner ? 'Mudar o dono' : 'Colocar em uma conta', target, text: c.owner ? `Dono atual: ${c.owner.name} (${c.owner.email}). O histórico vai junto; valores e oficinas com acesso, não.` : 'O histórico da placa vai junto.',
                      fields: [{ k: 'person', label: 'Novo dono', type: 'person' }], presets: ['Venda comprovada com o CRLV.', 'O carro estava na conta errada.'], ok: 'Mudar o dono',
                      run: async (v, r) => { if (!v.person) throw new Error('Escolha a pessoa na lista.'); await act('staff_set_owner', { p_plate: plate, p_person: v.person, p_reason: r }) },
                    })}><UserPlus size={18} />{c.owner ? 'Mudar o dono' : 'Colocar em uma conta'}</button>
                    {c.owner && <button className="btn ghost danger sm" onClick={() => change({ title: 'Tirar o carro da conta', target, text: `O carro sai da conta de ${c.owner!.name} (${c.owner!.email}). O histórico fica guardado na placa.`, presets: ['O carro não é desta pessoa.', 'A pessoa vendeu o carro.'], ok: 'Tirar da conta', danger: true, typed: c.plate, run: (_, r) => act('staff_set_owner', { p_plate: plate, p_person: null, p_reason: r }) })}><UserMinus size={18} />Tirar da conta</button>}
                  </div>
                  <h3 className="h3">Donos no app</h3>
                  <ul className="owners">{c.owners.map((o) => <li key={o.owner_number} className={o.ended_at ? '' : 'you'}><span className="num">{o.owner_number}º dono</span><span className="who-name">{o.name ?? 'Conta excluída'}</span><span className="mut small">{fmtDate(o.started_at)} {o.ended_at ? `até ${fmtDate(o.ended_at)}` : 'até hoje'}</span></li>)}</ul>
                </Block>
                <Block title="Dados do carro" action={<button className="btn ghost sm" onClick={() => change({
                  title: 'Corrigir dados do carro', target, ok: 'Salvar correção', presets: ['Conforme o documento do carro.', 'Pedido do dono no atendimento.'],
                  fields: [{ k: 'vehicle_type', label: 'Tipo', type: 'select', value: c.vehicle_type, options: VEHICLE_TYPES.map((t) => [t.id, t.label]) }, { k: 'brand', label: 'Marca', value: c.brand }, { k: 'model', label: 'Modelo', value: c.model }, { k: 'version', label: 'Versão', value: c.version },
                    { k: 'model_year', label: 'Ano do modelo', type: 'number', value: c.model_year }, { k: 'manufacture_year', label: 'Ano de fabricação', type: 'number', value: c.manufacture_year }, { k: 'color', label: 'Cor', value: c.color }, { k: 'engine', label: 'Motor', value: c.engine }, { k: 'power', label: 'Potência', value: c.power },
                    { k: 'fuel', label: 'Combustível', type: 'select', value: c.fuel, options: list(['Flex', 'Gasolina', 'Etanol', 'Diesel', 'GNV', 'Híbrido', 'Elétrico']) }, { k: 'transmission', label: 'Transmissão', type: 'select', value: c.transmission, options: list(['Manual', 'Automática', 'Automática (CVT)', 'Automatizada']) }, { k: 'usage', label: 'Uso', type: 'select', value: c.usage, options: USAGE }],
                  run: (_, r, d) => act('staff_edit_vehicle', { p_plate: plate, p_changes: d, p_reason: r }),
                })}><PencilLine size={18} />Corrigir</button>}>
                  <Kv rows={[['Tipo', VEHICLE_TYPES.find((t) => t.id === c.vehicle_type)?.label], ['Versão', c.version], ['Ano', [c.manufacture_year, c.model_year].filter(Boolean).join(' / ')], ['Cor', c.color], ['Motor', [c.engine, c.power].filter(Boolean).join(' · ')], ['Combustível', c.fuel], ['Transmissão', c.transmission], ['Uso', USAGE.find(([k]) => k === c.usage)?.[1]], ['Cadastrado em', stamp(c.created_at)], ['Relatório de venda', c.report_open ? 'Link aberto' : 'Sem link']]} />
                </Block>
                <Block title="Atendimentos"><TicketLines list={c.tickets} /></Block>
                <Block title="Mudanças grandes">
                  <p className="mut small">Confira a placa antes. As duas ações avisam o dono.</p>
                  <div className="pair-btn">
                    <button className="btn ghost sm" onClick={() => change({ title: 'Corrigir a placa', target, text: 'Tudo o que está neste carro passa para a placa nova.', fields: [{ k: 'plate', label: 'Placa certa', mask: normalizePlate, max: 8 }], presets: ['Placa digitada errada no cadastro.', 'Troca para a placa Mercosul.'], ok: 'Corrigir a placa', run: async (v, r) => { const n = String(v.plate ?? ''); if (!validPlate(n)) throw new Error('Confira a placa nova.'); await rpc('staff_change_plate', { p_plate: plate, p_new: n, p_reason: r }); go(`/equipe/carro/${n}`, { replace: true }) } })}>Corrigir a placa</button>
                    <button className="btn ghost danger sm" onClick={() => change({ title: 'Apagar o carro', target, text: 'Apaga a placa, as km e as declarações do dono. Não dá para desfazer. Carro com serviço de oficina não pode ser apagado.', presets: ['Cadastro duplicado.', 'Placa que não existe.'], ok: 'Apagar o carro', danger: true, typed: c.plate, run: async (_, r) => { await rpc('staff_delete_vehicle', { p_plate: plate, p_reason: r }); go('/equipe/buscar', { replace: true }) } })}><Trash2 size={18} />Apagar o carro</button>
                  </div>
                </Block>
              </div>
            )}
            {tab === 'km' && <Block title="Leituras de km">{c.km.length ? c.km.map((k) => <KmRowTeam key={k.id} k={k} act={act} target={target} />) : <p className="mut">Nenhuma leitura.</p>}</Block>}
            {tab === 'servicos' && <Block title="Serviços neste carro"><ServiceLines list={c.services} hide="carro" /></Block>}
            {tab === 'cobertura' && (c.coverages.length ? c.coverages.map((x) => (
              <Block key={x.id} title={`${COVERAGE_KIND[x.kind]} · ${x.provider_name}`} action={<Seal kind={COVER[x.status][0]}>{COVER[x.status][1]}</Seal>}>
                <Kv rows={[['Apólice ou contrato', x.policy_number], ['Vigência', `${fmtDate(x.starts_on)}${x.ends_on ? ` até ${fmtDate(x.ends_on)}` : ''}`], ['Observação', x.review_note]]} />
                {x.document_path && x.status !== 'em_analise' && <Doc bucket="coverage-docs" path={x.document_path} label="Documento" />}
                {x.payments.map((p) => <Row key={p.id} title={fmtMonth(p.ref_month)} sub={p.review_note} end={<Seal kind={COVER[p.status][0]}>{COVER[p.status][1]}</Seal>} />)}
                {x.status !== 'cancelada' && x.status !== 'em_analise' && <div className="pair-btn">{x.status !== 'recusada' && x.document_path && <button className="btn ghost danger sm" onClick={() => change({ title: 'Recusar documento', target, reasonLabel: 'O que o dono precisa corrigir', ok: 'Recusar', danger: true, run: (_, r) => act('staff_decide_coverage', { p_id: x.id, p_status: 'recusada', p_note: r }) })}>Recusar documento</button>}<button className="btn ghost danger sm" onClick={() => change({ title: 'Encerrar cobertura', target, ok: 'Encerrar', danger: true, run: (_, r) => act('staff_decide_coverage', { p_id: x.id, p_status: 'cancelada', p_note: r }) })}>Encerrar cobertura</button></div>}
              </Block>
            )) : <Block title="Cobertura"><p className="mut">Nenhum seguro ou proteção informado.</p></Block>)}
            {tab === 'acessos' && (
              <div className="cols2">
                <Block title="Oficinas">{c.links.length ? c.links.map((l) => (
                  <div key={l.shop_id}><Row icon={Store} to={`/equipe/oficina/${l.shop_id}`} title={l.shop} sub={`${l.city} · ${LINK[l.status]} · ${stamp(l.since)}`} />
                    {['ativo', 'pendente', 'convite'].includes(l.status) && <button className="linkish km-bad" onClick={() => change({ title: 'Tirar o acesso', target, text: `A ${l.shop} deixa de ver este carro.`, ok: 'Tirar o acesso', danger: true, run: (_, r) => act('staff_end_link', { p_plate: plate, p_shop: l.shop_id, p_reason: r }) })}>Tirar o acesso da {l.shop}</button>}</div>
                )) : <p className="mut">Nenhuma oficina.</p>}</Block>
                <Block title="Transferências">{c.transfers.length ? c.transfers.map((t) => (
                  <div className="review" key={t.id}><b>{REASONS[t.reason as TransferReason]} em {fmtDate(t.transfer_date)}</b><p className="mut small">Para {/@/.test(t.to_contact) ? t.to_contact : maskPhone(t.to_contact) || 'contato apagado'} · {{ pendente: 'Esperando aceite', aceita: 'Aceita', recusada: 'Recusada', cancelada: 'Cancelada' }[t.status]}</p>
                    {t.crlv_path && <Doc bucket="user-docs" path={t.crlv_path} label="CRLV" />}
                    {t.status === 'pendente' && <button className="btn ghost danger sm" onClick={() => change({ title: 'Cancelar transferência', target, ok: 'Cancelar transferência', danger: true, run: (_, r) => act('staff_cancel_transfer', { p_id: t.id, p_reason: r }) })}>Cancelar transferência</button>}</div>
                )) : <p className="mut">Nenhuma transferência.</p>}</Block>
              </div>
            )}
            {tab === 'registro' && <Block title="O que a equipe fez neste carro"><LogList rows={c.log} /></Block>}
          </>
        )
      }}</Load>
    </Shell>
  )
}

function KmRowTeam({ k, act, target }: { k: KmLine; act: (fn: string, a: Record<string, unknown>) => Promise<void>; target: React.ReactNode }) {
  const own = k.source === 'proprietario'
  return (
    <div className="row top-align">
      <span className="ico"><Gauge size={20} /></span>
      <span className="row-main"><b className={k.voided_at ? 'voided' : undefined}>{fmtKm(k.km)}</b><span className="mut small">{fmtDate(k.read_on)} · {own ? 'Dono' : k.shop ?? 'Oficina'} · lançada em {stamp(k.created_at)}</span>
        {k.note && <span className="small">Explicação: {k.note}</span>}{k.request && <span className="small">Pedido do dono: {k.request.reason}{k.request.answer && `. Resposta: ${k.request.answer}`}</span>}
        <span className="pills">{own ? <Seal kind="km_dono">Informada pelo dono</Seal> : k.photo_path ? <Seal kind="km">Com foto</Seal> : <Seal kind="km_sem">Sem foto</Seal>}{k.flagged && <Seal kind={k.reviewed_at ? 'neutro' : 'pendente'}>{k.reviewed_at ? 'Menor que a anterior, conferida' : 'Menor que a anterior'}</Seal>}{k.voided_at && <Seal kind="neutro">Anulada</Seal>}</span>
        {k.photo_path && <Doc bucket="service-docs" path={k.photo_path} label="Foto do painel" />}
        {own && !k.voided_at && k.request?.status !== 'pendente' && <button className="linkish km-bad" onClick={() => change({ title: 'Anular a km', target, text: `O registro de ${fmtKm(k.km)} deixa de valer, mas continua no histórico, riscado. O dono é avisado.`, presets: ['Erro claro de digitação.', 'Km impossível para o carro.'], ok: 'Anular', danger: true, run: (_, r) => act('staff_void_km', { p_reading: k.id, p_reason: r }) })}>Anular esta km</button>}
      </span>
      {k.service_id && <Link className="small" to={`/equipe/servico/${k.service_id}`}>Ver serviço</Link>}
    </div>
  )
}
