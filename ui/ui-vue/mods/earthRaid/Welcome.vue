<template>
  <!-- (7-dic) Asistente de primera vez: comprueba lo necesario y prepara piloto, copiloto y coche. Se vuelve a abrir
       desde Ajustes («Asistente de inicio»). Usa las mismas llamadas que el resto del menú (uiSetSetting, uiOnlineNick). -->
  <div class="impov wz" @keydown.esc.stop="finish">
    <section class="panel impbox wzbox">
      <header class="ttl">
        <span class="slash"></span>
        <h1>{{ t("wzTitle") }}</h1>
        <div class="grow"></div>
        <span class="dim small">{{ step + 1 }} / {{ steps.length }}</span>
        <button class="xbtn" @click="finish" :title="t('wzSkip')">✕</button>
      </header>
      <nav class="wzsteps">
        <button v-for="(k, i) in steps" :key="k" :class="{ on: i === step, done: i < step }" @click="step = i">{{ i + 1 }}. {{ t("wzS_" + k) }}</button>
      </nav>

      <div class="wzbody">
        <!-- 1. lo necesario -->
        <template v-if="cur === 'check'">
          <p>{{ t("wzHello") }}</p>
          <div class="wzrow" :class="earthOk ? 'ok' : 'bad'">
            <b>{{ earthOk ? "✓" : "✗" }} BeamNG.Earth</b>
            <span>{{ earthOk ? t("wzEarthOk") : t("wzEarthNo") }}</span>
          </div>
          <div class="wzrow" :class="onlOk ? 'ok' : (onlineOn ? 'warn' : 'off')">
            <b>{{ onlOk ? "✓" : "•" }} Earth.Raid Online</b>
            <span v-if="onlOk">{{ t("wzOnlOk") }}</span>
            <span v-else-if="onlineOn">{{ t("wzOnlNo") }}</span>
            <span v-else>{{ t("wzOnlOff") }} <button class="xbtn txt" @click="call('uiSetSetting', 'online', true)">{{ t("wzOnlTurnOn") }}</button></span>
          </div>
          <div class="wzrow" :class="s.hotwMod ? 'ok' : 'off'">
            <b>{{ s.hotwMod ? "✓" : "•" }} Hands On The Wheel</b>
            <span>{{ s.hotwMod ? t("wzHotwOk") : t("wzHotwNo") }}</span>
          </div>
        </template>

        <!-- 2. el piloto -->
        <template v-else-if="cur === 'driver'">
          <p class="dim">{{ t("wzDriverHelp") }}</p>
          <div class="frow">
            <label>{{ t("country") }}</label>
            <img v-if="set.country" :src="flag(set.country)" class="wzflag" alt="" />
            <BngDropdown class="wzcountry" :model-value="set.country || ''" :items="countryItems" :show-search="true"
                         @valueChanged="v => call('uiSetSetting', 'country', v || '')" />
          </div>
          <template v-if="onlOk">
            <div class="frow">
              <label>{{ t("onNick") }}</label>
              <input v-model="nick" maxlength="20" :placeholder="onl.nick || t('onNickPh')" @focus="typing(true)" @blur="typing(false)" @keydown.stop />
            </div>
            <div class="frow">
              <label>{{ t("onNumber") }}</label>
              <input v-model="num" maxlength="4" :placeholder="onl.number ? '#' + onl.number : t('onNumberPh')" @focus="typing(true)" @blur="typing(false)" @keydown.stop />
              <button class="xbtn txt" @click="saveDriver">{{ t("onNickSave") }}</button>
            </div>
            <p class="dim small">{{ t("onNumberHelp") }}</p>
            <p v-if="onl.msg" class="small" :class="onl.msgErr ? 'bad' : 'ok'">{{ onl.msg }}</p>
          </template>
          <p v-else class="dim small">{{ t("wzDriverOffline") }}</p>
        </template>

        <!-- 3. el copiloto -->
        <template v-else-if="cur === 'codriver'">
          <p class="dim">{{ t("wzCodriverHelp") }}</p>
          <div class="wzlist">
            <button v-for="v in voices" :key="v.id" class="wzopt" :class="{ on: v.id === set.voicepack }" @click="call('uiSetSetting', 'voicepack', v.id)">
              {{ v.name }}
            </button>
          </div>
        </template>

        <!-- 4. el coche -->
        <template v-else-if="cur === 'car'">
          <p class="dim">{{ t("wzCarHelp") }}</p>
          <div class="wzcars">
            <button v-for="c in cars" :key="c.id" class="wzcar" @click="call('uiSpawnCar', c.id)">
              <img :src="'/vehicles/sunburst2/earthraid_' + c.id + '.jpg'" alt="" />
              <span>{{ t("wzCar_" + c.id) }}</span>
            </button>
          </div>
          <p class="dim small">{{ t("wzCarStickers") }}</p>
        </template>

        <!-- 5. listo -->
        <template v-else>
          <p>{{ t("wzReady") }}</p>
          <ul class="dim">
            <li>{{ t("wzTip1") }}</li>
            <li>{{ t("wzTip2") }}</li>
            <li>{{ t("wzTip3") }}</li>
          </ul>
        </template>
      </div>

      <footer class="wzfoot">
        <button class="xbtn" @click="finish">{{ t("wzSkip") }}</button>
        <div class="grow"></div>
        <button v-if="step > 0" class="xbtn" @click="step--">‹ {{ t("wzBack") }}</button>
        <button v-if="step < steps.length - 1" class="xbtn go" @click="step++">{{ t("wzNext") }} ›</button>
        <button v-else class="xbtn go" @click="finish">{{ t("wzStart") }}</button>
      </footer>
    </section>
  </div>
</template>

