import { AlertTriangle, Bell, CalendarCheck, CalendarClock, CalendarX, Car, FileCheck2, FileText, Gauge, LifeBuoy, MessageCircle, ShieldCheck, Star, Store, Wrench, type LucideIcon } from 'lucide-react'
import { fmtTime } from './br'
import { osLabel, type OsStatus } from './data'
import { fmtKm } from './services'

export type Notice = { id: string; kind: string; ref_id: string | null; due_at: string; read_at: string | null; data: Record<string, string | number | null> }
export type NoticeView = { title: string; text: string; icon: LucideIcon; to: string; reminder?: boolean }

/** Title, text and destination of each notice. */
export function view(n: Notice): NoticeView {
  const d = n.data
  const car = d.plate ? ` do ${d.plate}` : ''
  const shop = d.shop ? String(d.shop) : 'A oficina'
  const client = d.client ? String(d.client) : 'O cliente'
  const ref = n.ref_id ?? ''
  const when = d.starts_at ? new Date(String(d.starts_at)) : null
  const at = when ? `${String(when.getDate()).padStart(2, '0')}/${String(when.getMonth() + 1).padStart(2, '0')} às ${fmtTime(String(d.starts_at))}` : ''
  const fromShop = !!d.shop
  switch (n.kind) {
    case 'vinculo': return { title: 'Pedido de acesso', text: `${shop} quer acessar o histórico${car}.`, icon: Store, to: '/acessos' }
    case 'vinculo_aceito': return { title: 'Acesso liberado', text: `O dono${car} autorizou a sua empresa.`, icon: ShieldCheck, to: `/placa/${ref}` }
    case 'vinculo_recusado': return { title: 'Acesso recusado', text: `O dono${car} não autorizou o acesso.`, icon: AlertTriangle, to: '/servicos' }
    case 'vinculo_removido': return { title: 'Acesso removido', text: `O dono${car} removeu o acesso da sua empresa.`, icon: AlertTriangle, to: '/servicos' }
    case 'confirmar_servico': return { title: 'Confirme o serviço', text: `${shop} registrou um serviço${car}. Confira o que foi feito e o valor.`, icon: FileText, to: `/servico/${ref}` }
    case 'servico_confirmado': return { title: 'Serviço confirmado', text: `O dono${car} confirmou o serviço e o pagamento.`, icon: ShieldCheck, to: '/servicos' }
    case 'servico_contestado': return { title: 'Serviço contestado', text: `O dono${car} contestou um serviço. Veja o motivo.`, icon: AlertTriangle, to: '/servicos?filtro=contestado' }
    case 'avaliar_pos': return { title: 'E agora, como está o carro?', text: `Já faz dois dias. Conte se o serviço da ${shop} resolveu.`, icon: Star, to: `/servico/${ref}`, reminder: true }
    case 'avaliacao': return { title: 'Nova avaliação', text: `Um cliente avaliou o serviço${car}. Você pode responder.`, icon: Star, to: '/avaliacoes' }
    case 'avaliacao_resposta': return { title: 'Resposta à sua avaliação', text: `${shop} respondeu o seu comentário.`, icon: Star, to: `/servico/${ref}` }
    case 'nf_verificada': return { title: 'Serviço verificado', text: `A nota fiscal do serviço${car} foi conferida pela equipe.`, icon: FileCheck2, to: `/servico/${ref}` }
    case 'nf_recusada': return { title: 'Nota fiscal recusada', text: `A nota do serviço${car} ${d.note ? `foi recusada: ${d.note}` : 'tem dados diferentes. Envie outra.'}`, icon: AlertTriangle, to: '/servicos?filtro=nota' }
    case 'os_etapa': return d.os_status === 'pronto'
      ? { title: 'Carro pronto', text: `O ${d.plate ?? 'seu carro'} está pronto para retirada na ${shop}.`, icon: Car, to: `/agendamento/${ref}` }
      : { title: osLabel(d.os_status as OsStatus), text: `${shop} atualizou a ordem de serviço${car}.`, icon: Wrench, to: `/agendamento/${ref}` }
    case 'agendamento_pedido': return { title: 'Pedido de agendamento', text: `${client}: ${d.service} em ${at}. Confirme ou recuse.`, icon: CalendarClock, to: `/agendamento/${ref}` }
    case 'agendamento_novo': return { title: 'Novo agendamento', text: `${shop} marcou ${d.service} em ${at}.`, icon: CalendarCheck, to: `/agendamento/${ref}` }
    case 'agendamento_confirmado': return { title: 'Agendamento confirmado', text: `${shop} espera você em ${at}.`, icon: CalendarCheck, to: `/agendamento/${ref}` }
    case 'agendamento_recusado': return { title: 'Horário não disponível', text: `${shop} não pode atender em ${at}. Escolha outro horário.`, icon: CalendarX, to: `/agendamento/${ref}` }
    case 'agendamento_cancelado': return { title: 'Agendamento cancelado', text: `${d.service} em ${at} foi cancelado.`, icon: CalendarX, to: `/agendamento/${ref}` }
    case 'agendamento_mudou': return { title: 'Horário alterado', text: `${d.service} agora é em ${at}.`, icon: CalendarClock, to: `/agendamento/${ref}` }
    case 'agendamento_hoje': return { title: 'É hoje!', text: `${d.service} às ${when ? fmtTime(String(d.starts_at)) : ''} na ${shop}.`, icon: CalendarClock, to: `/agendamento/${ref}`, reminder: true }
    case 'orcamento': return { title: 'Orçamento disponível', text: `${shop} enviou um orçamento${car}.`, icon: FileText, to: `/orcamento/${ref}` }
    case 'orcamento_respondido': return { title: Number(d.total) > 0 ? 'Orçamento aprovado' : 'Orçamento recusado', text: `O dono${car} respondeu o orçamento “${d.service}”.`, icon: FileText, to: `/orcamento/${ref}` }
    case 'mensagem': return { title: 'Nova mensagem', text: fromShop ? `${shop} respondeu.` : `${client} enviou uma mensagem.`, icon: MessageCircle, to: `/mensagens/${ref}` }
    case 'manutencao': return { title: d.status === 'atrasado' ? 'Manutenção atrasada' : 'Manutenção chegando', text: `${d.service}${car}. ${d.status === 'atrasado' ? 'Passou do prazo.' : 'Está perto do prazo.'}`, icon: CalendarClock, to: `/carro/${d.plate}/lembrete/${ref}`, reminder: true }
    case 'km_correcao_aceita': return { title: 'Correção de km aceita', text: `A equipe anulou o registro de ${fmtKm(Number(d.km))}${car}. Atualize a quilometragem com o número do painel.`, icon: Gauge, to: `/carro/${d.plate}/km` }
    case 'km_correcao_recusada': return { title: 'Correção de km recusada', text: `O registro de ${fmtKm(Number(d.km))}${car} foi mantido. Veja a resposta da equipe.`, icon: Gauge, to: `/carro/${d.plate}/km` }
    case 'transferencia_aceita': return { title: 'Transferência concluída', text: `O novo dono recebeu o ${d.plate ?? 'carro'}.`, icon: Car, to: '/' }
    case 'transferencia_recusada': return { title: 'Transferência recusada', text: `O carro ${d.plate ?? ''} continua com você.`, icon: Car, to: d.plate ? `/carro/${d.plate}` : '/' }
    case 'oficina_aprovada': return { title: 'Empresa aprovada!', text: 'Seu perfil já aparece nas buscas. Complete fotos e horários.', icon: ShieldCheck, to: '/perfil' }
    case 'equipe': return { title: String(d.title ?? 'Aviso da equipe'), text: String(d.text ?? ''), icon: ShieldCheck, to: String(d.to ?? '/') }
    case 'suporte': return { title: 'A equipe respondeu', text: `Atendimento: ${d.subject ?? 'sua mensagem'}.`, icon: LifeBuoy, to: `/atendimento/${ref}` }
    default: return { title: 'Aviso', text: 'Você tem uma novidade no app.', icon: Bell, to: '/' }
  }
}
