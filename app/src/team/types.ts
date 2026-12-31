import type { AccountKind, Coverage, Plan, Shop, Vehicle, VehicleType } from '../lib/supabase'
import type { Category, ContestReason, InvoiceStatus, Rating, ServiceStatus } from '../lib/services'
import type { Address } from '../lib/geo'
import type { Part } from './kit'

export type PersonRef = { id: string; name: string; email: string; phone: string | null; kind: AccountKind }
export type LogRow = { id: number; at: string; staff_name: string | null; action: string; kind: string; label: string; reason: string | null; changes: Record<string, [unknown, unknown]> | null }
export type QueueKind = 'suporte' | 'empresa' | 'contestacao' | 'km' | 'nota' | 'cobertura' | 'comprovante' | 'km_menor' | 'plano' | 'indicacao' | 'ponto'
export type QueueItem = { kind: QueueKind; id: string; since: string; plate: string | null; car: string | null; person_id: string | null; person: string | null; shop_id: string | null; shop: string | null; service_id: string | null; title: string; detail: string | null }
export type SearchResult = {
  people: { id: string; kind: AccountKind; name: string | null; email: string; phone: string | null; cars: number; shop: string | null }[]
  vehicles: { plate: string; brand: string; model: string; model_year: number | null; color: string | null; vehicle_type: VehicleType; odometer_km: number | null; owner_id: string | null; owner: string | null }[]
  shops: { id: string; trade_name: string; legal_name: string; cnpj: string; city: string; state: string; status: Shop['status']; plan: Plan }[]
}
export type TicketRow = { id: string; number: number; subject: string; status: 'aberto' | 'respondido' | 'resolvido'; plate: string | null; updated_at: string }
export type ServiceLine = { id: string; plate: string; car: string; service_date: string; category: Category; work_done: string; odometer_km: number | null; status: ServiceStatus; invoice_status: InvoiceStatus; declared: boolean; shop: string | null; shop_id: string | null; total: number; owner: string | null }
type Car = Pick<Vehicle, 'plate' | 'brand' | 'model' | 'model_year' | 'color' | 'vehicle_type' | 'odometer_km'>

export type PersonFile = PersonRef & {
  full_name: string | null; created_at: string; email_confirmed: boolean; last_sign_in_at: string | null; blocked: boolean; is_admin: boolean
  cars: Car[]; past_cars: { plate: string; ended_at: string }[]; shop: { id: string; trade_name: string; status: Shop['status'] } | null
  services: ServiceLine[]; tickets: TicketRow[]; log: LogRow[]
}
export type KmLine = { id: string; km: number; read_on: string; created_at: string; source: 'oficina' | 'proprietario'; shop: string | null; service_id: string | null; photo_path: string | null; note: string | null; flagged: boolean; reviewed_at: string | null; voided_at: string | null; request: { id: string; status: 'pendente' | 'aceita' | 'recusada'; reason: string; answer: string | null } | null }
export type Payment = { id: string; ref_month: string; status: 'em_analise' | 'verificada' | 'recusada'; document_path: string; review_note: string | null; created_at: string }
export type CarFile = Vehicle & {
  created_at: string; owner: PersonRef | null
  owners: { owner_number: number; owner_id: string | null; name: string | null; started_at: string; ended_at: string | null }[]
  km: KmLine[]; services: ServiceLine[]
  links: { shop_id: string; shop: string; city: string; status: 'pendente' | 'convite' | 'ativo' | 'recusado' | 'removido'; since: string }[]
  coverages: (Coverage & { payments: Payment[] })[]
  transfers: { id: string; to_contact: string; status: 'pendente' | 'aceita' | 'recusada' | 'cancelada'; reason: string; transfer_date: string; created_at: string; crlv_path: string | null }[]
  report_open: boolean; tickets: TicketRow[]; log: LogRow[]
}
export type ShopFile = Shop & {
  created_at: string; review_note: string | null; location_changed_at: string | null; checked_location: (Address & { lat: number | null; lng: number | null }) | null; account: PersonRef | null; photos: { id: string; path: string }[]
  mechanics: { id: string; name: string; specialty: string | null; active: boolean }[]; cars: number; services: ServiceLine[]
  reviews: { service_id: string; plate: string; author: string | null; rated_at: string; stars: number | null; comment: string | null; shop_reply: string | null }[]
  plan_request: { id: string; plan: Plan } | null; tickets: TicketRow[]; log: LogRow[]
}
export type ServiceFile = {
  id: string; plate: string; category: Category; service_date: string; created_at: string; odometer_km: number | null; odometer_photo_path: string | null; odometer_note: string | null; problem: string; work_done: string; mechanic_name: string | null
  labor_hours: number; labor_value: number; parts_value: number; detailing_value: number; status: ServiceStatus; confirmed_at: string | null; declared: boolean; declared_shop_name: string | null
  invoice_status: InvoiceStatus; invoice_path: string | null; invoice_total: number | null; invoice_note: string | null
  contest_reason: ContestReason | null; contest_paid: number | null; contest_note: string | null; contest_answer: string | null; contest_decided_at: string | null
  car: Car; owner: PersonRef | null; current_owner: PersonRef | null
  shop: { id: string; trade_name: string; legal_name: string; cnpj: string; phone: string; city: string; state: string; status: Shop['status'] } | null
  parts: Part[]; detailing: string[]; reading: { id: string; flagged: boolean; voided_at: string | null; reviewed_at: string | null } | null; previous_km: number | null; rating: Rating | null; log: LogRow[]
}
export type TicketFile = TicketRow & { created_at: string; person: PersonRef; shop: PersonFile['shop']; cars: { plate: string; brand: string; model: string }[]; service_id: string | null; messages: { id: number; from_team: boolean; author: string | null; body: string; created_at: string }[] }
