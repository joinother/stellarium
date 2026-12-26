import test from 'node:test'
import assert from 'node:assert/strict'
import { readFileSync, existsSync, statSync } from 'node:fs'
import { execFileSync } from 'node:child_process'
import { fileURLToPath } from 'node:url'
import { dirname, resolve } from 'node:path'
import { stripTypeScriptTypes } from 'node:module'

const root = resolve(dirname(fileURLToPath(import.meta.url)), '..')

async function loadTsModule(relPath) {
  const src = readFileSync(resolve(root, relPath), 'utf8')
  const js = stripTypeScriptTypes(src)
  const url = 'data:text/javascript;base64,' + Buffer.from(js, 'utf8').toString('base64')
  return await import(url)
}

const { computeStargazingIndex, bortleBaseNelm, isStargazingMatchRestorable, stargazingGradeAccent } = await loadTsModule(
  'harmonyos/ets-source/common/derive/stargazingIndex.ets'
)
const { sampleViirsBortleFloat, sampleViirsBortleInt } = await loadTsModule(
  'harmonyos/ets-source/common/derive/viirsBortle.ets'
)
const { nwScoreBestTonight, nwWindowFor, nwParseIsoOffsetMin } = await loadTsModule(
  'harmonyos/ets-source/common/derive/nightWindowScore.ets'
)

test('stargazing index rates dark moonless night as excellent with high NELM', () => {
  const s = computeStargazingIndex({
    onEarth: true,
    sunAltitudeDeg: -32,
    moonAltitudeDeg: -20,
    moonIlluminationPct: 10,
    bortleScale: 2,
    estimatedBortle: 2,
    estimatedBortleCity: '',
    realisticStarVisibility: false,
    language: 'zh_CN'
  })
  assert.equal(s.available, true)
  assert.equal(s.grade, 'excellent')
  assert.ok(s.score >= 85, `expected score >= 85, got ${s.score}`)
  assert.equal(s.nelm, bortleBaseNelm(2))
  assert.equal(s.shouldSuggestRealisticMatch, false)
})

test('stargazing index flags urban light pollution and suggests matching realistic magnitude', () => {
  const s = computeStargazingIndex({
    onEarth: true,
    sunAltitudeDeg: -28,
    moonAltitudeDeg: -10,
    moonIlluminationPct: 5,
    bortleScale: 3,
    estimatedBortle: 8,
    estimatedBortleCity: '北京',
    realisticStarVisibility: false,
    language: 'zh_CN'
  })
  assert.equal(s.effectiveBortle, 8)
  assert.equal(s.score, 22)
  assert.equal(s.grade, 'poor')
  assert.equal(s.shouldSuggestRealisticMatch, true)
  assert.equal(s.mismatchWithEstimated, true)
  assert.ok(s.nelm <= 4.1, `expected urban NELM <= 4.1, got ${s.nelm}`)
})

test('stargazing index penalizes full moon overhead and detects daylight/twilight', () => {
  const fullMoon = computeStargazingIndex({
    onEarth: true,
    sunAltitudeDeg: -30,
    moonAltitudeDeg: 65,
    moonIlluminationPct: 98,
    bortleScale: 3,
    estimatedBortle: 3,
    estimatedBortleCity: '',
    realisticStarVisibility: true,
    language: 'zh_CN'
  })
  assert.ok(fullMoon.nelm < bortleBaseNelm(3) - 0.8)
  assert.match(fullMoon.moonStatusTag, /强月光/)

  const daytime = computeStargazingIndex({
    onEarth: true,
    sunAltitudeDeg: 25,
    moonAltitudeDeg: -10,
    moonIlluminationPct: 50,
    bortleScale: 4,
    estimatedBortle: 4,
    estimatedBortleCity: '',
    realisticStarVisibility: false,
    language: 'zh_CN'
  })
  assert.equal(daytime.grade, 'daylight')
  assert.equal(daytime.shouldSuggestRealisticMatch, false)
})

