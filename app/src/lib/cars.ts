import { useState } from 'react'
import { useAuth } from '../auth'
import { useLoad } from '../ui'
import { rows, supabase, type Vehicle } from './supabase'

const KEY = 'omm-car'
/** The person's cars and the one chosen last. */
export function useCars() {
  const { session } = useAuth()
  const id = session!.user.id
  const q = useLoad(() => rows<Vehicle[]>(supabase.from('vehicles').select('*').eq('owner_id', id).order('created_at')), [id])
  const [plate, setPlate] = useState(() => localStorage.getItem(KEY) ?? '')
  const car = q.data?.find((c) => c.plate === plate) ?? q.data?.[0]
  return { q, car, cars: q.data ?? [], choose: (p: string) => { localStorage.setItem(KEY, p); setPlate(p) } }
}
