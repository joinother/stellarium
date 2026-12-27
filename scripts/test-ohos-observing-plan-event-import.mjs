import test from 'node:test'
import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import { stripTypeScriptTypes } from 'node:module'

// 天象单条导入观测计划：主体映射、备注生成/截断、非地球日期、控制器新增/更新与宿主接线。
const root = new URL('../', import.meta.url)
const read = (file) => readFileSync(new URL('harmonyos/ets-source/' + file, root), 'utf8')
const plain = (source) => stripTypeScriptTypes(source
  .replace(/^import[\s\S]*?from\s+'[^']+'\r?\n/gm, '')
  .replace(/^@Observed\r?\n/gm, ''))

const combined = [
  'common/derive/satelliteNames.ts',
  'common/derive/observingPlan.ets',
  'common/derive/observationInput.ets',
  'state/ObservationPlanStore.ets',
  'state/ObservationLogStore.ets',
  'capability/ObservingPlannerController.ets'
].map((file) => plain(read(file))).join('\n')
const m = await import('data:text/javascript,' + encodeURIComponent(
  "const I18n = { t: (key) => key, format: (key, values) => key, lang: 'zh' };\n" + combined))

const JD = 2461390.25

function expectedDate(jd, observerPlanet, utc) {
  const date = new Date(Math.round((jd - 2440587.5) * 86400000))
  const y = utc ? date.getUTCFullYear() : date.getFullYear()
  const mo = String((utc ? date.getUTCMonth() : date.getMonth()) + 1).padStart(2, '0')
  const d = String(utc ? date.getUTCDate() : date.getDate()).padStart(2, '0')
  return `${y}-${mo}-${d}`
}

function satelliteItem(overrides = {}) {
  return {
    id: 'occl:satellite-solar-transit:sun:25544:20261215T051243Z',
    kind: 'satellite-solar-transit',
    subtype: 'solar',
    title: 'ISS (ZARYA) 凌日',
    jd: JD,
    maxJd: JD + 0.0002,
    target: 'sun',
    observerPlanet: 'Earth',
    satelliteId: '25544',
    satelliteName: 'ISS (ZARYA)',
    durationSec: 1.24,
    separationDeg: 0.01,
    targetAltitudeDeg: 25.8,
    sunAltitudeDeg: 25.8,
    satelliteAltitudeDeg: 25.8,
    localVisible: true,
    propagationSource: 'oem',
    oemActive: true,
    confidence: 'high',
    ...overrides
  }
}

function forecastItem(overrides = {}) {
  return {
    id: 'occ-1',
    kind: 'lunar-occultation',
    target: 'Aldebaran',
    targetId: 'HIP 21421',
    occulter: 'Moon',
    occulterName: 'Moon',
    jd: JD,
    maxJd: JD + 0.0001,
    ingressJd: JD - 0.0005,
    egressJd: JD + 0.0010,
    targetMag: 0.9,
    dropMag: 3.2,
    durationSec: 12.5,
    separationArcsec: 12.34,
    targetAltitudeDeg: 35,
    moonAltitudeDeg: 40,
    localVisible: true,
    sourceKind: 'local',
    confidence: 'high',
    ...overrides
  }
}

function eclipseItem(overrides = {}) {
  return {
    kind: 'solar',
    type: '全食',
    jd: JD,
    magnitude: 1.01,
    localMagnitude: 0.98,
    localVisible: true,
    localSunAltitude: 25,
    firstContactJd: JD - 0.01,
    lastContactJd: JD + 0.01,
    durationMin: 3.2,
    observerPlanet: 'Earth',
    ...overrides
  }
}

function planetaryTransit(overrides = {}) {
  return {
    id: 'pt-1',
    planet: 'Venus',
    observerPlanet: 'Earth',
    jd: JD,
    middleJd: JD,
    firstContactJd: JD - 0.01,
    secondContactJd: JD - 0.005,
    thirdContactJd: JD + 0.005,
    lastContactJd: JD + 0.01,
    magnitude: 0.0003,
    minimumSeparation: 0.012,
    durationMin: 300,
    observableDurationMin: 200,
    localVisible: true,
    sunAltitude: 35,
    ...overrides
  }
}

