import { useEffect, useState, type FormEvent } from 'react'
import { Link, useNavigate } from 'react-router-dom'
import { fmtDate, normalizePlate, showPlate, validPlate } from '../lib/br'
import type { LinkStatus } from '../lib/services'
import { supabase } from '../lib/supabase'
import { Alert, Field, Spinner } from '../ui'

export type ShopCar = {
  plate: string; brand: string; model: string; model_year: number | null; link_status: LinkStatus
  has_owner: boolean; invite_code: string | null; last_service: string | null
}

const LABEL: Partial<Record<LinkStatus, string>> = {
  ativo: 'Liberado pelo dono',
  pendente: 'Aguardando o dono aceitar',
  convite: 'Dono ainda não está no app',
}

export default function OficinaCarros() {
  const nav = useNavigate()
  const [plate, setPlate] = useState('')
  const [error, setError] = useState('')
  const [cars, setCars] = useState<ShopCar[] | null>(null)
  const [failed, setFailed] = useState(false)

  useEffect(() => {
    supabase.rpc('shop_cars').then(({ data, error }) => {
      setFailed(!!error)
      setCars((data as ShopCar[]) ?? [])
    })
  }, [])

  function submit(e: FormEvent) {
    e.preventDefault()
    if (!validPlate(plate)) return setError('Placa inválida. Ex.: ABC1D23 ou ABC-1234.')
    nav(`/placa/${normalizePlate(plate)}`)
  }

  return (
    <>
      <form className="card" onSubmit={submit} noValidate>
        <h2>Lançar serviço</h2>
        <Field label="Placa do carro" error={error}>
          <input className="plate-input" value={plate} onChange={(e) => { setPlate(normalizePlate(e.target.value)); setError('') }} placeholder="ABC1D23" autoCapitalize="characters" autoComplete="off" />
        </Field>
        <button className="btn primary block">Continuar</button>
      </form>
      <h2>Carros atendidos</h2>
      {failed && <Alert>Não conseguimos carregar os carros. Verifique a internet e abra de novo.</Alert>}
      {!cars ? <Spinner /> : cars.length === 0 ? (!failed && <p className="mut">Os carros aparecem aqui depois do primeiro lançamento.</p>) : (
        <div className="cars">
          {cars.map((c) => (
            <Link to={`/placa/${c.plate}`} className="card car" key={c.plate}>
              <span className="plate-tag">{showPlate(c.plate)}</span>
              <b>{c.brand} {c.model}</b>
              <span className="small">{LABEL[c.link_status]}</span>
              <span className="mut small">{c.last_service ? `Último serviço em ${fmtDate(c.last_service)}` : 'Nenhum serviço lançado'}</span>
            </Link>
          ))}
        </div>
      )}
    </>
  )
}
