import { StrictMode } from 'react'
import { createRoot } from 'react-dom/client'
import App from './App'
import '@fontsource-variable/figtree'
import './index.css'

// A tab left open during an update asks for a file that no longer exists: load the new version once.
window.addEventListener('vite:preloadError', (e) => {
  const last = Number(sessionStorage.getItem('omm:reload') ?? 0)
  if (Date.now() - last < 30000) return
  e.preventDefault()
  sessionStorage.setItem('omm:reload', String(Date.now()))
  location.reload()
})

createRoot(document.getElementById('root')!).render(
  <StrictMode>
    <App />
  </StrictMode>,
)