function planTarget(overrides = {}) {
  return {
    targetKey: 'planet|sun',
    designation: 'Sun',
    name: 'Sun',
    nameI18n: '太阳',
    type: 'Planet',
    objtype: '行星',
    catalogId: 'Sun',
    magnitude: -999,
    constellation: '',
    raHours: 0,
    decDegrees: 0,
    hasManualCoords: false,
    priority: 'high',
    plannedDate: '2020-01-01',
    notes: '旧备注',
    addedAt: 1,
    ...overrides
  }
}

function plannerState(targets = [planTarget()], activePlanId = 'p1', plansExtra = []) {
  return {
    ok: true,
    activePlanId,
    plans: [
      { id: 'p1', name: '测试计划', description: '', creationDate: '', lastEdit: '', targets },
      ...plansExtra
    ],
    defaultListId: 'l1',
    lists: [{ id: 'l1', name: '我的观测记录', description: '', creationDate: '', lastEdit: '', sorting: '', entryCount: 0 }],
    activeList: {
      id: 'l1', name: '我的观测记录', description: '', creationDate: '', lastEdit: '', sorting: '', entryCount: 0, entries: []
    },
    entryCount: 0
  }
}

function makePlannerPort(state) {
  let current = state
  const calls = []
  const port = {
    calls,
    setState(next) { current = next },
    request(name, payload = '') {
      calls.push({ name, payload })
      if (name === 'getObservingPlannerState') return current
      if (name === 'getObservationPlans') return { ok: true, activePlanId: current.activePlanId, plans: current.plans }
      if (name === 'getObservationLists') return { ok: true, defaultListId: 'l1', lists: current.lists }
      if (name === 'getObservationEntries') return { ok: true, list: current.activeList }
      return { ok: true }
    },
    requestWhenReady(name, payload = '', onOk) {
      calls.push({ name, payload })
      if (name === 'addPlanTarget' || name === 'updatePlanTarget') {
        const body = JSON.parse(payload)
        const plan = current.plans.find((item) => item.id === current.activePlanId) || current.plans[0]
        if (name === 'addPlanTarget') {
          const target = body.target
          const designation = (target.designation || target.name || '').trim()
          const key = (target.type || '').trim().toLowerCase() + '|' + designation.toLowerCase()
          plan.targets.push({
            targetKey: key, designation, name: target.name || designation,
            nameI18n: target.nameI18n || designation, type: target.type || '',
            objtype: target.objtype || '', catalogId: target.catalogId || designation,
            magnitude: target.magnitude ?? -999, constellation: target.constellation || '',
            priority: target.priority || '', plannedDate: target.plannedDate || '',
            notes: target.notes || '', addedAt: 2
          })
        } else {
          const target = plan.targets.find((item) => item.targetKey === body.targetKey)
          if (target) Object.assign(target, body.target)
        }
      }
      onOk({ ok: true })
    },
    requestInteractive() {},
    requestLongRunning() {},
    fire() {}
  }
  return port
}

test('satellite transit import maps the transited body and forecast notes', () => {
  const solar = m.observationPlanTargetFromSatelliteTransit(satelliteItem(), 'zh')
  assert.ok(solar)
  assert.equal(solar.designation, 'Sun')
  assert.equal(solar.name, 'Sun')
  assert.equal(solar.nameI18n, '太阳')
  assert.equal(solar.type, 'Planet')
  assert.equal(solar.objtype, '行星')
  assert.equal(solar.catalogId, 'Sun')
  assert.equal(solar.magnitude, -999)
  assert.equal(solar.hasManualCoords, false)
  assert.equal(solar.plannedDate, expectedDate(JD, 'Earth', false))
  assert.match(solar.notes, /卫星凌日/)
  assert.match(solar.notes, /国际空间站 ISS 凌太阳/)
  assert.match(solar.notes, /最大时刻 \d{4}-\d{2}-\d{2} \d{2}:\d{2}/)
  assert.match(solar.notes, /持续 1\.2 s/)
  assert.match(solar.notes, /最小角距 0\.01°/)
  assert.match(solar.notes, /高置信度/)
  assert.ok(solar.notes.length <= 300)

  const lunar = m.observationPlanTargetFromSatelliteTransit(
    satelliteItem({ kind: 'satellite-lunar-transit', subtype: 'lunar', target: 'moon' }), 'zh')
  assert.equal(lunar.designation, 'Moon')
  assert.equal(lunar.nameI18n, '月亮')
  assert.match(lunar.notes, /卫星凌月/)

  const planet = m.observationPlanTargetFromSatelliteTransit(
    satelliteItem({ kind: 'satellite-planet-transit', subtype: 'jupiter', target: 'jupiter' }), 'en')
  assert.equal(planet.designation, 'Jupiter')
  assert.equal(planet.nameI18n, 'Jupiter')
  assert.match(planet.notes, /Satellite planet transit/)
  assert.match(planet.notes, /ISS \(ZARYA\) transits Jupiter/)
  assert.match(planet.notes, /Source OEM/)

  const mars = m.observationPlanTargetFromSatelliteTransit(
    satelliteItem({ observerPlanet: 'Mars', target: 'sun' }), 'zh')
  assert.equal(mars.plannedDate, expectedDate(JD, 'Mars', true))
  assert.match(mars.notes, /观测星球：火星/)
  assert.match(mars.notes, /UTC/)

  assert.equal(m.observationPlanTargetFromSatelliteTransit(
    satelliteItem({ kind: 'satellite-planet-transit', target: '', subtype: '' }), 'zh'), null)
  assert.equal(m.observationPlanTargetFromSatelliteTransit(
    satelliteItem({ jd: 0, maxJd: 0, bestJd: 0 }), 'zh'), null)
})