test('stargazing index marks off-Earth locations as unavailable for urban light pollution', () => {
  const mars = computeStargazingIndex({
    onEarth: false,
    sunAltitudeDeg: -40,
    moonAltitudeDeg: 20,
    moonIlluminationPct: 50,
    bortleScale: 4,
    estimatedBortle: 1,
    estimatedBortleCity: '',
    realisticStarVisibility: false,
    language: 'zh_CN'
  })
  assert.equal(mars.available, false)
  assert.equal(mars.shouldSuggestRealisticMatch, false)
})

test('stargazing match restore helper restores pre-match Bortle and realistic flag only while untouched', () => {
  assert.equal(isStargazingMatchRestorable(3, false, 4, 4, true), true)
  assert.equal(isStargazingMatchRestorable(3, true, 4, 4, true), true)
  // Same Bortle but realistic flag was off before matching: still meaningful.
  assert.equal(isStargazingMatchRestorable(4, false, 4, 4, true), true)
  // Nothing to restore when pre-match state already matched.
  assert.equal(isStargazingMatchRestorable(4, true, 4, 4, true), false)
  // No snapshot.
  assert.equal(isStargazingMatchRestorable(-1, true, 4, 4, true), false)
  // Manual Bortle change or turning realistic visibility off invalidates restore.
  assert.equal(isStargazingMatchRestorable(3, false, 4, 5, true), false)
  assert.equal(isStargazingMatchRestorable(3, false, 4, 4, false), false)
})

test('stargazing grade accent keeps day colors and uses warm night palette without blue/green glare', () => {
  assert.equal(stargazingGradeAccent('excellent', false), '#4CD995')
  assert.equal(stargazingGradeAccent('good', false), '#5BC0FF')
  assert.equal(stargazingGradeAccent('fair', false), '#F5B841')
  assert.equal(stargazingGradeAccent('poor', false), '#FF7A59')
  assert.equal(stargazingGradeAccent('daylight', false), '#94A3B8')

  const grades = ['excellent', 'good', 'fair', 'poor', 'daylight']
  const night = grades.map((grade) => stargazingGradeAccent(grade, true))
  assert.equal(new Set(night).size, grades.length)
  for (const hex of night) {
    const r = parseInt(hex.slice(1, 3), 16)
    const g = parseInt(hex.slice(3, 5), 16)
    const b = parseInt(hex.slice(5, 7), 16)
    // 夜间配色限定为暖红/琥珀色阶：红分量最高、蓝分量最低，避免夜间蓝绿光刺激。
    assert.ok(r >= g && g >= b && r > b, `unexpected non-warm night accent ${hex}`)
  }
  const card = readFileSync(resolve(root, 'harmonyos/ets-source/panels/layers/StargazingIndexCard.ets'), 'utf8')
  assert.match(card, /stargazingGradeAccent\(grade,\s*this\.c\.isNight\)/)
})

test('gyro power optimizations keep 30Hz non-AR sampling, low-rate aux sensors, stillness deadzone, and native idle cadence', () => {
  const sensorSrc = readFileSync(resolve(root, 'harmonyos/ets-source/capability/SensorController.ets'), 'utf8')
  assert.match(sensorSrc, /arLowLatencyMode \? 8333333 : 33333333/)
  assert.match(sensorSrc, /subscribeGravity\(gravityCallback, 100000000\)/)
  assert.match(sensorSrc, /subscribeMagneticField\(magneticCallback, 150000000\)/)
  assert.match(sensorSrc, /fwdDot >= 0\.99999975 && upDot >= 0\.9999985/)

  const cppSrc = readFileSync(resolve(root, 'src/StelMainView.cpp'), 'utf8')
  assert.match(cppSrc, /OHOS_GYRO_IDLE_HOLD_SECONDS/)
  assert.match(cppSrc, /ohosUpdateGyroTransition\(double dt\)/)
  assert.match(cppSrc, /commandName == "getStargazingCondition"/)
})

test('location power optimizations check getLastLocation cache and skip indoor GNSS altitude refine', () => {
  const portSrc = readFileSync(resolve(root, 'harmonyos/ets-source/bridge/ohos/HostLocationPort.ets'), 'utf8')
  assert.match(portSrc, /geoLocationManager\.getLastLocation\(\)/)

  const ctlSrc = readFileSync(resolve(root, 'harmonyos/ets-source/capability/LocationController.ets'), 'utf8')
  assert.match(ctlSrc, /CACHED_LAST_LOCATION_MAX_AGE_MS/)
  assert.match(ctlSrc, /INDOOR_ACCURACY_SKIP_GNSS_M/)
  assert.match(ctlSrc, /ALTITUDE_REFINE_FAIL_COOLDOWN_MS/)
})

