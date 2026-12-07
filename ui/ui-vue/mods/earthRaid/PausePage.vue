<template>
  <!-- Earth.Raid en el menú de pausa (Esc), con su propia pestaña como BeamNG.Earth y BeamMP: cada botón del lado
       muestra una de estas páginas en la tarjeta central; la tarjeta de la derecha es el estado del tramo -->
  <div class="erp" :class="'erp-' + page">
    <!-- tramo en marcha (tarjeta de la derecha) -->
    <template v-if="page === 'status'">
      <h3 class="erp-h"><span class="slash"></span>Earth.Raid</h3>
      <!-- rally completo: abandonar o reiniciar (desde el último TC o desde el principio) -->
      <template v-if="rallyOn">
        <div class="erp-run">
          <div class="dim small">{{ t("rallyRunning") }}</div>
          <b>{{ rallyOn.name }}</b>
          <div class="dim small" v-if="active">{{ active.title }}</div>
        </div>
        <BngButton :accent="ACCENTS.main" @click="call('uiRestartRally', true)">{{ t("restartFromTc") }}</BngButton>
        <BngButton :accent="ACCENTS.secondary" @click="call('uiRestartRally', false)">{{ t("restartRally") }}</BngButton>
        <BngButton :accent="ACCENTS.attention" @click="call('uiAbandon'); refresh()">{{ t("abandonRally") }}</BngButton>
      </template>
      <!-- tramo suelto: reiniciar o abandonar -->
      <template v-else-if="active">
        <div class="erp-run">
          <div class="dim small">{{ t("running") }}</div>
          <b>{{ active.title || active.stageId }}</b>
          <div class="dim small" v-if="activeEvent">{{ activeEvent.name }}</div>
        </div>
        <BngButton :accent="ACCENTS.main" @click="call('uiRestartStage')">{{ t("restartStage") }}</BngButton>
        <BngButton :accent="ACCENTS.attention" @click="call('uiAbandon'); refresh()">{{ t("abandonStage") }}</BngButton>
      </template>
      <p v-else class="dim">{{ t("pauseIdle") }}</p>
      <BngButton v-if="!active && !rallyOn" :accent="ACCENTS.main" @click="open()">{{ t("pauseOpen") }}</BngButton>
    </template>

    <!-- eventos -->
    <template v-else-if="page === 'events'">
      <h3 class="erp-h"><span class="slash"></span>{{ t("pauseEvents") }}</h3>
      <div v-if="!events.length" class="dim">{{ t("none") }}</div>
      <div class="erp-list">
        <button v-for="e in events" :key="e.id" class="erp-ev" @click="open(e.id)">
          <img v-if="e.logo" :src="e.logo" alt="" />
          <div v-else class="nologo">{{ (e.short || e.name || "").slice(0, 14) }}</div>
          <div class="erp-evinfo">
            <b>{{ e.name }}</b>
            <div class="dim small">{{ [e.city, e.championship, e.dates].filter(Boolean).join(" · ") }}</div>
            <div class="small">{{ e.stageCount || 0 }} {{ t("stagesShort") }} · {{ km(e.stageKm || 0) }}<template v-if="e.boxM != null"> · {{ dist(e.boxM) }}</template></div>
          </div>
        </button>
      </div>
    </template>

    <!-- importar -->
    <template v-else-if="page === 'import'">
      <h3 class="erp-h"><span class="slash"></span>{{ t("importTitle") }}</h3>
      <p class="dim">{{ t("pauseImport") }}</p>
      <BngButton :accent="ACCENTS.main" @click="openImport()">⤓ {{ t("newEvent") }}</BngButton>
    </template>

    <!-- ajustes -->
    <template v-else-if="page === 'settings'">
      <h3 class="erp-h"><span class="slash"></span>{{ t("settings") }}</h3>
      <div v-for="k in toggles" :key="k" class="erp-toggle" @click="toggle(k)">
        <span>{{ t(k) }}</span>
        <span class="tg" :class="{ on: set[k] }"><span class="knob"></span></span>
      </div>
      <div class="erp-perf">
        <span>{{ t("performance") }}</span>
        <span class="erp-chips">
          <button v-for="p in perfLevels" :key="p" class="erp-chip" :class="{ on: (set.performance || 'auto') === p }" @click="call('uiSetSetting', 'performance', p)">{{ t("perf_" + p) }}</button>
        </span>
      </div>
      <p class="dim small">{{ t("perfHelp") }}</p>
      <!-- (7-dic) el tiempo en los tramos: el del rally real o el de hoy -->
      <div class="erp-perf">
        <span>{{ t("weather") }}</span>
        <span class="erp-chips">
          <button v-for="p in ['rally', 'real']" :key="p" class="erp-chip" :class="{ on: (set.weather || 'rally') === p }" @click="call('uiSetSetting', 'weather', p)">{{ t("wx_" + p) }}</button>
        </span>
      </div>
      <p class="dim small">{{ t("wxHelp") }}</p>
      <!-- (4-dic) Earth.Raid Online: el enlace con el companion -->
      <div class="erp-toggle" @click="toggle('online')">
        <span>{{ t("online") }}</span>
        <span class="tg" :class="{ on: set.online }"><span class="knob"></span></span>
      </div>
      <div class="erp-online" v-if="set.online">
        <span class="dot" :class="'st-' + onl.state"></span>
        <span class="small">{{ t("on_" + onl.state) }}<template v-if="onl.companion"> · v{{ onl.companion }}</template></span>
        <button v-if="onl.state !== 'ready'" class="erp-chip" @click="call('uiOnlineRetry')">{{ t("onlineRetry") }}</button>
      </div>
      <p class="dim small" v-if="set.online && onl.error">{{ onl.error }}</p>
      <!-- (6-dic) país del jugador: bandera en la puerta del coche -->
      <div class="erp-nick">
        <span class="small">{{ t("country") }}</span>
        <img v-if="set.country" :src="flag(set.country)" class="erp-flag" alt="" />
        <!-- (7-dic) el desplegable del juego, con buscador: el <select> del navegador cogía otro país (un probador: «sale Bangladesh») -->
        <BngDropdown class="erp-country" :model-value="set.country || ''" :items="countryItems" :show-search="true"
                     @valueChanged="v => call('uiSetSetting', 'country', v || '')" />
      </div>
      <p class="dim small">{{ t("countryHelp") }}</p>
      <!-- (7-dic) volver a abrir el asistente de primera vez -->
      <div class="erp-nick"><button class="erp-chip" @click="call('uiSetSetting', 'welcomeDone', false); call('uiOpen')">🧭 {{ t("wzOpen") }}</button></div>
      <!-- (5-dic, F3b) clasificaciones online: el apodo (sin él no se envía nada) y borrar mis datos -->
      <template v-if="set.online && onl.state === 'ready'">
        <div class="erp-nick">
          <span class="small">{{ t("onNick") }}</span>
          <input v-model="nick" :placeholder="onl.nick || t('onNickPh')" maxlength="20" @focus="typing(true)" @blur="typing(false)" @keyup.enter="saveNick" />
          <button class="erp-chip" @click="saveNick">{{ t("onNickSave") }}</button>
        </div>
        <!-- (6-dic) dorsal ligado al apodo: vacío = el servidor da el más bajo libre -->
        <div class="erp-nick" v-if="onl.nick">
          <span class="small">{{ t("onNumber") }}</span>
          <input v-model="num" class="erp-num" :placeholder="onl.number ? '#' + onl.number : t('onNumberPh')" maxlength="4" inputmode="numeric" @focus="typing(true)" @blur="typing(false)" @keyup.enter="saveNum" />
          <button class="erp-chip" @click="saveNum">{{ t("onNickSave") }}</button>
        </div>
        <p class="dim small" v-if="onl.nick">{{ t("onNumberHelp") }}</p>
        <p class="dim small">{{ onl.nick ? t("onNickOn", { n: onl.nick }) : t("onNickHelp") }}</p>
        <p class="small" v-if="onl.msg" :class="{ red: onl.msgErr }">{{ onl.msg }}</p>
        <p class="small" v-if="onl.last">{{ lastRun }}</p>
        <button v-if="onl.nick" class="erp-chip erp-del" :class="{ armed: onl.delArm }" @click="call('uiOnlineDelete')">{{ t("onDelete") }}</button>
      </template>
      <p class="dim small">{{ t("onlineHelp") }}</p>
      <p class="dim small">{{ t("pauseMore") }}</p>
    </template>
  </div>
