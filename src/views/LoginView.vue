<script setup lang="ts">
import { ref } from 'vue'
import { signIn } from '../lib/api'
import { errorMessage } from '../lib/errors'

const email = ref('')
const password = ref('')
const busy = ref(false)
const error = ref('')

async function submit() {
  busy.value = true
  error.value = ''
  try {
    await signIn(email.value, password.value)
  } catch (err) {
    error.value = errorMessage(err)
  } finally {
    busy.value = false
  }
}
</script>

<template>
  <main class="page login">
    <h1 class="login-title">Van ruilen komt huilen</h1>
    <form class="card form" @submit.prevent="submit">
      <label class="field">
        <span>E-mailadres</span>
        <input v-model="email" type="email" autocomplete="username" required />
      </label>
      <label class="field">
        <span>Wachtwoord</span>
        <input v-model="password" type="password" autocomplete="current-password" required />
      </label>
      <p v-if="error" class="notice error">{{ error }}</p>
      <button class="btn primary" type="submit" :disabled="busy">
        {{ busy ? 'Bezig…' : 'Inloggen' }}
      </button>
    </form>
  </main>
</template>
