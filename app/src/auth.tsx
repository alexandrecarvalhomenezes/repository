import type { Session } from '@supabase/supabase-js'
import { createContext, useCallback, useContext, useEffect, useState, type ReactNode } from 'react'
import { supabase, type Profile, type Shop } from './lib/supabase'

type AuthState = {
  session: Session | null
  profile: Profile | null
  shop: Shop | null          // the company of a shop account, once registered
  loading: boolean
  recovering: boolean
  refreshProfile: () => Promise<void>
  refreshShop: () => Promise<void>
  signOut: () => Promise<void>
}

const AuthContext = createContext<AuthState | null>(null)

export function AuthProvider({ children }: { children: ReactNode }) {
  const [session, setSession] = useState<Session | null>(null)
  const [profile, setProfile] = useState<Profile | null>(null)
  const [shop, setShop] = useState<Shop | null>(null)
  const [loading, setLoading] = useState(true)
  const [recovering, setRecovering] = useState(false)

  const loadShop = useCallback(async () => {
    const { data } = await supabase.rpc('my_shop')   // own row, with the private columns
    setShop((data as Shop[] | null)?.[0] ?? null)
  }, [])

  const loadProfile = useCallback(async (s: Session | null) => {
    if (!s) {
      setProfile(null)
      setShop(null)
      return
    }
    const { data } = await supabase
      .from('profiles')
      .select('id, kind, full_name, phone, whatsapp, whatsapp_opt_in, notify_prefs, wants_quote, wants_tracking')
      .eq('id', s.user.id)
      .maybeSingle()
    if ((data as Profile | null)?.kind === 'shop') await loadShop()
    setProfile(data as Profile | null)
  }, [loadShop])

  useEffect(() => {
    supabase.auth.getSession().then(async ({ data }) => {
      setSession(data.session)
      await loadProfile(data.session)
      setLoading(false)
    })
    const { data: sub } = supabase.auth.onAuthStateChange((event, s) => {
      if (event === 'PASSWORD_RECOVERY') setRecovering(true)
      setSession(s)
      // Run outside the auth callback, as Supabase recommends.
      setTimeout(() => loadProfile(s), 0)
    })
    return () => sub.subscription.unsubscribe()
  }, [loadProfile])

  const value: AuthState = {
    session,
    profile,
    shop,
    loading,
    recovering,
    refreshProfile: () => loadProfile(session),
    refreshShop: loadShop,
    signOut: async () => {
      await supabase.auth.signOut()
      setRecovering(false)
    },
  }
  return <AuthContext.Provider value={value}>{children}</AuthContext.Provider>
}

export function useAuth() {
  const ctx = useContext(AuthContext)
  if (!ctx) throw new Error('useAuth outside AuthProvider')
  return ctx
}

