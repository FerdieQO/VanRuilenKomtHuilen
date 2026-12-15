<script setup lang="ts">
import { ref } from 'vue'
import { createLabel, deleteLabel, fetchLabels, updateLabel } from '../lib/api'
import { errorMessage } from '../lib/errors'
import { validateLabel } from '../lib/text'
import LabelForm from '../components/LabelForm.vue'
import { useAutoRefresh } from '../lib/useAutoRefresh'
import type { Label } from '../lib/types'

const labels = ref<Label[]>([])
const loading = ref(true)
const busy = ref(false)
const error = ref('')

const editingId = ref<number | null>(null)
const editText = ref('')
const editEmoji = ref('')

async function load() {
  error.value = ''
  try {
    labels.value = await fetchLabels()
  } catch (err) {
    error.value = errorMessage(err)
  } finally {
    loading.value = false
  }
}

useAutoRefresh(load)

async function add(text: string, emoji: string | null) {
  await createLabel(text, emoji)
  await load()
}

function startEdit(label: Label) {
  editingId.value = label.id
  editText.value = label.text
  editEmoji.value = label.emoji ?? ''
  error.value = ''
}

async function saveEdit(label: Label) {
  const text = editText.value.trim()
  const emoji = editEmoji.value.trim()
  error.value = validateLabel(text, emoji) ?? ''
  if (error.value) return

  busy.value = true
  try {
    await updateLabel(label.id, text, emoji || null)
    editingId.value = null
    await load()
  } catch (err) {
    error.value = errorMessage(err)
  } finally {
    busy.value = false
  }
}

async function remove(label: Label) {
  if (!window.confirm(`Ding '${label.text}' verwijderen? Bestaande voorstellen houden dit ding.`)) return
  busy.value = true
  error.value = ''
  try {
    await deleteLabel(label.id)
    await load()
  } catch (err) {
    error.value = errorMessage(err)
  } finally {
    busy.value = false
  }
}
</script>

<template>
  <main class="page">
    <div class="page-head">
      <h1>Dingen</h1>
      <button class="icon-btn" title="Vernieuwen" aria-label="Vernieuwen" @click="load">↻</button>
    </div>

    <LabelForm class="card" :on-create="add" submit-label="Toevoegen" :disabled="busy" />

    <p v-if="error" class="notice error">{{ error }}</p>
    <p v-if="loading" class="muted center">Laden…</p>
    <p v-else-if="labels.length === 0" class="muted center">Nog geen dingen.</p>

    <ul class="label-list">
      <li v-for="label in labels" :key="label.id" class="label-row">
        <template v-if="editingId === label.id">
          <form class="label-edit" @submit.prevent="saveEdit(label)">
            <div class="label-inputs">
              <input v-model="editEmoji" class="emoji-input" placeholder="🙂" aria-label="Emoji (optioneel)" />
              <input v-model="editText" class="grow" maxlength="50" aria-label="Tekst" />
            </div>
            <div class="row">
              <button class="btn primary small" type="submit" :disabled="busy">Opslaan</button>
              <button class="btn ghost small" type="button" @click="editingId = null">Annuleren</button>
            </div>
          </form>
        </template>
        <template v-else>
          <span class="label-emoji">{{ label.emoji ?? '' }}</span>
          <span class="label-text">{{ label.text }}</span>
          <button class="link-btn" :disabled="busy" @click="startEdit(label)">Wijzig</button>
          <button class="link-btn danger" :disabled="busy" @click="remove(label)">Verwijder</button>
        </template>
      </li>
    </ul>
  </main>
</template>
