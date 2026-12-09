import { useAuth } from '../auth'
import MeusDados from './MeusDados'
import Shell from './Shell'

export default function Dono() {
  const { profile } = useAuth()
  const first = profile?.full_name?.split(' ')[0]
  return (
    <Shell>
      <h1>Olá{first ? `, ${first}` : ''}!</h1>
      <section className="card empty">
        <h2>Meus carros</h2>
        <p className="mut">Aqui vai ficar o histórico de cada carro seu: serviços, quilometragem e avaliações.</p>
        <p className="mut small">Em breve: cadastrar o carro pela placa e aceitar o vínculo com as oficinas.</p>
      </section>
      <MeusDados />
    </Shell>
  )
}