test('occultation forecast import maps occulted star/planet/satellite and notes', () => {
  const lunarStar = m.observationPlanTargetFromOccultationForecast(forecastItem(), 'zh', {
    provider: 'Local sample dataset', product: 'fixture', version: 'v1',
    license: 'CC0', attribution: 'Stellarium OHOS test fixture', updatedAt: ''
  })
  assert.ok(lunarStar)
  assert.equal(lunarStar.designation, 'HIP 21421')
  assert.equal(lunarStar.name, 'Aldebaran')
  assert.equal(lunarStar.nameI18n, 'Aldebaran')
  assert.equal(lunarStar.type, 'Star')
  assert.equal(lunarStar.objtype, '恒星')
  assert.equal(lunarStar.magnitude, 0.9)
  assert.equal(lunarStar.plannedDate, expectedDate(JD, 'Earth', false))
  assert.match(lunarStar.notes, /月掩星 · 月亮掩 Aldebaran/)
  assert.match(lunarStar.notes, /掩始 \d{2}:\d{2}:\d{2}/)
  assert.match(lunarStar.notes, /掩终 \d{2}:\d{2}:\d{2}/)
  assert.match(lunarStar.notes, /目标星等 0\.9 等/)
  assert.match(lunarStar.notes, /星等下降 3\.2 等/)
  assert.match(lunarStar.notes, /最小角距 12\.34″/)
  assert.match(lunarStar.notes, /本机端侧计算/)
  assert.match(lunarStar.notes, /来源 Stellarium OHOS test fixture/)
  assert.ok(lunarStar.notes.length <= 300)

  const lunarPlanet = m.observationPlanTargetFromOccultationForecast({
    kind: 'lunar-planet-occultation', target: 'Jupiter', occulter: 'Moon',
    jd: JD, sourceKind: 'local'
  }, 'zh')
  assert.equal(lunarPlanet.designation, 'Jupiter')
  assert.equal(lunarPlanet.nameI18n, '木星')
  assert.equal(lunarPlanet.type, 'Planet')
  assert.equal(lunarPlanet.objtype, '行星')
  assert.match(lunarPlanet.notes, /月掩行星 · 月亮掩 木星/)

  const planetStar = m.observationPlanTargetFromOccultationForecast({
    kind: 'planet-star-occultation', target: 'Sirius', targetId: 'HIP 32349',
    occulter: 'Jupiter', jd: JD, sourceKind: 'imported'
  }, 'en')
  assert.equal(planetStar.designation, 'HIP 32349')
  assert.equal(planetStar.name, 'Sirius')
  assert.equal(planetStar.type, 'Star')
  assert.match(planetStar.notes, /Planet-star occultation · Jupiter occults Sirius/)

  const planetSatellite = m.observationPlanTargetFromOccultationForecast({
    kind: 'planet-satellite-occultation', target: 'Io', occulter: 'Jupiter',
    jd: JD, sourceKind: 'local'
  }, 'zh')
  assert.equal(planetSatellite.designation, 'Io')
  assert.equal(planetSatellite.nameI18n, '木卫一')
  assert.equal(planetSatellite.type, 'Planet')
  assert.match(planetSatellite.notes, /行星掩卫星 · 木星掩 木卫一/)

  const asteroid = m.observationPlanTargetFromOccultationForecast({
    kind: 'asteroid-occultation', target: 'HIP 54321', occulterName: 'Ceres',
    jd: JD, sourceKind: 'imported', inBand: true, localVisible: true
  }, 'zh')
  assert.equal(asteroid.designation, 'HIP 54321')
  assert.equal(asteroid.type, 'Star')
  assert.match(asteroid.notes, /小行星掩星 · Ceres掩 HIP 54321/)
  assert.match(asteroid.notes, /带内可见/)

  assert.equal(m.observationPlanTargetFromOccultationForecast({ kind: 'lunar-occultation', jd: JD }, 'zh'), null)
  assert.equal(m.observationPlanTargetFromOccultationForecast(
    forecastItem({ kind: 'unknown-kind' }), 'zh'), null)
  assert.equal(m.observationPlanTargetFromOccultationForecast(forecastItem({ jd: 0, maxJd: 0 }), 'zh'), null)
})

