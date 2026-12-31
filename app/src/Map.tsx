import L from 'leaflet'
import 'leaflet/dist/leaflet.css'
import { useEffect, useRef } from 'react'
import type { Point } from './lib/geo'

const pin = (color: string, big = false) => L.divIcon({
  className: 'pin', iconSize: big ? [40, 48] : [32, 40], iconAnchor: big ? [20, 46] : [16, 38],
  html: `<svg viewBox="0 0 32 40" width="100%" height="100%"><path d="M16 1a14 14 0 0 0-14 14c0 10 14 24 14 24s14-14 14-24A14 14 0 0 0 16 1Z" fill="${color}" stroke="#fff" stroke-width="2"/><circle cx="16" cy="15" r="5.5" fill="#fff"/></svg>`,
})
const BLUE = '#0b3fd1'
const ORANGE = '#ff5a1f'
const BRAZIL: L.LatLngBoundsExpression = [[-33.8, -73.9], [5.3, -34.8]]

function base(el: HTMLElement) {
  const map = L.map(el, { zoomControl: true, attributionControl: true }).fitBounds(BRAZIL)
  L.tileLayer('https://tile.openstreetmap.org/{z}/{x}/{y}.png', { maxZoom: 19, attribution: '© <a href="https://www.openstreetmap.org/copyright" target="_blank" rel="noreferrer">OpenStreetMap</a>' }).addTo(map)
  map.attributionControl.setPrefix('<a href="https://leafletjs.com" target="_blank" rel="noreferrer">Leaflet</a>')
  return map
}

export type Pin = Point & { id: string; name: string }
/** Workshops on the map: the selected one is orange, the others blue, and the person is the dark dot. */
export function ShopMap({ pins, selected, me, onSelect }: { pins: Pin[]; selected?: string; me: Point | null; onSelect: (id: string) => void }) {
  const el = useRef<HTMLDivElement>(null)
  const map = useRef<L.Map>(null)
  const layer = useRef<L.LayerGroup>(null)
  const pick = useRef(onSelect)
  useEffect(() => { pick.current = onSelect })
  useEffect(() => {
    const m = base(el.current!)
    map.current = m
    layer.current = L.layerGroup().addTo(m)
    return () => { m.remove() }
  }, [])
  useEffect(() => {
    const g = layer.current!
    g.clearLayers()
    for (const p of pins) {
      L.marker([p.lat, p.lng], { icon: pin(p.id === selected ? ORANGE : BLUE, p.id === selected), title: p.name, alt: p.name, zIndexOffset: p.id === selected ? 1000 : 0 })
        .on('click', () => pick.current(p.id)).addTo(g)
    }
    if (me) L.marker([me.lat, me.lng], { icon: L.divIcon({ className: 'me', iconSize: [18, 18] }), title: 'Você está aqui', alt: 'Você está aqui', interactive: false }).addTo(g)
  }, [pins, selected, me])
  // Reframe only when the set of pins or the position changes, not on each selection.
  const key = pins.map((p) => p.id).sort().join() + (me ? `${me.lat},${me.lng}` : '')
  useEffect(() => {
    // Around the person show the closest five; otherwise show everything found.
    const near = me ? [...pins].sort((a, b) => Math.hypot(a.lat - me.lat, a.lng - me.lng) - Math.hypot(b.lat - me.lat, b.lng - me.lng)).slice(0, 5) : pins
    const pts = [...near, ...(me ? [me] : [])].map((p) => [p.lat, p.lng] as L.LatLngTuple)
    if (pts.length) map.current!.fitBounds(L.latLngBounds(pts), { padding: [40, 40], maxZoom: 15 })
    // oxlint-disable-next-line react-hooks/exhaustive-deps -- "key" stands for pins and me
  }, [key])
  return <div ref={el} className="map" role="region" aria-label="Mapa das oficinas" />
}

/** The shop drags the pin, or taps the map, to mark its door. "center" only moves the map, without a pin. */
export function PinPicker({ value, center, onChange }: { value: Point | null; center?: Point | null; onChange: (p: Point) => void }) {
  const el = useRef<HTMLDivElement>(null)
  const map = useRef<L.Map>(null)
  const marker = useRef<L.Marker>(null)
  const change = useRef(onChange)
  useEffect(() => { change.current = onChange })
  useEffect(() => {
    const m = base(el.current!)
    map.current = m
    m.on('click', (e) => change.current({ lat: e.latlng.lat, lng: e.latlng.lng }))
    return () => { m.remove(); marker.current = null }
  }, [])
  useEffect(() => {
    if (!value) { marker.current?.remove(); marker.current = null; return }
    if (marker.current) marker.current.setLatLng([value.lat, value.lng])
    else {
      const k = L.marker([value.lat, value.lng], { icon: pin(ORANGE, true), draggable: true, title: 'Sua empresa', alt: 'Sua empresa' }).addTo(map.current!)
      k.on('dragend', () => { const p = k.getLatLng(); change.current({ lat: p.lat, lng: p.lng }) })
      marker.current = k
      map.current!.setView([value.lat, value.lng], 16)
      return
    }
    if (!map.current!.getBounds().contains([value.lat, value.lng])) map.current!.setView([value.lat, value.lng], 16)
  }, [value])
  useEffect(() => { if (center && !marker.current) map.current!.setView([center.lat, center.lng], 13) }, [center])
  return <div ref={el} className="map small-map" role="region" aria-label="Mapa para marcar a empresa" />
}
