<script setup lang="ts">
import { ref } from 'vue'
import { errorMessage } from '../lib/errors'
import { validateLabel } from '../lib/text'

const props = defineProps<{
  /** Slaat het label op; gooit een fout als dat niet lukt. */
  onCreate: (text: string, emoji: string | null) => Promise<void>
  submitLabel: string
  disabled?: boolean
}>()

const text = ref('')
const emoji = ref('')
const error = ref('')
const busy = ref(false)

async function submit() {
  const trimmedText = text.value.trim()
  const trimmedEmoji = emoji.value.trim()
  error.value = validateLabel(trimmedText, trimmedEmoji) ?? ''
  if (error.value) return

  busy.value = true
  try {
    await props.onCreate(trimmedText, trimmedEmoji || null)
    text.value = ''
    emoji.value = ''
  } catch (err) {
    error.value = errorMessage(err)
  } finally {
    busy.value = false
  }
}
</script>

<template>
  <form class="form" @submit.prevent="submit">
    <div class="label-inputs">
      <label class="field emoji-field">
        <span>Emoji</span>
        <input v-model="emoji" placeholder="🙂" aria-label="Emoji (optioneel)" />
      </label>
      <label class="field grow">
        <span>Tekst</span>
        <input v-model="text" maxlength="50" placeholder="Bijv. Afwas doen" />
      </label>
    </div>
    <small class="muted">Emoji is optioneel · {{ text.length }}/50</small>
    <p v-if="error" class="notice error">{{ error }}</p>
    <button class="btn primary" type="submit" :disabled="busy || disabled">{{ submitLabel }}</button>
  </form>
</template>
