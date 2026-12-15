<script setup lang="ts">
import LabelForm from './LabelForm.vue'
import type { Label } from '../lib/types'

defineProps<{
  title: string
  labels: Label[]
  loading: boolean
  busy: boolean
  error: string
  /** Maakt een nieuw label aan en voegt het direct aan deze kant toe. */
  onCreate: (text: string, emoji: string | null) => Promise<void>
}>()

const emit = defineEmits<{
  pick: [label: Label]
  close: []
}>()
</script>

<template>
  <div class="sheet-backdrop" @click.self="emit('close')">
    <div class="sheet" role="dialog" aria-modal="true" :aria-label="title">
      <div class="sheet-head">
        <h2>{{ title }}</h2>
        <button class="btn ghost small" @click="emit('close')">Sluiten</button>
      </div>
      <LabelForm class="picker-new" :on-create="onCreate" submit-label="Nieuw ding toevoegen" :disabled="busy" />
      <p v-if="error" class="notice error">{{ error }}</p>
      <h3 class="picker-subtitle">Bestaande dingen</h3>
      <p v-if="loading" class="muted center">Laden…</p>
      <p v-else-if="labels.length === 0" class="muted center">Nog geen dingen.</p>
      <ul class="picker-list">
        <li v-for="label in labels" :key="label.id">
          <button class="picker-item" :disabled="busy" @click="emit('pick', label)">
            <span class="picker-emoji">{{ label.emoji ?? '' }}</span>
            <span>{{ label.text }}</span>
          </button>
        </li>
      </ul>
    </div>
  </div>
</template>
