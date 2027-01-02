<!-- Phoenix Race Manager: THE LOBBY. Draws what lobby.lua sends and decides nothing. -->
<template>
  <div class="prm-lobby" v-bng-on-ui-nav:tab_l,tab_r="setup ? onSections : null">
    <section class="prm-lobby-box" :class="{ wide: setup || (garage && groups.length), tall: setup }">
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

      <div v-if="doc.setup" class="prm-lobby-tabs">
        <BngButton :accent="setup ? 'secondary' : 'main'" @click="tab = 'home'">Lobby</BngButton>
        <BngButton :accent="setup ? 'main' : 'secondary'" @click="tab = 'setup'">Race setup</BngButton>
      </div>

      <Setup v-if="setup" ref="setupPage" />
      <div v-else class="prm-lobby-cols">
        <div class="prm-lobby-col">
          <div v-if="doc.result" class="prm-lobby-tabs">
            <BngButton :accent="results ? 'main' : 'secondary'" @click="results = true">{{ doc.result.title }}</BngButton>
            <BngButton :accent="results ? 'secondary' : 'main'" @click="results = false">Players ({{ players.length }})</BngButton>
          </div>
          <h2 v-else>Players ({{ players.length }})</h2>

          <template v-if="doc.result && results">
            <p v-if="doc.result.provisional" class="prm-lobby-hint">Provisional: race control may still change it.</p>
            <ol class="prm-lobby-list">
              <li v-for="(r, i) in list(doc.result.rows)" :key="i" :class="{ me: r.me }">
                <span class="prm-lobby-pos">{{ r.pos || "-" }}</span>
                <span class="prm-lobby-name" :title="r.name">
                  {{ r.number ? "#" + r.number + " " : "" }}{{ r.name }}
                  <small v-if="r.note">{{ r.note }}</small>
                </span>
                <span class="prm-lobby-time">{{ r.value }}</span>
              </li>
            </ol>
            <p v-if="doc.result.note" class="prm-lobby-hint after">{{ doc.result.note }}</p>
          </template>

          <ul v-else class="prm-lobby-list">
            <li v-for="p in players" :key="p.id" :class="{ me: p.me }">
              <span class="prm-lobby-num">{{ p.number ? "#" + p.number : "" }}</span>
              <span class="prm-lobby-name">{{ p.name }}<span v-if="p.bot" class="prm-lobby-ai" title="An AI driver">AI</span></span>
              <span class="prm-lobby-tag" :class="TONES[p.tag]">{{ p.tag }}</span>
            </li>
            <li v-if="!players.length" class="prm-lobby-none">Waiting for the server</li>
          </ul>
        </div>

        <div v-if="groups.length" class="prm-lobby-col">
          <div class="prm-lobby-list">
            <template v-for="g in groups" :key="g.title">
              <h2>{{ g.title }}</h2>
              <dl class="prm-lobby-rules">
                <template v-for="r in g.rows" :key="r.label">
                  <dt>{{ r.label }}</dt>
                  <dd>{{ r.value }}</dd>
                </template>
              </dl>
            </template>
          </div>
        </div>

        <div v-if="garage" class="prm-lobby-col">
          <h2>Garage</h2>
          <template v-if="doc.choose">
            <p class="prm-lobby-hint">
              {{ doc.choose === "list" ? "Only approved cars are allowed, and only those show." : "Any car in the game." }}
              It replaces the car you have.
            </p>
            <BngButton class="prm-lobby-choose" :disabled="!doc.canTake || !!taking" @click="call('lobbyChoose')">
              Choose a car
            </BngButton>
          </template>
          <p v-if="cars.length" class="prm-lobby-hint" :class="{ next: doc.choose }">
            {{ doc.locked && !doc.choose ? "Only these cars are allowed." : "Approved cars, ready to drive." }}
            Take replaces the car you have.
          </p>
          <ul v-if="cars.length" class="prm-lobby-list">
            <li v-for="c in cars" :key="c.index">
              <span class="prm-lobby-name" :title="c.label">{{ c.label }}</span>
              <span v-if="c.class" class="prm-lobby-class">{{ c.class }}</span>
              <BngButton :disabled="!doc.canTake || !!taking" @click="take(c)">Take</BngButton>
            </li>
          </ul>
        </div>
      </div>

      <div v-if="doc.start" class="prm-lobby-start">
        <span class="prm-lobby-you">{{ doc.start.text }}</span>
        <BngButton
          v-for="b in list(doc.start.buttons)"
          :key="b.id"
          :accent="b.minor ? 'secondary' : 'main'"
          :disabled="!!b.off || pressed"
          @click="start(b)"
        >
          {{ asking === b.id ? b.ask : b.label }}
        </BngButton>
      </div>

      <footer>
        <span class="prm-lobby-you" role="status">{{ note || doc.you }}</span>
        <BngButton v-if="doc.enterNext" @click="call('lobbyEntry', JSON.stringify('next'))">Join next race</BngButton>
        <BngButton v-if="doc.enterNow" @click="call('lobbyEntry', JSON.stringify('now'))">Join in progress</BngButton>
        <BngButton v-if="doc.queued" @click="call('lobbyEntry', JSON.stringify('cancel'))">Cancel entry</BngButton>
        <BngButton v-if="doc.join" @click="call('lobbyJoin')">Join</BngButton>
        <BngButton :accent="doc.join ? 'secondary' : 'main'" @click="call(doc.watching ? 'lobbySpectate' : 'lobbyClose')">{{ doc.watching ? "Spectate" : "Go to track" }}</BngButton>
      </footer>
    </section>
  </div>
