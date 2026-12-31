import { Bell, CalendarDays, Car, CircleHelp, ClipboardList, Crown, LogOut, MessageCircle, ShieldCheck, Star, Store, Users } from 'lucide-react'
import { Link } from 'react-router-dom'
import { useAuth } from '../auth'
import { useCars } from '../lib/cars'
import { FaleComAEquipe } from './Atendimento'
import Shell from '../pages/Shell'
import { Action, Alert, Avatar, Row, Seal, ask } from '../ui'

const PLAN = { gratis: 'Grátis', pro: 'Pro', plus: 'Plus' }

export default function Perfil() {
  const { profile, session, shop, signOut } = useAuth()
  async function leave() {
    if (await ask({ title: 'Sair da conta?', text: 'Você precisa do e-mail e da senha para entrar de novo.', ok: 'Sair' })) await signOut()
  }
  const name = shop?.trade_name ?? profile?.full_name ?? 'Minha conta'
  return (
    <Shell>
      <section className="card row plain-row"><Avatar name={name} /><span className="row-main"><b className="big-name">{name}</b><span className="mut small">{session?.user.email}</span></span></section>
      {profile?.kind === 'shop' ? shop && (
        <>
          {shop.status !== 'aprovada' && <Alert kind="wait" title={shop.status === 'em_analise' ? 'Empresa em análise' : 'Empresa suspensa'}>{shop.status === 'em_analise' ? 'A equipe está conferindo o CNPJ. Enquanto isso, complete o perfil.' : 'O perfil está fora das buscas. Fale com a equipe em Ajuda e suporte.'}{shop.review_note && <p><b>Recado da equipe:</b> {shop.review_note}</p>}</Alert>}
          <section className="card list">
            <Row icon={Store} title="Perfil público" sub="Fotos, horários, marcas e ponto no mapa" to="/empresa/perfil" />
            <Row icon={ClipboardList} title="Dados da empresa" sub="CNPJ, telefone e endereço" to="/empresa/dados" />
            <Row icon={Star} title="Avaliações" to="/avaliacoes" />
            <Row icon={MessageCircle} title="Mensagens" to="/mensagens" />
            <Row icon={Users} title="Mecânicos" to="/mecanicos" />
            <Row icon={Crown} title="Planos" to="/planos" end={<Seal kind="ok">{PLAN[shop.plan]}</Seal>} />
          </section>
        </>
      ) : <OwnerRows />}
      <section className="card list">
        <Row icon={Bell} title="Notificações" sub={profile?.kind === 'owner' ? 'Orçamento, andamento e avisos' : 'Escolha o que quer receber'} to="/preferencias" />
        <Row icon={ShieldCheck} title="Privacidade e dados" sub="Editar, baixar ou excluir" to="/privacidade" />
        <Row icon={CircleHelp} title="Ajuda e suporte" to="/ajuda" />
      </section>
      <Action className="btn ghost danger block" icon={LogOut} onRun={leave}>Sair da conta</Action>
    </Shell>
  )
}
function OwnerRows() {
  const { cars } = useCars()
  return (
    <>
      <section className="card list">
        {cars.map((c) => <Row key={c.plate} icon={Car} title={`${c.brand} ${c.model}`} sub={c.plate} to={`/carro/${c.plate}`} />)}
        <Row icon={Car} title={cars.length ? 'Adicionar outro veículo' : 'Adicionar veículo'} to="/veiculo/novo" />
      </section>
      <section className="card list">
        <Row icon={Store} title="Oficinas com acesso" sub="Quem pode ver o histórico" to="/acessos" />
        <Row icon={CalendarDays} title="Meus agendamentos" to="/agendamentos" />
      </section>
    </>
  )
}

const FAQ: Record<'owner' | 'shop', [string, string][]> = {
  owner: [
    ['Posso atualizar a quilometragem?', 'Pode, na tela do carro. Ela ajuda nos lembretes e aparece com o selo “Adicionado pelo proprietário”. O registro não pode ser apagado nem diminuído. Só a km registrada pela oficina com foto do painel conta como prova para quem compra.'],
    ['Digitei a quilometragem errada. E agora?', 'No histórico de km, toque no lápis ao lado do registro e explique o que aconteceu. A equipe analisa e, se aceitar, anula o registro. Até lá, ele continua valendo.'],
    ['Qual a diferença entre Confirmado e Verificado?', 'Confirmado é quando você diz que o serviço foi feito e pago. Verificado é quando a nossa equipe conferiu a nota fiscal.'],
    ['Uma oficina pediu acesso ao meu carro. É seguro?', 'Ela vê o histórico sem nomes nem valores de outras empresas, e você remove o acesso quando quiser em Perfil, Oficinas com acesso.'],
    ['O serviço registrado está errado. E agora?', 'Abra o serviço e toque em Contestar serviço. Escolha o motivo e conte o que houve. A equipe analisa.'],
    ['Vendi o carro. O que eu faço?', 'Abra o carro, toque em Transferir veículo, informe o contato do novo dono e anexe o CRLV atualizado.'],
  ],
  shop: [
    ['Quando meu perfil aparece nas buscas?', 'Depois que a equipe confere o CNPJ. Para aparecer no mapa, marque o ponto da empresa no Perfil público.'],
    ['Como abro a agenda para os clientes?', 'Informe os horários de funcionamento no Perfil público. Os horários livres aparecem sozinhos para o cliente.'],
    ['O dono do carro não está no app. Posso registrar?', 'Pode. Registre o serviço pela placa e envie o convite pelo WhatsApp. Ele recebe o carro com o serviço.'],
    ['Preciso da foto do painel?', 'A km é obrigatória e a foto é opcional. Sem foto, a km aparece como não verificada.'],
    ['O dono informou uma km maior que a do painel. E agora?', 'Registre o que está no painel e explique a diferença. A sua leitura entra no histórico e a quilometragem do carro só diminui se a equipe anular o registro do dono.'],
    ['Posso pedir avaliação ao cliente?', 'O app faz o convite sozinho depois que o dono confirma o serviço. Você pode responder às avaliações.'],
  ],
}
export function Ajuda() {
  const { profile } = useAuth()
  return (
    <Shell title="Ajuda e suporte">
      <h1>Perguntas frequentes</h1>
      <section className="card list">{FAQ[profile?.kind === 'shop' ? 'shop' : 'owner'].map(([q, a]) => <details key={q}><summary>{q}</summary><p>{a}</p></details>)}</section>
      <FaleComAEquipe />
      <p className="center-text mut">Também estamos no Instagram: <a target="_blank" rel="noreferrer" href="https://instagram.com/omeumecanicoapp">@omeumecanicoapp</a></p>
      <p className="center-text"><Link to="/privacidade">Privacidade e dados</Link></p>
    </Shell>
  )
}
