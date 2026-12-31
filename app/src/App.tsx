import { lazy, Suspense, type ReactNode } from 'react'
import { BrowserRouter, Navigate, Route, Routes } from 'react-router-dom'
import { AuthProvider, useAuth } from './auth'
import { pendingCode } from './lib/services'
import Bemvindo, { welcomeSeen } from './pages/Bemvindo'
import CriarConta from './pages/CriarConta'
import Entrar from './pages/Entrar'
import Receber from './pages/Receber'
import { EsqueciSenha, NovaSenha } from './pages/Senha'
import Shell from './pages/Shell'
import { Alert, Overlays, Spinner } from './ui'

/** Loads each area only when somebody opens it, so the first screen stays light. */
const page = <M, K extends keyof M>(load: () => Promise<M>, name: K) =>
  lazy(async () => ({ default: (await load())[name] as unknown as React.ComponentType }))

const Inicio = page(() => import('./owner/Inicio'), 'default')
const NovoVeiculo = page(() => import('./owner/NovoVeiculo'), 'default')
const Veiculo = page(() => import('./owner/Veiculo'), 'default')
const EditarVeiculo = page(() => import('./owner/Veiculo'), 'EditarVeiculo')
const Km = page(() => import('./owner/Km'), 'default')
const Plano = page(() => import('./owner/Manutencao'), 'default')
const Lembrete = page(() => import('./owner/Manutencao'), 'Lembrete')
const Relatorio = page(() => import('./owner/Relatorio'), 'default')
const RelatorioPublico = page(() => import('./owner/Relatorio'), 'RelatorioPublico')
const Transferir = page(() => import('./owner/Transferir'), 'default')
const Historico = page(() => import('./owner/Historico'), 'default')
const Servico = page(() => import('./owner/Servico'), 'default')
const Oficinas = page(() => import('./owner/Oficinas'), 'default')
const PerfilOficina = page(() => import('./owner/PerfilOficina'), 'default')
const AvaliacoesOficina = page(() => import('./owner/PerfilOficina'), 'AvaliacoesOficina')
const Agendar = page(() => import('./owner/PerfilOficina'), 'Agendar')
const Agendamentos = page(() => import('./owner/PerfilOficina'), 'Agendamentos')
const Indicar = page(() => import('./owner/Indicar'), 'default')
const Agendamento = page(() => import('./owner/Agendamento'), 'default')
const Acessos = page(() => import('./owner/Acessos'), 'default')
const Solicitacao = page(() => import('./owner/Acessos'), 'Solicitacao')

const Orcamento = page(() => import('./shared/Orcamento'), 'default')
const Mensagens = page(() => import('./shared/Mensagens'), 'default')
const Conversa = page(() => import('./shared/Mensagens'), 'Conversa')
const Notificacoes = page(() => import('./shared/Notificacoes'), 'default')
const Preferencias = page(() => import('./shared/Notificacoes'), 'Preferencias')
const Perfil = page(() => import('./shared/Perfil'), 'default')
const Ajuda = page(() => import('./shared/Perfil'), 'Ajuda')
const Privacidade = page(() => import('./shared/Privacidade'), 'default')

const Atendimento = page(() => import('./shared/Atendimento'), 'default')

const Pendencias = page(() => import('./team/Pendencias'), 'default')
const Buscar = page(() => import('./team/Buscar'), 'default')
const FichaCarro = page(() => import('./team/Carro'), 'default')
const FichaPessoa = page(() => import('./team/Pessoa'), 'default')
const FichaEmpresa = page(() => import('./team/Empresa'), 'default')
const FichaServico = page(() => import('./team/Servico'), 'default')
const Atendimentos = page(() => import('./team/Atendimento'), 'default')
const Ticket = page(() => import('./team/Atendimento'), 'Ticket')
const Mais = page(() => import('./team/Mais'), 'default')
const Registro = page(() => import('./team/Mais'), 'Registro')
const Time = page(() => import('./team/Mais'), 'Time')
const Imagens = page(() => import('./team/Mais'), 'Imagens')

const Oficina = page(() => import('./pages/Oficina'), 'default')
const Painel = page(() => import('./shop/Painel'), 'default')
const Agenda = page(() => import('./shop/Agenda'), 'default')
const NovoAgendamento = page(() => import('./shop/Agenda'), 'NovoAgendamento')
const Ordem = page(() => import('./shop/Ordem'), 'default')
const Checklist = page(() => import('./shop/Checklist'), 'default')
const Servicos = page(() => import('./shop/Servicos'), 'default')
const NovoServico = page(() => import('./shop/Servicos'), 'NovoServico')
const Placa = page(() => import('./shop/Placa'), 'default')
const NovoOrcamento = page(() => import('./shop/NovoOrcamento'), 'default')
const Orcamentos = page(() => import('./shop/NovoOrcamento'), 'Orcamentos')
const Clientes = page(() => import('./shop/Clientes'), 'default')
const Cliente = page(() => import('./shop/Clientes'), 'Cliente')
const PerfilPublico = page(() => import('./shop/PerfilPublico'), 'default')
const Mecanicos = page(() => import('./shop/Equipe'), 'Mecanicos')
const Planos = page(() => import('./shop/Equipe'), 'Planos')
const MinhasAvaliacoes = page(() => import('./shop/Equipe'), 'MinhasAvaliacoes')

function Home() {
  const { session, profile, shop, loading, recovering } = useAuth()
  if (loading) return <Spinner />
  if (recovering) return <Navigate to="/nova-senha" replace />
  if (!session) return welcomeSeen() ? <Navigate to="/entrar" replace /> : <Bemvindo />
  if (!profile) return <Shell><Alert>Não encontramos o perfil desta conta. Saia e entre de novo; se continuar, fale com o suporte.</Alert></Shell>
  const code = pendingCode.get()
  if (code) return <Navigate to={`/receber/${code}`} replace />
  if (profile.kind === 'shop') return shop ? <Painel /> : <Oficina />
  if (profile.kind === 'staff') return <Pendencias />
  return <Inicio />
}

