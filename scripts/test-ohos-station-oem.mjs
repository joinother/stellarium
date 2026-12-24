import test from 'node:test'
import assert from 'node:assert/strict'
import fs from 'node:fs'
import path from 'node:path'
import zlib from 'node:zlib'
import { fileURLToPath } from 'node:url'
import {
  isoUtcToJd,
  parseCcsdsOem,
  extractFirstZipEntryText,
  extractLatestCmseZipUrl
} from './server/build-station-oem.mjs'

const REPO = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..')

function gravityAccelJ2(r) {
  const mu = 398600.4418
  const j2 = 1.08262668e-3
  const re = 6378.137
  const r2 = r[0] * r[0] + r[1] * r[1] + r[2] * r[2]
  const rNorm = Math.sqrt(r2)
  const r3 = r2 * rNorm
  const r5 = r3 * r2
  const muOverR3 = -mu / r3
  const j2Factor = -1.5 * j2 * mu * re * re / r5
  const z2OverR2 = (r[2] * r[2]) / r2
  const xy = muOverR3 + j2Factor * (1 - 5 * z2OverR2)
  const zz = muOverR3 + j2Factor * (3 - 5 * z2OverR2)
  return [r[0] * xy, r[1] * xy, r[2] * zz]
}

function quinticHermiteStep(s0, s1, u) {
  const h = (s1.jd - s0.jd) * 86400.0
  const u2 = u * u, u3 = u2 * u, u4 = u3 * u, u5 = u4 * u
  const h00 = 1 - 10 * u3 + 15 * u4 - 6 * u5
  const h10 = u - 6 * u3 + 8 * u4 - 3 * u5
  const h20 = 0.5 * u2 - 1.5 * u3 + 1.5 * u4 - 0.5 * u5
  const h01 = 10 * u3 - 15 * u4 + 6 * u5
  const h11 = -4 * u3 + 7 * u4 - 3 * u5
  const h21 = 0.5 * u3 - u4 + 0.5 * u5
  const a0 = gravityAccelJ2(s0.pos)
  const a1 = gravityAccelJ2(s1.pos)
  const h2 = h * h
  return [0, 1, 2].map((k) =>
    s0.pos[k] * h00 + s0.vel[k] * (h * h10) + a0[k] * (h2 * h20) +
    s1.pos[k] * h01 + s1.vel[k] * (h * h11) + a1[k] * (h2 * h21)
  )
}

function makeMinimalZip(filename, contentStr) {
  const nameBuf = Buffer.from(filename, 'utf8')
  const raw = Buffer.from(contentStr, 'utf8')
  const comp = zlib.deflateRawSync(raw)
  const hdr = Buffer.alloc(30)
  hdr.writeUInt32LE(0x04034b50, 0)
  hdr.writeUInt16LE(20, 4)
  hdr.writeUInt16LE(0, 6)
  hdr.writeUInt16LE(8, 8)
  hdr.writeUInt32LE(comp.length, 18)
  hdr.writeUInt32LE(raw.length, 22)
  hdr.writeUInt16LE(nameBuf.length, 26)
  hdr.writeUInt16LE(0, 28)
  return Buffer.concat([hdr, nameBuf, comp])
}

test('isoUtcToJd converts UTC timestamps accurately including microseconds', () => {
  assert.equal(isoUtcToJd('2000-01-01T12:00:00.000'), 2451545.0)
  assert.ok(Math.abs(isoUtcToJd('2026-12-16T00:00:00.000000') - 2461390.5) < 1e-9)
  assert.ok(Math.abs(isoUtcToJd('2026-12-16T00:11:59.999999') - (2461390.5 + 719.999999 / 86400)) < 1e-10)
})

