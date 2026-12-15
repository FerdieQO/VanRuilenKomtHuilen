const segmenter = new Intl.Segmenter('nl', { granularity: 'grapheme' })

/** Aantal zichtbare tekens (een emoji telt als één). */
export function visibleLength(value: string): number {
  return [...segmenter.segment(value)].length
}
