import { Car, Copy, Download, Gauge, History, Share2, ShieldCheck, Store, Users } from 'lucide-react'
import QRCode from 'qrcode'
import { useEffect, useState } from 'react'
import { Link, useParams } from 'react-router-dom'
import { fmtDate, fmtMonth } from '../lib/br'
import { CATEGORIES, brl, fmtKm, serviceTitle, type Category, type Service, type ServiceStatus } from '../lib/services'
import { COVERAGE_KIND, rows, rpc, supabase, type CoverageKind } from '../lib/supabase'
import Shell from '../pages/Shell'
import { Action, Alert, Empty, Info, Load, Logo, Plate, Seal, ask, toast, useLoad } from '../ui'
import { NoCar, useCar } from './Veiculo'

/** Owner's side: creates the link and the QR code. */
export default function Relatorio() {
  const { plate = '' } = useParams()
  const car = useCar(plate)
  const q = useLoad(async () => {
    const [services, link] = await Promise.all([
      rpc<Service[]>('owner_services', { p_plate: plate }),
      rows<{ token: string; show_values: boolean }[]>(supabase.from('share_links').select('token, show_values').eq('plate', plate).is('revoked_at', null).order('created_at', { ascending: false })),
    ])
    return { services, link: link[0] ?? null }
  }, [plate])
  const token = q.data?.link?.token
  const url = token ? `${location.origin}/relatorio/${token}` : ''
  const [qr, setQr] = useState('')
  useEffect(() => { if (url) QRCode.toDataURL(url, { width: 600, margin: 2, color: { dark: '#101215', light: '#ffffff' } }).then(setQr) }, [url])

  const create = async (values: boolean) => { await rpc('share_report', { p_plate: plate, p_show_values: values }); await q.reload() }
  async function share() {
    if (navigator.share) { try { await navigator.share({ title: `Relatório do ${plate}`, text: 'Veja o histórico de manutenção deste carro no O Meu Mecânico.', url }) } catch { /* the person closed the share sheet */ } return }
    await navigator.clipboard.writeText(url)
    toast('Link copiado.')
  }
  async function revoke() {
    if (!(await ask({ title: 'Desativar o link?', text: 'Quem tem o link ou o QR Code deixa de ver o relatório. Você pode criar outro depois.', ok: 'Desativar link', danger: true }))) return
    await rpc('revoke_report', { p_plate: plate })
    setQr('')
    await q.reload()
  }
  return (
    <Shell title="Relatório do veículo">
      <Load q={car}>{(c) => !c ? <NoCar /> : <Load q={q}>{({ services, link }) => {
        const km = services.filter((s) => s.odometer_km != null)
        const ok = services.filter((s) => s.status !== 'contestado')
        return (
          <>
            <Plate>{c.plate}</Plate>
            <h1 className="center-text">{c.brand} {c.model}</h1>
            <section className="card list">
              <Info icon={History} label="Histórico">{ok.length} {ok.length === 1 ? 'serviço registrado' : 'serviços registrados'} · {ok.filter((s) => s.invoice_status === 'verificada').length} verificados</Info>
              <Info icon={Gauge} label="Quilometragem">{km.filter((s) => s.odometer_photo_path).length} de {km.length} com foto</Info>
              <Info icon={ShieldCheck} label="Privacidade">Sem seus dados pessoais e sem valores</Info>
            </section>
            {link ? (
              <>
                <section className="card center-text">
                  {qr && <img className="qr" src={qr} alt="QR Code do relatório" />}
                  <p className="mut small">O comprador aponta a câmera e vê o histórico, sem precisar de conta.</p>
                  <div className="pair"><a className="btn ghost sm" href={qr} download={`relatorio-${plate}.png`}><Download size={18} />Baixar QR</a><button className="btn ghost sm" onClick={async () => { await navigator.clipboard.writeText(url); toast('Link copiado.') }}><Copy size={18} />Copiar link</button></div>
                </section>
                <label className="card row plain-row"><span className="row-main"><b>Mostrar os valores pagos</b><span className="mut small">Desligado por padrão.</span></span>
                  <input type="checkbox" role="switch" className="switch" checked={link.show_values} onChange={(e) => create(e.target.checked).catch((x) => toast(x.message, 'bad'))} /></label>
                <div className="foot">
                  <Action className="btn primary block" icon={Share2} onRun={share}>Compartilhar relatório</Action>
                  <Link className="btn ghost block" to={`/relatorio/${token}`}>Ver como o comprador vê</Link>
                  <Action className="btn danger block" onRun={revoke}>Desativar link</Action>
                </div>
              </>
            ) : <div className="foot"><Action className="btn primary block" icon={Share2} onRun={() => create(false)}>Gerar link e QR Code</Action></div>}
          </>
        )
      }}</Load>}</Load>
    </Shell>
  )
}

