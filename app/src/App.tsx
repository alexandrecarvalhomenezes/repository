import { BrowserRouter, Navigate, Route, Routes } from 'react-router-dom'
import { AuthProvider, useAuth } from './auth'
import Carro from './pages/Carro'
import CriarConta from './pages/CriarConta'
import Dono from './pages/Dono'
import Entrar from './pages/Entrar'
import Oficina from './pages/Oficina'
import Placa from './pages/Placa'
import Receber from './pages/Receber'
import { EsqueciSenha, NovaSenha } from './pages/Senha'
import Shell from './pages/Shell'
import { pendingCode } from './lib/services'
import { Alert, Spinner } from './ui'

function Home() {
  const { session, profile, loading, recovering } = useAuth()
  if (loading) return <Spinner />
  if (recovering) return <Navigate to="/nova-senha" replace />
  if (!session) return <Navigate to="/entrar" replace />
  if (!profile) {
    return (
      <Shell>
        <Alert>Não encontramos o perfil desta conta. Saia e entre de novo; se continuar, fale com o suporte.</Alert>
      </Shell>
    )
  }
  const code = pendingCode.get()
  if (code) return <Navigate to={`/receber/${code}`} replace />
  if (profile.kind === 'shop') return <Oficina />
  if (profile.kind === 'staff') {
    return (
      <Shell>
        <h1>Equipe O Meu Mecânico</h1>
        <p className="mut">A área da equipe ainda não está pronta.</p>
      </Shell>
    )
  }
  return <Dono />
}

function Only({ kind, children }: { kind: 'owner' | 'shop'; children: React.ReactNode }) {
  const { session, profile, loading } = useAuth()
  if (loading) return <Spinner />
  if (!session) return <Navigate to="/entrar" replace />
  if (profile && profile.kind !== kind) return <Navigate to="/" replace />
  return <>{children}</>
}

function GuestOnly({ children }: { children: React.ReactNode }) {
  const { session, loading } = useAuth()
  if (loading) return <Spinner />
  return session ? <Navigate to="/" replace /> : <>{children}</>
}

export default function App() {
  return (
    <AuthProvider>
      <BrowserRouter>
        <Routes>
          <Route path="/" element={<Home />} />
          <Route path="/carro/:plate" element={<Only kind="owner"><Carro /></Only>} />
          <Route path="/placa/:plate" element={<Only kind="shop"><Placa /></Only>} />
          <Route path="/receber/:code" element={<Receber />} />
          <Route path="/entrar" element={<GuestOnly><Entrar /></GuestOnly>} />
          <Route path="/criar-conta" element={<GuestOnly><CriarConta /></GuestOnly>} />
          <Route path="/esqueci-senha" element={<EsqueciSenha />} />
          <Route path="/nova-senha" element={<NovaSenha />} />
          <Route path="*" element={<Navigate to="/" replace />} />
        </Routes>
      </BrowserRouter>
    </AuthProvider>
  )
}
