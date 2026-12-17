<template>
  <div class="er" tabindex="-1" ref="rootEl" @keydown.esc.stop="escape">
    <!-- ===================== catálogo (como "Toda la jugabilidad") ===================== -->
    <template v-if="!sel">
      <div class="browser">
        <section class="main panel">
          <header class="ttl">
            <span class="slash"></span>
            <h1>{{ t("title") }} <span v-if="filtered" class="dim">{{ t("filtered") }}</span></h1>
            <div class="grow"></div>
            <form class="find" @submit.prevent>
              <input v-model="q" type="text" maxlength="60" :placeholder="t('search')" @keydown.stop @keyup.esc.stop="clearQ"
                     @input="typed" @focus="typing(true)" @blur="typing(false)" />
            </form>
            <button class="xbtn imp" @click="call('uiImportOpen', true)" :title="t('importTitle')">⤓ {{ t("import") }}</button>
            <button v-if="onlineOn" class="xbtn imp" @click="openOnline" :title="t('onlTitle')">🌐 {{ t("onlBtn") }}</button>
            <button class="xbtn" @click="call('uiReload')" :title="t('reload')">↻</button>
            <button class="xbtn" @click="call('uiStickerEditor')" :title="t('stickersTitle')">🏷 {{ t("stickers") }}</button>
            <button class="xbtn" @click="repOpen" :title="t('bugReportTitle')">🐞 {{ t("bugReport") }}</button>
            <button class="xbtn" @click="close" :title="t('close')">✕</button>
          </header>

          <div class="filters">
            <div class="fgroup">
              <span class="flabel">{{ t("radius") }}</span>
              <button v-for="r in radii" :key="r" class="chip" :class="{ on: radiusKm === r }" @click="call('uiSetSetting', 'radiusKm', r)">{{ r }} km</button>
              <button class="chip" :class="{ on: f.near === '1' }" @click="setF('near', f.near === '1' ? '' : '1')">📍 {{ t("onlyNear") }}</button>
            </div>
            <div class="fgroup">
              <span class="flabel">{{ t("country") }}</span>
              <button class="chip" :class="{ on: !f.country }" @click="setF('country', '')">{{ t("all") }}</button>
              <button v-for="c in facets.country" :key="c" class="chip" :class="{ on: f.country === c }" @click="setF('country', c)">
                <img :src="flag(c)" class="flag" alt="" />{{ c.toUpperCase() }}
              </button>
            </div>
            <div class="fgroup">
              <span class="flabel">{{ t("type") }}</span>
              <button class="chip" :class="{ on: !f.type }" @click="setF('type', '')">{{ t("all") }}</button>
              <button v-for="c in facets.type" :key="c" class="chip" :class="{ on: f.type === c }" @click="setF('type', c)">{{ t(c) }}</button>
            </div>
            <div class="fgroup" v-if="facets.category.length">
              <span class="flabel">{{ t("category") }}</span>
              <button class="chip" :class="{ on: !f.category }" @click="setF('category', '')">{{ t("all") }}</button>
              <button v-for="c in facets.category" :key="c" class="chip" :class="{ on: f.category === c }" @click="setF('category', c)">{{ c }}</button>
            </div>
            <div class="fgroup">
              <span class="flabel">{{ t("surface") }}</span>
              <button class="chip" :class="{ on: !f.surface }" @click="setF('surface', '')">{{ t("all") }}</button>
              <button v-for="c in facets.surface" :key="c" class="chip" :class="{ on: f.surface === c }" @click="setF('surface', c)">{{ t(c) }}</button>
            </div>
            <div class="fgroup">
              <span class="flabel">{{ t("status") }}</span>
              <button class="chip" :class="{ on: !f.status }" @click="setF('status', '')">{{ t("all") }}</button>
              <button v-for="c in facets.status" :key="c" class="chip" :class="{ on: f.status === c }" @click="setF('status', c)">{{ t(c) }}</button>
            </div>
          </div>

          <div class="scroll">
            <div v-if="s && !s.earth" class="notice">{{ s.reason }}</div>
            <!-- (7-dic) reto semanal (Earth.Raid Online) -->
            <div v-if="chal.eventId" class="chal">
              <div class="chalhead">
                <span class="slash small"></span>
                <b>🏆 {{ t("chalTitle") }}</b>
                <span class="dim small">&nbsp;· {{ chalLeft }}</span>
                <div class="grow"></div>
                <button v-if="chal.installed && !anyActive" class="xbtn imp chalgo" @click="call('uiPlay', chal.eventId, chal.stageId)">▶ {{ t("chalRun") }}</button>
                <button class="xbtn imp" @click="open(chal.eventId)">{{ t("chalSheet") }}</button>
              </div>
              <div class="chalbody">
                <div class="chalst">
                  <div class="chalname">{{ chal.title }}</div>
                  <div class="dim small">{{ chal.eventName }}<span v-if="chal.km"> · {{ chal.km.toFixed(1) }} km</span> · {{ chal.class === "stock" ? "Stock" : "Open" }}</div>
                  <div v-if="!chal.installed" class="small bad">{{ t("chalMissing") }}</div>
                </div>
                <div class="chalrows">
                  <div v-if="!chal.rows.length" class="dim small">{{ t("chalEmpty") }}</div>
                  <div v-for="r in chal.rows" :key="r.nick" class="chalrow" :class="{ me: r.me }">
                    <span class="chalrank">{{ r.rank || "–" }}</span>
                    <img v-if="r.country" :src="flag(r.country)" class="flag" alt="" /><span v-if="r.number" class="brd-num">{{ r.number }}</span>
                    <span class="grow">{{ r.nick }}</span><b>{{ clock(r.total) }}</b>
                  </div>
                  <div v-if="chal.me && !chal.rows.some(r => r.me)" class="chalrow me">
                    <span class="chalrank">{{ chal.me.rank || "–" }}</span><span class="grow">{{ t("chalYou") }}</span><b>{{ clock(chal.me.total) }}</b>
                  </div>
                  <div class="dim small">{{ t("chalPlayers", { n: chal.players }) }}</div>
                </div>
              </div>
            </div>
            <template v-for="g in groups" :key="g.key">
              <h2 class="sect"><span class="slash small"></span>{{ t(g.key) }}<span v-if="g.key === 'near'" class="dim small sectx">&nbsp;· {{ radiusKm }} km</span></h2>
              <div class="grid">
                <button v-for="e in g.items" :key="e.id" class="card" :class="{ on: focus && focus.id === e.id }"
                        @click="focusId = e.id" @dblclick="open(e.id)">
                  <div class="thumb">
                    <img v-if="e.logo" :src="e.logo" class="logo" alt="" />
                    <div v-else class="nologo">{{ e.short || e.name }}</div>
                    <span v-if="e.status === 'live'" class="badge live">{{ t("live") }}</span>
                    <span v-if="s.proposalId === e.id" class="badge here">{{ t("here") }}</span>
                  </div>
                  <div class="cap">
                    <img v-if="e.country" :src="flag(e.country)" class="flag" alt="" />
                    <span class="cname">{{ e.short || e.name }}</span>
                    <span v-if="e.boxM != null && e.near" class="cyear">{{ e.boxM > 0 ? dist(e.boxM) : '📍' }}</span>
                    <span v-else class="cyear">{{ e.custom ? t("custom") : (e.dates || '').slice(0, 4) }}</span>
                  </div>
                </button>
              </div>
            </template>
            <div v-if="s && !events.length" class="empty"><b>{{ t("none") }}</b><div class="dim">{{ t("noneHint") }}</div></div>
            <div v-if="s" class="dim small foot">{{ t("noneHint2", { dir: s.importDir, packs: list(s.packDirs).join(' · ') }) }}</div>
          </div>
        </section>

        <!-- panel derecho de detalle -->
        <aside class="side panel" v-if="focus">
          <h3 class="side-title">{{ focus.name }}</h3>
          <div class="side-scroll">
          <div class="side-img">
            <img v-if="focus.logo" :src="focus.logo" alt="" />
            <div v-else class="nologo big">{{ focus.short || focus.name }}</div>
          </div>
          <div class="tags">
            <span class="tagx"><img v-if="focus.country" :src="flag(focus.country)" class="flag" alt="" />{{ focus.city || focus.country }}</span>
            <span class="tagx">{{ t(focus.type) }}</span>
            <span class="tagx" v-for="c in list(focus.categories)" :key="c">{{ c }}</span>
            <span class="tagx" v-if="focus.source && !focus.custom">{{ t("official") }}</span>
          </div>
          <p class="desc">{{ focus.description }}</p>
          <ul class="info">
            <li><span class="ico">ⓘ</span><div><small>{{ t("challenge") }}:</small><b>{{ t(focus.type) }} · {{ t(focus.surface) }}</b></div></li>
            <li v-if="focus.championship"><span class="ico">🏆</span><div><small>{{ t("championship") }}:</small><b>{{ focus.championship }}</b></div></li>
            <li v-if="focus.organizer"><span class="ico">👤</span><div><small>{{ t("organizer") }}:</small><b>{{ focus.organizer }}</b></div></li>
            <li><span class="ico">📅</span><div><small>{{ t("dates") }}:</small><b>{{ dates(focus.dates) }}</b></div></li>
            <li><span class="ico">⛰</span><div><small>{{ t("place") }}:</small><b>{{ [focus.city, focus.region].filter(Boolean).join(', ') }}</b></div></li>
            <li><span class="ico">🏁</span><div><small>{{ t("stagesInfo") }}:</small><b>{{ focus.stageCount }} · {{ km(focus.stageKm) }}</b></div></li>
            <li v-if="focus.boxM != null"><span class="ico">📍</span><div><b>{{ focus.boxM > 0 ? t("away", { d: dist(focus.boxM) }) : t("here") }}</b></div></li>
          </ul>
          </div>
          <!-- (26-nov) fijo abajo: el texto se desplaza por encima, no hace falta bajar para abrir el rally -->
          <button class="go-btn side-go" @click="open(focus.id)">▶ {{ t("openRally") }}</button>
        </aside>
      </div>
    </template>

    <!-- ===================== ficha del rally (como la del modo rally del juego) ===================== -->
    <template v-else>
      <div class="rally">
        <div class="rcol panel">
          <header class="rhead">
            <span class="slash big"></span>
            <div class="rtitle">
              <h1>{{ sel.name }}</h1>
              <div class="rsub"><img v-if="sel.country" :src="flag(sel.country)" class="flag" alt="" />{{ [sel.city, dates(sel.dates), sel.championship].filter(Boolean).join(' · ') }}</div>
            </div>
            <img v-if="sel.logo" :src="sel.logo" class="rlogo" alt="" />
          </header>
          <nav class="tabs">
            <button class="navarrow" @click="back">‹</button>
            <button class="tab" :class="{ on: tab === 'info' }" @click="tab = 'info'" :title="t('summary')">ⓘ</button>
            <button class="tab" :class="{ on: tab === 'ratings' }" @click="tab = 'ratings'" :title="t('ratings')">▮▮▮</button>
            <div class="grow"></div>
            <button class="xbtn" @click="close" :title="t('close')">✕</button>
          </nav>

          <div class="rbody" v-if="tab === 'info'">
            <div class="col">
              <h2 class="sect"><span class="slash small"></span>{{ t("summary") }}</h2>
              <p class="desc">{{ sel.description }}</p>
              <ul class="bul">
                <li>{{ t("stageDist", { d: km(sel.stageKm) }) }}</li>
                <li>{{ t("liaisonDist", { d: km(sel.liaisonKm) }) }}</li>
                <li v-if="sel.totalKm">{{ t("totalDist", { d: km(sel.totalKm) }) }}</li>
                <li v-if="sel.rallyKm">{{ t("rallyDist", { d: km(sel.rallyKm), s: km(sel.rallyStageKm), l: km(sel.rallyLiaisonKm) }) }}</li>
              </ul>
              <ul class="bul stages-bul">
                <li v-for="st in stages" :key="st.id"><b>{{ plate(st) }} {{ st.title }}</b> — {{ km(st.km) }} · {{ t(st.surface) }} 100%<span v-if="st.construction" class="works"> · 🚧 {{ t("works") }}</span></li>
              </ul>
              <h2 class="sect"><span class="slash small"></span>{{ t("rules") }}</h2>
              <ul class="bul">
                <li v-for="k in (mode === 'rally' ? ['ruleR1','ruleR2','ruleR3','ruleR4','rule2','rule3','rule4','rule5'] : ['rule1','rule2','rule3','rule4','rule5','rule6'])" :key="k">{{ t(k) }}</li>
              </ul>
              <p class="dim small">{{ t("source") }}: {{ sel.source }}
                <a v-if="sel.link" class="ilink" @click="call('uiOpenLink', sel.link)">{{ sel.link }}</a></p>
            </div>
            <div class="col mapcol">
              <h2 class="sect"><span class="slash small"></span>{{ t("map") }}</h2>
              <div class="mapbox">
                <StageMap :stages="stages" :liaisons="list(sel.liaisons)" :pick-id="mapPick" :run-id="runningId" :plate="plate" :lang="s.lang" :mode="mode" :from-run="fromRun" @pick="id => { mode = 'stage'; pickId = id }" />
              </div>
              <p class="dim small maphelp">{{ t("mapHelp") }}</p>
              <!-- (5-dic) el mapa 3D de BeamNG.Earth en la zona del rally -->
              <button v-if="s.earthMap3d" class="chip earthmap" :disabled="anyActive" :title="anyActive ? t('earthMapBusy') : ''" @click="call('uiEarthMap', sel.id)">🌍 {{ t("earthMap") }}</button>
            </div>
          </div>

          <div class="rbody one" v-else>
            <div class="col wide">
              <h2 class="sect"><span class="slash small"></span>{{ t("ratings") }}</h2>
              <table class="rtable">
                <thead><tr><th></th><th>{{ t("tries") }}</th><th>{{ t("best") }}</th><th>{{ t("last") }}</th></tr></thead>
                <tbody>
                  <tr v-if="sel.rallyRuns">
                    <td><b>{{ t("rallyBest") }}</b></td><td class="mono">{{ sel.rallyRuns }}</td>
                    <td class="mono gold">{{ clock(sel.rallyBest) }}</td><td></td>
                  </tr>
                  <tr v-for="st in stages" :key="st.id">
                    <td><b>{{ plate(st) }}</b> {{ st.title }}</td>
                    <td class="mono">{{ st.tries || 0 }}</td>
                    <td class="mono gold">{{ clock(st.best) }}</td>
                    <td class="mono small">{{ list(st.attempts).slice(0, 3).map(a => clock(a.total) + (a.penalty ? ' (+' + a.penalty + 's)' : '')).join('  ·  ') || '—' }}</td>
                  </tr>
                </tbody>
              </table>
              <!-- (5-dic, F3c) clasificación online del tramo: Stock (coches de rally del juego sin tocar) / Open -->
              <template v-if="onlineOn">
                <h2 class="sect"><span class="slash small"></span>{{ t("brdTitle") }}</h2>
                <div class="chips-row">
                  <BngDropdown class="brd-sel" v-model="brd.stage" :items="brdOptions.map(o => ({ label: o.label, value: o.id }))" @valueChanged="brdLoad" />
                  <button class="chip" :class="{ on: brd.cls === 'stock' }" @click="brd.cls = 'stock'; brdLoad()">Stock</button>
                  <button class="chip" :class="{ on: brd.cls === 'open' }" @click="brd.cls = 'open'; brdLoad()">Open</button>
                  <BngDropdown v-if="brd.cls === 'open' && brdCars.length > 1" class="brd-sel" v-model="brd.car"
                               :items="[{ label: t('brdAllCars'), value: '' }, ...brdCars.map(c => ({ label: c[1], value: c[0] }))]" />
                  <button class="chip" @click="brdLoad" :title="t('brdRefresh')">↻</button>
                </div>
                <p class="dim small">{{ brd.cls === 'stock' ? t("brdStockHelp") : t("brdOpenHelp") }}</p>
                <p class="small" v-if="onlState !== 'ready'">{{ t("onlineHelp") }}</p>
                <p class="small red" v-else-if="brd.error">⚠ {{ brd.error }}</p>
                <p class="small" v-else-if="!brd.busy && brdRows.length === 0">{{ t("brdEmpty") }}</p>
                <p class="small" v-if="brdMe">{{ brdMe.rank ? t("brdYou", { n: brdMe.rank }) : t("brdYouProv") }}</p>
                <table class="rtable" v-if="brdRows.length">
                  <thead><tr><th>#</th><th>{{ t("brdDriver") }}</th><th>{{ t("brdTime") }}</th><th>{{ t("brdPen") }}</th><th>{{ t("brdCar") }}</th></tr></thead>
                  <tbody>
                    <tr v-for="r in brdRows" :key="r.nick" :class="{ me: r.me, prov: r.provisional }">
                      <td class="mono">{{ r.rank || '—' }}</td>
                      <td><img v-if="r.country" :src="flag(r.country)" class="flag" alt="" /><span v-if="r.number" class="brd-num">{{ r.number }}</span><b>{{ r.nick }}</b><span v-if="r.hardcore" class="dim small" :title="t('hardcore')"> · HC</span><span v-if="r.provisional" class="dim small" :title="t('brdProvTip')"> · ⏳ {{ t("brdProv") }}</span></td>
                      <td class="mono gold">{{ clock(r.total) }}</td>
                      <td class="mono small">{{ r.penalty ? '+' + r.penalty + 's' : '—' }}</td>
                      <td class="small">{{ r.vehicleName || r.vehicle }}</td>
                    </tr>
                  </tbody>
                </table>
              </template>
            </div>
          </div>
          <!-- con un tramo en marcha, en el sitio de Iniciar está Cancelar (no se puede iniciar otro a la vez) -->
          <div v-if="mode === 'stage' && anyActive" class="go-row bottom">
            <button class="go-btn" @click="call('uiRestartStage')">{{ t("restartStage") }}</button>
            <button class="go-btn danger" @click="call('uiAbandon')">{{ t("abandonStage") }}<template v-if="!isRunning(pick)"> · {{ activeLabel }}</template></button>
          </div>
          <!-- (7-dic) en la ficha de otro rally con algo montado: no se carga otro encima, primero se abandona -->
          <div v-else-if="mode !== 'stage' && anyActive && !rallyHere" class="go-row bottom">
            <button class="go-btn danger" @click="call('uiAbandon')">{{ t("abandonStage") }}<template v-if="activeLabel"> · {{ activeLabel }}</template></button>
          </div>
          <button v-else-if="mode === 'stage'" class="go-btn bottom" :disabled="!pick || !s.pos" @click="startPick">{{ t("start") }}</button>
          <button v-else class="go-btn bottom" :disabled="!s.pos || !itinerary.length || rallyHere || anyActive" @click="startRally">{{ rallyHere ? t("rallyRunning", { l: s.rallyActive.label || '' }) : t("startRally") }}</button>
          <!-- (9-dic) por qué Iniciar está en gris: antes no se decía nada -->
          <div v-if="!s.pos && !anyActive" class="wait-why">{{ waitText }}</div>
        </div>

        <!-- tramos del rally -->
        <div class="scol panel">
          <div class="modes">
            <button :class="{ on: mode === 'stage' }" @click="mode = 'stage'">{{ t("modeStage") }}</button>
            <button :class="{ on: mode === 'rally' }" :disabled="!itinerary.length" @click="mode = 'rally'">{{ t("modeRally") }}</button>
          </div>
          <template v-if="mode === 'rally'">
            <h2 class="sect"><span class="slash small"></span>{{ t("itinerary") }}</h2>
            <div class="smeta">{{ t("startFrom") }}: <b>{{ fromRun ? 'SS' + fromRun : t("fromStart") }}</b></div>
            <div class="slist">
              <button v-for="it in itinerary" :key="it.label" class="stage itin" :class="{ on: fromRun ? it.run === fromRun : it === itinerary[0], dimmed: fromRun && it.run && it.run < fromRun }"
                      :disabled="it.final" @click="fromRun = (it.run && it.run !== firstRun) ? it.run : null">
                <span class="plate tc">{{ it.label }}</span>
                <div class="sinfo">
                  <div class="sname">{{ it.final ? t("service") || it.title : it.title }}<span v-if="it.run" class="plate">SS{{ it.run }}</span></div>
                  <div class="smeta">{{ t("liaison") }} {{ km(it.liaisonKm) }} · {{ it.minutes }} min<template v-if="!it.real"> · {{ t("gpsOnly") }}</template></div>
                </div>
              </button>
            </div>
            <div class="sactions" v-if="rallyHere">
              <button class="btn" @click="call('uiSkipLiaison')">{{ t("skipLiaison") }}</button>
              <button class="btn danger" @click="call('uiAbandon')">{{ t("abandon") }}</button>
            </div>
          </template>
          <template v-else>
          <h2 class="sect"><span class="slash small"></span>{{ t("pickStage") }}</h2>
          <div class="slist">
            <button v-for="st in stages" :key="st.id" class="stage" :class="{ on: pick && pick.id === st.id, run: isRunning(st) }" @click="pickId = st.id">
              <div class="sart"><RouteArt :outline="st.outline" :tone="st.kind === 'ss' ? 'red' : 'blue'" /></div>
              <div class="sinfo">
                <div class="sname"><span class="plate">{{ plate(st) }}</span>{{ st.title }}</div>
                <div class="smeta works" v-if="st.construction" :title="st.construction">🚧 {{ t("works") }}</div>
                <div class="smeta">{{ km(st.km) }} · {{ t(st.surface) }}<template v-if="st.road"> · {{ st.road }}</template></div>
                <div class="smeta" v-if="st.distM != null">{{ t("startIn", { d: dist(st.distM) }) }}</div>
                <div class="smeta gold" v-if="st.best">{{ t("best") }}: {{ clock(st.best) }}</div>
              </div>
            </button>
          </div>
          <div class="modes" v-if="pick && pick.hasReverse && !anyActive">
            <button :class="{ on: !reverse }" @click="reverse = false">→ {{ t("dirNormal") }}</button>
            <button :class="{ on: reverse }" @click="reverse = true">← {{ t("dirReverse") }}</button>
          </div>
          <div class="sactions" v-if="pick && !anyActive">
            <button class="btn" :disabled="!s.pos" @click="call('uiGo', sel.id, pick.id, 'gps', reverse)">{{ t("gps") }}</button>
          </div>
          </template>
        </div>
      </div>
    </template>

    <!-- ===================== importar una ruta (KMZ, KML, GPX, GeoJSON, OSM) ===================== -->
    <!-- (7-dic) informe de fallo: descripción + enviar al servidor (prioridad automática) o solo copiar -->
    <div v-if="rep.open" class="impov" @keydown.esc.stop="rep.open = false">
      <section class="panel impbox repbox">
        <header class="ttl">
          <span class="slash"></span><h1>🐞 {{ t("repTitle") }}</h1><div class="grow"></div>
          <button class="xbtn" @click="rep.open = false">✕</button>
        </header>
        <div class="imphelp">
          <p class="dim small">{{ t("repHelp") }}</p>
          <textarea v-model="rep.text" rows="5" maxlength="4000" class="reptext" :placeholder="t('repPh')"
                    @keydown.stop @focus="typing(true)" @blur="typing(false)"></textarea>
          <p v-if="rep.msg" class="small" :class="rep.err ? 'bad' : 'ok'">{{ rep.msg }}</p>
          <div class="frow">
            <div class="grow"></div>
            <button class="xbtn imp" :disabled="rep.busy" @click="repSend(false)">📋 {{ t("repCopy") }}</button>
            <button v-if="onlState === 'ready'" class="xbtn imp chalgo" :disabled="rep.busy || !rep.text.trim()" @click="repSend(true)">📨 {{ t("repSend") }}</button>
          </div>
          <p v-if="onlState !== 'ready'" class="dim small">{{ t("repOffline") }}</p>
        </div>
      </section>
    </div>
    <!-- (7-dic) asistente de primera vez -->
    <Welcome v-if="s && s.settings && s.settings.welcomeDone === false && !s.stageActive && !s.rallyActive" />
    <div v-if="s && s.importOpen" class="impov" @keydown.esc.stop="call('uiImportOpen', false)">
      <section class="panel impbox">
        <header class="ttl">
          <span class="slash"></span>
          <h1>{{ t("importTitle") }}</h1>
          <div class="grow"></div>
          <button class="xbtn" @click="call('uiImportFolder')">📁 {{ t("openFolder") }}</button>
          <button class="xbtn" @click="call('uiImportRun', '')">↻ {{ t("importAll") }}</button>
          <button class="xbtn" @click="call('uiImportOpen', false)">✕</button>
        </header>
        <div class="imphelp dim small">
          <p>{{ t("importHelp1", { dir: s.importDir }) }}</p>
          <p>{{ t("importHelp2") }}</p>
        </div>
        <div class="newimp">
          <div class="set-label">{{ t("newEvent") }}</div>
          <div class="frow"><label>{{ t("m_name") }}</label>
            <input v-model="up.name" type="text" :placeholder="t('ph_name')" @keydown.stop @focus="typing(true)" @blur="typing(false)" /></div>
          <div class="frow"><label>{{ t("upRoute") }}</label>
            <input type="file" multiple accept=".kmz,.kml,.gpx,.geojson,.osm" @change="e => (up.routes = Array.from(e.target.files || []))" /></div>
          <div class="frow"><label>{{ t("upLogo") }}</label>
            <input type="file" accept=".png,.jpg,.jpeg,.webp" @change="e => (up.logo = (e.target.files || [])[0] || null)" /></div>
          <div class="frow"><label>{{ t("surface") }}</label>
            <BngDropdown v-model="up.surface" :items="[{ label: t('surfAuto'), value: '' }, ...['asphalt', 'gravel', 'snow', 'mixed'].map(o => ({ label: t(o), value: o }))]" /></div>
          <div class="frow"><label>{{ t("m_description") }}</label>
            <textarea v-model="up.description" rows="2" @keydown.stop @focus="typing(true)" @blur="typing(false)"></textarea></div>
          <div class="frow"><label>{{ t("m_link") }}</label>
            <input v-model="up.link" type="text" :placeholder="t('ph_link')" @keydown.stop @focus="typing(true)" @blur="typing(false)" /></div>
          <div class="frow btns">
            <button class="btn" :disabled="up.busy || !up.name || !up.routes.length" @click="startUpload">⤓ {{ t("upGo") }}</button>
            <span class="dim small">{{ up.msg }}</span>
          </div>
        </div>
        <div v-if="!imports.length" class="empty"><b>{{ t("importNone") }}</b></div>
        <div class="implist">
          <div v-for="i in imports" :key="i.key" class="impitem" :class="{ on: impKey === i.key }">
            <div class="imphead" @click="pickImport(i)">
              <img v-if="i.logo" :src="i.logo" class="implogo" alt="" />
              <div v-else class="implogo nologo">{{ (i.name || i.key).slice(0, 18) }}</div>
              <div class="grow">
                <b>{{ i.name || i.key }}</b>
                <div class="dim small">{{ list(i.files).join(" · ") }}<template v-if="!i.hasLogo"> · {{ t("noLogo") }}</template></div>
                <div class="small" v-if="i.status !== 'error'">{{ i.stageCount }} {{ t("stagesShort") }} · {{ km(i.stageKm) }} · {{ t("liaison") }} {{ km(i.liaisonKm) }}</div>
                <div class="small red" v-else>{{ i.error }}</div>
              </div>
              <span class="tagx" :class="i.status">{{ t("imp_" + i.status) }}</span>
            </div>
            <div v-if="impKey === i.key" class="impform">
              <div class="frow" v-for="k in metaKeys" :key="k">
                <label>{{ t("m_" + k) }}</label>
                <BngDropdown v-if="k === 'type'" v-model="form[k]" :items="['rally', 'raid', 'hillclimb', 'custom'].map(o => ({ label: t(o), value: o }))" />
                <BngDropdown v-else-if="k === 'surface'" v-model="form[k]" :items="['asphalt', 'gravel', 'snow', 'mixed'].map(o => ({ label: t(o), value: o }))" />
                <textarea v-else-if="k === 'description'" v-model="form[k]" rows="3" @keydown.stop @focus="typing(true)" @blur="typing(false)"></textarea>
                <input v-else v-model="form[k]" type="text" :placeholder="t('ph_' + k)" @keydown.stop @focus="typing(true)" @blur="typing(false)" />
              </div>
              <div class="dim small" v-if="list(i.warnings).length">⚠ {{ list(i.warnings).join(" · ") }}</div>
              <div class="dim small">{{ t("autoFilled") }}</div>
              <div class="impstages small">
                <span v-for="st in list(i.stages)" :key="st.id">{{ st.id.toUpperCase() }} {{ st.title }} ({{ km(st.km) }})</span>
              </div>
              <div class="frow btns">
                <button class="btn" @click="saveMeta(i)">{{ t("saveImport") }}</button>
                <button class="btn ghost" @click="call('uiImportRun', i.key)">↻ {{ t("reimport") }}</button>
                <button v-if="i.status !== 'error'" class="btn ghost" @click="openImported(i)">{{ t("seeEvent") }} ›</button>
              </div>
            </div>
          </div>
        </div>
      </section>
    </div>
    <!-- ===================== (F2b, 4-dic) Earth.Raid Online: rallies del servidor ===================== -->
    <div v-if="onl.open" class="impov" @keydown.esc.stop="onl.open = false">
      <section class="panel impbox">
        <header class="ttl">
          <span class="slash"></span>
          <h1>{{ t("onlTitle") }}</h1>
          <span class="dim small">{{ t("on_" + onlState) }}</span>
          <div class="grow"></div>
          <form class="find" @submit.prevent="onlSearch(0)">
            <input v-model="onl.q" type="text" maxlength="60" :placeholder="t('search')" @keydown.stop @keyup.esc.stop="onl.open = false"
                   @input="onlTyped" @focus="typing(true)" @blur="typing(false)" />
          </form>
          <button class="xbtn" @click="onlSearch(0)" :title="t('reload')">↻</button>
          <button class="xbtn" @click="onl.open = false">✕</button>
        </header>
        <div class="filters">
          <div class="fgroup">
            <button class="chip" :class="{ on: onl.mode === 'search' }" @click="onl.mode = 'search'; onlSearch(0)">{{ t("all") }}</button>
            <button class="chip" :class="{ on: onl.mode === 'near' }" @click="onl.mode = 'near'; onlSearch(0)">📍 {{ t("onlNear") }}</button>
            <button class="chip" :class="{ on: onl.playable }" @click="onl.playable = !onl.playable; onlSearch(0)">▶ {{ t("onlPlayable") }}</button>
            <button class="chip" :class="{ on: onl.mine }" @click="onl.mine = !onl.mine">✓ {{ t("onlMine") }}</button>
          </div>
          <div class="fgroup" v-for="k in ['country', 'year', 'surface', 'type']" :key="k" v-show="onl.mode === 'search' && list(onl.facets[k]).length">
            <span class="flabel">{{ t(k === 'year' ? 'onlYear' : k) }}</span>
            <button class="chip" :class="{ on: !onl.f[k] }" @click="onlSetF(k, '')">{{ t("all") }}</button>
            <button v-for="fv in list(onl.facets[k])" :key="fv[0]" class="chip" :class="{ on: String(onl.f[k]) === String(fv[0]) }" @click="onlSetF(k, fv[0])">
              <img v-if="k === 'country'" :src="flag(fv[0])" class="flag" alt="" />{{ k === 'country' ? String(fv[0]).toUpperCase() : (k === 'year' ? fv[0] : t(fv[0])) }}<span class="dim">&nbsp;{{ fv[1] }}</span>
            </button>
          </div>
        </div>
        <div class="imphelp dim small" v-if="onlState !== 'ready'"><p>{{ t("onlineHelp") }}</p></div>
        <div class="imphelp small" v-if="onl.msg"><p :class="{ red: onl.err }">{{ onl.msg }}</p></div>
        <div v-if="!onl.busy && onlShown.length === 0" class="empty"><b>{{ t("onlNone") }}</b></div>
        <div class="implist">
          <div v-for="r in onlShown" :key="r.id" class="impitem">
            <div class="imphead">
              <img v-if="localLogo(r.id)" :src="localLogo(r.id)" class="implogo" alt="" />
              <div v-else class="implogo nologo">{{ (r.short || r.name || r.id).slice(0, 24) }}</div>
              <div class="grow">
                <b><img v-if="r.country" :src="flag(r.country)" class="flag" alt="" />{{ r.name || r.id }}</b>
                <div class="dim small">{{ [r.city, r.region, dates(r.dates), r.championship].filter(Boolean).join(" · ") }}</div>
                <div class="small">{{ t(r.type || 'rally') }} · {{ t(r.surface || 'asphalt') }}<template v-if="r.stageCount"> · {{ r.stageCount }} {{ t("stagesShort") }}</template><template v-if="r.stageKm"> · {{ km(r.stageKm) }}</template><template v-if="r.edgeKm != null"> · 📍 {{ r.edgeKm > 0 ? r.edgeKm + ' km' : t('here') }}</template></div>
              </div>
              <template v-if="r.local === 'mod'"><span class="tagx">{{ t("onlInMod") }}</span><button class="btn ghost" @click="onlOpen(r.id)">{{ t("seeEvent") }} ›</button></template>
              <template v-else-if="onl.working[r.id]"><span class="tagx">{{ t("upSending") }}</span></template>
              <template v-else-if="r.local === 'online'">
                <span class="tagx">✓ {{ t("onlInstalled") }}</span>
                <button v-if="r.hasPackage" class="btn ghost" @click="onlInstall(r.id)" :title="t('onlUpdateTip')">↻ {{ t("onlUpdate") }}</button>
                <button class="btn ghost" @click="onlRemove(r.id)">✕ {{ t("onlRemove") }}</button>
                <button class="btn" @click="onlOpen(r.id)">{{ t("seeEvent") }} ›</button>
              </template>
              <button v-else-if="r.hasPackage" class="btn" :disabled="onlState !== 'ready'" @click="onlInstall(r.id)">⤓ {{ t("onlInstall") }}</button>
              <span v-else class="tagx">{{ t("onlNoPack") }}</span>
            </div>
          </div>
          <div class="frow btns" v-if="onl.mode === 'search' && onl.total > onl.list.length">
            <button class="btn ghost" :disabled="onl.busy" @click="onlSearch(onl.list.length)">{{ t("onlMore", { n: onl.total - onl.list.length }) }}</button>
          </div>
        </div>
      </section>
    </div>
  </div>
