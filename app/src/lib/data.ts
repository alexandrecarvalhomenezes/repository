import type { Hours, VehicleType } from './supabase'

export type PublicShop = {
  id: string; trade_name: string; street: string; number: string; district: string; city: string; state: string
  lat: number | null; lng: number | null; specialties: string[]; brands: string[]; vehicle_types: VehicleType[]; hours: Hours; opening_hours: string | null; about: string | null
  photos: string[]; founder: boolean; n: number; stars: number | null; attendance: number | null; service: number | null; agility: number | null; punctuality: number | null; score: number
}
export type Review = { service_id: string; author: string; rated_at: string; stars: number; comment: string | null; shop_reply: string | null; after_two_days: number | null }

export type AppointmentStatus = 'pedido' | 'confirmado' | 'concluido' | 'cancelado' | 'recusado'
export type OsStatus = 'recebido' | 'diagnostico' | 'orcamento' | 'peca' | 'execucao' | 'pronto' | 'entregue'
export const OS_STEPS: [OsStatus, string, string][] = [
  ['recebido', 'Recebido', 'Veículo na oficina'],
  ['diagnostico', 'Em diagnóstico', 'Avaliação técnica em andamento'],
  ['orcamento', 'Aguardando aprovação', 'Confirmação do dono no orçamento'],
  ['peca', 'Aguardando peça', 'Peça encomendada'],
  ['execucao', 'Em execução', 'Serviço em andamento'],
  ['pronto', 'Pronto', 'Disponível para retirada'],
  ['entregue', 'Entregue', 'Carro retirado'],
]
export const osLabel = (s: OsStatus) => OS_STEPS.find((x) => x[0] === s)![1]

export type Appointment = {
  id: string; os_number: number; shop_id: string; shop_name: string; address: string; plate: string | null; brand: string | null; model: string | null
  service: string; starts_at: string; ends_at: string; status: AppointmentStatus; os_status: OsStatus | null; note: string | null
  mechanic_id: string | null; mechanic: string | null; ready_at: string | null; service_value: number | null
  checklist: { name: string; done: boolean }[]; presence_confirmed_at: string | null; client: string | null; has_owner: boolean; wants_quote: boolean; wants_tracking: boolean; conversation_id: string | null
  events: { os_status: OsStatus; at: string }[]
  checkin: { damages: string[]; fuel: string | null; objects: string | null; notes: string | null; photo_paths: string[]; owner_confirmed_at: string | null; created_at: string } | null
  quotes: { id: string; title: string; status: string; valid_until: string }[]
}
export const APPOINTMENT_STATUS: Record<AppointmentStatus, string> = {
  pedido: 'Aguardando confirmação', confirmado: 'Confirmado', concluido: 'Concluído', cancelado: 'Cancelado', recusado: 'Recusado',
}

export type QuoteItem = { id: string; description: string; kind: 'peca' | 'mao' | 'svc'; value: number; need: 'nec' | 'rec'; approved: boolean | null }
export const ITEM_KIND = { peca: 'Peça', mao: 'Mão de obra', svc: 'Serviço' } as const
export type Quote = {
  id: string; shop_id: string; shop_name: string; plate: string | null; brand: string | null; model: string | null; client: string | null; appointment_id: string | null
  title: string; note: string | null; lead_time: string | null; valid_until: string; status: 'enviado' | 'respondido' | 'expirado'; created_at: string; answered_at: string | null; items: QuoteItem[]
}
export type Conversation = { id: string; shop_id: string; title: string; plate: string | null; last_body: string | null; last_message_at: string; unread: number }
export type OwnerLink = { plate: string; brand: string; model: string; shop_id: string; shop_name: string; city: string; state: string; status: 'pendente' | 'ativo'; since: string; stars: number | null; n: number }

export type MaintStatus = 'em_dia' | 'atencao' | 'atrasado' | 'sem_registro'
export type Maint = { id: string; plate: string; name: string; every_km: number | null; every_months: number | null; last_on: string | null; last_km: number | null; due_on: string | null; due_km: number | null; status: MaintStatus }
export const MAINT: Record<MaintStatus, { label: string; seal: 'ok' | 'pendente' | 'contestado' | 'neutro' }> = {
  em_dia: { label: 'Em dia', seal: 'ok' }, atencao: { label: 'Atenção', seal: 'pendente' }, atrasado: { label: 'Atrasado', seal: 'contestado' }, sem_registro: { label: 'Sem registro', seal: 'neutro' },
}
/** The worst item decides the car's status. */
export const carStatus = (items: Maint[]): MaintStatus =>
  (['atrasado', 'atencao', 'em_dia'] as const).find((s) => items.some((m) => m.status === s)) ?? 'sem_registro'

export type KmRow = { id: string; km: number; read_on: string; shop_name: string | null; photo_path: string | null; note: string | null; flagged: boolean; by_owner: boolean; mismatch: boolean; voided: boolean; request: 'pendente' | 'aceita' | 'recusada' | null; answer: string | null }
/** Average km a month between the first and the last regular readings; null while there is too little data. */
export function kmPerMonth(list: KmRow[]) {
  const ok = [...list].reverse().filter((r) => !r.flagged && !r.mismatch && !r.voided).sort((a, b) => a.read_on.localeCompare(b.read_on))
  if (ok.length < 2) return null
  const days = (Date.parse(ok[ok.length - 1].read_on) - Date.parse(ok[0].read_on)) / 86400000
  const km = ok[ok.length - 1].km - ok[0].km
  return days >= 30 && km > 0 ? Math.round((km / days) * 30.4) : null
}

const D = ['dom.', 'seg.', 'ter.', 'qua.', 'qui.', 'sex.', 'sáb.']
/** Opening hours grouped: "seg. a sex. 08:00–18:00". */
export function hoursText(h: Hours): string[] {
  const order = [1, 2, 3, 4, 5, 6, 0]
  const text = (d: number) => (h[d] ?? []).map((r) => r.join('–')).join(' e ')
  const out: string[] = []
  for (let i = 0; i < 7; ) {
    let j = i
    while (j + 1 < 7 && text(order[j + 1]) === text(order[i])) j++
    if (text(order[i])) out.push(`${D[order[i]]}${j > i ? ` a ${D[order[j]]}` : ''} ${text(order[i])}`)
    i = j + 1
  }
  return out
}
