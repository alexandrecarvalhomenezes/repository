import { ImagePlus, LogOut, PencilLine, ShieldCheck, Trash2, UserPlus, Users } from 'lucide-react'
import { useState } from 'react'
import { useAuth } from '../auth'
import CarImage from '../CarImage'
import { BODIES, brandKey, carPhotos, findPhoto, photoUrl, type CarPhoto } from '../lib/carphotos'
import { rows, rpc, supabase, type VehicleType } from '../lib/supabase'
import Shell from '../pages/Shell'
import { VEHICLE_TYPES } from '../VehiclePicker'
import { Action, Chips, Load, Row, Seal, ask, useLoad } from '../ui'
import { Block, LogList, PersonIdent, change } from './kit'
import type { LogRow, PersonRef } from './types'

export default function Mais() {
  const { profile, session, signOut } = useAuth()
  return (
    <Shell>
      <h1>Mais</h1>
      <p className="mut">{profile?.full_name} · {session?.user.email}</p>
      <section className="card list">
        <Row icon={Users} title="Equipe" sub="Quem entra nesta área" to="/equipe/time" />
        <Row icon={ImagePlus} title="Imagens dos modelos" sub="Fotos que aparecem no carro das pessoas" to="/equipe/imagens" />
        <Row icon={ShieldCheck} title="Trocar a minha senha" to="/esqueci-senha" />
      </section>
      <Action className="btn ghost danger block" icon={LogOut} onRun={async () => { if (await ask({ title: 'Sair da conta?', ok: 'Sair' })) await signOut() }}>Sair da conta</Action>
    </Shell>
  )
}

type LogKind = 'todos' | 'carro' | 'pessoa' | 'oficina' | 'servico' | 'equipe' | 'catalogo'
export function Registro() {
  const [kind, setKind] = useState<LogKind>('todos')
  const [n, setN] = useState(50)
  const q = useLoad(() => { let s = supabase.from('staff_log').select('id, at, staff_name, action, kind, label, reason, changes').order('id', { ascending: false }).limit(n); if (kind !== 'todos') s = s.eq('kind', kind); return rows<LogRow[]>(s) }, [kind, n])
  return (
    <Shell>
      <h1>Registro</h1>
      <p className="mut">Tudo o que a equipe mudou, com nome, hora e motivo. Ninguém apaga.</p>
      <Chips<LogKind> label="Assunto" value={kind} onChange={(k) => { setKind(k); setN(50) }} options={[['todos', 'Tudo'], ['carro', 'Carros'], ['pessoa', 'Pessoas'], ['oficina', 'Empresas'], ['servico', 'Serviços'], ['equipe', 'Equipe'], ['catalogo', 'Imagens']]} />
      <Load q={q}>{(l) => <section className="card"><LogList rows={l} />{l.length >= n && <button className="btn ghost sm" onClick={() => setN(n + 100)}>Ver mais</button>}</section>}</Load>
    </Shell>
  )
}

export function Time() {
  const q = useLoad(() => rpc<{ can_manage: boolean; members: (PersonRef & { admin: boolean })[] }>('staff_team'), [])
  const set = async (email: unknown, on: boolean, r: string) => { await rpc('staff_set_member', { p_email: email, p_on: on, p_reason: r }); await q.reload() }
  return (
    <Shell title="Equipe">
      <Load q={q}>{(t) => (
        <>
          <Block title="Quem faz parte">{t.members.map((m) => <div key={m.id}><PersonIdent p={m} />{m.admin ? <p><Seal kind="verificado">Administração</Seal></p> : t.can_manage && <p><button className="linkish km-bad" onClick={() => change({ title: 'Tirar da equipe', target: <PersonIdent p={m} link={false} />, ok: 'Tirar da equipe', danger: true, run: (_, r) => set(m.email, false, r) })}>Tirar da equipe</button></p>}</div>)}</Block>
          {t.can_manage ? (
            <Block title="Colocar alguém na equipe">
              <p className="mut">A pessoa cria uma conta de proprietário com um e-mail só para o trabalho, confirma o e-mail e não cadastra carro. Depois você coloca aqui.</p>
              <button className="btn primary" onClick={() => change({ title: 'Colocar na equipe', text: 'A pessoa passa a ver e corrigir tudo no app.', fields: [{ k: 'email', label: 'E-mail da conta', wide: true }], ok: 'Colocar na equipe', run: (v, r) => set(v.email, true, r) })}><UserPlus size={20} />Colocar na equipe</button>
            </Block>
          ) : <p className="mut">Só a administração muda quem faz parte da equipe.</p>}
        </>
      )}</Load>
    </Shell>
  )
}

