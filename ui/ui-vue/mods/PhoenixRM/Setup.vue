<!-- Phoenix Race Manager: RACE SETUP, a tab of the lobby for admins and moderators. Draws
     what lobbysetup.lua sends; the server checks every change and sends back what it is now. -->
<template>
  <div class="prm-setup">
    <nav class="prm-setup-nav">
      <BngButton v-for="s in sections" :key="s.id" :accent="section === s.id ? 'main' : 'secondary'" @click="pick(s.id)">
        {{ s.title }}
      </BngButton>
    </nav>

    <div class="prm-setup-body">
      <p v-if="doc.loop" class="prm-setup-hint">{{ doc.loop }}</p>

      <template v-if="section === 'tracks'">
        <p v-if="doc.busy" class="prm-setup-hint">{{ doc.busy }}</p>
        <template v-for="t in places" :key="t.title">
          <h2>{{ t.title }}</h2>
          <ul>
            <li v-for="p in t.list" :key="p.name" :class="{ on: p.on }">
              <span class="prm-setup-text"
                ><strong>{{ p.name }}</strong
                ><small>{{ p.detail }}</small></span
              >
              <span v-if="p.on" class="prm-setup-on">LOADED</span>
              <BngButton :accent="p.on ? 'secondary' : 'main'" :disabled="!!doc.busy" @click="call(t.call, p.name)">{{
                p.on ? "Reload" : "Load"
              }}</BngButton>
            </li>
            <li v-if="!t.list.length" class="prm-setup-hint">{{ t.none }}</li>
          </ul>
        </template>
      </template>

      <template v-else-if="section === 'sets'">
        <h2>Rulesets</h2>
        <p class="prm-setup-hint">{{ doc.running || "Every rule on these pages, kept under a name and loaded in one go." }}</p>
        <ul>
          <li v-for="name in sets" :key="name" :class="{ on: name === doc.active }">
            <span class="prm-setup-text"
              ><strong>{{ name }}</strong></span
            >
            <span v-if="name === doc.active" class="prm-setup-on">IN FORCE</span>
            <BngButton v-else :disabled="!!doc.running" @click="call('lobbySaved', 'load', name)">Load</BngButton>
          </li>
          <li :class="{ on: doc.defaults }">
            <span class="prm-setup-text"
              ><strong>Server defaults</strong><small>What the server starts with, from its config.json</small></span
            >
            <span v-if="doc.defaults" class="prm-setup-on">IN FORCE</span>
            <BngButton v-else accent="secondary" :disabled="!!doc.running" @click="call('lobbySaved', 'defaults')">Load</BngButton>
          </li>
        </ul>
        <div class="prm-setup-save">
          <BngInput v-model="name" type="text" maxlength="32" placeholder="Name for the rules now" :show-external-button="false" />
          <BngButton :disabled="!name.trim()" @click="save">{{ replacing ? "Replace it?" : taken ? "Update" : "Save" }}</BngButton>
        </div>
      </template>

      <template v-else-if="group">
        <h2>{{ group.title }}</h2>
        <p v-if="doc.running" class="prm-setup-hint">{{ doc.running }}</p>
        <ul>
          <li v-for="r in list(group.rows)" :key="r.key">
            <span class="prm-setup-text"
              ><strong>{{ r.label }}</strong
              ><small>{{ r.hint }}</small></span
            >
            <BngSwitch v-if="r.kind === 'switch'" :model-value="!!r.v" :disabled="!!r.off" @value-changed="v => set(r, v)" />
            <span v-else-if="r.kind === 'pick'" class="prm-setup-picks">
              <BngButton
                v-for="o in list(r.options)"
                :key="o.v"
                :accent="o.v === r.v ? 'main' : 'secondary'"
                :disabled="!!r.off"
                @click="o.v === r.v || set(r, o.v)"
                >{{ o.label }}</BngButton
              >
            </span>
            <span v-else class="prm-setup-number">
              <small v-if="r.word && !(r.key in draft)">{{ r.word }}</small>
              <BngInput
                type="number"
                :model-value="r.key in draft ? draft[r.key] : r.v"
                :min="r.lo"
                :max="r.hi"
                :step="r.step"
                :suffix="r.unit"
                :disabled="!!r.off"
                :show-external-button="false"
                @update:model-value="v => edit(r, v)"
                @blur="commit(r.key)"
              />
            </span>
          </li>
        </ul>
      </template>
      <p v-else class="prm-setup-hint">Asking the server for the rules</p>
    </div>
  </div>
</template>

<script setup>
import { computed, onBeforeUnmount, onMounted, reactive, ref, watch } from "vue"
import { useBridge } from "@/bridge"
import { BngButton, BngInput, BngSwitch } from "@/common/components/base"

const { api, events } = useBridge()

const list = v => (Array.isArray(v) ? v : [])

