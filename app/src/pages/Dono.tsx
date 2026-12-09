import { useAuth } from '../auth'
import Carros from './Carros'
import MeusDados from './MeusDados'
import Shell from './Shell'

export default function Dono() {
  const { profile } = useAuth()
  const first = profile?.full_name?.split(' ')[0]
  return (
    <Shell>
      <h1>Olá{first ? `, ${first}` : ''}!</h1>
      <Carros />
      <MeusDados />
    </Shell>
  )
}