</template>

<script setup>
import { computed, onBeforeUnmount, onMounted, ref, watch } from "vue"
import { useEvents } from "@/services/events"
import { BngDropdown } from "@/common/components/base"   // (7-dic) el <select> del navegador falla dentro del juego
import RouteArt from "./RouteArt.vue"
import StageMap from "./StageMap.vue"
import Welcome from "./Welcome.vue"
import { state, call, onState, typing, list, t, dist, km, clock, flag, dates } from "./store.js"

const events_ = useEvents()
events_.on("EarthRaidState", m => onState(m))

const rootEl = ref(null)
const s = state
const q = ref("")
const focusId = ref(null)
const pickId = ref(null)
const tab = ref("info")
const mode = ref("stage")
const reverse = ref(false)
const fromRun = ref(null)
const radii = [10, 25, 50, 100, 250, 1000]
let timer = null

onMounted(() => { if (rootEl.value) rootEl.value.focus(); call("uiState") })
onBeforeUnmount(() => { typing(false); if (timer) clearTimeout(timer); if (onlTimer) clearTimeout(onlTimer) })

const events = computed(() => list(s.value && s.value.events))
const f = computed(() => (s.value && s.value.filters) || {})
const facets = computed(() => {
  const x = (s.value && s.value.facets) || {}
  return { country: list(x.country), type: list(x.type), category: list(x.category), surface: list(x.surface), status: list(x.status) }
})
const radiusKm = computed(() => (s.value && s.value.settings && s.value.settings.radiusKm) || 50)
const filtered = computed(() => !!(f.value.country || f.value.type || f.value.category || f.value.surface || f.value.status || f.value.near || (s.value && s.value.q)))
const groups = computed(() => {
  const g = [
    { key: "near", items: events.value.filter(e => e.near) },
    { key: "live", items: events.value.filter(e => !e.near && e.status === "live") },
    { key: "upcoming", items: events.value.filter(e => !e.near && e.status === "upcoming") },
    { key: "past", items: events.value.filter(e => !e.near && e.status === "past") },
  ]
  return g.filter(x => x.items.length)
})
const focus = computed(() => events.value.find(e => e.id === focusId.value) || events.value[0] || null)
const sel = computed(() => (s.value && s.value.sel) || null)
const stages = computed(() => list(sel.value && sel.value.stages))
const pick = computed(() => stages.value.find(x => x.id === pickId.value) || stages.value.find(x => x.kind === "ss") || null)
watch(() => sel.value && sel.value.id, () => { pickId.value = null; fromRun.value = null })
const itinerary = computed(() => list(sel.value && sel.value.itinerary))
const firstRun = computed(() => (itinerary.value[0] && itinerary.value[0].run) || null)
const rallyHere = computed(() => !!(s.value && s.value.rallyActive && sel.value && s.value.rallyActive.eventId === sel.value.id))
watch(rallyHere, v => { if (v) mode.value = "rally" }, { immediate: true })
function startRally() { if (sel.value) call("uiStartRally", sel.value.id, fromRun.value || "nil") }