</template>

<script setup>
import { computed, onMounted, ref } from "vue"
import { BngButton, ACCENTS, BngDropdown } from "@/common/components/base"
import { useEvents } from "@/services/events"

import { state, call, onState, list, t, km, dist, typing, flag, COUNTRIES, countryName } from "./store.js"

const props = defineProps({ page: { type: String, default: "events" } })
useEvents().on("EarthRaidState", m => onState(m))

const s = state
const events = computed(() => list(s.value && s.value.events))
const active = computed(() => s.value && s.value.stageActive)
const rallyOn = computed(() => s.value && s.value.rallyActive)
const activeEvent = computed(() => active.value && events.value.find(e => e.id === active.value.eventId))
const set = computed(() => (s.value && s.value.settings) || {})
const toggles = computed(() => {
  const k = ["hardcore", "visualNotes", "voice", "noTraffic", "regionalTraffic", "closures", "ambience", "parkCars", "sounds", "ghost"]
  if (s.value && s.value.racingLineMod) k.push("racingLine")
  k.push("recModsAuto")
  return k
})

const onl = computed(() => (s.value && s.value.online) || { state: "off" })
const perfLevels = ["auto", "low", "medium", "high"]
const countryItems = computed(() => [{ label: t("countryNone"), value: "" }, ...countries.value.map(c => ({ label: c.name, value: c.code }))])
const countries = computed(() => {
  const lang = s.value && s.value.lang === "es" ? "es" : "en"
  return COUNTRIES.map(code => ({ code, name: countryName(code, lang) })).sort((a, b) => a.name.localeCompare(b.name, lang))
})
const nick = ref("")
function saveNick() { const n = nick.value.trim(); if (n) { call("uiOnlineNick", n); nick.value = "" } }
const num = ref("")
function saveNum() { const n = parseInt(String(num.value).replace(/\D/g, ""), 10); if (n > 0) { call("uiOnlineNick", "", n); num.value = "" } }
function clock(sec) { const m = Math.floor(sec / 60), r = (sec - m * 60).toFixed(2).padStart(5, "0"); return m + ":" + r }
const lastRun = computed(() => {
  const l = onl.value.last
  if (!l) return ""
  const head = (l.class === "stock" ? "Stock" : "Open") + " · " + clock(l.total || 0) + " · "
  if (l.queued) return head + t("onRunQueued")
  if (!l.ok) return head + t("onRunError") + (l.error ? ": " + l.error : "")
  if (l.status === "provisional" || l.status === "suspect") return head + t("onRunSuspect")
  if (l.status === "rejected") return head + t("onRunRejected")
  return head + t("onRunOk", { n: l.rank || "?" })
})
function refresh() { call("uiPeek") }
function open(id) { call("uiOpen"); if (id) call("uiSelect", id) }
function openImport() { call("uiOpen"); call("uiImportOpen", true) }
function toggle(k) { call("uiSetSetting", k, !set.value[k]) }
onMounted(refresh)
</script>