test('eclipse and planetary transit imports map Sun/Moon targets and forecast notes', () => {
  const solar = m.observationPlanTargetFromEclipse(eclipseItem(), 'zh')
  assert.ok(solar)
  assert.equal(solar.designation, 'Sun')
  assert.equal(solar.nameI18n, '太阳')
  assert.equal(solar.type, 'Planet')
  assert.equal(solar.objtype, '行星')
  assert.equal(solar.plannedDate, expectedDate(JD, 'Earth', false))
  assert.match(solar.notes, /日全食 · 月亮遮掩太阳/)
  assert.match(solar.notes, /极大 \d{4}-\d{2}-\d{2} \d{2}:\d{2}/)
  assert.match(solar.notes, /初亏 \d{2}:\d{2}:\d{2}/)
  assert.match(solar.notes, /复圆 \d{2}:\d{2}:\d{2}/)
  assert.match(solar.notes, /持续 3\.2 分钟/)
  assert.match(solar.notes, /食分 0\.980/)
  assert.match(solar.notes, /本地可见/)
  assert.match(solar.notes, /太阳高度 25\.0°/)

  const lunar = m.observationPlanTargetFromEclipse(eclipseItem({
    kind: 'lunar', type: '偏食', magnitude: undefined, umbralMagnitude: 0.3,
    localMagnitude: undefined, localVisible: undefined, visibility: '可见',
    localSunAltitude: undefined, localMoonAltitude: 30,
    firstContactJd: undefined, lastContactJd: undefined,
    penumbralStartJd: JD - 0.02, penumbralEndJd: JD + 0.02, durationMin: 90
  }), 'zh')
  assert.equal(lunar.designation, 'Moon')
  assert.equal(lunar.nameI18n, '月亮')
  assert.equal(lunar.type, 'Planet')
  assert.match(lunar.notes, /月偏食 · 地球本影遮掩月亮/)
  assert.match(lunar.notes, /食甚/)
  assert.match(lunar.notes, /半影食始/)
  assert.match(lunar.notes, /食分 0\.300/)
  assert.match(lunar.notes, /月亮高度 30\.0°/)

  const offEarth = m.observationPlanTargetFromEclipse(eclipseItem({
    occulter: '木卫一', observerPlanet: 'Jupiter', observerPlanetZh: '木星'
  }), 'zh')
  assert.equal(offEarth.designation, 'Sun')
  assert.equal(offEarth.plannedDate, expectedDate(JD, 'Jupiter', true))
  assert.match(offEarth.notes, /观测星球：木星/)
  assert.match(offEarth.notes, /木卫一日全食 · 木卫一遮掩太阳/)
  assert.match(offEarth.notes, /UTC/)

  assert.equal(m.observationPlanTargetFromEclipse(eclipseItem({ kind: 'unknown' }), 'zh'), null)
  assert.equal(m.observationPlanTargetFromEclipse(eclipseItem({ jd: 0 }), 'zh'), null)

  const venus = m.observationPlanTargetFromPlanetaryTransit(planetaryTransit(), 'zh')
  assert.ok(venus)
  assert.equal(venus.designation, 'Sun')
  assert.equal(venus.nameI18n, '太阳')
  assert.equal(venus.type, 'Planet')
  assert.match(venus.notes, /金星凌日 · 金星 凌太阳/)
  assert.match(venus.notes, /C1 \d{2}:\d{2}:\d{2}/)
  assert.match(venus.notes, /C4 \d{2}:\d{2}:\d{2}/)
  assert.match(venus.notes, /持续 300\.0 分钟/)
  assert.match(venus.notes, /食分 0\.000/)
  assert.match(venus.notes, /最小角距 0\.012°/)
  assert.match(venus.notes, /本地可见 200\.0 分钟/)
  assert.match(venus.notes, /当前观测点可见/)

  const en = m.observationPlanTargetFromPlanetaryTransit(planetaryTransit(), 'en')
  assert.match(en.notes, /Venus transit · Venus transits Sun/)
  assert.match(en.notes, /Visible from this site/)

  const mars = m.observationPlanTargetFromPlanetaryTransit(planetaryTransit({
    planet: 'Mercury', observerPlanet: 'Mars', observerPlanetZh: '火星'
  }), 'zh')
  assert.equal(mars.plannedDate, expectedDate(JD, 'Mars', true))
  assert.match(mars.notes, /观测星球：火星/)

  assert.equal(m.observationPlanTargetFromPlanetaryTransit(planetaryTransit({ jd: 0, middleJd: 0 }), 'zh'), null)
})

