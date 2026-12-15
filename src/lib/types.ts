export type TradeStatus = 'draft' | 'proposed' | 'rejected' | 'accepted'

export interface Profile {
  id: string
  first_name: string
}

export interface Label {
  id: number
  text: string
  emoji: string | null
  created_at: string
}

export interface Trade {
  id: number
  name: string
  status: TradeStatus
  created_by: string
  /** Wie er aan de beurt is; null zodra de deal bereikt is. */
  turn_user_id: string | null
  /** Wie de openstaande (of afgewezen) deal voorstelde. */
  proposed_by: string | null
  /** Al eens voorgesteld? Daarna kan de niet-maker niet meer klaarzetten. */
  ever_proposed: boolean
  created_at: string
  updated_at: string
}

export interface TradeLine {
  id: number
  trade_id: number
  /** De gebruiker die dit label weggeeft (de kant van de deal). */
  offered_by: string
  label_id: number | null
  label_text: string
  label_emoji: string | null
  quantity: number
}
