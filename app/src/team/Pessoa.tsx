import { Ban, KeyRound, MessageSquarePlus, PencilLine, Trash2 } from 'lucide-react'
import { Link, useNavigate, useParams } from 'react-router-dom'
import { fmtDate, maskPhone } from '../lib/br'
import { whatsUrl } from '../lib/services'
import { rpc, supabase } from '../lib/supabase'
import Shell from '../pages/Shell'
import { removeFiles } from '../shared/Privacidade'
import { Alert, Load, PlateTag, Seal, ask, toast, useLoad } from '../ui'
import { Block, CarIdent, Ident, Kv, LogList, NextInQueue, PersonIdent, change, stamp } from './kit'
import { ServiceLines, ShopSeal, TicketLines } from './lines'
import type { PersonFile } from './types'

export default function Pessoa() {
  const { id = '' } = useParams()
  const go = useNavigate()
  const q = useLoad(() => rpc<PersonFile>('staff_person', { p_id: id }), [id])
  return (
    <Shell title="Ficha da pessoa">
      <Load q={q}>{(p) => {
        const target = <PersonIdent p={p} link={false} />
        const act = async (fn: string, args: Record<string, unknown>) => { await rpc(fn, args); await q.reload() }
        async function reset() {
          if (!(await ask({ title: 'Enviar link de nova senha?', text: `O link vai para ${p.email}. Só a pessoa consegue usar.`, ok: 'Enviar link' }))) return
          const { error } = await supabase.auth.resetPasswordForEmail(p.email, { redirectTo: `${window.location.origin}/nova-senha` })
          toast(error ? 'Não foi possível enviar agora. Espere alguns minutos.' : 'Link enviado.', error ? 'bad' : 'ok')
        }
        return (
          <>
            <NextInQueue />
            <header className="file-head pessoa"><div><h1>{p.name}</h1><p className="ident-code">{p.email}</p><p className="mut">{p.kind === 'shop' ? 'Conta de empresa' : p.kind === 'staff' ? 'Equipe O Meu Mecânico' : 'Proprietário'}{p.phone && ` · ${maskPhone(p.phone)}`}</p></div>{p.blocked && <Seal kind="contestado">Conta bloqueada</Seal>}</header>
            {p.blocked && <Alert title="Conta bloqueada">A pessoa não consegue entrar no app.</Alert>}
            <div className="cols2">
              <Block title="Falar com a pessoa">
                <div className="pair-btn">
                  {p.kind !== 'staff' && <button className="btn primary sm" onClick={() => change({ title: 'Nova mensagem', target, reason: 'nao', fields: [{ k: 'subject', label: 'Assunto', max: 120, wide: true }, ...(p.cars.length ? [{ k: 'plate', label: 'Sobre qual carro', type: 'select' as const, wide: true, options: [['', 'Nenhum'], ...p.cars.map((c) => [c.plate, `${c.plate} · ${c.brand} ${c.model}`])] as [string, string][] }] : []), { k: 'body', label: 'Mensagem', type: 'textarea', max: 4000 }], ok: 'Enviar', done: 'Mensagem enviada. A pessoa recebe um aviso.', run: async (v) => { const t = await rpc<string>('staff_open_ticket', { p_person: id, p_subject: v.subject, p_body: v.body, p_plate: v.plate ?? null }); go(`/equipe/atendimento/${t}`) } })}><MessageSquarePlus size={18} />Mensagem no app</button>}
                  {p.phone && <a className="btn ghost sm" target="_blank" rel="noreferrer" href={whatsUrl(`Olá, ${p.name.split(' ')[0]}! Aqui é da equipe O Meu Mecânico.`, p.phone)}>WhatsApp</a>}
                </div>
                <h3 className="h3">Atendimentos</h3><TicketLines list={p.tickets} />
              </Block>
              <Block title="Dados da conta" action={<button className="btn ghost sm" onClick={() => change({ title: 'Corrigir dados da pessoa', target, fields: [{ k: 'full_name', label: 'Nome completo', value: p.full_name, max: 120 }, { k: 'phone', label: 'Celular com DDD', value: p.phone, mask: maskPhone, clean: (v) => v.replace(/\D/g, '') }], presets: ['Pedido da pessoa no atendimento.'], ok: 'Salvar correção', run: (_, r, d) => act('staff_edit_person', { p_id: id, p_changes: d, p_reason: r }) })}><PencilLine size={18} />Corrigir</button>}>
                <Kv rows={[['E-mail', <>{p.email} {p.email_confirmed ? <Seal kind="ok">Confirmado</Seal> : <Seal kind="pendente">Não confirmado</Seal>}</>], ['Celular', p.phone && maskPhone(p.phone)], ['Conta criada', stamp(p.created_at)], ['Última entrada', stamp(p.last_sign_in_at)]]} />
              </Block>
              {p.kind === 'owner' && <Block title="Carros desta pessoa">{p.cars.length ? p.cars.map((c) => <CarIdent key={c.plate} c={c} />) : <p className="mut">Nenhum carro.</p>}{p.past_cars.length > 0 && <><h3 className="h3">Carros que já foram dela</h3>{p.past_cars.map((c) => <p key={c.plate + c.ended_at}><Link to={`/equipe/carro/${c.plate}`}><PlateTag>{c.plate}</PlateTag></Link> <span className="mut small">até {fmtDate(c.ended_at)}</span></p>)}</>}</Block>}
              {p.kind === 'shop' && <Block title="Empresa desta conta">{p.shop ? <Ident what="oficina" title={p.shop.trade_name} to={`/equipe/oficina/${p.shop.id}`}><ShopSeal status={p.shop.status} /></Ident> : <p className="mut">Ainda não cadastrou a empresa.</p>}</Block>}
              {p.kind !== 'staff' && (
                <Block title="Acesso à conta">
                  <div className="pair-btn">
                    <button className="btn ghost sm" onClick={reset}><KeyRound size={18} />Enviar link de nova senha</button>
                    <button className={p.blocked ? 'btn ghost sm' : 'btn ghost danger sm'} onClick={() => change({ title: p.blocked ? 'Desbloquear a conta' : 'Bloquear a conta', target, text: p.blocked ? 'A pessoa volta a entrar normalmente.' : 'A pessoa não entra mais. Se estiver com o app aberto, sai em até uma hora. Os dados ficam guardados.', ok: p.blocked ? 'Desbloquear' : 'Bloquear', danger: !p.blocked, run: (_, r) => act('staff_block_person', { p_id: id, p_block: !p.blocked, p_reason: r }) })}><Ban size={18} />{p.blocked ? 'Desbloquear' : 'Bloquear'}</button>
                    <button className="btn ghost danger sm" onClick={() => change({
                      title: 'Excluir a conta', target, danger: true, typed: 'EXCLUIR', ok: 'Excluir a conta', done: 'Conta excluída.', presets: ['A pessoa pediu a exclusão.'],
                      text: p.shop ? `Apaga a conta e tira a ${p.shop.trade_name} do app. Os serviços continuam no histórico dos carros. Não dá para desfazer.` : 'Apaga os dados, as mensagens e os agendamentos. Os serviços e a km continuam na placa, sem o nome. Não dá para desfazer.',
                      run: async (_, r) => { if (r.length < 5) throw new Error('Escreva o motivo.'); await removeFiles(id, p.cars.map((c) => c.plate), p.shop?.id); await rpc('staff_delete_person', { p_id: id, p_reason: r }); go('/equipe/buscar', { replace: true }) },
                    })}><Trash2 size={18} />Excluir a conta</button>
                  </div>
                </Block>
              )}
              {p.kind === 'owner' && <Block title="Serviços pagos por ela"><ServiceLines list={p.services} /></Block>}
              <Block title="O que a equipe fez nesta conta"><LogList rows={p.log} /></Block>
            </div>
          </>
        )
      }}</Load>
    </Shell>
  )
}