test('calendar event import reuses result mappings and handles eclipse events', () => {
  const eventOcc = {
    id: 'occ-event', kind: 'lunar-occultation', title: '月掩 Aldebaran', jd: JD,
    occultation: {
      provider: 'Native predictor', product: 'OccultationEngine', version: 'v1',
      license: 'GPL', attribution: 'Stellarium OHOS', updatedAt: '',
      item: forecastItem()
    }
  }
  const mappedOcc = m.observationPlanTargetFromCalendarEvent(eventOcc, 'zh')
  assert.equal(mappedOcc.designation, 'HIP 21421')
  assert.match(mappedOcc.notes, /来源 Stellarium OHOS/)

  const mappedSat = m.observationPlanTargetFromCalendarEvent({
    id: 'sat-event', kind: 'satellite-solar-transit', title: 'ISS 凌日', jd: JD,
    satelliteTransit: { satelliteId: '25544', satelliteName: 'ISS (ZARYA)', resultItem: satelliteItem() }
  }, 'zh')
  assert.equal(mappedSat.designation, 'Sun')
  assert.match(mappedSat.notes, /国际空间站 ISS 凌太阳/)

  const mappedSatSynthetic = m.observationPlanTargetFromCalendarEvent({
    id: 'sat-event-2', kind: 'satellite-lunar-transit', title: 'CSS 凌月',
    jd: JD, target: 'Moon', observerPlanet: 'Earth',
    satelliteTransit: {
      satelliteId: '48274', satelliteName: 'CSS (TIANHE)', durationSec: 2.0,
      localVisible: true, targetAltitudeDeg: 40, sunAltitudeDeg: -5,
      separationDeg: 0.2, propagationSource: 'tle', confidence: 'medium'
    }
  }, 'zh')
  assert.equal(mappedSatSynthetic.designation, 'Moon')
  assert.match(mappedSatSynthetic.notes, /中国空间站 天宫 凌月亮/)

  const mappedSolar = m.observationPlanTargetFromCalendarEvent({
    id: 'solar-event', kind: 'solar-eclipse', title: '日全食', jd: JD,
    eclipseMagnitude: 1.01, localMagnitude: 0.95, localVisible: true,
    localMaxAlt: 22, eclipseStartAt: Math.round((JD - 0.01 - 2440587.5) * 86400000),
    eclipseEndAt: Math.round((JD + 0.01 - 2440587.5) * 86400000), observerPlanet: 'Earth'
  }, 'zh')
  assert.equal(mappedSolar.designation, 'Sun')
  assert.match(mappedSolar.notes, /日全食 · 月亮遮掩太阳/)
  assert.match(mappedSolar.notes, /开始 \d{2}:\d{2}:\d{2}/)
  assert.match(mappedSolar.notes, /结束 \d{2}:\d{2}:\d{2}/)
  assert.match(mappedSolar.notes, /食分 1\.010/)
  assert.match(mappedSolar.notes, /本地食分 0\.950/)
  assert.match(mappedSolar.notes, /太阳高度 22\.0°/)

  const mappedLunar = m.observationPlanTargetFromCalendarEvent({
    id: 'lunar-event', kind: 'lunar-eclipse', title: '月全食', jd: JD,
    umbralMagnitude: 1.2, localVisible: false, localMaxAlt: -10, observerPlanet: 'Earth'
  }, 'zh')
  assert.equal(mappedLunar.designation, 'Moon')
  assert.match(mappedLunar.notes, /月全食 · 地球本影遮掩月亮/)
  assert.match(mappedLunar.notes, /食分 1\.200/)
  assert.match(mappedLunar.notes, /本地不可见/)

  assert.equal(m.observationPlanTargetFromCalendarEvent({
    id: 'phase', kind: 'moon-phase', title: '满月', jd: JD
  }, 'zh'), null)
})

