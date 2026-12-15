#!/usr/bin/env node
import assert from 'node:assert/strict'
import { existsSync, readFileSync } from 'node:fs'
import { dirname, resolve } from 'node:path'
import { fileURLToPath } from 'node:url'
import { stripTypeScriptTypes } from 'node:module'

const scriptDir = dirname(fileURLToPath(import.meta.url))
const repoRoot = resolve(scriptDir, '..')
const requireNw = process.argv.includes('--require-nightwindow')

function resolveNightWindowRoot() {
  const candidates = [
    process.env.NIGHTWINDOW_ROOT,
    resolve(repoRoot, '..', 'Documents', 'nightwindow'),
    resolve(repoRoot, '..', 'nightwindow')
  ].filter(Boolean)
  for (const dir of candidates) {
    const scorePath = resolve(dir, 'entry/src/main/ets/core/score/Score.ets')
    if (existsSync(scorePath)) return dir
  }
  return ''
}

function toDataUrl(jsCode) {
  return 'data:text/javascript;base64,' + Buffer.from(jsCode, 'utf8').toString('base64')
}

function stripArkTs(src) {
  return stripTypeScriptTypes(
    src
      .replace(/^\s*@ObservedV2\b[^\n]*$/gm, '')
      .replace(/^\s*@Observed\b[^\n]*$/gm, '')
      .replace(/(^|\s)@Trace\s+/g, '$1')
  )
}

async function loadTsWithRewrites(absPath, rewrites = {}) {
  let src = readFileSync(absPath, 'utf8')
  for (const [spec, replacement] of Object.entries(rewrites)) {
    src = src.replaceAll(`'${spec}'`, `'${replacement}'`).replaceAll(`"${spec}"`, `"${replacement}"`)
  }
  return await import(toDataUrl(stripArkTs(src)))
}

function loadNightWindowI18nStubUrl() {
  const stub = `
    export class I18n {
      static isEn() { return false }
      static t(k) { return k }
      static grade(idx) { return ['极佳', '良', '一般', '差'][idx] ?? '差' }
      static limitFactor(idx) {
        return ['降水', '目标过低', '云量', '通透度', '视宁度', '湿度结露', '风速', '光污染', '月光'][idx] ?? ''
      }
      static moonPhase(age) { return String(age) }
      static targetName(name) { return name }
    }
  `
  return toDataUrl(stub)
}

function buildScenarioDay(ymd, tzOffsetMin, profile) {
  const hourly = []
  for (let i = 0; i < 24; i++) {
    const cloud = typeof profile.cloud === 'function' ? profile.cloud(i) : profile.cloud
    const cloudLow = profile.cloudLow !== undefined ? profile.cloudLow : cloud
    const cloudMid = profile.cloudMid !== undefined ? profile.cloudMid : 0
    const cloudHigh = profile.cloudHigh !== undefined ? profile.cloudHigh : 0
    const precip = typeof profile.precip === 'function' ? profile.precip(i) : (profile.precip ?? 0)
    hourly.push({
      time: i,
      cloud,
      cloudLow,
      cloudMid,
      cloudHigh,
      humidity: profile.humidity ?? 50,
      temp: profile.temp ?? 12,
      dewPoint: profile.dewPoint ?? 2,
      windSpeed: profile.windSpeed ?? 5,
      windDir: 90,
      precip,
      pressure: 1014
    })
  }
  return {
    date: `${ymd[0]}-${String(ymd[1]).padStart(2, '0')}-${String(ymd[2]).padStart(2, '0')}`,
    hourly,
    tzOffsetMin,
    transp: profile.transp ?? 0.85,
    seeing: profile.seeing ?? 1.5,
    aod: profile.aod ?? 0.14,
    aqi: profile.aqi ?? 35,
    pm25: profile.pm25 ?? 18,
    airCat: profile.airCat ?? '优'
  }
}