// el tramo resaltado en el mapa: el elegido (tramo suelto) o el de la pasada desde la que se empieza (rally)
const mapPick = computed(() => {
  if (mode.value === "rally") {
    const it = itinerary.value.find(x => (fromRun.value ? x.run === fromRun.value : x === itinerary.value[0]))
    return (it && it.stageId) || null
  }
  return pick.value ? pick.value.id : null
})
const runningId = computed(() => {
  const a = s.value && s.value.stageActive
  return a && sel.value && a.eventId === sel.value.id ? String(a.stageId).replace(/R$/, "") : null
})

function typed() { if (timer) clearTimeout(timer); timer = setTimeout(() => call("uiSearch", q.value), 200) }
function clearQ() { q.value = ""; call("uiSearch", "") }
function setF(k, v) { call("uiFilter", k, v) }
function open(id) { tab.value = "info"; call("uiSelect", id) }
function back() { call("uiBack") }
// ---- importar
const imports = computed(() => list(s.value && s.value.imports))
const metaKeys = ["name", "short", "dates", "country", "city", "region", "championship", "organizer", "type", "surface", "link", "source", "description"]
const impKey = ref(null)
const form = ref({})

// ---- subir un evento: los archivos se leen aquí y van a Lua en trozos (Lua valida y escribe en la carpeta de import)
const CHUNK = 48000
const up = ref({ name: "", routes: [], logo: null, description: "", link: "", surface: "", busy: false, msg: "", key: null })
let upResolve = null
events_.on("EarthRaidUpload", d => {
  if (!d) return
  if (d.phase === "error") { up.value.busy = false; up.value.msg = "⚠ " + (d.file ? d.file + ": " : "") + d.error }
  if (upResolve) { const r = upResolve; upResolve = null; r(d) }
})
function waitUpload(ms = 20000) {
  return new Promise((res, rej) => { upResolve = res; setTimeout(() => { if (upResolve === res) { upResolve = null; rej(new Error("timeout")) } }, ms) })
}
function readB64(file) {
  return new Promise((res, rej) => {
    const r = new FileReader()
    r.onload = () => res(String(r.result).replace(/^data:[^,]*,/, ""))
    r.onerror = () => rej(r.error)
    r.readAsDataURL(file)
  })
}
async function sendFile(key, file) {
  const b64 = await readB64(file)
  const n = Math.max(1, Math.ceil(b64.length / CHUNK))
  const done = waitUpload(60000)
  for (let i = 0; i < n; i++) {
    call("uiUpload", key, file.name, i + 1, n, b64.slice(i * CHUNK, (i + 1) * CHUNK))
    up.value.msg = file.name + " " + Math.round(((i + 1) / n) * 100) + " %"
    if (i % 4 === 3) await new Promise(r => setTimeout(r, 0))
  }
  return done
}
// (17-dic) MARK:logo-standard — el logo que sube el jugador se deja como los del mod: sin márgenes transparentes, lado
// largo de 1600 px y en PNG (el juego no carga WebP y el motor de las pegatinas no dibuja JPG). Si algo falla, va tal cual.
const LOGO_LONG = 1600
async function normLogo(file) {
  try {
    const url = URL.createObjectURL(file)
    const img = await new Promise((ok, ko) => { const i = new Image(); i.onload = () => ok(i); i.onerror = ko; i.src = url })
    URL.revokeObjectURL(url)
    const w0 = img.naturalWidth, h0 = img.naturalHeight
    if (!w0 || !h0) return file
    const c0 = document.createElement("canvas"); c0.width = w0; c0.height = h0
    const g0 = c0.getContext("2d"); g0.drawImage(img, 0, 0)
    const d = g0.getImageData(0, 0, w0, h0).data
    let x0 = w0, y0 = h0, x1 = -1, y1 = -1
    for (let y = 0; y < h0; y++) for (let x = 0; x < w0; x++) {
      if (d[(y * w0 + x) * 4 + 3] > 8) { if (x < x0) x0 = x; if (x > x1) x1 = x; if (y < y0) y0 = y; if (y > y1) y1 = y }
    }
    if (x1 < 0) { x0 = 0; y0 = 0; x1 = w0 - 1; y1 = h0 - 1 }
    const pad = Math.max(2, Math.round(Math.max(w0, h0) * 0.01))
    x0 = Math.max(0, x0 - pad); y0 = Math.max(0, y0 - pad); x1 = Math.min(w0 - 1, x1 + pad); y1 = Math.min(h0 - 1, y1 + pad)
    const cw = x1 - x0 + 1, ch = y1 - y0 + 1
    const k = Math.min(6, LOGO_LONG / Math.max(cw, ch))
    const c = document.createElement("canvas"); c.width = Math.round(cw * k); c.height = Math.round(ch * k)
    const g = c.getContext("2d"); g.imageSmoothingEnabled = true; g.imageSmoothingQuality = "high"
    g.drawImage(c0, x0, y0, cw, ch, 0, 0, c.width, c.height)
    const blob = await new Promise(ok => c.toBlob(ok, "image/png"))
    if (!blob) return file
    return new File([blob], (file.name || "logo").replace(/\.[^.]+$/, "") + ".png", { type: "image/png" })
  } catch (e) { return file }
}
async function startUpload() {
  const u = up.value
  if (u.busy || !u.name || !u.routes.length) return
  u.busy = true; u.msg = t("upSending"); typing(false)
  try {
    const k = waitUpload()
    call("uiUploadNew", u.name)
    const first = await k
    if (!first || first.phase !== "key") return
    const key = first.key
    const logo = u.logo ? await normLogo(u.logo) : null
    for (const f of [...u.routes, ...(logo ? [logo] : [])]) {
      const r = await sendFile(key, f)
      if (!u.busy || (r && r.phase === "error")) return
    }
    const fin = waitUpload(60000)
    call("uiUploadFinish", key, JSON.stringify({ name: u.name, description: u.description, link: u.link, surface: u.surface }))
    const end = await fin
    if (end && end.phase === "error") return
    u.msg = "✓ " + t("upDone"); impKey.value = key
    Object.assign(u, { name: "", routes: [], logo: null, description: "", link: "", surface: "" })
  } catch (e) {
    u.msg = "⚠ " + (e && e.message ? e.message : e)
  } finally { u.busy = false }
}
function pickImport(i) {
  impKey.value = impKey.value === i.key ? null : i.key
  const m = Object.assign({}, i.meta || {})
  if (!m.name) m.name = i.name || ""
  if (!m.type) m.type = "rally"
  if (!m.surface) m.surface = "asphalt"
  form.value = m
}
function saveMeta(i) { typing(false); call("uiImportMeta", i.key, JSON.stringify(form.value)) }
function openImported(i) { call("uiImportOpen", false); open(i.id) }
// ---- (F2b) Earth.Raid Online: buscar e instalar rallies del servidor (las respuestas llegan por 'EarthRaidOnline')
const onlineOn = computed(() => !!(s.value && s.value.settings && s.value.settings.online))
const onlState = computed(() => (s.value && s.value.online && s.value.online.state) || "off")
const onl = ref({ open: false, mode: "search", q: "", f: {}, playable: false, mine: false, facets: {}, list: [], total: 0,
  busy: false, msg: "", err: false, working: {}, tag: 0 })
