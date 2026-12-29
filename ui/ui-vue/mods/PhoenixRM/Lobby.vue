<!-- Phoenix Race Manager: THE LOBBY. Draws what lobby.lua sends and decides nothing. -->
<template>
  <div class="prm-lobby">
    <section class="prm-lobby-box">
      <header class="prm-lobby-head">
        <div>
          <div class="prm-lobby-brand">Phoenix Race Manager</div>
          <h1>Lobby</h1>
        </div>
        <div class="prm-lobby-now">
          <strong>{{ doc.phase || "Waiting" }}</strong>
          <span>{{ doc.track || "No track loaded" }}</span>
        </div>
      </header>

      <h2>Players ({{ players.length }})</h2>
      <ul class="prm-lobby-list">
        <li v-for="p in players" :key="p.id" :class="{ me: p.me }">
          <span class="prm-lobby-num">{{ p.number ? "#" + p.number : "" }}</span>
          <span class="prm-lobby-name">{{ p.name }}</span>
          <span class="prm-lobby-tag" :class="TONES[p.tag]">{{ p.tag }}</span>
        </li>
        <li v-if="!players.length" class="prm-lobby-none">Waiting for the server</li>
      </ul>

      <footer>
        <BngButton @click="close">Go to track</BngButton>
      </footer>
    </section>
  </div>
</template>

<script setup>
import { computed, onMounted, onUnmounted, ref } from "vue"
import { useBridge } from "@/bridge"
import { BngButton } from "@/common/components/base"

const { api, events } = useBridge()

// Anything not named here is in and fine: green.
const TONES = { "NOT READY": "wait", "NO CAR": "off", WATCHING: "off", OUT: "off", DSQ: "off" }

const doc = ref({})
// Lua's empty list arrives as {}.
const players = computed(() => (Array.isArray(doc.value.players) ? doc.value.players : []))

function call(name) {
  api.engineLua(`if raceManager and raceManager.${name} then raceManager.${name}() end`)
}

function onLobby(data) {
  doc.value = data || {}
}

function close() {
  call("lobbyClose")
}

onMounted(() => {
  events.on("RaceManagerLobby", onLobby)
  call("lobbyReady")
})

onUnmounted(() => {
  events.off("RaceManagerLobby", onLobby)
  call("lobbyGone")
})
</script>

<style scoped>
.prm-lobby {
  position: absolute;
  inset: 0;
  display: flex;
  align-items: center;
  justify-content: center;
  background: rgba(8, 9, 12, 0.72);
  color: #f2f2f2;
  font-family: "Overpass", "Noto Sans", sans-serif;
}
.prm-lobby-box {
  display: flex;
  flex-direction: column;
  box-sizing: border-box;
  width: 44rem;
  max-width: 92vw;
  max-height: 84vh;
  padding: 1.5rem;
  border-top: 0.25rem solid #ff9e29;
  border-radius: 0.5rem;
  background: rgba(20, 22, 28, 0.96);
}
.prm-lobby-head {
  display: flex;
  align-items: flex-end;
  justify-content: space-between;
  gap: 1rem;
}
.prm-lobby-brand {
  color: #ff9e29;
  font-weight: 700;
}
.prm-lobby h1 {
  margin: 0;
  font-size: 2.25rem;
  line-height: 1.1;
}
.prm-lobby h2 {
  margin: 1.25rem 0 0.5rem;
  font-size: 1.1rem;
}
.prm-lobby-now {
  display: flex;
  flex-direction: column;
  min-width: 0;
  text-align: right;
}
.prm-lobby-now span {
  overflow: hidden;
  color: #b8bcc6;
  text-overflow: ellipsis;
}
.prm-lobby-list {
  flex: 1 1 auto;
  min-height: 6rem;
  margin: 0;
  padding: 0;
  overflow-y: auto;
  list-style: none;
}
.prm-lobby-list li {
  display: flex;
  align-items: center;
  gap: 0.75rem;
  padding: 0.55rem 0.75rem;
  border-bottom: 1px solid rgba(255, 255, 255, 0.08);
}
.prm-lobby-list li.me {
  background: rgba(255, 158, 41, 0.14);
}
.prm-lobby-num {
  flex: 0 0 3rem;
  color: #b8bcc6;
}
.prm-lobby-name {
  flex: 1 1 auto;
  min-width: 0;
  overflow: hidden;
  font-weight: 600;
  text-overflow: ellipsis;
  white-space: nowrap;
}
.prm-lobby-tag {
  flex: 0 0 auto;
  color: #7ddc8b;
  font-size: 0.85rem;
  font-weight: 700;
  white-space: nowrap;
}
.prm-lobby-tag.wait {
  color: #ffc24a;
}
.prm-lobby-tag.off,
.prm-lobby-none {
  color: #b8bcc6;
}
.prm-lobby footer {
  display: flex;
  justify-content: flex-end;
  margin-top: 1rem;
}
</style>