async function main() {
  const nwRoot = resolveNightWindowRoot()
  if (!nwRoot) {
    const msg = 'NightWindow sibling repo not found (set NIGHTWINDOW_ROOT to run cross-repo score parity)'
    if (requireNw) {
      console.error('FAIL:', msg)
      process.exit(1)
    }
    console.log('SKIP:', msg)
    return
  }

  const nwBase = resolve(nwRoot, 'entry/src/main/ets')
  const i18nUrl = loadNightWindowI18nStubUrl()

  // Load NightWindow pure modules in dependency order
  const coordSrc = readFileSync(resolve(nwBase, 'core/geo/Coord.ets'), 'utf8')
  const coordUrl = toDataUrl(stripArkTs(coordSrc))

  const modelsSrc = readFileSync(resolve(nwBase, 'core/data/Models.ets'), 'utf8')
  const modelsUrl = toDataUrl(stripArkTs(modelsSrc))

  const tzSrc = readFileSync(resolve(nwBase, 'core/astro/TzUtil.ets'), 'utf8')
    .replaceAll("'../geo/Coord'", `'${coordUrl}'`)
  const tzUrl = toDataUrl(stripArkTs(tzSrc))

  const astroSrc = readFileSync(resolve(nwBase, 'core/astro/Astro.ets'), 'utf8')
    .replaceAll("'../../common/I18n'", `'${i18nUrl}'`)
    .replaceAll("'./TzUtil'", `'${tzUrl}'`)
    .replace(/\bZonedParts\s*,\s*/g, '')
  const astroUrl = toDataUrl(stripArkTs(astroSrc))

  const nwScore = await loadTsWithRewrites(resolve(nwBase, 'core/score/Score.ets'), {
    '../data/Models': modelsUrl,
    '../astro/Astro': astroUrl,
    '../astro/TzUtil': tzUrl,
    '../../common/I18n': i18nUrl
  })
  const nwModels = await import(modelsUrl)
  const skyScore = await loadTsWithRewrites(resolve(repoRoot, 'harmonyos/ets-source/common/derive/nightWindowScore.ets'))
  const skyOffline = await loadTsWithRewrites(resolve(repoRoot, 'harmonyos/ets-source/common/derive/stargazingIndex.ets'))

  // Ensure cloud bias is 0 (baseline parity)
  if (typeof nwScore.setCloudBias === 'function') nwScore.setCloudBias(0)

  const places = [
    { name: 'Chengdu', lat: 30.57, lon: 104.07, tz: 480, bortle: 9 },
    { name: 'WestSichuan', lat: 30.05, lon: 101.96, tz: 480, bortle: 2 },
    { name: 'Beijing', lat: 39.90, lon: 116.41, tz: 480, bortle: 8 },
    { name: 'Tokyo', lat: 35.68, lon: 139.69, tz: 540, bortle: 7 },
    { name: 'Atacama', lat: -24.63, lon: -70.40, tz: -240, bortle: 1 },
    { name: 'Tromso', lat: 69.65, lon: 18.96, tz: 60, bortle: 4 }
  ]

  const dates = [
    [2026, 12, 9],  // winter new moon
    [2026, 12, 16], // winter first quarter
    [2026, 12, 24], // winter full moon
    [2026, 7, 15],  // summer Milky Way
    [2026, 3, 20],  // spring equinox
    [2026, 10, 10]  // autumn
  ]

  const profiles = [
    { name: 'clear_dry', cloud: 0, windSpeed: 2, humidity: 35, temp: 12, dewPoint: 0, precip: 0, aqi: 20, transp: 0.94, seeing: 1.2 },
    { name: 'variable_cloud', cloud: (i) => Math.round(15 + 50 * Math.abs(Math.sin(i / 4))), windSpeed: 12, humidity: 72, temp: 10, dewPoint: 5, precip: 0, aqi: 65, transp: 0.78, seeing: 2.1 },
    { name: 'overcast_urban', cloud: 92, windSpeed: 8, humidity: 82, temp: 14, dewPoint: 11, precip: 0, aqi: 145, transp: 0.55, seeing: 2.3 },
    { name: 'drizzle', cloud: 60, windSpeed: 7, humidity: 86, temp: 11, dewPoint: 9, precip: (i) => (i === 10 || i === 11 ? 0.25 : 0), aqi: 40 },
    { name: 'heavy_rain', cloud: 100, windSpeed: 14, humidity: 95, temp: 9, dewPoint: 8.5, precip: 2.5, aqi: 25 },
    { name: 'dew_frost', cloud: 10, windSpeed: 3, humidity: 96, temp: 5, dewPoint: 4.6, precip: 0, aqi: 30 },
    { name: 'high_wind', cloud: 5, windSpeed: 36, humidity: 40, temp: 8, dewPoint: -2, precip: 0, aqi: 22, seeing: 3.4 },
    { name: 'layered_clouds', cloud: 50, cloudLow: 10, cloudMid: 30, cloudHigh: 80, windSpeed: 9, humidity: 60, temp: 10, dewPoint: 3, precip: 0, aqi: 55 }
  ]

  // Verify DEEP_TARGETS catalog parity
  assert.equal(skyScore.NW_DEEP_TARGETS.length, nwScore.DEEP_TARGETS.length, 'DEEP_TARGETS length drifted')
  for (let i = 0; i < nwScore.DEEP_TARGETS.length; i++) {
    assert.equal(skyScore.NW_DEEP_TARGETS[i].nameZh, nwScore.DEEP_TARGETS[i].name)
    assert.equal(skyScore.NW_DEEP_TARGETS[i].ra, nwScore.DEEP_TARGETS[i].ra)
    assert.equal(skyScore.NW_DEEP_TARGETS[i].dec, nwScore.DEEP_TARGETS[i].dec)
    assert.equal(skyScore.NW_DEEP_TARGETS[i].kind, nwScore.DEEP_TARGETS[i].kind)
  }

  let pairChecks = 0
  let bestTonightChecks = 0

  for (let pIdx = 0; pIdx < places.length; pIdx++) {
    const place = places[pIdx]
    const ymd = dates[pIdx % dates.length]
    const nwCity = new nwModels.City(place.name, place.lat, place.lon, place.bortle, 0)

    for (const profile of profiles) {
      const day = buildScenarioDay(ymd, place.tz, profile)
      let nwBest = null
      let nwBestWin = null
      let nwBestTarget = null

      for (let tIdx = 0; tIdx < nwScore.DEEP_TARGETS.length; tIdx++) {
        const nwT = nwScore.DEEP_TARGETS[tIdx]
        const skyT = skyScore.NW_DEEP_TARGETS[tIdx]
        const label = `${place.name} ${day.date} ${profile.name} ${nwT.name}`

        const nwWin = nwScore.windowFor(day, nwCity, nwT, ymd)
        const skyWin = skyScore.nwWindowFor(day, place.lat, place.lon, skyT, ymd)

        if (nwWin === null) {
          assert.equal(skyWin, null, `[window null mismatch] ${label}`)
        } else {
          assert.ok(skyWin !== null, `[window missing] ${label}`)
          assert.equal(skyWin.start, nwWin.start, `[window.start] ${label}`)
          assert.equal(skyWin.end, nwWin.end, `[window.end] ${label}`)
          assert.equal(skyWin.text, nwWin.text, `[window.text] ${label}`)
        }

        const nwRes = nwScore.scoreFor(day, nwCity, nwT, nwWin, ymd)
        const skyRes = skyScore.nwScoreFor(day, place.lat, place.lon, place.bortle, skyT, skyWin, ymd)

        assert.equal(skyRes.total, nwRes.total, `[total] ${label}`)
        assert.equal(skyRes.weather, nwRes.weather, `[weather] ${label}`)
        assert.equal(skyRes.sky, nwRes.sky, `[sky] ${label}`)
        assert.equal(skyRes.cloudPct, nwRes.cloudPct, `[cloudPct] ${label}`)
        assert.equal(skyRes.bortle, nwRes.bortle, `[bortle] ${label}`)
        assert.equal(skyRes.wet, nwRes.wet, `[wet] ${label}`)
        assert.equal(skyRes.gradeZh, nwRes.grade, `[grade] ${label}`)
        assert.equal(skyRes.limitZh, nwRes.limit, `[limit] ${label}`)
        pairChecks++

        const nwWinText = nwRes.wet || nwWin === null ? '' : nwWin.text
        const nwBestWinText = nwBest === null || nwBest.wet || nwBestWin === null ? '' : nwBestWin.text
        if (nwBest === null || nwRes.total > nwBest.total ||
            (nwRes.total === nwBest.total && nwWinText.length > 0 && nwBestWinText.length === 0)) {
          nwBest = nwRes
          nwBestWin = nwWin
          nwBestTarget = nwT
        }
      }

      // Verify nwScoreBestTonight picks the exact same best tonight result
      // Pick local 21:00 on ymd as epochMs so nwCurrentNightYmd resolves to exact ymd
      const utcMs = Date.UTC(ymd[0], ymd[1] - 1, ymd[2], 21, 0, 0) - place.tz * 60000
      const skyBest = skyScore.nwScoreBestTonight(day, place.lat, place.lon, place.bortle, utcMs)
      assert.equal(skyBest.total, nwBest.total, `[bestTonight.total] ${place.name} ${profile.name}`)
      assert.equal(skyBest.weather, nwBest.weather, `[bestTonight.weather] ${place.name} ${profile.name}`)
      assert.equal(skyBest.sky, nwBest.sky, `[bestTonight.sky] ${place.name} ${profile.name}`)
      assert.equal(skyBest.targetNameZh, nwBestTarget.name, `[bestTonight.target] ${place.name} ${profile.name}`)
      bestTonightChecks++
    }
  }

  // Verify offline Bortle sky-score formula parity (moonless night)
  for (let bortle = 1; bortle <= 9; bortle++) {
    const expectedSky = Math.round(((10 - bortle) / 9) * 100)
    const offline = skyOffline.computeStargazingIndex({
      onEarth: true,
      sunAltitudeDeg: -30,
      moonAltitudeDeg: -20,
      moonIlluminationPct: 0,
      bortleScale: bortle,
      estimatedBortle: bortle,
      estimatedBortleCity: '',
      viirsBortleFloat: bortle,
      realisticStarVisibility: true,
      language: 'zh_CN'
    })
    assert.equal(offline.score, expectedSky, `[offline skyBase parity] Bortle ${bortle}`)
  }

  console.log(
    `OK: NightWindow <-> Sky Instrument score parity verified (${pairChecks} target-scenario pairs, ` +
    `${bestTonightChecks} best-tonight selections, 9 Bortle offline checks, 0 drift)`
  )
}

main().catch((err) => {
  console.error('FAIL:', err && err.stack ? err.stack : err)
  process.exit(1)
})
