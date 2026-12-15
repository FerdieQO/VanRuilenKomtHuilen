// Ingelogde gebruiker en de twee profielen (jij en Babe).
import { reactive, readonly } from 'vue'
import { supabase } from './supabase'
import { fetchProfiles } from './api'
import { errorMessage } from './errors'
import type { Profile } from './types'

/** De andere gebruiker heet in de app altijd zo. */
export const OTHER_NAME = 'Babe'

const state = reactive({
  ready: false,
  userId: null as string | null,
  me: null as Profile | null,
  other: null as Profile | null,
  error: '',
})

async function applyUser(userId: string | null): Promise<void> {
  state.userId = userId
  state.me = null
  state.other = null
  state.error = ''
  if (!userId) return

  try {
    const profiles = await fetchProfiles()
    state.me = profiles.find((p) => p.id === userId) ?? null
    state.other = profiles.find((p) => p.id !== userId) ?? null
    if (!state.me) state.error = 'Je profiel ontbreekt. Voeg je voornaam toe in Supabase (zie README).'
    else if (!state.other) state.error = 'Er is nog geen tweede gebruiker met een profiel.'
  } catch (err) {
    state.error = errorMessage(err)
  }
}

export function initSession(): void {
  supabase.auth.onAuthStateChange((event, session) => {
    const userId = session?.user.id ?? null
    if (event !== 'INITIAL_SESSION' && userId === state.userId) return
    // Buiten de callback om, zoals Supabase aanraadt (voorkomt deadlocks).
    setTimeout(() => {
      void applyUser(userId).finally(() => {
        state.ready = true
      })
    }, 0)
  })
}

export function retrySession(): Promise<void> {
  return applyUser(state.userId)
}

export function useSession() {
  return readonly(state)
}