type Report = {
  plate: string; brand: string; model: string; version: string | null; model_year: number | null; color: string | null; odometer_km: number | null; odometer_source: 'oficina' | 'proprietario' | null; shop_km: { km: number; read_on: string } | null; show_values: boolean
  services: { date: string; category: Category; work_done: string; km: number | null; photo: boolean; km_lower: boolean; status: ServiceStatus; verified: boolean; shop: string | null; value: number | null }[]
}
type Period = { owner_number: number; started_at: string; ended_at: string | null; previous_owners_declared: number | null }
type Cover = { kind: CoverageKind; provider_name: string; starts_on: string; ends_on: string | null; verified: boolean; confirmed_month: string | null }

/** Public page behind the link or QR code. */
export function RelatorioPublico() {
  const { token = '' } = useParams()
  const q = useLoad(async () => {
    const [r, owners, cover] = await Promise.all([rpc<Report | null>('report_public', { p_token: token }), rpc<Period[]>('vehicle_owners_public', { p_token: token }), rpc<Cover[]>('vehicle_coverage_public', { p_token: token })])
    return { r, owners, cover }
  }, [token])
  return (
    <div className="shell">
      <header className="top"><Logo light /></header>
      <main className="page">
        <Load q={q}>{({ r, owners, cover }) => !r ? <Empty icon={Car} title="Relatório não disponível">O link foi desativado ou o carro mudou de dono. Peça outro link a quem está vendendo.</Empty> : (
          <>
            <h1 className="center-text">Relatório do veículo</h1>
            <Plate>{r.plate}</Plate>
            <div className="center-text"><b className="big-name">{r.brand} {r.model}</b><p className="mut">{[r.version, r.model_year, r.color].filter(Boolean).join(' · ')}</p></div>
            <section className="card list">
              <Info icon={Gauge} label="Última quilometragem">{r.odometer_km != null ? fmtKm(r.odometer_km) : 'Sem registro'}{r.odometer_source === 'proprietario' && <span className="pills"><Seal kind="km_dono">Adicionado pelo proprietário</Seal></span>}</Info>
              {r.odometer_source === 'proprietario' && <Info icon={Store} label="Última km registrada por oficina">{r.shop_km ? `${fmtKm(r.shop_km.km)} em ${fmtDate(r.shop_km.read_on)}` : 'Nenhuma ainda'}</Info>}
              <Info icon={History} label="Serviços">{r.services.length} registrados · {r.services.filter((s) => s.verified).length} verificados com nota fiscal</Info>
              <Info icon={Users} label="Donos">{owners.length} desde que entrou no app{owners[0]?.previous_owners_declared ? ` · mais ${owners[0].previous_owners_declared} antes, informado pelo dono` : ''}</Info>
              {cover.map((c, i) => <Info key={i} icon={ShieldCheck} label={COVERAGE_KIND[c.kind]}>{c.provider_name}, desde {fmtDate(c.starts_on)}{c.ends_on ? ` até ${fmtDate(c.ends_on)}` : ''} · {c.verified ? 'documento conferido' : c.confirmed_month ? `confirmado em ${fmtMonth(c.confirmed_month)}` : 'informado pelo dono'}</Info>)}
            </section>
            <h2>Histórico de serviços</h2>
            {r.services.length === 0 && <p className="mut">Nenhum serviço registrado ainda.</p>}
            {r.services.map((s, i) => (
              <article className="card" key={i}>
                <div className="row-between"><b>{serviceTitle(s)}</b>{s.value != null && <b>{brl(s.value)}</b>}</div>
                <p className="mut small">{fmtDate(s.date)}{s.km != null && ` · ${fmtKm(s.km)}`} · {CATEGORIES[s.category]}</p>
                {s.shop && <p className="small"><Store size={14} /> {s.shop}</p>}
                <div className="pills">
                  {s.verified ? <Seal kind="verificado">Verificado</Seal> : s.status === 'confirmado' ? <Seal kind="confirmado">Confirmado</Seal> : s.status === 'declarado' ? <Seal kind="neutro">Declarado pelo dono</Seal> : <Seal kind="pendente">Pendente</Seal>}
                  {s.km != null && (s.photo ? <Seal kind="km">Km com foto</Seal> : <Seal kind="km_sem">Km sem foto, não verificado</Seal>)}
                  {s.km_lower && <Seal kind="pendente">Redução em revisão</Seal>}
                </div>
              </article>
            ))}
            <Alert kind="info" title="Como ler os selos">“Verificado” é nota fiscal conferida pela nossa equipe. “Confirmado” é a confirmação do dono. A km “Adicionado pelo proprietário” foi digitada por ele, sem conferência. O relatório é um registro do que foi informado no app e não substitui a vistoria.</Alert>
            <button className="btn ghost block" onClick={() => print()}>Imprimir ou salvar em PDF</button>
          </>
        )}</Load>
      </main>
    </div>
  )
}