const doc = ref({})
const section = ref("tracks")
const sets = computed(() => list(doc.value.sets))
const sections = computed(() => [{ id: "tracks", title: "Tracks" }, { id: "sets", title: "Rulesets" }, ...list(doc.value.groups)])
const group = computed(() => list(doc.value.groups).find(g => g.id === section.value))
const places = computed(() => [
  { title: "Tracks on this map", list: list(doc.value.tracks), call: "lobbyTrack", none: "None saved for this map. Build one with the Track tab in the panel." },
  { title: "Derby arenas", list: list(doc.value.arenas), call: "lobbyArena", none: "None saved for this map. Build one with the Derby tab in the panel." },
])

// Text goes into a line of Lua, so nothing that is not printable, and quoted.
const lua = v => (typeof v === "string" ? JSON.stringify(v.replace(/[\u0000-\u001f\u007f]/g, "")) : String(v))
function call(name, ...args) {
  api.engineLua(`if raceManager and raceManager.${name} then raceManager.${name}(${args.map(lua).join(", ")}) end`)
}

const set = (r, v) => call("lobbyRule", r.key, v)

// A NUMBER BEING TYPED is held here, so the server's next word does not undo it, and
// sent once typing stops. Out of range is not sent: the box says so itself.
const draft = reactive({})
const waiting = {}

function row(key) {
  for (const g of list(doc.value.groups)) for (const r of list(g.rows)) if (r.key === key) return r
}

function edit(r, v) {
  draft[r.key] = v
  clearTimeout(waiting[r.key])
  waiting[r.key] = setTimeout(() => commit(r.key), 800)
}

function commit(key) {
  if (!(key in waiting)) return
  clearTimeout(waiting[key])
  delete waiting[key]
  const r = row(key)
  const v = draft[key]
  const n = v === "" || v == null ? NaN : Number(v)
  if (!r || !Number.isFinite(n) || n === r.v) delete draft[key]
  else if (n >= r.lo && n <= r.hi) set(r, n)
}

// Everything typed, now: before a race is started, or the page goes.
function flush() {
  Object.keys(waiting).forEach(commit)
}

function pick(id) {
  flush()
  section.value = id
}

function onSetup(data) {
  doc.value = data || {}
  // The server's answer to what was sent.
  Object.keys(draft).forEach(key => key in waiting || delete draft[key])
}

// Saving over a name asks first, on the button.
const name = ref("")
const replacing = ref(false)
const taken = computed(() => sets.value.find(s => s.toLowerCase() === name.value.trim().toLowerCase()))
watch(name, () => (replacing.value = false))

function save() {
  if (taken.value && !replacing.value) {
    replacing.value = true
    return
  }
  flush()
  call("lobbySaved", "save", taken.value || name.value.trim())
  name.value = ""
}

defineExpose({ flush })

onMounted(() => {
  events.on("RaceManagerLobbySetup", onSetup)
  call("lobbySetup", true)
})

onBeforeUnmount(() => {
  flush()
  events.off("RaceManagerLobbySetup", onSetup)
  call("lobbySetup", false)
})
</script>

<style scoped>
.prm-setup {
  display: flex;
  flex: 1 1 auto;
  gap: 1.5rem;
  min-height: 0;
  margin-top: 1rem;
}
.prm-setup-nav {
  display: flex;
  flex: 0 0 13rem;
  flex-direction: column;
  gap: 0.35rem;
  min-height: 0;
  overflow-y: auto;
}
.prm-setup-nav > * {
  flex: 0 0 auto;
}
.prm-setup-body {
  flex: 1 1 auto;
  min-width: 0;
  padding-right: 0.75rem;
  overflow-y: auto;
}
.prm-setup h2 {
  margin: 0 0 0.5rem;
  font-size: 1.1rem;
}
.prm-setup ul + h2 {
  margin-top: 1.5rem;
}
.prm-setup ul {
  margin: 0;
  padding: 0;
  list-style: none;
}
.prm-setup li {
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 1.5rem;
  padding: 0.55rem 0.75rem;
  border-bottom: 1px solid rgba(255, 255, 255, 0.08);
}
.prm-setup li.on {
  background: rgba(255, 158, 41, 0.14);
}
.prm-setup-text {
  display: flex;
  flex: 1 1 14rem;
  flex-direction: column;
  min-width: 0;
  overflow-wrap: anywhere;
}
.prm-setup small,
.prm-setup-hint {
  color: #b8bcc6;
  font-size: 0.9rem;
}
.prm-setup-hint {
  margin: 0 0 0.75rem;
}
.prm-setup-on {
  flex: 0 0 auto;
  color: #ff9e29;
  font-size: 0.85rem;
  font-weight: 700;
}
.prm-setup-picks {
  display: flex;
  flex: 0 1 auto;
  flex-wrap: wrap;
  justify-content: flex-end;
  gap: 0.35rem;
}
.prm-setup-number {
  display: flex;
  flex: 0 0 auto;
  align-items: center;
  gap: 0.75rem;
}
.prm-setup-number > :last-child {
  width: 12rem;
}
.prm-setup-save {
  display: flex;
  align-items: center;
  gap: 0.75rem;
  margin-top: 1rem;
}
.prm-setup-save > :first-child {
  flex: 1 1 auto;
}
</style>
