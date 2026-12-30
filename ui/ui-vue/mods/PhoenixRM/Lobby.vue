<!-- Phoenix Race Manager: THE LOBBY. Draws what lobby.lua sends and decides nothing. -->
<template>
  <div class="prm-lobby">
    <section class="prm-lobby-box" :class="{ wide: cars.length }">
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

      <div class="prm-lobby-cols">
        <div class="prm-lobby-col">
          <h2>Players ({{ players.length }})</h2>
          <ul class="prm-lobby-list">
            <li v-for="p in players" :key="p.id" :class="{ me: p.me }">
              <span class="prm-lobby-num">{{ p.number ? "#" + p.number : "" }}</span>
              <span class="prm-lobby-name">{{ p.name }}</span>
              <span class="prm-lobby-tag" :class="TONES[p.tag]">{{ p.tag }}</span>
            </li>
            <li v-if="!players.length" class="prm-lobby-none">Waiting for the server</li>
          </ul>
        </div>

        <div v-if="cars.length" class="prm-lobby-col">
          <h2>Garage ({{ cars.length }})</h2>
          <p class="prm-lobby-hint">
            {{ doc.locked ? "Only these cars are allowed." : "Approved cars, ready to drive." }}
            Take replaces the car you have.
          </p>
          <ul class="prm-lobby-list">
            <li v-for="c in cars" :key="c.index">
              <span class="prm-lobby-name" :title="c.label">{{ c.label }}</span>
              <span v-if="c.class" class="prm-lobby-class">{{ c.class }}</span>
              <BngButton :disabled="!doc.canTake || !!taking" @click="take(c)">Take</BngButton>
            </li>
          </ul>
        </div>
      </div>

      <footer>
        <span class="prm-lobby-you" role="status">{{ note || doc.you }}</span>
        <BngButton v-if="doc.join" @click="call('lobbyJoin')">Join</BngButton>
        <BngButton @click="call('lobbyClose')">Go to track</BngButton>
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

// Lua's empty list arrives as {}.
const list = v => (Array.isArray(v) ? v : [])

const doc = ref({})
const players = computed(() => list(doc.value.players))
const cars = computed(() => list(doc.value.cars))

// A line over the usual one for a few seconds, and Take held while one is on its way:
// a second press would ask for a second car.
const note = ref("")
const taking = ref(false)
let timer = null

function say(text, busy) {
  clearTimeout(timer)
  note.value = text
  taking.value = busy
  timer = setTimeout(() => {
    note.value = ""
    taking.value = false
  }, 4000)
}

function call(name, arg = "") {
  api.engineLua(`if raceManager and raceManager.${name} then raceManager.${name}(${arg}) end`)
}

function take(car) {
  say(`Getting ${car.label}`, true)
  call("lobbyTake", Number(car.index))
}

function onLobby(data) {
  doc.value = data || {}
}

// Why a car did not come.
function onMsg(data) {
  if (data && data.msg) say(String(data.msg), false)
}

onMounted(() => {
  events.on("RaceManagerLobby", onLobby)
  events.on("RaceManagerEditorMsg", onMsg)
  call("lobbyReady")
})

onUnmounted(() => {
  clearTimeout(timer)
  events.off("RaceManagerLobby", onLobby)
  events.off("RaceManagerEditorMsg", onMsg)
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
  background: rgba(8, 9, 12, 0.4);
  color: #f2f2f2;
  font-family: "Overpass", "Noto Sans", sans-serif;
  /* The HUD apps beside the box, the chat above all, stay in use. */
  pointer-events: none;
}
.prm-lobby-box {
  pointer-events: auto;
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
.prm-lobby-box.wide {
  width: 72rem;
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
.prm-lobby-cols {
  display: flex;
  flex: 1 1 auto;
  gap: 1.5rem;
  min-height: 0;
}
.prm-lobby-col {
  display: flex;
  flex: 1 1 0;
  flex-direction: column;
  min-width: 0;
}
.prm-lobby-hint {
  margin: 0 0 0.5rem;
  color: #b8bcc6;
  font-size: 0.9rem;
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
.prm-lobby-class {
  flex: 0 0 auto;
  color: #ff9e29;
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
  align-items: center;
  gap: 0.75rem;
  margin-top: 1rem;
}
.prm-lobby-you {
  flex: 1 1 auto;
  min-width: 0;
}
</style>
