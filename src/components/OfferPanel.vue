<script setup lang="ts">
import type { TradeLine } from '../lib/types'

defineProps<{
  title: string
  lines: TradeLine[]
  editable: boolean
  busy: boolean
}>()

const emit = defineEmits<{
  add: []
  change: [line: TradeLine, quantity: number]
}>()
</script>

<template>
  <section class="panel">
    <h2 class="panel-title">{{ title }}</h2>
    <ul class="lines">
      <li v-for="line in lines" :key="line.id" class="line">
        <span class="line-label">
          <span v-if="line.label_emoji" class="line-emoji">{{ line.label_emoji }}</span>
          <span class="line-text">{{ line.label_text }}</span>
          <span v-if="line.quantity > 1" class="line-qty">{{ line.quantity }}x</span>
        </span>
        <span v-if="editable" class="stepper">
          <button
            class="step"
            :disabled="busy"
            :aria-label="line.quantity > 1 ? 'Eén minder' : 'Verwijderen'"
            @click="emit('change', line, line.quantity - 1)"
          >
            −
          </button>
          <button
            class="step"
            :disabled="busy || line.quantity >= 999"
            aria-label="Eén meer"
            @click="emit('change', line, line.quantity + 1)"
          >
            +
          </button>
        </span>
      </li>
    </ul>
    <p v-if="lines.length === 0" class="panel-empty">Nog niets</p>
    <button v-if="editable" class="add-btn" :disabled="busy" @click="emit('add')">+ Label</button>
  </section>
</template>
