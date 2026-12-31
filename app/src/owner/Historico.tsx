import { Wrench } from 'lucide-react'
import { useState } from 'react'
import { Link } from 'react-router-dom'
import { useCars } from '../lib/cars'
import { serviceGroup, type Service, type ServiceGroup } from '../lib/services'
import { rpc } from '../lib/supabase'
import Shell from '../pages/Shell'
import { Chips, Empty, Load, useLoad } from '../ui'
import { ServiceRow } from './ServiceRow'

export default function Historico() {
  const { q, car, cars, choose } = useCars()
  const [group, setGroup] = useState<ServiceGroup>('todos')
  const plate = car?.plate
  const list = useLoad(async () => (plate ? rpc<Service[]>('owner_services', { p_plate: plate }) : []), [plate])
  return (
    <Shell>
      <h1>Histórico</h1>
      <Load q={q}>{() => !car ? <Empty icon={Wrench} title="Nenhum veículo" action={<Link className="btn primary" to="/veiculo/novo">Adicionar veículo</Link>}>Cadastre o carro para guardar o histórico.</Empty> : (
        <>
          {cars.length > 1 ? <Chips label="Veículo" value={car.plate} onChange={choose} options={cars.map((c) => [c.plate, `${c.model.split(' ')[0]} · ${c.plate}`])} /> : <p className="mut">{car.brand} {car.model} · {car.plate}</p>}
          <Chips label="Tipo de serviço" value={group} onChange={setGroup} options={[['todos', 'Todos'], ['revisoes', 'Revisões'], ['trocas', 'Trocas'], ['outros', 'Outros']]} />
          <Load q={list} key={car.plate}>{(services) => {
            const shown = services.filter((s) => group === 'todos' || serviceGroup(s) === group)
            if (!services.length) return <Empty icon={Wrench} title="Nenhum serviço ainda" action={<Link className="btn primary" to="/oficinas">Buscar oficinas</Link>}>Quando uma oficina registrar um serviço, ele aparece aqui.</Empty>
            if (!shown.length) return <Empty icon={Wrench} title="Nada neste filtro" action={<button className="btn ghost" onClick={() => setGroup('todos')}>Ver todos</button>}>Este carro ainda não tem serviço desse tipo.</Empty>
            return <section className="card list">{shown.map((s) => <ServiceRow key={s.id} s={s} />)}</section>
          }}</Load>
        </>
      )}</Load>
    </Shell>
  )
}
