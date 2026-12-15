const segmenter = new Intl.Segmenter('nl', { granularity: 'grapheme' })

/** Aantal zichtbare tekens (een emoji telt als één). */
export function visibleLength(value: string): number {
  return [...segmenter.segment(value)].length
}

/** Controleert een label; geeft een foutmelding terug of null. */
export function validateLabel(text: string, emoji: string): string | null {
  if (!text) return 'Vul een tekst in.'
  if (text.length > 50) return 'De tekst mag maximaal 50 tekens zijn.'
  if (emoji && visibleLength(emoji) > 1) return 'Kies maximaal één emoji.'
  return null
}
