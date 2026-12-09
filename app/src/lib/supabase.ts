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
}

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
  status: 'em_analise' | 'aprovada' | 'suspensa'
}

// Supabase Auth answers in English; show the common cases in Portuguese.
export function authMessage(message: string): string {
  const m = message.toLowerCase()
  if (m.includes('invalid login credentials')) return 'Email ou senha incorretos.'
  if (m.includes('email not confirmed')) return 'Confirme seu email antes de entrar. Procure a mensagem na sua caixa de entrada.'
  if (m.includes('user already registered')) return 'Já existe uma conta com este email. Tente entrar ou recuperar a senha.'
  if (m.includes('password should be at least')) return 'A senha precisa ter pelo menos 6 caracteres.'
  if (m.includes('rate limit') || m.includes('too many')) return 'Muitas tentativas seguidas. Espere alguns minutos e tente de novo.'
  if (m.includes('unable to validate email') || m.includes('invalid format')) return 'Email inválido.'
  if (m.includes('failed to fetch') || m.includes('network')) return 'Sem conexão. Verifique a internet e tente de novo.'
  return message
}

export type Vehicle = {
  plate: string
  owner_id: string | null
  brand: string
  model: string
  version: string | null
  model_year: number | null
  manufacture_year: number | null
  color: string | null
  odometer_km: number | null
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
  return /[áàâãéêíóôõúç]|^(Só|Já|Para|Informe|Explique|Entre|Este|Você|O contato|A data|Transferência)/i.test(message) ? message : fallback
}
