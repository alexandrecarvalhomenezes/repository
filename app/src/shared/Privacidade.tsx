import { Download, Trash2 } from 'lucide-react'
import { useAuth } from '../auth'
import { rows, rpc, supabase } from '../lib/supabase'
import MeusDados from '../pages/MeusDados'
import Shell from '../pages/Shell'
import { Action, Alert, ask, toast } from '../ui'

/** Files go first, while the account can still delete them. Service files stay: they are proof of the car's history. */
export async function removeFiles(uid: string, plates: string[], shop?: string) {
  const { data: photos } = shop ? await supabase.storage.from('shop-photos').list(shop, { limit: 1000 }) : { data: null }
  if (shop && photos?.length) await supabase.storage.from('shop-photos').remove(photos.map((f) => `${shop}/${f.name}`))
  for (const bucket of ['user-docs', 'coverage-docs']) {
    const { data: folders } = await supabase.storage.from(bucket).list(uid, { limit: 1000 })
    for (const folder of new Set([...plates, ...(folders ?? []).map((f) => f.name)])) {
      const { data } = await supabase.storage.from(bucket).list(`${uid}/${folder}`, { limit: 1000 })
      if (data?.length) await supabase.storage.from(bucket).remove(data.map((f) => `${uid}/${folder}/${f.name}`))
    }
  }
}

export default function Privacidade() {
  const { session, shop, signOut } = useAuth()
  const uid = session!.user.id
  async function download() {
    const data = await rpc<unknown>('export_my_data')
    const url = URL.createObjectURL(new Blob([JSON.stringify(data, null, 2)], { type: 'application/json' }))
    Object.assign(document.createElement('a'), { href: url, download: 'meus-dados-o-meu-mecanico.json' }).click()
    setTimeout(() => URL.revokeObjectURL(url), 10000)
    toast('Arquivo com os seus dados baixado.')
  }
  async function remove() {
    const text = shop
      ? 'A empresa sai das buscas e sua agenda, clientes e mensagens são apagados. Os serviços registrados continuam no histórico dos carros. Não dá para desfazer.'
      : 'Seus dados, mensagens e agendamentos são apagados. Os serviços e a km continuam ligados à placa, sem o seu nome. Não dá para desfazer.'
    if (!(await ask({ title: 'Excluir a conta?', text, ok: 'Excluir minha conta', danger: true, typed: 'EXCLUIR' }))) return
    const cars = await rows<{ plate: string }[]>(supabase.from('vehicles').select('plate').eq('owner_id', uid))
    await removeFiles(uid, cars.map((c) => c.plate), shop?.id)
    await rpc('delete_my_account', { p_confirm: 'EXCLUIR' })
    await signOut()
  }
  return (
    <Shell title="Privacidade e dados">
      <MeusDados />
      <section className="card">
        <h2>Como tratamos seus dados</h2>
        <ul className="plain-list">
          <li>Usamos seus dados só para o histórico do veículo e o contato com as oficinas que você escolher.</li>
          <li>Nenhuma oficina vê o histórico sem a sua autorização.</li>
          <li>O relatório de venda sai sem dados pessoais e sem valores.</li>
          <li>A sua localização é usada só no seu aparelho, para calcular distâncias.</li>
          <li>As imagens do mapa vêm do OpenStreetMap. O endereço da empresa é enviado a ele para achar o ponto no mapa.</li>
        </ul>
      </section>
      <section className="card"><h2>Baixar meus dados</h2><p className="mut">Um arquivo com tudo o que está ligado à sua conta.</p><Action className="btn ghost block" icon={Download} onRun={download}>Baixar dados</Action></section>
      <section className="card"><h2>Excluir conta</h2><Alert kind="bad">Esta ação é definitiva.</Alert><Action className="btn ghost danger block" icon={Trash2} onRun={remove}>Excluir minha conta</Action></section>
    </Shell>
  )
}