let onlTimer = null
const onlShown = computed(() => onl.value.list.filter(r => !onl.value.mine || r.local))
events_.on("EarthRaidOnline", d => {
  if (!d) return
  const o = onl.value
  if (d.phase === "facets") { o.facets = d.facets || {}; return }
  if (d.phase === "list") {
    if (d.tag !== o.tag) return            // (una respuesta vieja: ya se pidió otra cosa)
    const rows = list(d.rallies)
    o.list = d.offset ? o.list.concat(rows) : rows
    o.total = d.total != null ? d.total : rows.length
    o.busy = false; o.err = false; o.msg = d.cached ? t("onlCached") : ""
    return
  }
  if (d.phase === "busy") { o.working = { ...o.working, [d.id]: true }; return }
  if (d.phase === "installed" || d.phase === "removed") {
    const w = { ...o.working }; delete w[d.id]; o.working = w
    const r = o.list.find(x => x.id === d.id)
    if (r) r.local = d.phase === "installed" ? "online" : null
    o.err = false; o.msg = d.phase === "installed" ? "✓ " + t("onlInstalled") + (d.cached ? " · " + t("onlCached") : "") : ""
    return
  }
  if (d.phase === "error") {
    if (d.id) { const w = { ...o.working }; delete w[d.id]; o.working = w }
    if (d.tag != null && d.tag !== o.tag) return
    o.busy = false; o.err = true; o.msg = "⚠ " + (d.error || "?")
  }
})
// ---- (7-dic) informe de fallo
const rep = ref({ open: false, text: "", busy: false, msg: "", err: false, tag: 0 })
function repOpen() { rep.value = { open: true, text: "", busy: false, msg: "", err: false, tag: rep.value.tag } }
function repSend(send) { const r = rep.value; r.busy = true; r.msg = ""; r.tag++; call("uiBugReport", r.text.trim(), send, r.tag) }
events_.on("EarthRaidOnline", d => {
  if (!d || d.phase !== "report" || d.tag !== rep.value.tag) return
  const r = rep.value
  r.busy = false
  if (d.sent) { r.err = false; r.msg = t(d.duplicate ? "repDup" : "repSent", { id: d.id, p: t("repP" + (d.priority || 2)) }); r.text = "" }
  else if (d.copied) { r.err = !!d.error; r.msg = d.error ? t("repCopiedErr", { e: d.error }) : t("repCopied") }
  else { r.err = true; r.msg = d.error || "?" }
})