type Kind = 'owner' | 'shop' | 'staff'
/** Opens a page only for the right account; a shop also needs its company registered. */
function Only({ kind, children }: { kind?: Kind; children: ReactNode }) {
  const { session, profile, shop, loading } = useAuth()
  if (loading) return <Spinner />
  if (!session) return <Navigate to="/entrar" replace />
  if (!profile) return <Navigate to="/" replace />
  if (kind && profile.kind !== kind) return <Navigate to="/" replace />
  if (kind === 'shop' && !shop) return <Navigate to="/" replace />
  return <>{children}</>
}
/** The same address shows a different page to the owner and to the shop (links in notices). */
function ByKind({ owner, shop }: { owner: ReactNode; shop: ReactNode }) {
  const { profile } = useAuth()
  return profile?.kind === 'shop' ? <Only kind="shop">{shop}</Only> : <Only kind="owner">{owner}</Only>
}
function GuestOnly({ children }: { children: ReactNode }) {
  const { session, loading } = useAuth()
  if (loading) return <Spinner />
  return session ? <Navigate to="/" replace /> : <>{children}</>
}

const OWNER: [string, ReactNode][] = [
  ['/veiculo/novo', <NovoVeiculo />], ['/carro/:plate', <Veiculo />], ['/carro/:plate/editar', <EditarVeiculo />], ['/carro/:plate/km', <Km />],
  ['/carro/:plate/plano', <Plano />], ['/carro/:plate/lembrete/:id', <Lembrete />], ['/carro/:plate/relatorio', <Relatorio />], ['/carro/:plate/transferir', <Transferir />],
  ['/historico', <Historico />], ['/oficinas', <Oficinas />], ['/oficina/:id/agendar', <Agendar />], ['/indicar', <Indicar />],
  ['/agendamentos', <Agendamentos />], ['/acessos', <Acessos />], ['/acessos/:shop/:plate', <Solicitacao />],
]
const SHOP: [string, ReactNode][] = [
  ['/agenda', <Agenda />], ['/agenda/novo', <NovoAgendamento />], ['/agendamento/:id/checklist', <Checklist />], ['/servicos', <Servicos />], ['/servicos/novo', <NovoServico />],
  ['/placa/:plate', <Placa />], ['/orcamento/novo', <NovoOrcamento />], ['/orcamentos', <Orcamentos />], ['/clientes', <Clientes />], ['/clientes/:id', <Cliente />],
  ['/avaliacoes', <MinhasAvaliacoes />], ['/empresa/perfil', <PerfilPublico />], ['/empresa/dados', <Oficina />], ['/mecanicos', <Mecanicos />], ['/planos', <Planos />],
]
const STAFF: [string, ReactNode][] = [
  ['/equipe/buscar', <Buscar />], ['/equipe/carro/:plate', <FichaCarro />], ['/equipe/pessoa/:id', <FichaPessoa />], ['/equipe/oficina/:id', <FichaEmpresa />], ['/equipe/servico/:id', <FichaServico />],
  ['/equipe/atendimento', <Atendimentos />], ['/equipe/atendimento/:id', <Ticket />], ['/equipe/registro', <Registro />], ['/equipe/mais', <Mais />], ['/equipe/time', <Time />], ['/equipe/imagens', <Imagens />],
]
const BOTH: [string, ReactNode][] = [
  ['/oficina/:id', <PerfilOficina />], ['/oficina/:id/avaliacoes', <AvaliacoesOficina />], ['/orcamento/:id', <Orcamento />], ['/mensagens', <Mensagens />], ['/mensagens/:id', <Conversa />],
  ['/notificacoes', <Notificacoes />], ['/preferencias', <Preferencias />], ['/perfil', <Perfil />], ['/privacidade', <Privacidade />], ['/ajuda', <Ajuda />], ['/atendimento/:id', <Atendimento />],
]

export default function App() {
  return (
    <AuthProvider>
      <BrowserRouter>
        <Suspense fallback={<Spinner />}>
          <Routes>
            <Route path="/" element={<Home />} />
            {OWNER.map(([path, el]) => <Route key={path} path={path} element={<Only kind="owner">{el}</Only>} />)}
            {SHOP.map(([path, el]) => <Route key={path} path={path} element={<Only kind="shop">{el}</Only>} />)}
            {STAFF.map(([path, el]) => <Route key={path} path={path} element={<Only kind="staff">{el}</Only>} />)}
            {BOTH.map(([path, el]) => <Route key={path} path={path} element={<Only>{el}</Only>} />)}
            <Route path="/servico/:id" element={<ByKind owner={<Servico />} shop={<Navigate to="/servicos" replace />} />} />
            <Route path="/agendamento/:id" element={<ByKind owner={<Agendamento />} shop={<Ordem />} />} />
            <Route path="/relatorio/:token" element={<RelatorioPublico />} />
            <Route path="/receber/:code" element={<Receber />} />
            <Route path="/entrar" element={<GuestOnly><Entrar /></GuestOnly>} />
            <Route path="/criar-conta" element={<GuestOnly><CriarConta /></GuestOnly>} />
            <Route path="/esqueci-senha" element={<EsqueciSenha />} />
            <Route path="/nova-senha" element={<NovaSenha />} />
            <Route path="*" element={<Navigate to="/" replace />} />
          </Routes>
        </Suspense>
        <Overlays />
      </BrowserRouter>
    </AuthProvider>
  )
}
