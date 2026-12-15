<script setup lang="ts">
import { computed, ref } from 'vue'
import { useRouter } from 'vue-router'
import OfferPanel from '../components/OfferPanel.vue'
import LabelPicker from '../components/LabelPicker.vue'
import {
  acceptTrade,
  addTradeLine,
  createLabel,
  deleteTrade,
  fetchLabels,
  fetchTrade,
  proposeTrade,
  rejectTrade,
  setTradeLineQuantity,
  withdrawTrade,
} from '../lib/api'
import { errorMessage } from '../lib/errors'
import { OTHER_NAME, useSession } from '../lib/session'
import { STATUS_LABELS, STATUS_TONE, tradeActions, tradeHint, turnText } from '../lib/tradeRules'
import { useAutoRefresh } from '../lib/useAutoRefresh'
import type { Label, Trade, TradeLine } from '../lib/types'

const props = defineProps<{ id: number }>()

const session = useSession()
const router = useRouter()

const trade = ref<Trade | null>(null)
const lines = ref<TradeLine[]>([])
const loading = ref(true)
const notFound = ref(false)
const busy = ref(false)
const error = ref('')

const myId = computed(() => session.me!.id)
const otherId = computed(() => session.other!.id)
/** Naam zoals de app hem toont: je eigen voornaam, of 'Babe' voor de ander. */
function displayName(userId: string): string {
  return userId === myId.value ? session.me!.first_name : OTHER_NAME
}

/** Het aanbod van de maker van het voorstel staat altijd eerst (links). */
const panels = computed(() => {
  if (!trade.value) return []
  const order = trade.value.created_by === myId.value ? [myId.value, otherId.value] : [otherId.value, myId.value]
  return order.map((userId) => ({
    userId,
    title: `Aanbod van ${displayName(userId)}`,
    lines: lines.value.filter((l) => l.offered_by === userId),
  }))
})
const actions = computed(() => (trade.value ? tradeActions(trade.value, lines.value.length, myId.value) : null))
const hint = computed(() => (trade.value ? tradeHint(trade.value, lines.value.length, myId.value) : ''))

async function load() {
  try {
    const result = await fetchTrade(props.id)
    notFound.value = result === null
    trade.value = result?.trade ?? null
    lines.value = result?.lines ?? []
  } catch (err) {
    error.value = errorMessage(err)
  } finally {
    loading.value = false
  }
}

useAutoRefresh(load)

/** Voert een actie uit en laadt daarna altijd de actuele stand opnieuw. */
async function perform(action: () => Promise<void>) {
  busy.value = true
  error.value = ''
  try {
    await action()
  } catch (err) {
    error.value = errorMessage(err)
  } finally {
    await load()
    busy.value = false
  }
}

// --- Labels kiezen ----------------------------------------------------------
const pickerFor = ref<string | null>(null)
const labels = ref<Label[]>([])
const labelsLoading = ref(false)
const pickerError = ref('')

const pickerTitle = computed(() => (pickerFor.value ? `Aanbod van ${displayName(pickerFor.value)}` : ''))

async function openPicker(offeredBy: string) {
  pickerFor.value = offeredBy
  pickerError.value = ''
  labelsLoading.value = true
  try {
    labels.value = await fetchLabels()
  } catch (err) {
    pickerError.value = errorMessage(err)
  } finally {
    labelsLoading.value = false
  }
}

async function pick(label: Label) {
  const offeredBy = pickerFor.value
  if (!offeredBy) return
  busy.value = true
  pickerError.value = ''
  try {
    await addTradeLine(props.id, label.id, offeredBy)
    pickerFor.value = null // gelukt: popup dicht, terug naar het voorstel
  } catch (err) {
    pickerError.value = errorMessage(err)
  } finally {
    await load()
    busy.value = false
  }
}

/** Nieuw label: opslaan in de gedeelde lijst en direct aan deze kant toevoegen. */
async function createAndPick(text: string, emoji: string | null) {
  await createLabel(text, emoji)
  labels.value = await fetchLabels()
  const created = labels.value.find((l) => l.text.toLowerCase() === text.toLowerCase())
  if (created) await pick(created)
}

// --- Knoppen ----------------------------------------------------------------
function onDeal() {
  if (actions.value?.canPropose) void perform(() => proposeTrade(props.id))
  else if (actions.value?.canAccept) void perform(() => acceptTrade(props.id))
}

function onNoDeal() {
  void perform(() => rejectTrade(props.id))
}

function onWithdraw() {
  void perform(() => withdrawTrade(props.id))
}

function onChangeQuantity(line: TradeLine, quantity: number) {
  void perform(() => setTradeLineQuantity(line.id, quantity))
}

async function onDelete() {
  if (!trade.value) return
  if (!window.confirm(`Voorstel '${trade.value.name}' verwijderen? Dit kan niet ongedaan worden gemaakt.`)) return
  busy.value = true
  error.value = ''
  try {
    await deleteTrade(props.id)
    await router.push({ name: 'trades' })
  } catch (err) {
    error.value = errorMessage(err)
    await load()
  } finally {
    busy.value = false
  }
}
</script>

<template>
  <main class="page">
    <div class="page-head">
      <RouterLink to="/" class="back">← Voorstellen</RouterLink>
      <button class="icon-btn" title="Vernieuwen" aria-label="Vernieuwen" @click="load">↻</button>
    </div>

    <p v-if="loading" class="muted center">Laden…</p>

    <div v-else-if="notFound" class="notice">
      Dit voorstel bestaat niet meer. <RouterLink to="/">Terug naar voorstellen</RouterLink>
    </div>

    <template v-else-if="trade && actions">
      <div class="trade-head">
        <h1>{{ trade.name }}</h1>
        <button v-if="actions.canDelete" class="link-btn danger" :disabled="busy" @click="onDelete">
          Verwijderen
        </button>
      </div>

      <section class="trade-window" :class="`tone-${STATUS_TONE[trade.status]}`">
        <div class="trade-status">
          <span class="status-pill">{{ STATUS_LABELS[trade.status] }}</span>
          <span v-if="trade.status !== 'accepted'" class="turn" :class="{ mine: trade.turn_user_id === myId }">
            {{ turnText(trade, myId) }}
          </span>
        </div>

        <div class="offers">
          <OfferPanel
            v-for="panel in panels"
            :key="panel.userId"
            :title="panel.title"
            :lines="panel.lines"
            :editable="panel.userId === myId ? actions.canEditOwnSide : actions.canEditOtherSide"
            :busy="busy"
            @add="openPicker(panel.userId)"
            @change="onChangeQuantity"
          />
        </div>

        <div class="deal-buttons">
          <button class="btn deal" :disabled="busy || !(actions.canPropose || actions.canAccept)" @click="onDeal">
            {{ actions.dealButtonText }}
          </button>
          <button class="btn no-deal" :disabled="busy || !actions.canReject" @click="onNoDeal">
            Geen deal...
          </button>
        </div>
        <button v-if="actions.canWithdraw" class="btn ghost block" :disabled="busy" @click="onWithdraw">
          Intrekken
        </button>

        <p class="hint">{{ hint }}</p>
      </section>

      <p v-if="error" class="notice error">{{ error }}</p>
    </template>

    <p v-else-if="error" class="notice error">{{ error }}</p>

    <LabelPicker
      v-if="pickerFor"
      :title="pickerTitle"
      :labels="labels"
      :loading="labelsLoading"
      :busy="busy"
      :error="pickerError"
      :on-create="createAndPick"
      @pick="pick"
      @close="pickerFor = null"
    />
  </main>
</template>