test('VIIRS offline Bortle grid interpolates continuous 1.0-9.0 values and raster asset is bundled', () => {
  const pngPath = resolve(root, 'harmonyos/resources/rawfile/bortle_global.png')
  assert.equal(existsSync(pngPath), true, 'bortle_global.png must exist in harmonyos/resources/rawfile/')
  assert.ok(statSync(pngPath).size > 100000, 'bortle_global.png should be the full global raster')

  // 4x3 synthetic grid: top row 0 (Bortle 1), middle row 128 (~Bortle 5), bottom row 255 (Bortle 9)
  const grid = {
    width: 4,
    height: 3,
    data: new Uint8Array([
      0, 0, 0, 0,
      128, 128, 128, 128,
      255, 255, 255, 255
    ])
  }
  assert.equal(sampleViirsBortleFloat(grid, 89.9, 0), 1.0)
  assert.equal(sampleViirsBortleInt(grid, 0, 0), 5)
  assert.equal(sampleViirsBortleFloat(grid, -89.9, 0), 9.0)
  assert.equal(sampleViirsBortleFloat(null, 39.9, 116.4), -1)

  const summary = computeStargazingIndex({
    onEarth: true,
    sunAltitudeDeg: -30,
    moonAltitudeDeg: -10,
    moonIlluminationPct: 0,
    bortleScale: 3,
    estimatedBortle: 4,
    estimatedBortleCity: '北京',
    viirsBortleFloat: 8.2,
    realisticStarVisibility: false,
    language: 'zh_CN'
  })
  assert.equal(summary.estimatedBortleSource, 'viirs')
  assert.equal(summary.estimatedBortle, 8)
  assert.equal(summary.estimatedBortleFloat, 8.2)
  // Matches NightWindow skyScore: round((10 - 8.2) / 9 * 100) = 20
  assert.equal(summary.score, 20)
  assert.equal(summary.grade, 'poor')
  assert.equal(summary.shouldSuggestRealisticMatch, true)
})

test('auxiliary gravity and magnetic sensors are strictly on-demand for calibration panel', () => {
  const sensorSrc = readFileSync(resolve(root, 'harmonyos/ets-source/capability/SensorController.ets'), 'utf8')
  assert.match(sensorSrc, /setAuxiliaryCompassActive\(active: boolean\): void/)
  assert.match(sensorSrc, /if \(this\.auxCompassWanted \|\| this\.gyroStore\.gyroCalibPanelOpen\)/)
  assert.match(sensorSrc, /if \(this\.gyroGravitySubscribed && this\.gyroMagneticSubscribed\)/)

  const calibSrc = readFileSync(resolve(root, 'harmonyos/ets-source/panels/sensors/GyroCalibPanel.ets'), 'utf8')
  assert.match(calibSrc, /this\.onCompassNeeded\(true\)/)
  assert.match(calibSrc, /this\.onCompassNeeded\(false\)/)
})

test('Option A NightWindow cross-app handoff uses local startAbility without network access', () => {
  const portSrc = readFileSync(resolve(root, 'harmonyos/ets-source/bridge/ohos/HostPlatformPort.ets'), 'utf8')
  assert.match(portSrc, /bundleName: 'com\.skyinstrument\.nightwindow'/)
  assert.match(portSrc, /abilityName: 'EntryAbility'/)
  assert.match(portSrc, /source: 'skyinstrument'/)
})