</template>

<script setup>
import { computed, onMounted, onUnmounted, ref, watch } from "vue"
import { useBridge } from "@/bridge"
import { BngButton } from "@/common/components/base"
import { vBngOnUiNav } from "@/common/directives"
import Setup from "./Setup.vue"

const { api, events } = useBridge()

// Anything not named here is in and fine: green.
const TONES = { "NOT READY": "wait", "NO CAR": "off", WATCHING: "off", OUT: "off", DSQ: "off" }

// Lua's empty list arrives as {}.
const list = v => (Array.isArray(v) ? v : [])

const doc = ref({})
const players = computed(() => list(doc.value.players))
const cars = computed(() => list(doc.value.cars))
const garage = computed(() => cars.value.length > 0 || !!doc.value.choose)
const groups = computed(() =>
  [
    { title: "Race settings", rows: list(doc.value.rules) },
    { title: "Derby settings", rows: list(doc.value.derby) },
  ].filter(g => g.rows.length),
)

// An admin's Race setup. Logged out, the page goes back by itself.
const tab = ref("home")
const setup = computed(() => !!doc.value.setup && tab.value === "setup")
const setupPage = ref(null)
const onSections = evt => setupPage.value?.step(evt.detail.name === "tab_l" ? -1 : 1)

// The results or the players. New results turn to themselves, once.
const results = ref(false)
watch(
  () => !!doc.value.news,
  news => {
    if (news) results.value = true
  },
)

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

// An admin's buttons. One that carries a question asks it first, in its own place.
// Held for a moment after a press: a second one would call the grid again.
const asking = ref("")
const pressed = ref(false)
let askTimer = null

function start(b) {
  clearTimeout(askTimer)
  // A number typed a moment ago is for this race.
  if (setupPage.value) setupPage.value.flush()
  if (b.ask && asking.value !== b.id) {
    asking.value = b.id
    askTimer = setTimeout(() => (asking.value = ""), 5000)
    return
  }
  asking.value = ""
  pressed.value = true
  askTimer = setTimeout(() => (pressed.value = false), 1500)
  call("lobbyStart", JSON.stringify(String(b.id)))
}

function onLobby(data) {
  doc.value = data || {}
}

// Why a car did not come, or a rule did not change.
function onMsg(data) {
  if (data && data.msg) say(String(data.msg), false)
}

onMounted(() => {
  events.on("RaceManagerLobby", onLobby)
  events.on("RaceManagerEditorMsg", onMsg)
  events.on("RaceManagerLobbyNote", onMsg)
  call("lobbyReady")
})

onUnmounted(() => {
  clearTimeout(timer)
  clearTimeout(askTimer)
  events.off("RaceManagerLobby", onLobby)
  events.off("RaceManagerEditorMsg", onMsg)
  events.off("RaceManagerLobbyNote", onMsg)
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
  width: 60rem;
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
/* One height for every page of Race setup, or the box jumps with each. */
.prm-lobby-box.tall {
  height: 90vh;
  max-height: 90vh;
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
.prm-lobby-hint.after {
  margin: 0.5rem 0 0;
}
.prm-lobby-hint.next {
  margin-top: 1.25rem;
}
.prm-lobby-choose {
  flex: 0 0 auto;
  align-self: flex-start;
}
.prm-lobby-tabs {
  display: flex;
  gap: 0.5rem;
  margin: 1rem 0 0.5rem;
}
.prm-lobby-rules {
  display: grid;
  grid-template-columns: 7.5rem 1fr;
  gap: 0.45rem 1rem;
  margin: 0;
  padding-right: 0.75rem;
}
.prm-lobby-rules dt {
  color: #b8bcc6;
}
.prm-lobby-rules dd {
  margin: 0;
  font-weight: 600;
  overflow-wrap: anywhere;
}
.prm-lobby-start {
  display: flex;
  flex-wrap: wrap;
  align-items: center;
  gap: 0.75rem;
  margin-top: 1rem;
  padding: 0.75rem 1rem;
  border-radius: 0.35rem;
  background: rgba(255, 158, 41, 0.14);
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
.prm-lobby-pos {
  flex: 0 0 1.75rem;
  font-weight: 700;
}
.prm-lobby-name small {
  display: block;
  overflow: hidden;
  color: #b8bcc6;
  font-weight: 400;
  text-overflow: ellipsis;
}
.prm-lobby-ai {
  margin-left: 0.4rem;
  padding: 0 0.25rem;
  border: 1px solid rgba(159, 211, 255, 0.45);
  border-radius: 2px;
  color: #9fd3ff;
  font-size: 0.7em;
  font-weight: 700;
}
.prm-lobby-time {
  flex: 0 0 auto;
  font-variant-numeric: tabular-nums;
  white-space: nowrap;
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