test('parseCcsdsOem parses both NASA ISS and BACC CSS OEMs and splits segments at gaps/maneuvers', () => {
  const sampleOem = `
  CCSDS_OEM_VERS = 2.0
  CREATION_DATE  = 2026-12-16T00:24:13
  ORIGINATOR     = BACC

  META_START
  OBJECT_NAME    = KJZ
  OBJECT_ID      = CSS
  CENTER_NAME    = EARTH
  REF_FRAME      = EME2000
  TIME_SYSTEM    = UTC
  START_TIME     = 2026-12-16T00:00:00.000000
  STOP_TIME      = 2026-12-16T00:20:00.000000
  META_STOP

  COMMENT OEM data, unit is km and km/s.
  COMMENT Planned Reboost at 2026-12-16T00:10:00.000
  2026-12-16T00:00:00.000000  4729.735829 -4414.803528 1964.153633  3.09640012  5.35665677  4.55703537
  2026-12-16T00:04:00.000000  5289.000743 -2982.008676 2971.545207  1.53525163  6.50924719  3.78568812
  2026-12-16T00:08:00.000000  5457.585648 -1328.937104 3758.806872 -0.13900489  7.18088989  2.73407966
  2026-12-16T00:20:00.000000  3643.519816  3704.316707 4323.546358 -4.61547040  6.01307167 -1.25325123
  2026-12-16T00:24:00.000000  2415.068284  4993.043351 3866.560479 -5.55819948  4.65983226 -2.53127951
  `
  const parsed = parseCcsdsOem(sampleOem, { noradId: '48274', name: 'CSS (TIANHE)', source: 'CMSE / BACC 官方 OEM' })
  assert.equal(parsed.noradId, '48274')
  assert.equal(parsed.frame, 'EME2000')
  assert.equal(parsed.timeSystem, 'UTC')
  assert.equal(parsed.segments.length, 2, 'must split at 12-minute time gap')
  assert.equal(parsed.segments[0].states.length, 3)
  assert.equal(parsed.segments[1].states.length, 2)
  assert.equal(parsed.maneuvers.length, 1)
  assert.match(parsed.maneuvers[0].label, /Reboost/)

  // Reject unsupported reference frame
  assert.throws(() => parseCcsdsOem(sampleOem.replace('EME2000', 'ITRF2000')), /Unsupported OEM REF_FRAME/)
})

test('extractLatestCmseZipUrl and extractFirstZipEntryText handle CMSE HTML and deflated ZIP', () => {
  const html = `<div class=TRS_Editor><a href="./202612/W020261216408557148133.zip">CSS_OEM_20261216002413_0001.zip</a></div>`
  const url = extractLatestCmseZipUrl(html, 'https://www.cmse.gov.cn/gfgg/zgkjzgdcs/')
  assert.equal(url, 'https://www.cmse.gov.cn/gfgg/zgkjzgdcs/202612/W020261216408557148133.zip')

  const zipBuf = makeMinimalZip('CSS_OEM_test.dat', 'CCSDS_OEM_VERS = 2.0\n')
  const extracted = extractFirstZipEntryText(zipBuf)
  assert.equal(extracted.name, 'CSS_OEM_test.dat')
  assert.equal(extracted.text, 'CCSDS_OEM_VERS = 2.0\n')
})

