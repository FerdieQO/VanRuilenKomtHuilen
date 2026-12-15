// Alle communicatie met Supabase. Elke functie gooit een AppError met een
// Nederlandse melding als er iets misgaat.
import { supabase } from './supabase'
import { toAppError } from './errors'
import type { Label, Profile, Trade, TradeLine } from './types'

interface QueryResult<T> {
  data: T | null
  error: unknown
  status?: number
}

async function run<T>(query: PromiseLike<QueryResult<T>>): Promise<T> {
  let result: QueryResult<T>
  try {
    result = await query
  } catch (err) {
    throw toAppError(err)
  }
  if (result.error) throw toAppError(result.error, result.status)
  return result.data as T
}

// --- Inloggen ---------------------------------------------------------------

export async function signIn(email: string, password: string): Promise<void> {
  try {
    const { error } = await supabase.auth.signInWithPassword({ email: email.trim(), password })
    if (error) throw error
  } catch (err) {
    throw toAppError(err)
  }
}

export async function signOut(): Promise<void> {
  await supabase.auth.signOut()
}

// --- Profielen --------------------------------------------------------------

export function fetchProfiles(): Promise<Profile[]> {
  return run<Profile[]>(supabase.from('profiles').select('id, first_name'))
}

// --- Labels -----------------------------------------------------------------

export function fetchLabels(): Promise<Label[]> {
  return run<Label[]>(supabase.from('labels').select('*').order('id'))
}

export async function createLabel(text: string, emoji: string | null): Promise<void> {
  await run(supabase.from('labels').insert({ text, emoji }))
}

export async function updateLabel(id: number, text: string, emoji: string | null): Promise<void> {
  await run(supabase.from('labels').update({ text, emoji }).eq('id', id))
}

export async function deleteLabel(id: number): Promise<void> {
  await run(supabase.from('labels').delete().eq('id', id))
}

// --- Sessies ----------------------------------------------------------------

export function fetchTrades(): Promise<Trade[]> {
  return run<Trade[]>(supabase.from('trades').select('*').order('updated_at', { ascending: false }))
}

/** Haalt een sessie met regels op; null als de sessie niet (meer) bestaat. */
export async function fetchTrade(id: number): Promise<{ trade: Trade; lines: TradeLine[] } | null> {
  const [trade, lines] = await Promise.all([
    run<Trade | null>(supabase.from('trades').select('*').eq('id', id).maybeSingle()),
    run<TradeLine[]>(supabase.from('trade_lines').select('*').eq('trade_id', id).order('id')),
  ])
  return trade ? { trade, lines } : null
}

export function createTrade(name: string): Promise<number> {
  return run<number>(supabase.rpc('create_trade', { p_name: name }))
}

export async function addTradeLine(tradeId: number, labelId: number, offeredBy: string): Promise<void> {
  await run(supabase.rpc('add_trade_line', { p_trade_id: tradeId, p_label_id: labelId, p_offered_by: offeredBy }))
}

/** Zet het aantal van een regel; 0 verwijdert de regel. */
export async function setTradeLineQuantity(lineId: number, quantity: number): Promise<void> {
  await run(supabase.rpc('set_trade_line_quantity', { p_line_id: lineId, p_quantity: quantity }))
}

export async function proposeTrade(tradeId: number): Promise<void> {
  await run(supabase.rpc('propose_trade', { p_trade_id: tradeId }))
}

export async function acceptTrade(tradeId: number): Promise<void> {
  await run(supabase.rpc('accept_trade', { p_trade_id: tradeId }))
}

export async function rejectTrade(tradeId: number): Promise<void> {
  await run(supabase.rpc('reject_trade', { p_trade_id: tradeId }))
}

export async function withdrawTrade(tradeId: number): Promise<void> {
  await run(supabase.rpc('withdraw_trade', { p_trade_id: tradeId }))
}

export async function deleteTrade(tradeId: number): Promise<void> {
  await run(supabase.rpc('delete_trade', { p_trade_id: tradeId }))
}