// ---------- pictures ----------
type Model = { vehicle_type: VehicleType; brand: string; model: string; model_year: number | null; n: number }
async function shrink(file: File) {
  const bmp = await createImageBitmap(file)
  const k = Math.min(1, 800 / bmp.width)
  const c = Object.assign(document.createElement('canvas'), { width: Math.round(bmp.width * k), height: Math.round(bmp.height * k) })
  c.getContext('2d')!.drawImage(bmp, 0, 0, c.width, c.height)
  const blob = await new Promise<Blob | null>((r) => c.toBlob(r, 'image/webp', 0.86))
  if (!blob) throw new Error('Não foi possível ler a foto. Tente outra.')
  return blob
}
export function Imagens() {
  const q = useLoad(async () => { const [models, photos] = await Promise.all([rpc<Model[]>('staff_models'), carPhotos(true)]); return { models, photos } }, [])
  const [all, setAll] = useState<'faltam' | 'fotos'>('faltam')
  function edit(p: Partial<CarPhoto>, id: string | null) {
    change({
      title: id ? 'Trocar a imagem' : 'Nova imagem do modelo', reason: 'nao', ok: 'Salvar imagem', done: 'Imagem salva.',
      text: 'Use foto com licença livre ou autorização do dono da foto. O ideal é o carro sem fundo, em PNG ou WebP.',
      fields: [{ k: 'vehicle_type', label: 'Tipo', type: 'select', value: p.vehicle_type ?? 'carro', options: VEHICLE_TYPES.map((t) => [t.id, t.label]) }, { k: 'brand', label: 'Marca', value: p.brand }, { k: 'model', label: 'Começo do nome do modelo', value: p.model, hint: '“Onix” vale para todos os Onix.' },
        { k: 'body', label: 'Formato', type: 'select', value: p.body, options: [['', 'Não informar'], ...Object.entries(BODIES)] as [string, string][] }, { k: 'year_from', label: 'Do ano', type: 'number', value: p.year_from }, { k: 'year_to', label: 'Até o ano', type: 'number', value: p.year_to },
        { k: 'file', label: 'Foto', type: 'file', hint: p.path ? 'Deixe vazio para manter a atual.' : 'Sem foto, vale o desenho no formato escolhido.' }, { k: 'credit', label: 'Autor da foto', value: p.credit }, { k: 'license', label: 'Licença', value: p.license, hint: 'Ex.: CC BY-SA 4.0 ou “Autorizada”.' }, { k: 'source_url', label: 'Link de origem', value: p.source_url }],
      run: async (v) => {
        const { file, ...d } = v
        let path = p.path ?? null
        if (file) {
          if (!v.credit) throw new Error('Informe de quem é a foto.')
          path = `${crypto.randomUUID()}.webp`
          const { error } = await supabase.storage.from('car-photos').upload(path, await shrink(file as File), { contentType: 'image/webp', cacheControl: '31536000' })
          if (error) throw new Error('Não foi possível enviar a foto. Tente de novo.')
        }
        try { await rpc('staff_save_car_photo', { p_id: id, p_data: { ...d, path } }) } catch (e) { if (file && path) await supabase.storage.from('car-photos').remove([path]); throw e }
        if (file && id && p.path) await supabase.storage.from('car-photos').remove([p.path])
        await q.reload()
      },
    })
  }
  async function remove(p: CarPhoto) {
    if (!(await ask({ title: 'Remover a imagem?', text: `${p.brand} ${p.model}. O carro volta a mostrar a foto do app ou o desenho.`, ok: 'Remover', danger: true }))) return
    const path = await rpc<string | null>('staff_delete_car_photo', { p_id: p.id })
    if (path) await supabase.storage.from('car-photos').remove([path])
    await q.reload()
  }
  return (
    <Shell title="Imagens dos modelos">
      <Load q={q}>{({ models, photos }) => {
        const missing = models.filter((m) => !findPhoto(photos, m, 'path'))
        return (
          <>
            <div className="row-between"><p className="mut">{photos.filter((p) => p.path).length} fotos. {missing.length} modelos em uso ainda sem foto.</p><button className="btn primary sm" onClick={() => edit({}, null)}><ImagePlus size={18} />Nova imagem</button></div>
            <Chips label="Mostrar" value={all} onChange={setAll} options={[['faltam', 'Sem foto'], ['fotos', 'Com foto']]} />
            <div className="gallery">
              {all === 'faltam' ? missing.map((m) => (
                <article className="card" key={`${m.brand}${m.model}${m.model_year}`}><CarImage car={m} /><b>{m.brand} {m.model}</b><p className="mut small">{m.model_year ?? 'Ano não informado'} · {m.n} {m.n === 1 ? 'carro' : 'carros'}</p><button className="btn ghost sm" onClick={() => edit({ vehicle_type: m.vehicle_type, brand: m.brand, model: m.model.split(' ')[0] }, null)}>Colocar foto</button></article>
              )) : photos.filter((p) => p.path).sort((a, b) => brandKey(a.brand).localeCompare(brandKey(b.brand)) || a.model.localeCompare(b.model)).map((p) => (
                <article className="card" key={p.id}><figure className="car-img"><img src={photoUrl(p.path!)} alt="" loading="lazy" /></figure><b>{p.brand} {p.model}</b><p className="mut small">{[p.year_from, p.year_to].some(Boolean) ? `${p.year_from ?? 'início'} a ${p.year_to ?? 'hoje'}` : 'Todos os anos'} · {p.credit ? [p.credit, p.license].filter(Boolean).join(', ') : 'Imagem do aplicativo'}</p>
                  {p.id.startsWith('app-') ? <button className="btn ghost sm" onClick={() => edit({ ...p, path: null, credit: null, license: null, source_url: null }, null)}>Usar outra foto</button>
                    : <div className="pair-btn"><button className="btn ghost sm" onClick={() => edit(p, p.id)}><PencilLine size={18} />Editar</button><button className="btn ghost danger sm" onClick={() => remove(p)}><Trash2 size={18} />Remover</button></div>}</article>
              ))}
            </div>
            {all === 'faltam' && !missing.length && <p className="mut">Todos os modelos em uso têm foto.</p>}
          </>
        )
      }}</Load>
    </Shell>
  )
}