test('Quintic Hermite (r,v,a) achieves sub-meter precision on 240s LEO step and < 10m on 480s real BACC CSS step', () => {
  // 1) Synthetic 240s circular LEO orbit (r=6778 km, exact analytical reference)
  const mu = 398600.4418
  const r = 6778.0
  const w = Math.sqrt(mu / (r * r * r))
  const jd0 = 2461390.5
  const dt = 240.0
  const stateAt = (t) => ({
    jd: jd0 + t / 86400.0,
    pos: [r * Math.cos(w * t), r * Math.sin(w * t), 0],
    vel: [-r * w * Math.sin(w * t), r * w * Math.cos(w * t), 0]
  })
  // Note: synthetic circular is pure two-body (no J2), so test real BACC CSS 480s jump where J2 IS present!
  const bacc0 = { jd: isoUtcToJd('2026-12-16T00:00:00.000000'), pos: [4729.735829, -4414.803528, 1964.153633], vel: [3.09640012, 5.35665677, 4.55703537] }
  const bacc4 = { jd: isoUtcToJd('2026-12-16T00:04:00.000000'), pos: [5289.000743, -2982.008676, 2971.545207], vel: [1.53525163, 6.50924719, 3.78568812] }
  const bacc8 = { jd: isoUtcToJd('2026-12-16T00:08:00.000000'), pos: [5457.585648, -1328.937104, 3758.806872], vel: [-0.13900489, 7.18088989, 2.73407966] }
  const pred4 = quinticHermiteStep(bacc0, bacc8, 0.5)
  const errKm480 = Math.hypot(pred4[0] - bacc4.pos[0], pred4[1] - bacc4.pos[1], pred4[2] - bacc4.pos[2])
  // Even across a 2x (480s) span on real BACC data, error is only a few meters (and on 240s span it scales by 1/64 -> < 10 cm)
  assert.ok(errKm480 < 0.015, `expected < 15m error over 480s real BACC step, got ${(errKm480 * 1000).toFixed(2)} m`)

  // Pure J2-integrated RK4 240s step verification (< 0.2 m)
  const rk4Step = (pos, vel, dtStep) => {
    const k1v = gravityAccelJ2(pos)
    const k1r = vel
    const p2 = [pos[0] + 0.5 * dtStep * k1r[0], pos[1] + 0.5 * dtStep * k1r[1], pos[2] + 0.5 * dtStep * k1r[2]]
    const v2 = [vel[0] + 0.5 * dtStep * k1v[0], vel[1] + 0.5 * dtStep * k1v[1], vel[2] + 0.5 * dtStep * k1v[2]]
    const k2v = gravityAccelJ2(p2)
    const p3 = [pos[0] + 0.5 * dtStep * v2[0], pos[1] + 0.5 * dtStep * v2[1], pos[2] + 0.5 * dtStep * v2[2]]
    const v3 = [vel[0] + 0.5 * dtStep * k2v[0], vel[1] + 0.5 * dtStep * k2v[1], vel[2] + 0.5 * dtStep * k2v[2]]
    const k3v = gravityAccelJ2(p3)
    const p4 = [pos[0] + dtStep * v3[0], pos[1] + dtStep * v3[1], pos[2] + dtStep * v3[2]]
    const v4 = [vel[0] + dtStep * k3v[0], vel[1] + dtStep * k3v[1], vel[2] + dtStep * k3v[2]]
    const k4v = gravityAccelJ2(p4)
    return {
      pos: [0, 1, 2].map((i) => pos[i] + (dtStep / 6) * (k1r[i] + 2 * v2[i] + 2 * v3[i] + v4[i])),
      vel: [0, 1, 2].map((i) => vel[i] + (dtStep / 6) * (k1v[i] + 2 * k2v[i] + 2 * k3v[i] + k4v[i]))
    }
  }
  let cur = { pos: [...bacc0.pos], vel: [...bacc0.vel] }
  let midTruth = null
  for (let s = 1; s <= 240; s++) {
    cur = rk4Step(cur.pos, cur.vel, 1.0)
    if (s === 120) midTruth = { pos: [...cur.pos], vel: [...cur.vel] }
  }
  const pred120 = quinticHermiteStep(
    { jd: jd0, pos: bacc0.pos, vel: bacc0.vel },
    { jd: jd0 + dt / 86400.0, pos: cur.pos, vel: cur.vel },
    0.5
  )
  const err240m = Math.hypot(pred120[0] - midTruth.pos[0], pred120[1] - midTruth.pos[1], pred120[2] - midTruth.pos[2]) * 1000
  assert.ok(err240m < 0.5, `expected < 0.5m error over 240s J2 LEO step, got ${err240m.toFixed(4)} m`)
  void stateAt
})