test('nightWindowScore matches NightWindow online formula for clear dark sky vs overcast urban sky', () => {
  assert.equal(nwParseIsoOffsetMin('2026-12-16T20:00+08:00'), 480)
  assert.equal(nwParseIsoOffsetMin('2026-12-16T20:00Z'), 0)

  const makeDay = (cloud, precip = 0, aqi = 30) => {
    const hourly = []
    for (let i = 0; i < 24; i++) {
      hourly.push({
        time: i,
        cloud,
        cloudLow: cloud,
        cloudMid: 0,
        cloudHigh: 0,
        humidity: 45,
        temp: 12,
        dewPoint: 2,
        windSpeed: 3,
        windDir: 90,
        precip,
        pressure: 1015
      })
    }
    return {
      date: '2026-12-16',
      hourly,
      tzOffsetMin: 480,
      transp: 0.9,
      seeing: 1.4,
      aod: 0.1,
      aqi,
      pm25: 15,
      airCat: '优'
    }
  }

  // 固定到测试日期当夜（2026-12-16 21:00 +08:00），避免随真实月相/日期漂移。
  const fixtureEpochMs = Date.UTC(2026, 11, 16, 13, 0)
  // Dark clear winter night in western Sichuan (Bortle 2, 0% cloud)
  const darkClear = nwScoreBestTonight(makeDay(0), 30.5, 100.5, 2, fixtureEpochMs)
  assert.ok(darkClear.weather >= 85, `expected clear weather >= 85, got ${darkClear.weather}`)
  assert.ok(darkClear.sky >= 75, `expected B2 sky >= 75, got ${darkClear.sky}`)
  assert.equal(darkClear.total, Math.round(darkClear.weather * darkClear.sky / 100))
  assert.ok(darkClear.windowText.includes('—') || darkClear.windowText.includes('-'), `expected non-empty best window, got ${darkClear.windowText}`)
  assert.ok(darkClear.targetNameZh.length > 0)

  // Overcast Chengdu urban night (Bortle 9, 95% cloud): mirrors NightWindow low score (~4)
  const urbanOvercast = nwScoreBestTonight(makeDay(95, 0, 90), 30.57, 104.07, 9, fixtureEpochMs)
  assert.equal(urbanOvercast.total, Math.round(urbanOvercast.weather * urbanOvercast.sky / 100))
  assert.ok(urbanOvercast.total <= 12, `expected overcast B9 total <= 12, got ${urbanOvercast.total}`)
  assert.ok(urbanOvercast.cloudPct >= 85 && urbanOvercast.cloudPct <= 95, `expected high cloudPct, got ${urbanOvercast.cloudPct}`)

  // Heavy rain forces weather = 0 and total = 0
  const rain = nwScoreBestTonight(makeDay(100, 3.0), 30.57, 104.07, 4, fixtureEpochMs)
  assert.equal(rain.weather, 0)
  assert.equal(rain.total, 0)

  const win = nwWindowFor(makeDay(0), 30.57, 104.07, { nameZh: '猎户座 M42', nameEn: 'Orion M42', ra: 5.588, dec: -5.39, kind: 'deep' }, [2026, 12, 16])
  assert.ok(win !== null && win.start >= 5 && win.end > win.start && win.text.length > 0)
})

test('online weather controller and full-screen map heatmap enforce privacy gates, atomic swap, and resource cleanup', () => {
  const ctlSrc = readFileSync(resolve(root, 'harmonyos/ets-source/capability/StargazingWeatherController.ets'), 'utf8')
  assert.match(ctlSrc, /isOnlineAllowed\(\)/)
  assert.match(ctlSrc, /isEarthObserver\(\)/)
  assert.match(ctlSrc, /recomputeFromCache\(\)/)
  assert.match(ctlSrc, /nwScoreBestTonight\(day, lat, lon, bortle\)/)

  const mapSrc = readFileSync(resolve(root, 'harmonyos/ets-source/panels/location/LocationFullScreenMap.ets'), 'utf8')
  assert.match(mapSrc, /commitHeatmapOverlays/)
  assert.match(mapSrc, /ctrl\.addImageOverlay\(sp\)/)
  assert.match(mapSrc, /pm\.release\(\)/)
  assert.match(mapSrc, /zIndex: 5/)
  assert.match(mapSrc, /clickable: false/)
  assert.match(mapSrc, /toggleStargazingHeatmap/)
  assert.match(mapSrc, /观星图/)

  const invSrc = readFileSync(resolve(root, 'docs/harmonyos/NETWORK-INVENTORY.md'), 'utf8')
  assert.match(invSrc, /https:\/\/skyinstrument\.cn\/nw\/v1\/wx/)
  assert.match(invSrc, /https:\/\/skyinstrument\.cn\/nw\/v1\/grid/)

  const wxPortSrc = readFileSync(resolve(root, 'harmonyos/ets-source/bridge/ohos/NightWindowWeatherPort.ets'), 'utf8')
  assert.match(wxPortSrc, /const NW_APP_ID: string = 'skyinstrument'/)
  assert.match(wxPortSrc, /headers\['X-NW-App'\] = NW_APP_ID/)
})

