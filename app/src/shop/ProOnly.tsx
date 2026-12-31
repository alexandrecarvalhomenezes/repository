import { Crown } from 'lucide-react'
import { Link } from 'react-router-dom'
import { Empty } from '../ui'

export function ProOnly({ plan = 'Pro', children }: { plan?: 'Pro' | 'Plus'; children: string }) {
  return <Empty icon={Crown} title={`Recurso do plano ${plan}`} action={<Link className="btn primary" to="/planos">Conhecer os planos</Link>}>{children}</Empty>
}
export function ProCard({ children }: { children: string }) {
  return <Link className="card row plain-row" to="/planos"><span className="ico orange"><Crown size={20} aria-hidden="true" /></span><span className="row-main"><b>Recurso do plano Pro</b><span className="mut small">{children}</span></span></Link>
}
