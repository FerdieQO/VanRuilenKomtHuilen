import { createClient } from '@supabase/supabase-js'

const url = import.meta.env.VITE_SUPABASE_URL as string | undefined
const key = import.meta.env.VITE_SUPABASE_KEY as string | undefined

/** True als de build zonder Supabase-gegevens is gemaakt. */
export const configMissing = !url || !key

export const supabase = createClient(url ?? 'http://localhost', key ?? 'ontbreekt', {
  auth: { persistSession: true, autoRefreshToken: true },
})
