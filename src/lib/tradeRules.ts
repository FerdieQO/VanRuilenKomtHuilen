// Weergave van de ruilregels in de app. De database dwingt dezelfde regels af
// (supabase/01_schema.sql); dit bestand bepaalt alleen wat er zichtbaar en klikbaar is.
import { OTHER_NAME } from './session'
import type { Trade, TradeStatus } from './types'

export const STATUS_LABELS: Record<TradeStatus, string> = {
  draft: 'Deal in opzet',
  proposed: 'Deal voorgesteld',
  rejected: 'Deal afgewezen',
  accepted: 'Deal bereikt',
}

/** Kleur per status: groen bij bereikt, rood bij afgewezen, de rest oranje. */
export const STATUS_TONE: Record<TradeStatus, 'orange' | 'red' | 'green'> = {
  draft: 'orange',
  proposed: 'orange',
  rejected: 'red',
  accepted: 'green',
}

/** Tekst in het sessie-overzicht: wie er aan de beurt is, of 'Deal!'. */
export function turnText(trade: Trade, myId: string): string {
  if (trade.status === 'accepted') return 'Deal!'
  return trade.turn_user_id === myId ? 'Jij bent aan de beurt' : `${OTHER_NAME} is aan de beurt`
}

export interface TradeActions {
  /** Regels aan je eigen kant toevoegen of aantallen wijzigen. */
  canEditOwnSide: boolean
  /** Regels aan de kant van de ander toevoegen of aantallen wijzigen. */
  canEditOtherSide: boolean
  /** 'Deal!' (of 'Deal voorstellen') als voorstel. */
  canPropose: boolean
  /** Tekst van de voorstelknop: 'Deal voorstellen' bij klaarzetten, anders 'Deal!'. */
  dealButtonText: string
  /** 'Deal!' als accepteren. */
  canAccept: boolean
  /** 'Geen deal...' (afwijzen). */
  canReject: boolean
  canWithdraw: boolean
  canDelete: boolean
}

/**
 * Klaarzetten: zolang het voorstel nog nooit is voorgesteld, mag de niet-maker
 * alvast dingen aan zijn eigen kant zetten en de deal voorstellen.
 */
export function canPrepare(trade: Trade, myId: string): boolean {
  return trade.status === 'draft' && !trade.ever_proposed && trade.created_by !== myId
}

export function tradeActions(trade: Trade, lineCount: number, myId: string): TradeActions {
  const myTurn = trade.turn_user_id === myId
  const editableByTurn = (trade.status === 'draft' || trade.status === 'rejected') && myTurn
  const preparing = !myTurn && canPrepare(trade, myId)
  return {
    canEditOwnSide: editableByTurn || preparing,
    canEditOtherSide: editableByTurn,
    canPropose: trade.status === 'draft' && (myTurn || preparing) && lineCount > 0,
    dealButtonText: preparing ? 'Deal voorstellen' : 'Deal!',
    canAccept: trade.status === 'proposed' && myTurn,
    canReject: trade.status === 'proposed' && myTurn,
    canWithdraw: (trade.status === 'proposed' || trade.status === 'rejected') && trade.proposed_by === myId,
    canDelete: trade.created_by === myId,
  }
}

/** Korte uitleg onder de knoppen over wat er nu kan. */
export function tradeHint(trade: Trade, lineCount: number, myId: string): string {
  const myTurn = trade.turn_user_id === myId
  switch (trade.status) {
    case 'draft':
      if (!myTurn && canPrepare(trade, myId)) {
        return `${OTHER_NAME} is de deal aan het opstellen. Je kunt alvast dingen aan jouw kant klaarzetten of op 'Deal voorstellen' drukken.`
      }
      if (!myTurn) return `${OTHER_NAME} is de deal nog aan het opstellen.`
      return lineCount === 0
        ? "Voeg dingen toe en druk op 'Deal!' om de deal voor te stellen."
        : "Tevreden? Druk op 'Deal!' om de deal voor te stellen."
    case 'proposed':
      return myTurn
        ? `${OTHER_NAME} stelt deze deal voor. Kies 'Deal!' of 'Geen deal...'.`
        : `Wachten op ${OTHER_NAME}. Je kunt de deal nog intrekken.`
    case 'rejected':
      return myTurn
        ? 'Je hebt de deal afgewezen. Pas hem aan om een tegenbod te doen.'
        : `${OTHER_NAME} heeft de deal afgewezen. Wacht op een tegenbod of trek de deal in.`
    case 'accepted':
      return 'Deal bereikt.'
  }
}
