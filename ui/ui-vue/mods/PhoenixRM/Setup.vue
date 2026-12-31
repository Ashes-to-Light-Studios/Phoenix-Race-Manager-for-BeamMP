<!-- Phoenix Race Manager: RACE SETUP, a tab of the lobby for admins and moderators. Draws
     what lobbysetup.lua sends; the server checks every change and sends back what it is now. -->
<template>
  <div class="prm-setup">
    <nav class="prm-setup-nav">
      <span class="prm-setup-keys"><BngBinding ui-event="tab_l" controller /><BngBinding ui-event="tab_r" controller /></span>
      <BngButton v-for="s in sections" :key="s.id" :class="{ 'prm-setup-here': section === s.id }" :accent="section === s.id ? 'main' : 'secondary'" @click="pick(s.id)">
        {{ s.title }}
      </BngButton>
    </nav>

    <div ref="body" class="prm-setup-body" v-bng-on-ui-nav:focus_l,focus_r,focus_lr="onSideways">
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
        <!-- The game's own settings row: up and down pick one, left and right change it. -->
        <BngRow v-for="r in list(group.rows)" :key="r.key" class="prm-setup-row" :data-rule="r.key" :disabled="!!r.off">
          <template #label>
            <span class="prm-setup-text"
              ><strong>{{ r.label }}</strong
              ><small
                ><b v-if="r.low && Number(shown(r)) === r.lo">{{ r.low }}. </b>{{ about(r) }}</small
              ></span
            >
          </template>
          <BngSwitch v-if="r.kind === 'switch'" :model-value="!!r.v" @value-changed="v => set(r, v)" />
          <BngSelect
            v-else-if="r.kind === 'pick'"
            class="prm-setup-control"
            loop
            :options="list(r.options)"
            :config="PICK"
            :model-value="shown(r)"
            @update:model-value="v => edit(r, v)"
          />
          <BngInput
            v-else
            :ref="c => (boxes[r.key] = c)"
            class="prm-setup-control"
            type="number"
            :model-value="shown(r)"
            :min="r.lo"
            :max="r.hi"
            :step="r.step"
            :suffix="r.unit"
            :show-external-button="false"
            @update:model-value="v => edit(r, v)"
            @blur="commit(r.key)"
          >
            <!-- The same arrows as a choice has: the box's own turn into button icons with a controller. -->
            <template #spinner-down="{ changeValue }">
              <BngButton v-bng-click="{ clickCallback: changeValue, holdCallback: changeValue }" accent="text" bng-no-nav="true">
                <BngIcon :type="icons.arrowLargeLeft" />
              </BngButton>
            </template>
            <template #spinner-up="{ changeValue }">
              <BngButton v-bng-click="{ clickCallback: changeValue, holdCallback: changeValue }" accent="text" bng-no-nav="true">
                <BngIcon :type="icons.arrowLargeRight" />
              </BngButton>
            </template>
          </BngInput>
        </BngRow>
      </template>
      <p v-else class="prm-setup-hint">Asking the server for the rules</p>
    </div>
  </div>
</template>

<script setup>
import { computed, nextTick, onBeforeUnmount, onMounted, reactive, ref, watch } from "vue"
import { useBridge } from "@/bridge"
import { BngBinding, BngButton, BngIcon, BngInput, BngRow, BngSelect, BngSwitch, icons } from "@/common/components/base"
import { vBngClick, vBngOnUiNav } from "@/common/directives"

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

// A VALUE BEING CHANGED is held here, so the server's next word does not undo it, and sent
// once it rests: an option passed on the way to another is never set.
const draft = reactive({})
const waiting = {}
const shown = r => (r.key in draft ? draft[r.key] : r.v)

