import { showPlate } from './br'
import { supabase } from './supabase'

export type Category = 'mecanica' | 'estetica' | 'funilaria' | 'vidros' | 'eletrica' | 'pneus' | 'acessorios'
export const CATEGORIES: Record<Category, string> = {
  mecanica: 'Mecânica',
  estetica: 'Estética',
  funilaria: 'Funilaria e pintura',
  vidros: 'Vidros',
  eletrica: 'Elétrica',
  pneus: 'Pneus e rodas',
  acessorios: 'Acessórios',
}

export type LinkStatus = 'pendente' | 'convite' | 'ativo' | 'recusado' | 'removido'
export type ServiceStatus = 'aguardando' | 'confirmado' | 'contestado' | 'declarado'
export type InvoiceStatus = 'nenhuma' | 'analise' | 'verificada' | 'recusada'

export const SERVICE_STATUS: Record<ServiceStatus, string> = {
  aguardando: 'Aguardando o dono',
  confirmado: 'Confirmado pelo dono',
  contestado: 'Contestado pelo dono',
  declarado: 'Declarado pelo dono',
}
export const INVOICE_STATUS: Record<InvoiceStatus, string> = {
  nenhuma: 'Sem nota fiscal',
  analise: 'Nota fiscal em análise',
  verificada: 'Nota fiscal verificada',
  recusada: 'Nota fiscal recusada',
}

export type ContestReason = 'nao_feito' | 'valor_diferente' | 'incompleto' | 'km_errado'
export const CONTEST: Record<ContestReason, string> = {
  nao_feito: 'O serviço não foi feito',
  valor_diferente: 'Paguei um valor diferente',
  incompleto: 'O serviço ficou incompleto',
  km_errado: 'A quilometragem está errada',
}

export type Service = {
  id: string
  plate: string
  owner_id: string | null
  category: Category
  service_date: string
  odometer_km: number | null
  odometer_note: string | null
  odometer_photo_path: string | null
  problem: string
  work_done: string
  labor_hours: number
  labor_value: number
  parts_value: number
  detailing_value: number
  status: ServiceStatus
  invoice_status: InvoiceStatus
  invoice_path: string | null
  declared: boolean
  declared_shop_name: string | null
  contest_reason: ContestReason | null
  shops: { trade_name: string } | null
  service_detailing: { detailing_services: { emoji: string; name: string } }[]
  service_parts: { id: string; name: string; quantity: number; unit_value: number }[]
}
export const SERVICE_SELECT = '*, shops(trade_name), service_parts(id, name, quantity, unit_value), service_detailing(detailing_services(emoji, name))'

export const brl = (n: number) => Number(n).toLocaleString('pt-BR', { style: 'currency', currency: 'BRL' })
export const fmtKm = (n: number) => `${n.toLocaleString('pt-BR')} km`

// Money fields: the person types digits and the last two are the cents ("12345" -> "123,45").
export function maskMoney(v: string) {
  const d = v.replace(/\D/g, '').replace(/^0+/, '').slice(0, 9)
  return d ? (Number(d) / 100).toLocaleString('pt-BR', { minimumFractionDigits: 2 }) : ''
}
export const moneyValue = (v: string) => Number(v.replace(/\D/g, '') || 0) / 100

export const maskKm = (v: string) => {
  const d = v.replace(/\D/g, '').slice(0, 7)
  return d ? Number(d).toLocaleString('pt-BR') : ''
}

export async function sha256(blob: Blob) {
  const hash = await crypto.subtle.digest('SHA-256', await blob.arrayBuffer())
  return [...new Uint8Array(hash)].map((b) => b.toString(16).padStart(2, '0')).join('')
}

// Private files open through a link that lasts one minute. The tab opens first, or phones block it.
export async function openServiceDoc(path: string) {
  const tab = window.open('', '_blank')
  const { data, error } = await supabase.storage.from('service-docs').createSignedUrl(path, 60)
  if (error || !data) {
    tab?.close()
    return false
  }
  if (tab) tab.location.href = data.signedUrl
  else window.location.href = data.signedUrl
  return true
}

export const codeUrl = (code: string) => `${window.location.origin}/receber/${code}`
export const whatsUrl = (text: string, phone = '') => {
  const d = phone.replace(/\D/g, '')
  return `https://wa.me/${d && d.length <= 11 ? `55${d}` : d}?text=${encodeURIComponent(text)}`
}
export const inviteText = (shop: string, car: { brand: string; model: string; plate: string }, code: string) =>
  `Olá! Aqui é da ${shop}. O histórico do seu ${car.brand} ${car.model} (placa ${showPlate(car.plate)}) está no O Meu Mecânico. Abra o link para ver o serviço e guardar tudo na sua conta: ${codeUrl(code)}`

// A code opened before signing in waits here until the person has an account.
const KEY = 'omm-code'
export const pendingCode = {
  get: () => localStorage.getItem(KEY),
  set: (c: string) => localStorage.setItem(KEY, c),
  clear: () => localStorage.removeItem(KEY),
}
