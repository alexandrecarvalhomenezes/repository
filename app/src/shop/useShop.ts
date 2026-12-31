import { useAuth } from '../auth'
import { rows, rpc, supabase, type Plan } from '../lib/supabase'
import { useLoad } from '../ui'

/** The company of the signed-in account. Screens under it only open once it is registered. */
export function useShop() {
  const { shop } = useAuth()
  return shop!
}
export type Mechanic = { id: string; name: string; specialty: string | null; color: string; active: boolean }
export function useMechanics() {
  const { id } = useShop()
  return useLoad(() => rows<Mechanic[]>(supabase.from('mechanics').select('id, name, specialty, color, active').eq('shop_id', id).order('created_at')), [id])
}
export type Client = {
  id: string; name: string; phone: string | null; stage: Stage; notes: string | null; has_account: boolean; conversation_id: string | null
  plate: string | null; car: string | null; last_service: string | null
}
export type Stage = 'lead' | 'conversa' | 'agendado' | 'cliente'
export const STAGES: Record<Stage, { label: string; plural: string; tone: string }> = {
  lead: { label: 'Novo lead', plural: 'Novo lead', tone: 'grey' },
  conversa: { label: 'Em conversa', plural: 'Em conversa', tone: 'wait' },
  agendado: { label: 'Agendado', plural: 'Agendado', tone: 'blue' },
  cliente: { label: 'Cliente', plural: 'Cliente', tone: 'ok' },
}
export const useClients = () => useLoad(() => rpc<Client[]>('shop_clients'), [])
export const isPro = (p: Plan) => p !== 'gratis'