test('notes are capped at 300 chars, drop low-priority clauses and never split surrogate pairs', () => {
  const long = m.observationPlanEventNotes('zh',
    ['首句', '第二句'], ['细节' + '很'.repeat(400)], ['来源'])
  assert.ok(long.length <= 300)
  assert.match(long, /^首句；第二句/)
  assert.ok(!long.includes('来源'))

  const emoji = m.observationPlanEventNotes('en', ['Core ' + '😀'.repeat(200)], [], [])
  assert.ok(emoji.length <= 300)
  assert.equal(emoji.endsWith('…'), true)
  for (let i = 0; i < emoji.length; i++) {
    const code = emoji.charCodeAt(i)
    if (code >= 0xD800 && code <= 0xDBFF) {
      const next = emoji.charCodeAt(i + 1)
      assert.ok(next >= 0xDC00 && next <= 0xDFFF, 'lone high surrogate at ' + i)
      i += 1
    } else {
      assert.ok(code < 0xDC00 || code > 0xDFFF, 'lone low surrogate at ' + i)
    }
  }

  const longTarget = m.observationPlanTargetFromOccultationForecast(forecastItem({
    target: 'X' + '星'.repeat(400), targetId: ''
  }), 'zh')
  assert.ok(longTarget.notes.length <= 300)
})

test('observationPlanEventDate uses UTC for non-Earth observers and rejects invalid JD', () => {
  assert.equal(m.observationPlanEventDate(JD, 'Earth'), expectedDate(JD, 'Earth', false))
  assert.equal(m.observationPlanEventDate(JD, 'Mars'), expectedDate(JD, 'Mars', true))
  assert.equal(m.observationPlanEventDate(JD, ''), expectedDate(JD, 'Earth', false))
  assert.equal(m.observationPlanEventDate(0), '')
  assert.equal(m.observationPlanEventDate(NaN), '')
})

