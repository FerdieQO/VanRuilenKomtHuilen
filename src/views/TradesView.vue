<script setup lang="ts">
import { nextTick, ref } from 'vue'
import { useRouter } from 'vue-router'
import { createTrade, fetchTrades } from '../lib/api'
import { errorMessage } from '../lib/errors'
import { useSession } from '../lib/session'
import { STATUS_LABELS, STATUS_TONE, turnText } from '../lib/tradeRules'
import { useAutoRefresh } from '../lib/useAutoRefresh'
import type { Trade } from '../lib/types'

const session = useSession()
const router = useRouter()

const trades = ref<Trade[]>([])
const loading = ref(true)
const error = ref('')

const showForm = ref(false)
const name = ref('')
const nameInput = ref<HTMLInputElement | null>(null)
const busy = ref(false)
const formError = ref('')

async function load() {
  error.value = ''
  try {
    trades.value = await fetchTrades()
  } catch (err) {
    error.value = errorMessage(err)
  } finally {
    loading.value = false
  }
}

useAutoRefresh(load)

async function openForm() {
  showForm.value = true
  formError.value = ''
  await nextTick()
  nameInput.value?.focus()
}

function closeForm() {
  showForm.value = false
  name.value = ''
}

async function submit() {
  const trimmed = name.value.trim()
  if (!trimmed) {
    formError.value = 'Geef het voorstel een naam.'
    return
  }
  busy.value = true
  formError.value = ''
  try {
    const id = await createTrade(trimmed)
    await router.push({ name: 'trade', params: { id } })
  } catch (err) {
    formError.value = errorMessage(err)
  } finally {
    busy.value = false
  }
}
</script>

<template>
  <main class="page">
    <div class="page-head">
      <h1>Voorstellen</h1>
      <button class="icon-btn" title="Vernieuwen" aria-label="Vernieuwen" @click="load">↻</button>
    </div>

    <form v-if="showForm" class="card form" @submit.prevent="submit">
      <label class="field">
        <span>Naam van het voorstel</span>
        <input ref="nameInput" v-model="name" maxlength="25" placeholder="Bijv. Weekendklusjes" />
        <small class="muted">{{ name.length }}/25</small>
      </label>
      <p v-if="formError" class="notice error">{{ formError }}</p>
      <div class="row">
        <button class="btn primary" type="submit" :disabled="busy">Aanmaken</button>
        <button class="btn ghost" type="button" @click="closeForm">Annuleren</button>
      </div>
    </form>
    <button v-else class="btn primary block" @click="openForm">+ Nieuw voorstel</button>

    <p v-if="error" class="notice error">{{ error }}</p>
    <p v-else-if="loading" class="muted center">Laden…</p>
    <p v-else-if="trades.length === 0" class="muted center">
      Nog geen voorstellen. Maak je eerste voorstel aan.
    </p>

    <ul class="trade-list">
      <li v-for="trade in trades" :key="trade.id">
        <RouterLink :to="{ name: 'trade', params: { id: trade.id } }" class="trade-item" :class="`tone-${STATUS_TONE[trade.status]}`">
          <span class="trade-name">{{ trade.name }}</span>
          <span class="trade-meta">
            <span class="turn" :class="{ deal: trade.status === 'accepted', mine: trade.turn_user_id === session.userId }">
              {{ turnText(trade, session.userId!) }}
            </span>
            <span class="status-text">{{ STATUS_LABELS[trade.status] }}</span>
          </span>
        </RouterLink>
      </li>
    </ul>
  </main>
</template>