// What the option showing does, or the rule itself.
const PICK = { value: o => o?.v, label: o => o?.label }
const about = r => (r.kind === "pick" && list(r.options).find(o => o.v === shown(r))?.hint) || r.hint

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
  let v = draft[key]
  if (r?.kind === "number") v = v === "" || v == null ? NaN : Number(v)
  if (!r || Number.isNaN(v) || v === r.v) delete draft[key]
  // Out of range is not sent: the box says so itself.
  else if (r.kind !== "number" || (v >= r.lo && v <= r.hi)) set(r, v)
}

// Everything changed, now: before a race is started, or the page goes.
function flush() {
  Object.keys(waiting).forEach(commit)
}

// LEFT AND RIGHT ON A RULE never leave it. The game's own controls change the value and let
// the press go on, and it then moves the selection to the next button: stopped here. They
// also know no left or right for a switch, nor the stick for a choice: done here.
// The release goes on. Stopped, a press that began on another button would repeat for ever.
let stick = 0
function onSideways(evt) {
  const { name, value } = evt.detail
  const analog = name === "focus_lr"
  const now = analog ? (Math.abs(value) >= 0.5 ? Math.sign(value) : 0) : value ? (name === "focus_l" ? -1 : 1) : 0
  // The stick keeps reporting where it is: one step for each push.
  const by = analog && now === stick ? 0 : now
  if (analog) stick = now
  const at = document.activeElement?.closest?.(".prm-setup-row")
  if (!at || !now) return
  evt.stopPropagation()
  const r = row(at.dataset.rule)
  if (!r || r.off || !by) return
  if (r.kind === "switch" && !!r.v !== by > 0) set(r, by > 0)
  if (r.kind === "pick" && analog) {
    const all = list(r.options)
    if (all.length) edit(r, all[(all.findIndex(o => o.v === shown(r)) + by + all.length) % all.length].v)
  }
}

const body = ref(null)
function pick(id) {
  flush()
  section.value = id
  nextTick(() => {
    if (!body.value) return
    body.value.scrollTop = 0
    body.value.parentElement.querySelector(".prm-setup-here")?.scrollIntoView({ block: "nearest" })
  })
}

function onSetup(data) {
  doc.value = data || {}
  // The server's answer to what was sent.
  Object.keys(draft).forEach(key => key in waiting || delete draft[key])
  // Back, in a number box, returns to its clean value: what the page opened on, if not told.
  nextTick(() => Object.keys(boxes).forEach(key => key in draft || boxes[key]?.setCleanValue?.(row(key)?.v)))
}
const boxes = {}

// The shoulder buttons go through the sections: left and right change values here. The rule
// that was selected is gone then, so the first one is, or up and down would do nothing.
function step(by) {
  const all = sections.value
  pick(all[(all.findIndex(s => s.id === section.value) + by + all.length) % all.length].id)
  const first = '[tabindex="0"]:not([disabled])'
  nextTick(() => (body.value?.querySelector(first) || body.value?.parentElement.querySelector(first))?.focus())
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

defineExpose({ flush, step })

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
  /* Room for the focus frame, which else brings up a sideways scroll bar. */
  padding: 0.25rem;
  overflow: hidden auto;
}
.prm-setup-keys {
  display: flex;
  justify-content: space-between;
}
.prm-setup-nav > * {
  flex: 0 0 auto;
}
.prm-setup-body {
  flex: 1 1 auto;
  min-width: 0;
  padding: 0.25rem 0.75rem 0.25rem 0.25rem;
  overflow: hidden auto;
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
/* The game's own settings for its row: where the value starts, and the size of a switch. */
.prm-setup-row {
  --bng-row-breakpoint: calc(100% - 19rem);
  --bng-switch-toggle-size: 1.75rem;
  align-items: center;
  margin: 0 0 0.3rem;
}
.prm-setup-row small b {
  color: #ff9e29;
  font-weight: 600;
}
.prm-setup-control {
  flex: 1 1 auto;
  min-width: 0;
}
/* The box also has a second, stacked pair of arrows that shows under the mouse. */
.prm-setup-row :deep(.hover-spinner) {
  display: none;
}
.prm-setup-row :deep(input) {
  padding-right: 0;
  text-align: center;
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