// ---- (7-dic) reto semanal: se pide al abrir el menú y cada vez que el online pasa a «listo»
const chal = ref({ eventId: "", rows: [], tag: 0 })
function chalLoad() { if (onlState.value !== "ready") return; chal.value.tag++; call("uiChallenge", chal.value.tag) }
events_.on("EarthRaidOnline", d => {
  if (!d || d.phase !== "challenge" || d.tag !== chal.value.tag) return
  if (d.error) return
  chal.value = { ...d, rows: list(d.rows), tag: chal.value.tag }
})
watch(onlState, v => { if (v === "ready") chalLoad() }, { immediate: true })
const chalLeft = computed(() => {
  const c = chal.value
  if (!c.endsAt || !c.now) return ""
  const left = Math.max(0, c.endsAt - c.now), d = Math.floor(left / 86400), h = Math.floor((left % 86400) / 3600)
  return t("chalLeft", { d, h })
})

// ---- (F3c) clasificación online del tramo elegido (las respuestas llegan por 'EarthRaidOnline', phase 'board')
const brd = ref({ stage: "", cls: "stock", car: "", rows: [], busy: false, error: "", tag: 0, withTimes: [] })
// los tramos del evento y, si tienen tiempos online, sus variantes: invertido («R») y circuito con vueltas («@NL»)
const brdOptions = computed(() => {
  const out = stages.value.map(st => ({ id: st.id, label: plate(st) + " " + st.title }))
  const known = new Set(out.map(o => o.id))
  for (const v of brd.value.withTimes) {
    if (known.has(v.stageId)) continue
    const m = /^(.*?)(R)?(?:@(\d+)L)?$/.exec(v.stageId)
    const st = m && stages.value.find(x => x.id === m[1])
    if (!st) continue
    const extra = [m[2] ? t("brdReverse") : "", m[3] ? t("brdLaps", { n: m[3] }) : ""].filter(Boolean).join(" · ")
    out.push({ id: v.stageId, label: plate(st) + " " + st.title + " · " + extra })
    known.add(v.stageId)
  }
  return out
})
const brdCars = computed(() => {
  const m = new Map()
  for (const r of brd.value.rows) if (r.vehicle) m.set(r.vehicle, r.vehicleName || r.vehicle)
  return [...m.entries()].sort((a, b) => a[1].localeCompare(b[1]))
})
const brdRows = computed(() => {
  const all = brd.value.rows.filter(r => brd.value.cls !== "open" || !brd.value.car || r.vehicle === brd.value.car)
  // (con filtro de coche, la posición dentro de ese coche)
  if (!(brd.value.car && brd.value.cls === "open")) return all
  let n = 0
  return all.map(r => ({ ...r, rank: r.provisional ? null : ++n }))
})
const brdMe = computed(() => brdRows.value.find(r => r.me) || null)
function brdLoad() {
  const b = brd.value
  if (!sel.value || !b.stage || onlState.value !== "ready") return
  b.tag++; b.busy = true; b.error = ""
  call("uiOnlineBoard", sel.value.id, b.stage, b.cls, b.tag)
}
events_.on("EarthRaidOnline", d => {
  if (!d || d.phase !== "board") return
  const b = brd.value
  if (d.tag !== b.tag) return
  b.busy = false; b.error = d.error || ""; b.rows = list(d.rows)
  if (d.stages) b.withTimes = list(d.stages)
  if (b.car && !b.rows.some(r => r.vehicle === b.car)) b.car = ""
})
watch(() => [tab.value, sel.value && sel.value.id, onlState.value], () => {
  if (tab.value !== "ratings" || !sel.value) return
  if (!brdOptions.value.some(x => x.id === brd.value.stage)) { brd.value.stage = stages.value.length ? stages.value[0].id : ""; brd.value.rows = []; brd.value.car = ""; brd.value.withTimes = [] }
  brdLoad()
})
function onlSearch(offset) {
  const o = onl.value
  o.tag++; o.busy = true; o.msg = offset ? o.msg : ""
  if (!offset) { o.list = []; o.total = 0 }
  const args = { q: o.q, offset: offset || 0, playable: o.playable }
  for (const k of ["country", "year", "surface", "type"]) if (o.f[k]) args[k] = String(o.f[k])
  call("uiOnlineQuery", o.mode === "near" ? "near" : "search", JSON.stringify(args), o.tag)
}
function onlTyped() { if (onlTimer) clearTimeout(onlTimer); onlTimer = setTimeout(() => { onl.value.mode = "search"; onlSearch(0) }, 350) }
function onlSetF(k, v) { onl.value.f = { ...onl.value.f, [k]: v }; onlSearch(0) }
function openOnline() { onl.value.open = true; call("uiOnlineQuery", "facets", "{}", 0); onlSearch(0) }
function onlInstall(id) { call("uiOnlineInstall", id) }
function onlRemove(id) { call("uiOnlineRemove", id) }
function onlOpen(id) { onl.value.open = false; open(id) }
function localLogo(id) { const e = events.value.find(x => x.id === id); return (e && e.logo) || null }
watch(onlState, (v, old) => { if (onl.value.open && v === "ready" && old !== "ready") { call("uiOnlineQuery", "facets", "{}", 0); onlSearch(0) } })
function close() { call("uiClose") }
function escape() { if (onl.value.open) onl.value.open = false; else if (s.value && s.value.importOpen) call("uiImportOpen", false); else if (sel.value) back(); else close() }
// la sigla de un tramo: SS + sus pasadas en el rally; fuera del rally, por su clase (superespecial SSS, especial ES / SP,
// shakedown SD)
function plate(st) {
  const r = list(st.runs)
  if (r.length) return "SS" + r.join("/")
  const k = String(st.kind || "")
  if (/super|sss/i.test(k)) return "SSS"
  if (/special|especial/i.test(k)) return s.value && s.value.lang === "es" ? "ES" : "SP"
  return "SD"
}
function isRunning(st) {
  const a = s.value && s.value.stageActive
  return !!(st && a && sel.value && a.eventId === sel.value.id && (a.stageId === st.id || a.stageId === st.id + "R"))
}
// un tramo en marcha (de este evento o de otro): se preselecciona y no se puede iniciar otro
const anyActive = computed(() => !!(s.value && (s.value.busy || s.value.stageActive || s.value.rallyActive || s.value.pre)))
const activeLabel = computed(() => (s.value && s.value.stageActive && s.value.stageActive.title) || "")
function selectActive() {
  const a = s.value && s.value.stageActive
  if (!a) return
  if (!sel.value || sel.value.id !== a.eventId) { call("uiSelect", a.eventId); return }
  const base = String(a.stageId).replace(/R$/, "")
  if (stages.value.some(x => x.id === base)) {
    mode.value = "stage"
    pickId.value = base
    reverse.value = String(a.stageId).endsWith("R") && base !== a.stageId
  }
}
watch(() => [s.value && s.value.stageActive && s.value.stageActive.stageId, sel.value && sel.value.id], selectActive, { immediate: true })
// sin tramo al revés en el rally, siempre en su sentido
watch(() => pick.value && pick.value.id, () => { if (pick.value && !pick.value.hasReverse && !isRunning(pick.value)) reverse.value = false })
// Iniciar: si estás lejos, el tramo se carga y el coche aparece 100 m antes del control horario (pantalla de carga)
const waitText = computed(() => {
  const w = s.value && s.value.waitWhy
  if (w === 'earth') return t("waitEarth", { r: (s.value && s.value.reason) || '' })
  if (w === 'world') return t("waitWorld")
  if (w === 'app') return t("waitApp")
  return t("waitLoading")
})
function startPick() { if (pick.value && !anyActive.value) call("uiPlay", sel.value.id, pick.value.id, reverse.value) }
</script>