test('controller importEventTarget adds new targets and updates existing ones preserving priority', () => {
  const state = plannerState()
  const port = makePlannerPort(state)
  const plans = new m.ObservationPlanStore()
  const logs = new m.ObservationLogStore()
  const hints = []
  const controller = new m.ObservingPlannerController()
  controller.attach(port, plans, logs, {
    ensureObservingPanel: () => {},
    flashHint: (text) => hints.push(text)
  })
  assert.equal(controller.load(), true)

  // Existing Sun target: update date/notes only, preserve high priority and target fields.
  const eclipseTarget = m.observationPlanTargetFromEclipse(eclipseItem(), 'zh')
  assert.equal(controller.importEventTarget(eclipseTarget), true)
  const updateCall = port.calls.find((call) => call.name === 'updatePlanTarget')
  assert.ok(updateCall)
  const updatePayload = JSON.parse(updateCall.payload)
  assert.equal(updatePayload.targetKey, 'planet|sun')
  assert.deepEqual(updatePayload.target, {
    priority: 'high',
    plannedDate: eclipseTarget.plannedDate,
    notes: eclipseTarget.notes
  })
  assert.equal(port.calls.some((call) => call.name === 'addPlanTarget'), false)
  assert.equal(plans.activeTargets()[0].plannedDate, eclipseTarget.plannedDate)
  assert.equal(plans.activeTargets()[0].notes, eclipseTarget.notes)
  assert.equal(plans.activeTargets()[0].priority, 'high')
  assert.deepEqual(hints, ['obs_plan_import_updated'])

  // New target: add full mapped target with plannedDate and notes.
  const moonTarget = m.observationPlanTargetFromOccultationForecast({
    kind: 'lunar-planet-occultation', target: 'Jupiter', occulter: 'Moon', jd: JD, sourceKind: 'local'
  }, 'zh')
  assert.equal(controller.importEventTarget(moonTarget), true)
  const addCall = port.calls.find((call) => call.name === 'addPlanTarget')
  assert.ok(addCall)
  const addPayload = JSON.parse(addCall.payload)
  assert.equal(addPayload.target.designation, 'Jupiter')
  assert.equal(addPayload.target.type, 'Planet')
  assert.equal(addPayload.target.plannedDate, moonTarget.plannedDate)
  assert.equal(addPayload.target.notes, moonTarget.notes)
  assert.equal(plans.activeTargets().some((target) => target.targetKey === 'planet|jupiter'), true)
  assert.deepEqual(hints, ['obs_plan_import_updated', 'obs_plan_import_added'])

  // Invalid target is rejected without issuing a command.
  const callCount = port.calls.length
  assert.equal(controller.importEventTarget({ designation: '', name: '', type: 'Planet', plannedDate: '2026-01-01', notes: 'x' }), false)
  assert.equal(controller.importEventTarget({ designation: 'Sun', type: 'Planet', plannedDate: '', notes: 'x' }), false)
  assert.equal(port.calls.length, callCount)
  assert.deepEqual(hints.slice(-2), ['obs_plan_import_failed', 'obs_plan_import_failed'])

  // No active plan: refresh the snapshot once, then fail gracefully instead of creating one.
  plans.applyState({ ok: true, activePlanId: '', plans: [] })
  port.setState({ ...state, activePlanId: '', plans: [] })
  const noPlanCalls = port.calls.length
  assert.equal(controller.importEventTarget(moonTarget), false)
  assert.equal(port.calls.slice(noPlanCalls).some((call) =>
    call.name === 'addPlanTarget' || call.name === 'updatePlanTarget'), false)
  assert.equal(port.calls.slice(noPlanCalls).some((call) => call.name === 'getObservingPlannerState'), true)
  assert.equal(hints[hints.length - 1], 'obs_plan_import_no_plan')
})

test('controller hydrates plans before importing when the plan store was never loaded', () => {
  const port = makePlannerPort(plannerState([]))
  const plans = new m.ObservationPlanStore()
  const logs = new m.ObservationLogStore()
  const hints = []
  const controller = new m.ObservingPlannerController()
  controller.attach(port, plans, logs, { ensureObservingPanel: () => {}, flashHint: (text) => hints.push(text) })
  assert.equal(plans.activePlan(), null)
  const target = m.observationPlanTargetFromOccultationForecast({
    kind: 'lunar-planet-occultation', target: 'Jupiter', occulter: 'Moon', jd: JD, sourceKind: 'local'
  }, 'zh')
  assert.equal(controller.importEventTarget(target), true)
  assert.equal(port.calls.some((call) => call.name === 'getObservingPlannerState'), true)
  assert.equal(port.calls.some((call) => call.name === 'addPlanTarget'), true)
  assert.equal(plans.activeTargets().some((item) => item.targetKey === 'planet|jupiter'), true)
  assert.deepEqual(hints, ['obs_plan_import_added'])
})

test('controller treats only the active plan for duplicate updates', () => {
  const otherPlan = {
    id: 'p2', name: '其他计划', description: '', creationDate: '', lastEdit: '',
    targets: [planTarget({ targetKey: 'planet|jupiter', designation: 'Jupiter', name: 'Jupiter', nameI18n: '木星', priority: 'low' })]
  }
  const port = makePlannerPort(plannerState([], 'p1', [otherPlan]))
  const plans = new m.ObservationPlanStore()
  const logs = new m.ObservationLogStore()
  const controller = new m.ObservingPlannerController()
  controller.attach(port, plans, logs, { ensureObservingPanel: () => {}, flashHint: () => {} })
  controller.load()
  const target = m.observationPlanTargetFromOccultationForecast({
    kind: 'lunar-planet-occultation', target: 'Jupiter', occulter: 'Moon', jd: JD, sourceKind: 'local'
  }, 'zh')
  assert.equal(controller.importEventTarget(target), true)
  assert.equal(port.calls.some((call) => call.name === 'addPlanTarget'), true)
  assert.equal(port.calls.some((call) => call.name === 'updatePlanTarget'), false)
})