<script setup>
import { ref, computed } from "vue"
import { BngDropdown } from "@/common/components/base"
import { state, call, typing, list, t, flag, COUNTRIES, countryName } from "./store.js"

const s = state
const steps = ["check", "driver", "codriver", "car", "ready"]
const step = ref(0)
const cur = computed(() => steps[step.value])
const set = computed(() => (s.value && s.value.settings) || {})
const onl = computed(() => (s.value && s.value.online) || {})
const onlineOn = computed(() => !!set.value.online)
const onlOk = computed(() => onl.value.state === "ready")
const earthOk = computed(() => !!(s.value && s.value.earth))
const voices = computed(() => list(s.value && s.value.voicepacks))
const countries = computed(() => {
  const lang = s.value && s.value.lang === "es" ? "es" : "en"
  return COUNTRIES.map(code => ({ code, name: countryName(code, lang) })).sort((a, b) => a.name.localeCompare(b.name, lang))
})
const countryItems = computed(() => [{ label: t("countryNone"), value: "" }, ...countries.value.map(c => ({ label: c.name, value: c.code }))])
const cars = [{ id: "asfalto" }, { id: "tierra" }, { id: "invierno" }, { id: "nieve" }, { id: "hielo" }]
const nick = ref("")
const num = ref("")
function saveDriver() {
  const n = nick.value.trim(), d = parseInt(String(num.value).replace(/\D/g, ""), 10)
  if (n || d > 0) call("uiOnlineNick", n, d > 0 ? d : "nil")
  nick.value = ""; num.value = ""
}
function finish() { typing(false); call("uiSetSetting", "welcomeDone", true) }
</script>

<style scoped>
/* copias de las reglas del menú (RaidMenu.vue tiene estilos locales); los colores son las variables de .er */
.impov { position: fixed; inset: 0; z-index: 70; background: rgba(0, 0, 0, 0.55); display: flex; align-items: center; justify-content: center; }
.impbox { max-height: 88vh; display: flex; flex-direction: column; padding: 0 0 14px; }
.panel { background: var(--panel, rgba(18, 19, 22, 0.88)); border-radius: 6px; box-shadow: 0 10px 40px rgba(0, 0, 0, 0.5); color: var(--ink, #f2f2f2); }
.ttl { display: flex; align-items: center; padding: 14px 18px; gap: 8px; }
.ttl h1 { margin: 0; font-size: 26px; font-style: italic; font-weight: 800; }
.slash { display: inline-block; width: 16px; height: 34px; background: var(--or, #ff6600); transform: skewX(-18deg); margin-right: 14px; flex: none; }
.xbtn { background: none; border: 0; color: var(--ink, #f2f2f2); font-size: 18px; cursor: pointer; padding: 4px 12px; border-radius: 4px; }
.xbtn:hover { color: var(--or, #ff6600); }
.xbtn.txt { font-size: 14px; border: 1px solid rgba(255, 255, 255, 0.2); }
.dim { color: var(--dim, #a7abb3); } .small { font-size: 12.5px; } .grow { flex: 1; }
.frow { display: flex; gap: 10px; align-items: center; }
.frow label { width: 150px; color: #a7abb3; font-size: 13px; }
.frow input, .frow select { flex: 1; background: rgba(0, 0, 0, 0.35); color: #f2f2f2; border: 1px solid rgba(255, 255, 255, 0.15); border-radius: 4px; padding: 5px 8px; font-size: 14px; }
.wzbox { width: min(860px, 92vw); }
.wzsteps { display: flex; gap: 6px; padding: 0 18px 8px; flex-wrap: wrap; }
.wzsteps button { background: rgba(0, 0, 0, 0.35); color: #a7abb3; border: 1px solid rgba(255, 255, 255, 0.1); border-radius: 4px; padding: 4px 10px; font-size: 13px; }
.wzsteps button.on { color: #fff; border-color: var(--bng-orange, #ff6600); }
.wzsteps button.done { color: #d9dce2; }
.wzbody { padding: 6px 20px 10px; overflow: auto; display: flex; flex-direction: column; gap: 10px; min-height: 260px; }
.wzrow { display: flex; gap: 12px; align-items: center; padding: 8px 10px; border-radius: 6px; background: rgba(40, 42, 48, 0.85); border-left: 4px solid #666; }
.wzrow b { width: 210px; flex: none; }
.wzrow.ok { border-left-color: #3aa55a; } .wzrow.bad { border-left-color: #d64545; } .wzrow.warn { border-left-color: var(--bng-orange, #ff6600); }
.wzcountry { flex: 1; }
.wzflag { height: 16px; border-radius: 2px; }
.wzlist { display: flex; flex-wrap: wrap; gap: 8px; }
.wzopt { background: rgba(40, 42, 48, 0.85); color: #f2f2f2; border: 1px solid rgba(255, 255, 255, 0.1); border-radius: 6px; padding: 8px 12px; }
.wzopt.on { border-color: var(--bng-orange, #ff6600); }
.wzcars { display: grid; grid-template-columns: repeat(auto-fill, minmax(150px, 1fr)); gap: 10px; }
.wzcar { background: rgba(40, 42, 48, 0.85); border: 1px solid rgba(255, 255, 255, 0.1); border-radius: 6px; padding: 6px; color: #f2f2f2; display: flex; flex-direction: column; gap: 4px; font-size: 13px; }
.wzcar:hover { border-color: var(--bng-orange, #ff6600); }
.wzcar img { width: 100%; border-radius: 4px; }
.wzfoot { display: flex; gap: 8px; padding: 8px 18px 0; align-items: center; }
.xbtn.go { background: var(--or, #ff6600); color: #fff; font-size: 16px; }
.xbtn.go:hover { color: #fff; filter: brightness(1.1); }
.ok { color: #6fd08c; } .bad { color: #ff7b7b; }
</style>