<style scoped lang="scss">
.erp { display: flex; flex-direction: column; gap: 10px; padding: 14px 16px; color: #fff; min-width: 0; }
.erp-h { display: flex; align-items: center; margin: 0 0 4px; font-size: 1.35em; font-style: italic; font-weight: 800; }
.slash { display: inline-block; width: 9px; height: 1.1em; background: #ff6600; transform: skewX(-18deg); margin-right: 10px; }
.dim { color: #a9a294; margin: 0; }
.small { font-size: 0.85em; }
.erp-run { display: flex; flex-direction: column; gap: 2px; padding: 8px 10px; border-left: 3px solid #ff6600; background: rgba(255, 255, 255, 0.05); }
.erp-list { display: flex; flex-direction: column; gap: 6px; max-height: 60vh; overflow-y: auto; }
.erp-ev {
  display: flex; align-items: center; gap: 12px; text-align: left; color: inherit; cursor: pointer;
  background: rgba(255, 255, 255, 0.04); border: 1px solid rgba(255, 255, 255, 0.08); border-radius: 6px; padding: 8px;
  &:hover, &:focus { border-color: #ff6600; background: rgba(255, 102, 0, 0.12); }
  img, .nologo { width: 120px; height: 56px; object-fit: contain; flex: 0 0 120px; }
  .nologo { display: flex; align-items: center; justify-content: center; background: #222; font-size: 0.8em; }
}
.erp-evinfo { display: flex; flex-direction: column; gap: 2px; min-width: 0; }
.erp-toggle { display: flex; justify-content: space-between; align-items: center; padding: 6px 2px; cursor: pointer; border-bottom: 1px solid rgba(255, 255, 255, 0.06); }
.erp-online { display: flex; align-items: center; gap: 8px; padding: 2px 2px 4px;
  .dot { width: 9px; height: 9px; border-radius: 50%; background: #777; flex: 0 0 9px; }
  .st-ready { background: #3fbf5f; } .st-noserver, .st-connecting { background: #e0a020; } .st-nocompanion { background: #d04040; } }
.erp-perf { display: flex; justify-content: space-between; align-items: center; padding: 6px 2px; }
.erp-chips { display: flex; gap: 4px; }
.erp-nick { display: flex; align-items: center; gap: 8px; padding: 2px;
  input { flex: 1; min-width: 0; color: #fff; background: rgba(0, 0, 0, 0.35); border: 1px solid rgba(255, 255, 255, 0.2); border-radius: 4px; padding: 3px 8px; } }
.erp-country { flex: 1; min-width: 0; }
.erp-nick select { flex: 1; min-width: 0; color: #fff; background: rgba(0, 0, 0, 0.6); border: 1px solid rgba(255, 255, 255, 0.2); border-radius: 4px; padding: 3px 6px; }
.erp-num { flex: 0 0 90px !important; }
.erp-flag { height: 14px; border-radius: 2px; }
.erp-del { align-self: flex-start; &.armed { border-color: #d04040; background: rgba(208, 64, 64, 0.25); } }
.red { color: #ff7a6a; }
.erp-chip { color: inherit; cursor: pointer; background: rgba(255, 255, 255, 0.06); border: 1px solid rgba(255, 255, 255, 0.14); border-radius: 4px; padding: 3px 10px;
  &.on { background: #ff6600; border-color: #ff6600; color: #111; font-weight: 700; } }
.tg { position: relative; width: 36px; height: 18px; border-radius: 9px; background: #555; flex: 0 0 36px;
  .knob { position: absolute; top: 2px; left: 2px; width: 14px; height: 14px; border-radius: 50%; background: #fff; transition: left 0.15s; }
  &.on { background: #ff6600; .knob { left: 20px; } } }
</style>