test('detail actions, host forwarding, I18n keys and docs are wired without new native commands', () => {
  const model = read('common/derive/occultationDetailModel.ets')
  assert.match(model, /observingPlanEnabled\?: boolean/)
  assert.match(model, /occultation-event-import-plan/)
  assert.match(model, /导入观测计划/)
  assert.match(model, /Import to observing plan/)

  const panel = read('panels/astro/OccultationEventsPanel.ets')
  assert.match(panel, /observationPlanTargetFromSatelliteTransit/)
  assert.match(panel, /observationPlanTargetFromOccultationForecast/)
  assert.match(panel, /importEventTarget: \(target: ObservationPlanTargetInput\) => boolean/)
  assert.match(panel, /occultation-event-import-plan/)

  const eclipseFeature = read('panels/astro/features/AstroEclipseTransit.ets')
  assert.match(eclipseFeature, /astro-eclipse-import-plan/)
  assert.match(eclipseFeature, /astro-planetary-transit-import-plan/)
  assert.match(eclipseFeature, /observationPlanTargetFromEclipse/)
  assert.match(eclipseFeature, /observationPlanTargetFromPlanetaryTransit/)
  assert.match(eclipseFeature, /importEventTarget/)

  const calendar = read('panels/panels/AstronomyCalendarPanel.ets')
  assert.match(calendar, /calendar-eclipse-import-plan/)
  assert.match(calendar, /occultation-event-import-plan/)
  assert.match(calendar, /observationPlanTargetFromCalendarEvent/)
  assert.match(calendar, /importEventTarget\?\(target: ObservationPlanTargetInput\): boolean/)

  const host = read('pages/MainWindowNativeNode.ets')
  assert.equal((host.match(/this\.observingPlannerCtl\(\)\.importEventTarget\(target\)/g) || []).length >= 2, true)
  assert.equal((host.match(/importEventTarget: \(target: ObservationPlanTargetInput\): boolean =>/g) || []).length >= 2, true)

  const astroPanel = read('panels/astro/AstroPanel.ets')
  assert.match(astroPanel, /importEventTarget: \(target: ObservationPlanTargetInput\) => boolean/)
  assert.equal((astroPanel.match(/importEventTarget: \(target: ObservationPlanTargetInput\) => this\.host\.importEventTarget\(target\)/g) || []).length, 3)

  const satelliteFeature = read('panels/astro/features/AstroSatelliteTransits.ets')
  const occultationFeature = read('panels/astro/features/AstroOccultationCalc.ets')
  assert.match(satelliteFeature, /importEventTarget/)
  assert.match(occultationFeature, /importEventTarget/)

  const controller = read('capability/ObservingPlannerController.ets')
  assert.match(controller, /importEventTarget\(target: ObservationPlanTargetInput\): boolean/)
  assert.match(controller, /obs_plan_import_updated/)
  assert.match(controller, /obs_plan_import_added/)
  assert.match(controller, /obs_plan_import_failed/)
  assert.match(controller, /obs_plan_import_no_plan/)

  const i18n = read('capability/I18n.ets')
  for (const key of ['obs_plan_import_action', 'obs_plan_import_added', 'obs_plan_import_updated',
    'obs_plan_import_failed', 'obs_plan_import_no_plan']) {
    assert.match(i18n, new RegExp("'" + key + "'"))
  }
  for (const lang of ["'en'", "'zh_CN'", "'zh_HK'", "'zh_TW'", "'ja'", "'ko'", "'fr'", "'de'", "'es'", "'ru'"]) {
    const line = i18n.split('\n').find((text) => text.includes("'obs_plan_import_action'")) || ''
    assert.ok(line.includes(lang), 'missing language ' + lang)
  }

  // No new native command or C++ planner changes are required for this import.
  const catalog = readFileSync(new URL('../src/StelOhosCommandCatalog.hpp', import.meta.url), 'utf8')
  assert.match(catalog, /addPlanTarget/)
  assert.match(catalog, /updatePlanTarget/)
  const plannerCpp = readFileSync(new URL('../plugins/ObservingPlanner/src/ObservingPlanner.cpp', import.meta.url), 'utf8')
  assert.doesNotMatch(plannerCpp, /importEventTarget|eventNotes/)
})
