import { onMounted, onUnmounted } from 'vue'

/** Laadt bij openen en opnieuw zodra de app weer zichtbaar wordt (geen live sync). */
export function useAutoRefresh(load: () => Promise<void>): void {
  const onVisible = () => {
    if (document.visibilityState === 'visible') void load()
  }
  onMounted(() => {
    void load()
    document.addEventListener('visibilitychange', onVisible)
  })
  onUnmounted(() => document.removeEventListener('visibilitychange', onVisible))
}
