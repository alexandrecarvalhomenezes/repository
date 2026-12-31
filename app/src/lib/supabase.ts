import { createClient } from '@supabase/supabase-js'

// Both values are public. The data is protected by Row Level Security in the database.
const url = import.meta.env.VITE_SUPABASE_URL ?? 'https://brxbhxojwyrialnbreuc.supabase.co'
const key = import.meta.env.VITE_SUPABASE_PUBLISHABLE_KEY ?? 'sb_publishable_MQzlU5l9Bi7rewdnIlos4g_VtRrjmP3'

export const supabase = createClient(url, key, {
  auth: { persistSession: true, autoRefreshToken: true, detectSessionInUrl: true },
})

export type AccountKind = 'owner' | 'shop' | 'staff'

export type Profile = {
  id: string
  kind: AccountKind
  full_name: string | null
  phone: string | null
  whatsapp: string | null
  whatsapp_opt_in: boolean
  notify_prefs: Record<string, boolean>
  wants_quote: boolean | null       // quote in the app before the service; null = not answered yet
  wants_tracking: boolean | null    // follows each step of the service
}

export type Plan = 'gratis' | 'pro' | 'plus'
// Opening hours by weekday, 0 = Sunday: { "1": [["08:00", "12:00"], ["13:30", "18:00"]] }
export type Hours = Record<string, [string, string][]>

export type Shop = {
  id: string
  account_id: string
  legal_name: string
  trade_name: string
  cnpj: string
  state_registration: string | null
  phone: string
  email: string
  cep: string
  street: string
  number: string
  district: string
  city: string
  state: string
  specialties: string[]
  opening_hours: string | null
  brands: string[]
  vehicle_types: VehicleType[]
  hours: Hours
  slot_minutes: number
  about: string | null
  lat: number | null
  lng: number | null
  plan: Plan
  founder: boolean
  status: 'em_analise' | 'aprovada' | 'suspensa'
  review_note?: string | null
}

/** Sign-in methods switched on in the Supabase project; the Google button only appears when it works. */
let methods: Promise<boolean> | null = null
export const hasGoogle = () => (methods ??= fetch(`${url}/auth/v1/settings`, { headers: { apikey: key } }).then((r) => r.json()).then((s) => !!s?.external?.google).catch(() => { methods = null; return false }))
export async function signInWithGoogle() {
  const { error } = await supabase.auth.signInWithOAuth({ provider: 'google', options: { redirectTo: window.location.origin } })
  if (error) throw new Error('Não foi possível abrir o Google. Tente de novo ou use o e-mail.')
}

// Supabase Auth answers in English; show the common cases in Portuguese.
export function authMessage(message: string): string {
  const m = message.toLowerCase()
  if (m.includes('invalid login credentials')) return 'E-mail ou senha incorretos.'
  if (m.includes('email not confirmed')) return 'Confirme seu e-mail antes de entrar. Procure a mensagem na sua caixa de entrada.'
  if (m.includes('user already registered')) return 'Já existe uma conta com este e-mail. Tente entrar ou recuperar a senha.'
  if (m.includes('password should be at least')) return 'A senha precisa ter pelo menos 6 caracteres.'
  if (m.includes('rate limit') || m.includes('too many')) return 'Muitas tentativas seguidas. Espere alguns minutos e tente de novo.'
  if (m.includes('unable to validate email') || m.includes('invalid format')) return 'E-mail inválido.'
  if (m.includes('failed to fetch') || m.includes('network')) return 'Sem conexão. Verifique a internet e tente de novo.'
  return message
}

export type VehicleType = 'carro' | 'moto' | 'caminhao' | 'van' | 'onibus' | 'outro'

export type Vehicle = {
  vehicle_type: VehicleType
  plate: string
  owner_id: string | null
  brand: string
  model: string
  version: string | null
  model_year: number | null
  manufacture_year: number | null
  color: string | null
  odometer_km: number | null
  odometer_source: 'oficina' | 'proprietario' | null
  engine: string | null
  power: string | null
  fuel: string | null
  transmission: string | null
  usage: 'particular' | 'app' | 'frota'
  previous_owners_declared: number | null
}

export type TransferReason = 'venda' | 'doacao' | 'troca' | 'heranca' | 'outro'

export const REASONS: Record<TransferReason, string> = {
  venda: 'Venda',
  doacao: 'Doação',
  troca: 'Troca',
  heranca: 'Herança',
  outro: 'Outro',
}

export type Transfer = {
  id: string
  plate: string
  from_owner: string
  to_contact: string
  to_owner: string | null
  status: 'pendente' | 'aceita' | 'recusada' | 'cancelada'
  reason: TransferReason
  reason_note: string | null
  transfer_date: string
  code: string
  created_at: string
}

export type OwnerRow = {
  owner_number: number
  display_name: string | null
  started_at: string
  ended_at: string | null
  end_reason: TransferReason | null
  is_you: boolean
}

// Postgres errors raised by our functions are already in Portuguese.
export function dbMessage(message: string, fallback = 'Não foi possível concluir. Tente de novo.') {
  return /[áàâãéêíóôõúç]|^(Só|Já|Para|Dê|Preencha|Escolha|Confira|Confirme|Inclua|Digite|Avalie|Mude|Informe|Explique|Entre|Est[ea]|Você|O contato|A data|Transferência)/i.test(message) ? message : fallback
}

export type CoverageKind = 'seguro' | 'protecao_veicular'

export type Coverage = {
  id: string
  kind: CoverageKind
  provider_name: string
  policy_number: string | null
  starts_on: string
  ends_on: string | null
  status: 'informada' | 'em_analise' | 'verificada' | 'recusada' | 'cancelada'
  review_note: string | null
  document_path: string | null
  confirmed_month: string | null
  last_proof_status: 'em_analise' | 'verificada' | 'recusada' | null
  is_mine: boolean
}

export const COVERAGE_KIND: Record<CoverageKind, string> = { seguro: 'Seguro', protecao_veicular: 'Proteção veicular' }

export async function uploadPrivate(bucket: string, userId: string, plate: string, file: File) {
  const ext = (file.name.split('.').pop() || 'pdf').toLowerCase().replace(/[^a-z0-9]/g, '')
  const path = `${userId}/${plate}/${crypto.randomUUID()}.${ext}`
  const { error } = await supabase.storage.from(bucket).upload(path, file, { contentType: file.type || undefined })
  if (error) throw error
  return path
}

/** Calls a database function and throws the message ready to show. */
export async function rpc<T>(fn: string, args?: Record<string, unknown>): Promise<T> {
  const { data, error } = await supabase.rpc(fn, args)
  if (error) throw new Error(friendly(error.message))
  return data as T
}
/** Same for a table query. */
export async function rows<T>(q: PromiseLike<{ data: unknown; error: { message: string } | null }>): Promise<T> {
  const { data, error } = await q
  if (error) throw new Error(friendly(error.message))
  return data as T
}
function friendly(m: string) {
  if (/failed to fetch|network|load failed/i.test(m)) return 'Sem conexão. Verifique a internet e tente de novo.'
  return dbMessage(m)
}
