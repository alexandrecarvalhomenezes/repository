// Brazilian document and address helpers.

export const digits = (s: string) => s.replace(/\D/g, '')

export function maskCnpj(v: string) {
  const d = digits(v).slice(0, 14)
  return d
    .replace(/^(\d{2})(\d)/, '$1.$2')
    .replace(/^(\d{2})\.(\d{3})(\d)/, '$1.$2.$3')
    .replace(/\.(\d{3})(\d)/, '.$1/$2')
    .replace(/(\d{4})(\d)/, '$1-$2')
}

export function validCnpj(v: string) {
  const d = digits(v)
  if (d.length !== 14 || /^(\d)\1+$/.test(d)) return false
  const calc = (len: number) => {
    const w = len === 12 ? [5, 4, 3, 2, 9, 8, 7, 6, 5, 4, 3, 2] : [6, 5, 4, 3, 2, 9, 8, 7, 6, 5, 4, 3, 2]
    const sum = w.reduce((acc, wi, i) => acc + Number(d[i]) * wi, 0)
    const r = sum % 11
    return r < 2 ? 0 : 11 - r
  }
  return calc(12) === Number(d[12]) && calc(13) === Number(d[13])
}

export function maskPhone(v: string) {
  const d = digits(v).slice(0, 11)
  if (d.length <= 10) return d.replace(/^(\d{2})(\d)/, '($1) $2').replace(/(\d{4})(\d)/, '$1-$2')
  return d.replace(/^(\d{2})(\d)/, '($1) $2').replace(/(\d{5})(\d)/, '$1-$2')
}

export const validPhone = (v: string) => digits(v).length >= 10

export function maskCep(v: string) {
  return digits(v).slice(0, 8).replace(/^(\d{5})(\d)/, '$1-$2')
}

export type CepResult = { street: string; district: string; city: string; state: string }

export async function lookupCep(cep: string): Promise<CepResult | null> {
  const d = digits(cep)
  if (d.length !== 8) return null
  try {
    const r = await fetch(`https://viacep.com.br/ws/${d}/json/`)
    const j = await r.json()
    if (j.erro) return null
    return { street: j.logradouro ?? '', district: j.bairro ?? '', city: j.localidade ?? '', state: j.uf ?? '' }
  } catch {
    return null
  }
}

export const UFS = 'AC AL AP AM BA CE DF ES GO MA MT MS MG PA PB PR PE PI RJ RN RS RO RR SC SP SE TO'.split(' ')

// Plates: old format ABC1234 or Mercosul ABC1D23. Stored uppercase without dash.
export const normalizePlate = (v: string) => v.toUpperCase().replace(/[^A-Z0-9]/g, '').slice(0, 7)
export const validPlate = (v: string) => /^[A-Z]{3}[0-9][A-Z0-9][0-9]{2}$/.test(normalizePlate(v))
// The brand manual writes every plate without a dash: ABC1D34.
export const showPlate = (p: string) => p

const SHORT = ['jan', 'fev', 'mar', 'abr', 'mai', 'jun', 'jul', 'ago', 'set', 'out', 'nov', 'dez']
// "2025-05-15" -> "15 mai. 2025" (dates without time zone shift)
export function fmtDate(d: string | null | undefined) {
  if (!d) return ''
  const [y, m, day] = d.slice(0, 10).split('-')
  return `${Number(day)} ${SHORT[Number(m) - 1]}. ${y}`
}
const DAYS = ['Dom', 'Seg', 'Ter', 'Qua', 'Qui', 'Sex', 'Sáb']
export const weekday = (d: Date) => DAYS[d.getDay()]
export const isoDay = (d: Date) => `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, '0')}-${String(d.getDate()).padStart(2, '0')}`
export const addDays = (iso: string, n: number) => { const [y, m, d] = iso.split('-').map(Number); return isoDay(new Date(y, m - 1, d + n)) }
export const fmtTime = (t: string) => new Date(t).toLocaleTimeString('pt-BR', { hour: '2-digit', minute: '2-digit' })
// "Ter, 20 mai. 2025 · 09:30"
export const fmtWhen = (t: string) => { const d = new Date(t); return `${weekday(d)}, ${fmtDate(isoDay(d))} · ${fmtTime(t)}` }
// "Hoje", "Ontem" or the date
export function fmtDay(t: string) {
  const day = isoDay(new Date(t))
  const today = todayISO()
  return day === today ? 'Hoje' : day === addDays(today, -1) ? 'Ontem' : day === addDays(today, 1) ? 'Amanhã' : fmtDate(day)
}

export const todayISO = () => {
  const d = new Date()
  return new Date(d.getTime() - d.getTimezoneOffset() * 60000).toISOString().slice(0, 10)
}

const MONTHS = ['janeiro', 'fevereiro', 'março', 'abril', 'maio', 'junho', 'julho', 'agosto', 'setembro', 'outubro', 'novembro', 'dezembro']
// "2026-12-01" -> "dezembro/2026"
export function fmtMonth(d: string | null | undefined) {
  if (!d) return ''
  const [y, m] = d.slice(0, 10).split('-')
  return `${MONTHS[Number(m) - 1]}/${y}`
}
export const monthISO = (d = todayISO()) => `${d.slice(0, 7)}-01`
export function daysBetween(a: string, b: string) {
  return Math.round((Date.parse(b.slice(0, 10)) - Date.parse(a.slice(0, 10))) / 86400000)
}
