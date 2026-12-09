import type { ReactNode } from 'react'
import { useAuth } from '../auth'
import { Logo } from '../ui'

export default function Shell({ children }: { children: ReactNode }) {
  const { profile, signOut } = useAuth()
  return (
    <div className="shell">
      <header className="top">
        <Logo small />
        <div className="who">
          <span className="mut small">{profile?.full_name ?? ''}</span>
          <button className="btn ghost sm" onClick={signOut}>Sair</button>
        </div>
      </header>
      <main className="page">{children}</main>
    </div>
  )
}
