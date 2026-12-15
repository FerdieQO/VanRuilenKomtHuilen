<script setup lang="ts">
import type { Label } from '../lib/types'

defineProps<{
  title: string
  labels: Label[]
  loading: boolean
  busy: boolean
  error: string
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
        <button class="btn ghost small" @click="emit('close')">Klaar</button>
      </div>
      <p v-if="error" class="notice error">{{ error }}</p>
      <p v-if="loading" class="muted center">Laden…</p>
      <p v-else-if="labels.length === 0" class="muted center">
        Nog geen labels. Maak ze aan onder <RouterLink to="/labels">Labels</RouterLink>.
      </p>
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