<style scoped lang="scss">
.impov { position: fixed; inset: 0; z-index: 60; background: rgba(0, 0, 0, 0.55); display: flex; align-items: center; justify-content: center; }
.impbox { width: min(1100px, 92vw); max-height: 88vh; display: flex; flex-direction: column; padding: 0 0 14px; }
.impbox .ttl { display: flex; align-items: center; padding: 14px 18px; gap: 8px; }
.imphelp { padding: 0 20px; } .imphelp p { margin: 4px 0; }
.implist { overflow: auto; padding: 6px 18px; display: flex; flex-direction: column; gap: 8px; }
.impitem { background: rgba(40, 42, 48, 0.85); border-radius: 6px; border: 1px solid rgba(255, 255, 255, 0.08); }
.impitem.on { border-color: var(--bng-orange, #ff6600); }
.imphead { display: flex; gap: 14px; align-items: center; padding: 10px 12px; cursor: pointer; }
.implogo { width: 140px; height: 70px; object-fit: contain; background: rgba(255, 255, 255, 0.06); border-radius: 4px; display: flex; align-items: center; justify-content: center; font-size: 13px; text-align: center; }
.impform { padding: 4px 14px 12px; display: flex; flex-direction: column; gap: 6px; }
.frow { display: flex; gap: 10px; align-items: center; }
.frow label { width: 150px; color: #a7abb3; font-size: 13px; }
.frow input, .frow select, .frow textarea { flex: 1; background: rgba(0, 0, 0, 0.35); color: #f2f2f2; border: 1px solid rgba(255, 255, 255, 0.15); border-radius: 4px; padding: 5px 8px; font-size: 14px; }
.frow.btns { justify-content: flex-end; margin-top: 6px; }
.impstages { display: flex; flex-wrap: wrap; gap: 4px 12px; color: #c9ccd2; }
.tagx.new { background: #2e7d32; } .tagx.ok { background: #455a64; } .tagx.error { background: #b71c1c; }
.red { color: #ff6b6b; }
.ilink { color: #4fc3f7; cursor: pointer; margin-left: 6px; text-decoration: underline; }
.xbtn.imp { width: auto; padding: 0 12px; }
// Colores y formas del menú del juego: paneles oscuros translúcidos, títulos en cursiva con la barra naranja, botón
// principal naranja
.er {
  --or: var(--bng-orange, #ff6600);
  --panel: rgba(18, 19, 22, 0.88);
  --panel2: rgba(40, 42, 48, 0.85);
  --ink: #f2f2f2;
  --dim: #a7abb3;
  --hair: rgba(255, 255, 255, 0.1);
  position: fixed; inset: 0; z-index: 50; color: var(--ink); outline: none; pointer-events: auto;
  background: rgba(0, 0, 0, 0.35); font-size: 15px;
}
.panel { background: var(--panel); border-radius: 6px; box-shadow: 0 10px 40px rgba(0, 0, 0, 0.5); }
.dim { color: var(--dim); }
.small { font-size: 12.5px; }
.grow { flex: 1; }
.mono { font-variant-numeric: tabular-nums; }
.gold { color: #f5c400; }
.flag { width: 22px; height: 15px; object-fit: cover; border-radius: 2px; margin-right: 6px; vertical-align: -2px; box-shadow: 0 0 0 1px rgba(0,0,0,.4); }
.repbox { width: min(720px, 92vw); }
.reptext { width: 100%; box-sizing: border-box; background: rgba(0, 0, 0, 0.35); color: #f2f2f2; border: 1px solid rgba(255, 255, 255, 0.15); border-radius: 4px; padding: 8px; font-size: 14px; resize: vertical; }
.ok { color: #6fd08c; }
.chal { margin: 4px 0 14px; background: var(--panel2); border: 1px solid var(--or); border-radius: 6px; padding: 8px 12px; }
.chalhead { display: flex; align-items: center; gap: 6px; }
.chalgo { background: var(--or); color: #fff; border-radius: 4px; }
.chalbody { display: flex; gap: 18px; margin-top: 6px; }
.chalst { flex: 1; } .chalname { font-size: 20px; font-weight: 800; font-style: italic; }
.chalrows { flex: 1; display: flex; flex-direction: column; gap: 3px; }
.chalrow { display: flex; align-items: center; gap: 6px; font-size: 14px; } .chalrow.me { color: var(--or); }
.chalrank { width: 22px; text-align: right; color: var(--dim); }
.bad { color: #ff7b7b; }
.brd-num { display: inline-block; min-width: 26px; padding: 0 4px; margin-right: 6px; border-radius: 3px; background: #2b2d33; color: #fff; font-weight: 800; font-style: italic; text-align: center; font-size: 0.85em; }
.slash { display: inline-block; width: 16px; height: 34px; background: var(--or); transform: skewX(-18deg); margin-right: 14px; flex: none; }
.slash.small { width: 8px; height: 20px; margin-right: 10px; }
.slash.big { width: 30px; height: 96px; }
h1 { margin: 0; font-size: 34px; font-style: italic; font-weight: 800; }
.sect { display: flex; align-items: center; margin: 14px 0 10px; font-size: 22px; font-style: italic; font-weight: 800; }
.xbtn { background: none; border: 0; color: var(--ink); font-size: 22px; cursor: pointer; padding: 4px 10px; }
.xbtn:hover { color: var(--or); }

// ---- catálogo
.browser { position: absolute; inset: 1.2vh 1vw; display: grid; grid-template-columns: 1fr 490px; gap: 14px; }
.main { display: flex; flex-direction: column; min-height: 0; }
.ttl { display: flex; align-items: center; padding: 10px 14px; border-bottom: 1px solid var(--hair); }
.find input { width: 340px; padding: 8px 12px; border-radius: 4px; border: 1px solid var(--hair); background: rgba(0,0,0,.4); color: var(--ink); font: inherit; }
.find input:focus { outline: 2px solid var(--or); }
.filters { display: flex; flex-wrap: wrap; gap: 6px 22px; padding: 10px 16px; border-bottom: 1px solid var(--hair); }
.fgroup { display: flex; flex-wrap: wrap; gap: 6px; align-items: center; }
.flabel { color: var(--dim); font-size: 12px; text-transform: uppercase; letter-spacing: .1em; margin-right: 4px; }
.chip { display: inline-flex; align-items: center; padding: 4px 10px; border-radius: 3px; border: 1px solid var(--hair); background: var(--panel2);
  color: var(--ink); font: inherit; font-size: 13px; cursor: pointer; }
.chip.on { background: var(--or); border-color: var(--or); color: #fff; }
.chip.earthmap { margin-top: 8px; cursor: pointer; }
.chip.earthmap:disabled { opacity: 0.5; cursor: default; }
.scroll { flex: 1; overflow-y: auto; padding: 4px 16px 16px; }
.grid { display: grid; grid-template-columns: repeat(auto-fill, minmax(250px, 1fr)); gap: 10px; }
.card { padding: 0; border: 2px solid transparent; background: #15161a; color: var(--ink); text-align: left; cursor: pointer; border-radius: 3px; overflow: hidden; font: inherit; }
.card:hover, .card.on { border-color: var(--or); }
.thumb { position: relative; height: 140px; background: radial-gradient(circle at 50% 40%, #3a3d45, #16171b); display: flex; align-items: center; justify-content: center; }
.thumb .logo { max-width: 92%; max-height: 88%; object-fit: contain; }
.nologo { font-size: 22px; font-style: italic; font-weight: 800; padding: 10px; text-align: center; }
.nologo.big { font-size: 30px; height: 200px; display: flex; align-items: center; justify-content: center; }
.badge { position: absolute; top: 8px; left: 8px; font-size: 11px; font-weight: 800; text-transform: uppercase; padding: 2px 7px; border-radius: 2px; }
.badge.live { background: #e0393e; }
.badge.here { left: auto; right: 8px; background: #17c936; color: #062b0d; }
.cap { display: flex; align-items: center; padding: 8px 10px; background: #1f2126; }
.cname { flex: 1; font-weight: 700; white-space: nowrap; overflow: hidden; text-overflow: ellipsis; }
.cyear { color: var(--dim); font-size: 13px; }
.empty, .notice { padding: 24px 6px; }
.side { display: flex; flex-direction: column; padding: 14px 16px; overflow: hidden; min-height: 0; }
.side-scroll { flex: 1 1 auto; min-height: 0; overflow-y: auto; }
.side-go { flex: none; margin-top: 12px; }
.side-title { margin: 0 0 10px; font-size: 26px; font-style: italic; font-weight: 800; }
.side-img { background: radial-gradient(circle at 50% 40%, #3a3d45, #121316); border-radius: 3px; padding: 14px; display: flex; justify-content: center; }
.side-img img { max-width: 100%; max-height: 220px; object-fit: contain; }
.tags { display: flex; flex-wrap: wrap; gap: 6px; margin: 10px 0; }
.tagx { display: inline-flex; align-items: center; padding: 3px 10px; background: var(--panel2); border-radius: 3px; font-size: 14px; }
.desc { line-height: 1.45; color: #dcdfe4; }
.info { list-style: none; padding: 0; margin: 8px 0 14px; display: grid; gap: 10px; }
.info li { display: flex; gap: 12px; align-items: flex-start; }
.info .ico { width: 26px; text-align: center; font-size: 18px; }
.info small { display: block; color: var(--dim); }
.go-btn { margin-top: auto; width: 100%; padding: 14px; border: 0; border-radius: 3px; background: var(--or); color: #fff;
  font: inherit; font-size: 22px; font-weight: 800; font-style: italic; cursor: pointer; }
.go-btn:hover { filter: brightness(1.1); }
.go-btn:disabled { opacity: .45; cursor: default; }
.wait-why { margin-top: 6px; font-size: 12px; color: #ffb066; text-align: center; }

// ---- ficha del rally
.rally { position: absolute; inset: 1.2vh 1vw; display: grid; grid-template-columns: minmax(780px, 1.35fr) minmax(420px, 1fr); gap: 14px; }
.rcol { display: flex; flex-direction: column; min-height: 0; padding-bottom: 12px; }
.rhead { display: flex; align-items: center; padding: 12px 16px 6px; }
.rtitle { flex: 1; }
.rtitle h1 { font-size: 44px; line-height: 1.05; }
.rsub { color: var(--dim); margin-top: 4px; display: flex; align-items: center; }
.rlogo { height: 92px; max-width: 220px; object-fit: contain; }
.tabs { display: flex; align-items: center; gap: 6px; padding: 4px 16px 8px; border-bottom: 1px solid var(--hair); }
.navarrow { background: var(--panel2); border: 0; color: var(--ink); font-size: 24px; width: 40px; height: 40px; border-radius: 3px; cursor: pointer; }
.tab { width: 52px; height: 40px; background: transparent; border: 0; border-radius: 3px; color: var(--ink); font-size: 18px; cursor: pointer; }
.tab.on { background: var(--or); }
.rbody { flex: 1; min-height: 0; overflow-y: auto; display: grid; grid-template-columns: 1.1fr 1fr; gap: 18px; padding: 0 16px; }
.rbody.one { grid-template-columns: 1fr; }
.mapcol { position: sticky; top: 0; align-self: start; display: flex; flex-direction: column; }
.mapbox { height: 60vh; min-height: 380px; }
.maphelp { margin: 6px 0 0; }
.bul { margin: 4px 0 10px; padding-left: 20px; line-height: 1.55; }
.stages-bul b { font-weight: 800; }
.set-label { font-weight: 700; margin: 6px 0; }
.selector { display: grid; grid-template-columns: 44px 1fr 44px; align-items: center; background: #0f1013; border-radius: 4px; margin-bottom: 10px; }
.selector button { height: 64px; background: transparent; border: 0; color: var(--ink); font-size: 26px; cursor: pointer; }
.selector button:hover { color: var(--or); }
.sel-val { text-align: center; padding: 6px 0; }
.sel-val small { display: block; color: var(--dim); }
.dots { display: flex; gap: 4px; justify-content: center; margin-top: 6px; }
.dots span { width: 36px; height: 3px; background: #444; }
.dots span.on { background: var(--or); }
.toggle-row { display: flex; align-items: center; justify-content: space-between; padding: 12px 12px; margin-bottom: 4px;
  background: rgba(255,255,255,.04); border-radius: 3px; cursor: pointer; }
.toggle-row:hover { background: rgba(255,255,255,.08); }
.toggle { width: 34px; height: 16px; border-radius: 8px; background: #555; position: relative; flex: none; }
.toggle .knob { position: absolute; top: 2px; left: 2px; width: 12px; height: 12px; border-radius: 50%; background: #ddd; transition: left .15s; }
.toggle.on { background: var(--or); }
.toggle.on .knob { left: 20px; background: #fff; }
.rtable { width: 100%; border-collapse: collapse; }
.rtable th { text-align: left; font-style: italic; color: var(--dim); padding: 6px 8px; border-bottom: 1px solid var(--hair); }
.rtable td { padding: 9px 8px; border-bottom: 1px solid var(--hair); }
.rtable tr.me td { background: rgba(255, 102, 0, 0.14); }
.rtable tr.prov td { opacity: 0.7; }
.brd-sel { background: var(--panel2); color: var(--ink); border: 1px solid var(--hair); border-radius: 3px; padding: 4px 8px; font: inherit; max-width: 320px; }
.rcol .go-btn.bottom { margin: 12px 16px 0; width: calc(100% - 32px); flex: none; }
.scol { display: flex; flex-direction: column; min-height: 0; padding: 4px 14px 14px; }
.slist { flex: 1; overflow-y: auto; display: grid; gap: 8px; align-content: start; }
.stage { display: grid; grid-template-columns: 120px 1fr; gap: 12px; padding: 6px; border: 2px solid transparent; border-radius: 4px;
  background: #15161a; color: var(--ink); text-align: left; cursor: pointer; font: inherit; }
.stage:hover, .stage.on { border-color: var(--or); }
.stage.run { box-shadow: inset 4px 0 0 #17c936; }
.sart { height: 90px; }
.sname { font-weight: 800; font-size: 17px; display: flex; align-items: center; gap: 8px; }
.plate { background: var(--or); color: #fff; font-size: 12px; font-weight: 800; padding: 2px 6px; border-radius: 2px; }
.smeta { color: var(--dim); font-size: 13.5px; margin-top: 3px; }
.sactions { display: flex; gap: 8px; margin-top: 10px; flex-wrap: wrap; }
.btn { flex: 1; padding: 10px; border: 1px solid var(--hair); border-radius: 3px; background: var(--panel2); color: var(--ink); font: inherit; font-weight: 700; cursor: pointer; }
.btn:hover { border-color: var(--or); }
.btn:disabled { opacity: .45; }
.btn.danger { background: #b9282d; border-color: #b9282d; }
.modes { display: grid; grid-template-columns: 1fr 1fr; gap: 6px; margin: 10px 0 2px; }
.modes button { padding: 10px; border: 1px solid var(--hair); border-radius: 3px; background: var(--panel2); color: var(--ink);
  font: inherit; font-weight: 800; font-style: italic; font-size: 16px; cursor: pointer; }
.modes button.on { background: var(--or); border-color: var(--or); }
.modes button:disabled { opacity: .4; cursor: default; }
.stage.itin { grid-template-columns: 70px 1fr; align-items: center; }
.stage.itin.dimmed { opacity: .45; }
.stage:disabled { cursor: default; }
.plate.tc { background: #1e88d6; font-size: 15px; text-align: center; padding: 6px 0; }
.sname .plate { margin-left: 8px; }
.chips-row { display: flex; flex-wrap: wrap; gap: 6px; margin-bottom: 12px; }
.foot { margin-top: 18px; }
.sectx { font-style: normal; font-weight: 400; }
.recmod { margin: 2px 0 6px; font-size: 0.82em; opacity: 0.85; line-height: 1.35; .ok { color: #7bd88f; } .warn { color: #ffb347; } a { color: #ff8a3d; margin-left: 4px; } }
.newimp { border: 1px solid rgba(255,255,255,0.12); border-radius: 6px; padding: 8px 10px; margin: 6px 0 10px; }
.newimp input[type=file] { color: inherit; font-size: 0.85em; }
.go-btn.danger { background: #b3261e; }
.rcol .go-row.bottom { display: flex; gap: 8px; margin: 12px 16px 0; flex: none; .go-btn { flex: 1; margin: 0; width: auto; font-size: 18px; } }
.works { color: #ffb020; font-weight: 600; }
</style>