test('stargazing strip/card layout and location-panel embedding follow panel conventions', () => {
  const quick = readFileSync(resolve(root, 'harmonyos/ets-source/panels/panels/QuickPanel.ets'), 'utf8')
  const strip = readFileSync(resolve(root, 'harmonyos/ets-source/panels/quick/QuickStargazingStrip.ets'), 'utf8')
  const card = readFileSync(resolve(root, 'harmonyos/ets-source/panels/layers/StargazingIndexCard.ets'), 'utf8')
  const controller = readFileSync(resolve(root, 'harmonyos/ets-source/capability/LayerController.ets'), 'utf8')
  const layerTabs = readFileSync(resolve(root, 'harmonyos/ets-source/panels/layers/LayerViewTabs.ets'), 'utf8')
  const layersPanel = readFileSync(resolve(root, 'harmonyos/ets-source/panels/panels/LayersPanel.ets'), 'utf8')
  const place = readFileSync(resolve(root, 'harmonyos/ets-source/panels/panels/PlacePanel.ets'), 'utf8')
  const hostSrc = readFileSync(resolve(root, 'harmonyos/ets-source/pages/MainWindowNativeNode.ets'), 'utf8')
  // Quick panel: clear-sky strip moved out of scrolling content into title-bar chrome.
  assert.doesNotMatch(quick, /StargazingIndexCard/)
  assert.match(strip, /StargazingIndexCard\(\{[\s\S]{0,220}compact: true/)
  assert.match(strip, /@Prop routeOpacity: number = 1/)
  assert.match(strip, /@Prop routeOffsetX: number = 0/)
  assert.match(strip, /\.opacity\(this\.routeOpacity\)/)
  assert.match(strip, /\.translate\(\{ x: this\.routeOffsetX, y: 0 \}\)/)
  assert.match(hostSrc, /QuickStargazingStrip\(\{[\s\S]{0,220}routeOpacity: this\.panelRouteOpacity,[\s\S]{0,80}routeOffsetX: this\.panelRouteOffsetX/)
  assert.match(strip, /onRestoreRealisticMatch: \(\) => \{ this\.onRestoreRealisticMatch\(\) \}/)
  assert.match(card, /\.margin\(\{ top: 8, bottom: 8 \}\)/)
  assert.match(hostSrc, /quickPanelStargazingStripExtra\(\): number \{[\s\S]{0,180}\(8 \+ 42 \+ 8\)/)
  assert.match(hostSrc, /panelTopChromeHeight\(isCompact: boolean\)[\s\S]{0,600}this\.quickPanelStargazingStripExtra\(\)/)
  const stripMounts = hostSrc.match(/if \(this\.quickPanelStargazingStripVisible\(\)\) \{\s*this\.quickPanelStargazingStrip\(\)\s*\}/g) ?? []
  assert.equal(stripMounts.length, 2, 'floating and compact title bars must both mount the strip')
  const quickGridIdx = hostSrc.indexOf('QuickPanel({')
  assert.ok(quickGridIdx > 0)
  assert.doesNotMatch(hostSrc.slice(quickGridIdx, quickGridIdx + 900), /onMatchRealisticSky|layerStore: this\.layerStore/)
  assert.match(hostSrc, /QuickStargazingStrip\(\{[\s\S]{0,420}matchStargazingSky\(bortle\)[\s\S]{0,220}restoreStargazingMatch\(\)/)
  // Layer/Location card: score badge moved below the title row, with standard bottom gap.
  const titleIdx = card.indexOf("Text(this.hasOnlineScore() ? '今夜观星指数'")
  const refreshIdx = card.indexOf("Text(this.layerViewStore.onlineScoreLoading ? '更新中…' : '刷新')")
  const scoreIdx = card.indexOf("this.layerViewStore.onlineScoreTotal.toString() + ' 分 · ' + this.onlineGradeLabel()", refreshIdx)
  assert.ok(titleIdx > 0 && refreshIdx > titleIdx, 'title/refresh row expected')
  assert.ok(scoreIdx > refreshIdx, 'score badge should render below the title row')
  assert.match(card, /\.margin\(\{ bottom: 6 \}\)/)
  // Full card uses the same large-group backing as the atmospheric environment section.
  assert.match(card, /\.backgroundColor\(this\.c\.soft\)\s*\.border\(\{ width: 1, color: this\.c\.softStrong \}\)\s*\.margin\(\{ bottom: 6 \}\)/)
  const layerCardIdx = layerTabs.indexOf('StargazingIndexCard({')
  const bortleIdx = layerTabs.indexOf("Text('光污染等级')")
  assert.ok(layerCardIdx >= 0 && bortleIdx > layerCardIdx, 'stargazing card must precede Bortle row')
  assert.match(layerTabs, /onMatchRealisticSky: \(bortle: number\) => \{ this\.onMatchRealisticSky\(bortle\) \}/)
  assert.match(layerTabs, /onRestoreRealisticMatch: \(\) => \{ this\.onRestoreRealisticMatch\(\) \}/)
  assert.match(layersPanel, /onRestoreRealisticMatch: \(\) => void/)
  assert.match(layersPanel, /onRestoreRealisticMatch: \(\) => \{ this\.onRestoreRealisticMatch\(\) \}/)
  // Location panel: card embeds between location picker and observing environment section.
  const placePicker = place.indexOf('LocationPickerPanel({')
  const placeCard = place.indexOf('StargazingIndexCard({')
  const placeEnv = place.indexOf('PlaceEnvironmentSection({')
  assert.ok(placePicker >= 0 && placeCard > placePicker && placeEnv > placeCard,
    'location panel must place the stargazing card below the location picker and above environment')
  assert.match(place, /@ObjectLink layerStore: LayerStore/)
  assert.match(place, /@ObjectLink layerViewStore: LayerViewStore/)
  assert.match(place, /onSetSkyDisplay: \(setting: string, value: boolean \| number\) => void/)
  assert.match(place, /onMatchRealisticSky: \(bortle: number\) => void/)
  assert.match(place, /onRestoreRealisticMatch: \(\) => void/)
  assert.match(hostSrc, /onSetSkyDisplay:[\s\S]{0,700}layerCtl\(\)\.setSkyDisplaySetting\(setting, value\)/)
  // Match/restore state machine and card restore entry points.
  assert.match(controller, /matchStargazingSky\(bortle: number\): void/)
  assert.match(controller, /restoreStargazingMatch\(\): void/)
  assert.match(controller, /preserveStargazingMatchSnapshot/)
  assert.match(controller, /isStargazingMatchRestorable\(/)
  assert.match(controller, /onRealisticStarVisibilityEnabled\(\)/)
  assert.match(controller, /setSkyDisplaySetting\('bortleScale', target\)/)
  assert.match(controller, /setSkyDisplaySetting\('realisticStarVisibility', preRealistic\)/)
  assert.match(card, /if \(this\.canRestoreMatch\(\)\) \{[\s\S]{0,420}onRestoreRealisticMatch\(\)[\s\S]{0,420}else if \(this\.summary\(\)\.shouldSuggestRealisticMatch\)/)
  assert.doesNotMatch(card, /onMatchRealisticSky\(this\.layerViewStore\.bortleScale, false\)/)
  assert.match(card, /恢复匹配前（B/)
})

test('cross-repo score parity with NightWindow Score.ets + Astro.ets stays at zero drift', () => {
  const parityScript = resolve(root, 'scripts/check-ohos-nightwindow-score-parity.mjs')
  assert.equal(existsSync(parityScript), true)
  const out = execFileSync(process.execPath, [parityScript], { encoding: 'utf8' })
  assert.match(out, /^(OK: NightWindow <-> Sky Instrument score parity verified|SKIP: NightWindow sibling repo not found)/m)
})