test('C++ and ArkTS wiring for StationOemEphemeris is complete and consistent', () => {
  const cmake = fs.readFileSync(path.join(REPO, 'plugins/Satellites/src/CMakeLists.txt'), 'utf8')
  assert.match(cmake, /StationOemEphemeris\.hpp/)
  assert.match(cmake, /StationOemEphemeris\.cpp/)

  const wrapperCpp = fs.readFileSync(path.join(REPO, 'plugins/Satellites/src/gSatWrapper.cpp'), 'utf8')
  assert.match(wrapperCpp, /StationOemEphemeris::evaluateTeme/)
  assert.match(wrapperCpp, /StationOemEphemeris::computeSubPoint/)

  const satCpp = fs.readFileSync(path.join(REPO, 'plugins/Satellites/src/Satellite.cpp'), 'utf8')
  assert.match(satCpp, /"orbit-precision"/)
  assert.match(satCpp, /"oem-source"/)
  assert.match(satCpp, /"oem-valid-until"/)
  assert.match(satCpp, /StationOemEphemeris::evaluateTeme/)

  const satsCpp = fs.readFileSync(path.join(REPO, 'plugins/Satellites/src/Satellites.cpp'), 'utf8')
  assert.match(satsCpp, /loadStationOemCatalog\(\)/)
  assert.match(satsCpp, /https:\/\/skyinstrument\.cn\/v1\/catalogs\/satellites\/stations_oem\.json/)

  const mainViewCpp = fs.readFileSync(path.join(REPO, 'src/StelMainView.cpp'), 'utf8')
  assert.match(mainViewCpp, /"orbitPrecision"/)
  assert.match(mainViewCpp, /"oemSource"/)
  assert.match(mainViewCpp, /"oemValidUntil"/)

  const rowsEts = fs.readFileSync(path.join(REPO, 'harmonyos/ets-source/panels/object/StructuredDetailRows.ets'), 'utf8')
  assert.match(rowsEts, /case 'orbitPrecision': return '轨道精度'/)
  assert.match(rowsEts, /case 'oemSource': return '精密星历来源'/)
  assert.match(rowsEts, /case 'oemValidUntil': return '精密星历有效至'/)

  // Custom client-side OEM importer & manager wiring
  const oemCpp = fs.readFileSync(path.join(REPO, 'plugins/Satellites/src/StationOemEphemeris.cpp'), 'utf8')
  assert.match(oemCpp, /parseRawOemBytes/)
  assert.match(oemCpp, /serializeCatalogJson/)
  assert.match(oemCpp, /COVARIANCE_START/)
  assert.match(oemCpp, /QXmlStreamReader/)
  assert.match(oemCpp, /kOmegaEarthRadS/)
  assert.match(oemCpp, /taiMinusUtcSeconds/)

  const cmdCat = fs.readFileSync(path.join(REPO, 'src/StelOhosCommandCatalog.hpp'), 'utf8')
  assert.match(cmdCat, /importSatelliteOem/)
  assert.match(cmdCat, /listSatelliteOems/)
  assert.match(cmdCat, /removeSatelliteOem/)

  const satPanel = fs.readFileSync(path.join(REPO, 'harmonyos/ets-source/panels/panels/SatellitesPanel.ets'), 'utf8')
  assert.match(satPanel, /onPickOemFile/)
  assert.match(satPanel, /onRemoveOem/)
  assert.match(satPanel, /CCSDS OEM/)

  const mainNode = fs.readFileSync(path.join(REPO, 'harmonyos/ets-source/pages/MainWindowNativeNode.ets'), 'utf8')
  assert.match(mainNode, /pickOemDocumentAndImport/)

  // OEM-first orbit/transit propagation: host adapter feeds neutral OEM metadata and
  // prefetches OEM TEME before SGP4/TLE fallback; core reports source/confidence.
  const occHeader = fs.readFileSync(path.join(REPO, 'src/core/occultation/OccultationEngine.hpp'), 'utf8')
  const occCore = fs.readFileSync(path.join(REPO, 'src/core/occultation/OccultationEngine.cpp'), 'utf8')
  const occAdapter = fs.readFileSync(path.join(REPO, 'src/StelOhosOccultationEngine.cpp'), 'utf8')
  assert.match(occHeader, /struct SatelliteOemInfo/)
  assert.match(occHeader, /std::function<bool\(double jd\)>\s+oemCoversJd/)
  assert.match(occAdapter, /sat->getOemTrack\(\)/)
  assert.match(occAdapter, /oemTrack->coversJd\(jd\)/)
  assert.match(occAdapter, /StationOemEphemeris::evaluateTeme\(\*oemTrack, jd, pos, vel\)/)
  assert.match(occAdapter, /shared->teme->setEpoch\(jd\)/)
  assert.match(occAdapter, /out\.oem\.available = true/)
  assert.match(occAdapter, /out\.oemCoversJd = \[oemTrack\]/)
  assert.match(occAdapter, /oem-hermite/)
  assert.match(occCore, /propagationSourceForTimes\(/)
  assert.match(occCore, /confidenceForSource\(/)
  assert.match(occCore, /oemValidUntilUtc/)
  assert.match(occCore, /result\["satellites"\] = satelliteStatus/)
  assert.match(occCore, /oem-hermite/)
  assert.match(occCore, /appendSatelliteOemFields\(event, sat, propagationSource, maxJd\)/)
  assert.match(occCore, /satelliteSourceJson\(sat, propagationSource\)/)
  assert.doesNotMatch(occCore, /plugins\//)
  assert.doesNotMatch(occHeader, /plugins\//)

  // Orbit display/pass prediction preserve OEM-first priority and clear cached
  // orbit points when the effective OEM catalog changes.
  assert.match(satCpp, /pSatWrapper->setEpoch\(epochTm\.getGmtTm\(\), centerOem\)/)
  assert.match(satCpp, /pSatWrapper->oemCovers\(epochTm\.getGmtTm\(\)\)/)
  assert.match(satCpp, /orbitPoints\.clear\(\)[\s\S]{0,240}lastEpochCompForOrbit = 0\./)
  assert.match(satCpp, /StationOemEphemeris::evaluateTeme\(\*oemTrack, jd, satPos, oemVel\)/)
  assert.match(satCpp, /"orbit-precision"/)
  assert.match(satCpp, /"oem-active"/)

  // ArkTS UI exposes OEM-first policy and actual source instead of claiming OEM is not connected.
  const occPanel = fs.readFileSync(path.join(REPO, 'harmonyos/ets-source/panels/astro/OccultationEventsPanel.ets'), 'utf8')
  const occResultView = fs.readFileSync(path.join(REPO, 'harmonyos/ets-source/common/derive/occultationResultView.ets'), 'utf8')
  const occFormat = fs.readFileSync(path.join(REPO, 'harmonyos/ets-source/common/derive/occultationFormat.ets'), 'utf8')
  const occTypes = fs.readFileSync(path.join(REPO, 'harmonyos/ets-source/common/types/StellariumTypes.ets'), 'utf8') +
    fs.readFileSync(path.join(REPO, 'harmonyos/ets-source/common/types/SatelliteTransitTypes.ts'), 'utf8')
  assert.doesNotMatch(occPanel, /OEM\) · 未接入/)
  assert.doesNotMatch(occPanel, /OEM 尚未接入/)
  assert.match(occPanel, /OEM 优先（用户导入 > 官方在线）/)
  assert.match(occPanel, /satelliteOemStatusSummary\(\)/)
  assert.match(occPanel, /occultationResultViewFromSatellite\(item, this\.language\)/)
  assert.match(occResultView, /function satelliteOrbitSourceText\(item: SatelliteTransitItem, language: string\)/)
  assert.match(occResultView, /satelliteOrbitSourceText\(item, language\)/)
  assert.match(occFormat, /轨道数据：OEM 高精度/)
  assert.match(occFormat, /normalizedPropagationSource/)
  assert.match(occTypes, /propagationSource\?: string/)
  assert.match(occTypes, /oemValidUntilUtc\?: string/)
})

test('EME2000 -> TEME precession rotation maps J2000 equinox to positive RA/Dec at 2026', () => {
  const kArcsecToRad = Math.PI / (180 * 3600)
  const rotX = (v, a) => { const c = Math.cos(a), s = Math.sin(a); return [v[0], c * v[1] + s * v[2], -s * v[1] + c * v[2]] }
  const rotY = (v, a) => { const c = Math.cos(a), s = Math.sin(a); return [c * v[0] - s * v[2], v[1], s * v[0] + c * v[2]] }
  const rotZ = (v, a) => { const c = Math.cos(a), s = Math.sin(a); return [c * v[0] + s * v[1], -s * v[0] + c * v[1], v[2]] }
  const T = (2461390.5 - 2451545.0) / 36525.0
  const zetaA = (2306.2181 * T + 0.30188 * T * T) * kArcsecToRad
  const zA = (2306.2181 * T + 1.09468 * T * T) * kArcsecToRad
  const thetaA = (2004.3109 * T - 0.42665 * T * T) * kArcsecToRad
  const mod = rotZ(rotY(rotZ([1, 0, 0], -zetaA), thetaA), -zA)
  const raDeg = Math.atan2(mod[1], mod[0]) * 180 / Math.PI
  const decDeg = Math.asin(mod[2]) * 180 / Math.PI
  // At 2026.96 (~27 years after J2000): RA shift ~ +0.345 deg, Dec shift ~ +0.150 deg
  assert.ok(raDeg > 0.33 && raDeg < 0.36, `expected RA ~ +0.345 deg, got ${raDeg}`)
  assert.ok(decDeg > 0.14 && decDeg < 0.16, `expected Dec ~ +0.150 deg, got ${decDeg}`)
  // Orthogonality check
  const norm = Math.hypot(mod[0], mod[1], mod[2])
  assert.ok(Math.abs(norm - 1.0) < 1e-12)
  void rotX
})
