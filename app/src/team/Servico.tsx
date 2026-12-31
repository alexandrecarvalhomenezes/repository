import { Ban, PencilLine } from 'lucide-react'
import { useParams } from 'react-router-dom'
import { fmtDate, maskCnpj } from '../lib/br'
import { CATEGORIES, CONTEST, INVOICE_STATUS, SERVICE_STATUS, brl, fmtKm, serviceTitle } from '../lib/services'
import { rpc } from '../lib/supabase'
import { StatusSeals } from '../owner/ServiceRow'
import Shell from '../pages/Shell'
import { Alert, Load, Stars, useLoad } from '../ui'
import { Block, CarIdent, Doc, Ident, Kv, LogList, NextInQueue, PersonIdent, change, serviceNo, stamp, type Change } from './kit'
import type { ServiceFile } from './types'

export default function Servico() {
  const { id = '' } = useParams()
  const q = useLoad(() => rpc<ServiceFile>('staff_service', { p_id: id }), [id])
  return (
    <Shell title="Ficha do serviço">
      <Load q={q}>{(s) => {
        const total = Number(s.labor_value) + Number(s.parts_value) + Number(s.detailing_value)
        const shop = s.shop?.trade_name ?? s.declared_shop_name ?? 'Oficina'
        const target = <><Ident what="servico" title={serviceTitle(s)} code={serviceNo(s.id)} sub={`${fmtDate(s.service_date)} · ${brl(total)} · ${shop}`} /><CarIdent c={s.car} link={false} /></>
        const act = async (fn: string, args: Record<string, unknown>) => { await rpc(fn, args); await q.reload() }
        const edit = (more: Partial<Change> = {}, reconfirm = false) => change({
          title: 'Corrigir o serviço', target, ok: 'Salvar correção', text: 'O dono e a oficina recebem um aviso com o motivo.',
          fields: [{ k: 'work_done', label: 'O que foi feito', type: 'textarea', value: s.work_done }, { k: 'problem', label: 'Problema', type: 'textarea', value: s.problem }, { k: 'category', label: 'Tipo', type: 'select', value: s.category, options: Object.entries(CATEGORIES) }, { k: 'service_date', label: 'Data', type: 'date', value: s.service_date },
            ...(s.declared ? [] : [{ k: 'odometer_km', label: 'Km do painel', type: 'km' as const, value: s.odometer_km }, { k: 'mechanic_name', label: 'Mecânico', value: s.mechanic_name }]),
            { k: 'labor_hours', label: 'Horas de mão de obra', type: 'number', value: String(s.labor_hours).replace('.', ',') }, { k: 'labor_value', label: 'Valor da mão de obra', type: 'money', value: s.labor_value }, { k: 'detailing_value', label: 'Valor da estética', type: 'money', value: s.detailing_value }, { k: 'parts', label: 'Peças', type: 'parts', value: s.parts },
            ...(s.declared || !s.owner ? [] : [{ k: 'again', label: 'Pedir nova confirmação do dono', type: 'check' as const, value: reconfirm, hint: 'Marque quando o valor, a km ou o serviço mudou.' }])],
          run: async (v, r, d) => { const { parts, again: _, ...rest } = d; await act('staff_edit_service', { p_id: id, p_changes: rest, p_parts: parts ?? null, p_reconfirm: !!v.again, p_reason: r }) },
          ...more,
        })
        const contested = s.status === 'contestado', open = s.status !== 'anulado'
        return (
          <>
            <NextInQueue />
            <header className="file-head servico"><div><h1>{serviceTitle(s)}</h1><p className="ident-code">{serviceNo(s.id)}</p><p className="mut">{CATEGORIES[s.category]} · {fmtDate(s.service_date)}{s.odometer_km != null && ` · ${fmtKm(s.odometer_km)}`} · <b>{brl(total)}</b></p>{open ? <StatusSeals status={s.status} invoice={s.invoice_status} km={s.odometer_km != null} photo={!!s.odometer_photo_path} lower={s.reading?.flagged && !s.reading.voided_at} /> : <StatusSeals status="anulado" invoice="nenhuma" />}</div></header>
            <div className="trio"><CarIdent c={s.car} />{s.owner ? <PersonIdent p={s.owner} /> : <PersonIdent p={null} empty="Dono da época não identificado" />}{s.shop ? <Ident what="oficina" title={s.shop.trade_name} code={s.shop.cnpj.startsWith('excluida') ? 'Conta excluída' : maskCnpj(s.shop.cnpj)} sub={`${s.shop.city}, ${s.shop.state}`} to={`/equipe/oficina/${s.shop.id}`} /> : <Ident what="oficina" title={shop} sub="Declarada pelo dono, sem conta no app" />}</div>
            {s.owner && s.current_owner?.id !== s.owner.id && <Alert kind="wait" title="O carro mudou de dono">Quem pagou este serviço foi {s.owner.name}. O dono de hoje é {s.current_owner?.name ?? 'ninguém no app'}.</Alert>}

            {contested && (
              <Block title="Decidir: contestação" className="decide">
                <Kv rows={[['Motivo do dono', s.contest_reason && CONTEST[s.contest_reason]], ['O dono diz que pagou', s.contest_paid != null ? brl(s.contest_paid) : 'Não informou'], ['A oficina registrou', brl(total)], ['Relato', s.contest_note]]} />
                <p className="mut small">Ouça os dois lados pelo atendimento antes de decidir. A resposta vai para o dono e para a oficina.</p>
                <div className="pair-btn">
                  <button className="btn primary" onClick={() => change({ title: 'Manter o serviço', target, text: 'O serviço vale como está e fica confirmado.', reasonLabel: 'Resposta para os dois lados', presets: ['A oficina comprovou o serviço e o valor.'], ok: 'Manter o serviço', run: (_, r) => act('staff_decide_contest', { p_service: id, p_decision: 'manter', p_answer: r }) })}>A oficina tem razão</button>
                  <button className="btn ghost" onClick={() => edit({ title: 'Corrigir e devolver ao dono', reasonLabel: 'Resposta para os dois lados' }, true)}>Corrigir o serviço</button>
                  <button className="btn ghost danger" onClick={() => change({ title: 'Anular o serviço', target, text: 'O serviço sai do histórico de venda e a km dele deixa de valer.', reasonLabel: 'Resposta para os dois lados', presets: ['O serviço não foi feito.', 'Lançado no carro errado.'], ok: 'Anular o serviço', danger: true, run: (_, r) => act('staff_decide_contest', { p_service: id, p_decision: 'anular', p_answer: r }) })}>O dono tem razão: anular</button>
                </div>
              </Block>
            )}
            {s.invoice_status === 'analise' && open && (
              <Block title="Decidir: nota fiscal" className="decide">
                <div className="cols2">
                  {s.invoice_path && <Doc bucket="service-docs" path={s.invoice_path} label="Nota fiscal" />}
                  <div><Kv rows={[['Total do serviço', <b className="money">{brl(total)}</b>], ['CNPJ da empresa', s.shop && maskCnpj(s.shop.cnpj)], ['Data do serviço', fmtDate(s.service_date)], ['Cliente', s.owner?.name], ['Placa', s.plate]]} /><p className="mut small">Confira CNPJ, data, valor e descrição. O total da nota precisa ser igual ao do serviço.</p></div>
                </div>
                <div className="pair-btn">
                  <button className="btn primary" onClick={() => change({ title: 'Verificar a nota', target, reason: 'opcional', fields: [{ k: 'total', label: 'Total escrito na nota', type: 'money', wide: true }], ok: 'Verificar', run: (v, r) => act('staff_decide_invoice', { p_service: id, p_accept: true, p_total: v.total, p_note: r }) })}>A nota confere</button>
                  <button className="btn ghost danger" onClick={() => change({ title: 'Recusar a nota', target, reasonLabel: 'O que a oficina precisa corrigir', presets: ['O valor da nota é diferente do valor do serviço.', 'A nota está ilegível.', 'O CNPJ da nota é de outra empresa.', 'A nota é de outro serviço ou carro.'], ok: 'Recusar', danger: true, run: (_, r) => act('staff_decide_invoice', { p_service: id, p_accept: false, p_total: null, p_note: r }) })}>Recusar</button>
                </div>
              </Block>
            )}
            {s.reading?.flagged && !s.reading.reviewed_at && !s.reading.voided_at && (
              <Block title="Decidir: km menor que a anterior" className="decide">
                <Kv rows={[['Km deste serviço', s.odometer_km != null && fmtKm(s.odometer_km)], ['Maior km antes dele', s.previous_km != null && fmtKm(s.previous_km)], ['Explicação da oficina', s.odometer_note]]} />
                {s.odometer_photo_path && <Doc bucket="service-docs" path={s.odometer_photo_path} label="Foto do painel" />}
                <div className="pair-btn"><button className="btn primary" onClick={() => change({ title: 'Marcar como conferida', target, reasonLabel: 'O que você conferiu', presets: ['A explicação e a foto conferem.', 'A km anterior do dono é que estava errada.'], ok: 'Marcar como conferida', run: (_, r) => act('staff_review_km', { p_reading: s.reading!.id, p_note: r }) })}>Está certa</button><button className="btn ghost" onClick={() => edit()}>Corrigir a km</button></div>
              </Block>
            )}

            <div className="cols2">
              <Block title="O que foi feito" action={open && !contested && <button className="btn ghost sm" onClick={() => edit()}><PencilLine size={18} />Corrigir</button>}>
                <Kv rows={[['Problema', s.problem], ['Serviço', s.work_done], ['Mecânico', s.mechanic_name], ['Estética', s.detailing.join(', ')], ['Situação', SERVICE_STATUS[s.status]], ['Confirmado em', stamp(s.confirmed_at)], ['Registrado em', stamp(s.created_at)], ['Explicação da km', s.odometer_note]].filter(([k, v]) => v || k === 'Problema') as [string, string][]} />
                {s.contest_answer && <p className="reply"><b>Resposta da equipe à contestação:</b> {s.contest_answer}</p>}
                {s.odometer_photo_path && <Doc bucket="service-docs" path={s.odometer_photo_path} label="Foto do painel" />}
              </Block>
              <Block title="Valores">
                <ul className="parts">{s.parts.map((p) => <li key={p.name}><span>{p.quantity}x {p.name}</span><span>{brl(p.quantity * p.unit_value)}</span></li>)}<li><span>Mão de obra ({String(s.labor_hours).replace('.', ',')} h)</span><span>{brl(s.labor_value)}</span></li>{Number(s.detailing_value) > 0 && <li><span>Estética</span><span>{brl(s.detailing_value)}</span></li>}</ul>
                <p className="total"><span>Total</span><b>{brl(total)}</b></p>
                <Kv rows={[['Nota fiscal', INVOICE_STATUS[s.invoice_status]], ...(s.invoice_note ? [['Motivo', s.invoice_note] as [string, string]] : [])]} />
                {s.invoice_path && s.invoice_status !== 'analise' && <Doc bucket="service-docs" path={s.invoice_path} label="Nota fiscal" />}
              </Block>
              {s.rating && (
                <Block title="Avaliação do dono">
                  <Stars value={(s.rating.attendance + s.rating.service + s.rating.proactivity + s.rating.punctuality) / 4} />
                  {s.rating.comment && <p>{s.rating.comment}</p>}{s.rating.shop_reply && <p className="reply"><b>Resposta:</b> {s.rating.shop_reply}</p>}
                  <button className="btn ghost danger sm" onClick={() => change({ title: 'Remover avaliação', target, fields: [{ k: 'part', label: 'O que remover', type: 'select', wide: true, value: 'comentario', options: [['comentario', 'Só o texto (as estrelas ficam)'], ['resposta', 'Só a resposta da oficina'], ['tudo', 'A avaliação inteira']] }], presets: ['Ofensa ou palavrão.', 'Dados pessoais no texto.', 'Avaliação falsa.'], ok: 'Remover', danger: true, run: (v, r) => act('staff_remove_review', { p_service: id, p_part: v.part, p_reason: r }) })}>Remover avaliação</button>
                </Block>
              )}
              {open && !contested && <Block title="Anular o serviço"><p className="mut small">Use quando o serviço não existiu ou foi lançado no carro errado. Ele sai do relatório de venda e a km deixa de valer.</p><button className="btn ghost danger sm" onClick={() => change({ title: 'Anular o serviço', target, presets: ['Lançado no carro errado.', 'Lançado duas vezes.', 'O serviço não existiu.'], ok: 'Anular o serviço', danger: true, typed: s.plate, run: (_, r) => act('staff_void_service', { p_id: id, p_reason: r }) })}><Ban size={18} />Anular o serviço</button></Block>}
              <Block title="O que a equipe fez neste serviço"><LogList rows={s.log} /></Block>
            </div>
          </>
        )
      }}</Load>
    </Shell>
  )
}
