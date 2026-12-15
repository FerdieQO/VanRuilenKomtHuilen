<script setup lang="ts">
import { onMounted } from 'vue'
import { RouterLink, RouterView } from 'vue-router'
import { configMissing } from './lib/supabase'
import { initSession, retrySession, useSession } from './lib/session'
import { signOut } from './lib/api'
import LoginView from './views/LoginView.vue'

const session = useSession()

onMounted(() => {
  if (!configMissing) initSession()
})
</script>

<template>
  <main v-if="configMissing" class="page">
    <div class="notice error">
      De app is nog niet gekoppeld aan Supabase. Stel <code>VITE_SUPABASE_URL</code> en
      <code>VITE_SUPABASE_KEY</code> in (zie README).
    </div>
  </main>

  <main v-else-if="!session.ready" class="page">
    <p class="muted center">Laden…</p>
  </main>

  <LoginView v-else-if="!session.userId" />

  <main v-else-if="session.error" class="page">
    <div class="notice error">{{ session.error }}</div>
    <div class="row">
      <button class="btn" @click="retrySession">Opnieuw proberen</button>
      <button class="btn ghost" @click="signOut">Uitloggen</button>
    </div>
  </main>

  <template v-else>
    <header class="topbar">
      <div class="topbar-inner">
        <span class="brand"><span class="brand-full">Van ruilen komt huilen</span><span class="brand-short">Ruilen</span></span>
        <nav class="tabs">
          <RouterLink to="/" class="tab" :class="{ active: $route.name === 'trades' || $route.name === 'trade' }">
            Voorstellen
          </RouterLink>
          <RouterLink to="/dingen" class="tab" active-class="active">Dingen</RouterLink>
        </nav>
        <button class="link-btn" @click="signOut">Uitloggen</button>
      </div>
    </header>
    <RouterView />
  </template>
</template>
