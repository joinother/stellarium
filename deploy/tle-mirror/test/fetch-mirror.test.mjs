import assert from 'node:assert/strict'
import { createHash } from 'node:crypto'
import { mkdtemp, mkdir, readFile, readdir, rename, rm, writeFile } from 'node:fs/promises'
import { tmpdir } from 'node:os'
import { join } from 'node:path'
import test from 'node:test'
import { atomicWrite, convert3leToGpCsv, fetchOne, MAX_BYTES, runMirror, validatePayload } from '../fetch-mirror.mjs'
import { csv, csvHeader, csvRow, csvSource, json, jsonSource, satnogs, tle, tle1, tle2 } from './fixtures.mjs'

const logger = { log() {} }
const firstTime = '2026-11-11T12:00:00.000Z'
const nextTime = '2026-11-11T15:00:00.000Z'
const sha256 = (value) => createHash('sha256').update(value).digest('hex')
const mockFetch = async (url) => new Response(url.endsWith('.csv') ? csv : json)

async function workspace(context) {
  const root = await mkdtemp(join(tmpdir(), 'tle-mirror-test-'))
  context.after(() => rm(root, { recursive: true, force: true }))
  return root
}

function run(root, overrides = {}) {
  return runMirror({ root, sources: [csvSource], fetchImpl: mockFetch, now: () => firstTime, logger, ...overrides })
}

test('CSV accepts quoted commas, escaped quotes, CRLF and a complete orbital row', () => {
  assert.equal(validatePayload(csv, csvSource), 1)
  assert.equal(validatePayload(`\uFEFF${csv}`, csvSource), 1)
})

test('CSV rejects the observed Invalid query response and malformed or empty catalogues', () => {
  for (const body of ['Invalid query: "GROUP=gpz&FORMAT=CSV" (GROUP=gpz not found)',
    '<!DOCTYPE HTML><HTML>denied</HTML>', csvHeader, `${csvHeader}\n${csvRow},extra`,
    csv.replace('MEAN_MOTION,', 'MISSING,'), csv.replace('15.49150046', 'NaN'),
    csv.replace('15.49150046', '0x10'), csv.replace('0.0007139', '1.5'),
    csv.replace('2026-11-02', '2026-02-30'), csv.replace('51.6332', '181'),
    `${csvHeader}\n"unterminated`, `${csvHeader}\n${csvRow}\ninvalid row`]) {
    assert.throws(() => validatePayload(body, csvSource), /invalid_payload/)
  }
})

test('TLE requires complete triples, matching catalogue ids, checksums and valid orbital fields', () => {
  const source = { format: 'tle-3le' }
  assert.equal(validatePayload(tle, source), 1)
  const otherId = tle2.replace('25544', '25553')
  for (const body of [`ISS\n${tle1}`, `${tle}\nbroken`, tle.replace(tle2, otherId),
    tle.replace(tle1, `${tle1.slice(0, -1)}0`), 'ISS\n1 25544\n2 25544']) {
    assert.throws(() => validatePayload(body, source), /invalid_payload/)
  }
})

test('SatNOGS requires a nonempty array with matching NORAD ids (including Alpha-5 and 98xxx/99xxx temp ids) and complete valid TLE pairs', () => {
  const source = { format: 'satnogs-json' }
  assert.equal(validatePayload(satnogs, source), 1)
  const alpha5Tle1 = '1 A0885U 26227C   26322.97941572  .00006202  00000-0  30901-3 0  999'
  const sum = (line) => [...line].reduce((total, ch) => total + (/\d/.test(ch) ? Number(ch) : ch === '-' ? 1 : 0), 0) % 10
  const alpha5Line1 = alpha5Tle1 + sum(alpha5Tle1)
  const alpha5Tle2 = '2 A0885  97.6790 116.8672 0010268 303.6137  56.4147 15.7655383912423'
  const alpha5Line2 = alpha5Tle2 + sum(alpha5Tle2)
  assert.equal(validatePayload(JSON.stringify([
    { norad_cat_id: 100885, tle1: alpha5Line1, tle2: alpha5Line2 },
    { norad_cat_id: 99004, tle1, tle2 }
  ]), source), 2)
  for (const body of ['[]', '{}', '{"error":"denied"}', '[null]',
    JSON.stringify([{ norad_cat_id: 25545, tle1, tle2 }]),
    JSON.stringify([{ norad_cat_id: 100886, tle1: alpha5Line1, tle2: alpha5Line2 }]),
    JSON.stringify([{ norad_cat_id: 25544, tle1 }])]) {
    assert.throws(() => validatePayload(body, source), /invalid_payload/)
  }
})

test('checksum-correct invalid TLE propagation fields are rejected', () => {
  for (const [start, end, value] of [[33, 43, 'ABCDEFGHIJ'], [44, 52, 'ABCDEFGH'], [53, 61, 'ABCDEFGH']]) {
    const line = tle1.slice(0, start) + value + tle1.slice(end, 68)
    const sum = [...line].reduce((total, character) => total + (/\d/.test(character) ? Number(character) : character === '-' ? 1 : 0), 0)
    assert.throws(() => validatePayload(tle.replace(tle1, line + sum % 10), { format: 'tle-3le' }), /invalid_payload/)
  }
})

test('batch deadline publishes explicit fallback without starting more upstream requests', async (context) => {
  const root = await workspace(context)
  await run(root)
  const result = await run(root, { batchBudgetMs: 0, fetchImpl: async () => assert.fail('budget exceeded') })
  assert.equal(result.manifest.sources[0].status, 'stale')
  assert.equal(result.manifest.sources[0].error, 'batch_timeout')
  assert.equal(result.exitCode, 1)
})

test('JSON validates known catalogue schemas and minimum counts; unsupported formats fail closed', () => {
  assert.equal(validatePayload(json, jsonSource), 1)
  for (const body of ['null', '[]', '{}', '{"error":"failure"}', '{"version":1,"nova":{}}',
    '{"version":1,"nova":{"fixture":null}}', '{"version":1,"nova":{"fixture":{}}}']) {
    assert.throws(() => validatePayload(body, jsonSource), /invalid_payload/)
  }
  assert.throws(() => validatePayload('{"version":1,"pulsars":{"one":{"name":"one"}}}',
    { id: 'catalog.pulsars', format: 'json' }), /invalid_payload/)
  assert.throws(() => validatePayload('apparently valid text', { format: 'mpc-orbit-elements' }), /unsupported_format/)
})

test('MPC comet and minor-planet one-line catalogues validate orbital fields and reject malformed payloads', () => {
  const validComet = '    CJ95O010  1997 03 29.0300  0.927215  0.994892  130.7417  281.8180   89.7294  20261120  -2.0  4.0  C/1995 O1 (Hale-Bopp)                                    MPC194091'
  const validAsteroid = '00001    3.35  0.15 K25BL 231.53975   73.29974   80.24963   10.58789  0.0795763  0.21429712   2.7656157  0 MPO950947  7369 126 1801-2025 0.69 M-v 30k MPC        0000              (1) Ceres'
  assert.equal(validatePayload(validComet, { format: 'mpc-comet-lines' }), 1)
  assert.equal(validatePayload(validAsteroid, { format: 'mpc-minor-planet-lines' }), 1)
  for (const bad of ['', '<!DOCTYPE html><html>error</html>', 'short line', validComet.replace('0.927215', '-0.50000'), validComet.replace('89.7294', '199.000')]) {
    assert.throws(() => validatePayload(bad, { format: 'mpc-comet-lines' }), /invalid_payload/)
  }
  for (const bad of ['', '<!DOCTYPE html><html>error</html>', 'short line', validAsteroid.replace('K25BL', 'ZZZZZ'), validAsteroid.replace('2.7656157', '-1.000000')]) {
    assert.throws(() => validatePayload(bad, { format: 'mpc-minor-planet-lines' }), /invalid_payload/)
  }
})

test('all six bundled JSON catalogue schemas pass without any downloads', async () => {
  for (const [folder, filename, id] of [
    ['Exoplanets', 'exoplanets', 'exoplanets'], ['MeteorShowers', 'MeteorShowers', 'meteor-showers'],
    ['Novae', 'novae', 'novae'], ['Supernovae', 'supernovae', 'supernovae'],
    ['Pulsars', 'pulsars', 'pulsars'], ['Quasars', 'quasars', 'quasars'],
  ]) {
    const body = await readFile(new URL(`../../../plugins/${folder}/resources/${filename}.json`, import.meta.url), 'utf8')
    assert.ok(validatePayload(body, { id: `catalog.${id}`, format: 'json' }) > 0)
  }
})

test('download preserves original bytes and rejects malformed UTF-8', async () => {
  assert.deepEqual(await fetchOne(csvSource, { fetchImpl: mockFetch }), Buffer.from(csv))
  await assert.rejects(fetchOne(csvSource, { fetchImpl: async () => new Response(new Uint8Array([255, 254])) }), /invalid_encoding/)
})

test('unsupported upstream formats are rejected before any request', async () => {
  await assert.rejects(fetchOne({ ...csvSource, format: 'mpc-orbit-elements' }, {
    fetchImpl: async () => assert.fail('unexpected request'),
  }), /unsupported_format/)
})

test('download enforces both Content-Length and actual streamed bytes, cancelling excess input', async () => {
  await assert.rejects(fetchOne(csvSource, { fetchImpl: async () => new Response(csv,
    { headers: { 'content-length': String(MAX_BYTES + 1) } }) }), /payload_too_large/)
  for (const headers of [{}, { 'content-length': '1' }]) {
    let cancelled = false
    let chunks = 0
    const body = new ReadableStream({
      pull(controller) { chunks++; controller.enqueue(new Uint8Array(8)) },
      cancel() { cancelled = true },
    })
    await assert.rejects(fetchOne(csvSource, { maxBytes: 12,
      fetchImpl: async () => new Response(body, { headers }) }), /payload_too_large/)
    assert.equal(cancelled, true)
    assert.ok(chunks <= 3)
  }
})

test('deadline bounds both an unresponsive fetch and a stalled response body', async () => {
  let signal
  await assert.rejects(fetchOne(csvSource, { timeoutMs: 10, fetchImpl: async (_, options) => {
    signal = options.signal
    return new Promise(() => {})
  } }), /download_timeout/)
  assert.equal(signal.aborted, true)
  let cancelled = false
  await assert.rejects(fetchOne(csvSource, { timeoutMs: 10, fetchImpl: async () =>
    new Response(new ReadableStream({ cancel() { cancelled = true } })) }), /download_timeout/)
  assert.equal(cancelled, true)
})

test('success publishes accurate metadata without server paths or upstream URLs', async (context) => {
  const root = await workspace(context)
  const result = await run(root)
  assert.equal(result.exitCode, 0)
  const manifest = JSON.parse(await readFile(join(root, 'v1/manifest.json')))
  assert.deepEqual(manifest, result.manifest)
  assert.deepEqual(manifest.sources[0], { id: csvSource.id, path: csvSource.mirrorPath,
    bytes: Buffer.byteLength(csv), sha256: sha256(csv), ok: true, available: true,
    stale: false, status: 'fresh', lastAttemptAt: firstTime, lastSuccessAt: firstTime })
  assert.equal(JSON.stringify(manifest).includes(root), false)
  assert.equal(JSON.stringify(manifest).includes('fixtures.invalid'), false)
  assert.equal(await readFile(join(root, csvSource.mirrorPath), 'utf8'), csv)
  assert.deepEqual(await readdir(root), ['v1'])
})

test('failure retains last-good bytes/hash/time and explicitly marks stale through repeated attempts', async (context) => {
  const root = await workspace(context)
  await run(root)
  const failedFetch = async () => new Response('forbidden', { status: 403 })
  for (let attempt = 0; attempt < 2; attempt++) {
    const result = await run(root, { fetchImpl: failedFetch, now: () => nextTime })
    const entry = result.manifest.sources[0]
    assert.equal(result.exitCode, 1)
    assert.equal(entry.status, 'stale')
    assert.equal(entry.ok, false)
    assert.equal(entry.available, true)
    assert.equal(entry.stale, true)
    assert.equal(entry.sha256, sha256(csv))
    assert.equal(entry.bytes, Buffer.byteLength(csv))
    assert.equal(entry.lastSuccessAt, firstTime)
    assert.equal(entry.lastAttemptAt, nextTime)
    assert.equal(entry.error, 'http_403')
    assert.equal(await readFile(join(root, csvSource.mirrorPath), 'utf8'), csv)
  }
})

test('first failure is unavailable and network exception details never enter the manifest', async (context) => {
  const root = await workspace(context)
  const result = await run(root, { fetchImpl: async () => { throw new Error('/private/key https://secret.invalid/?token=secret') } })
  const entry = result.manifest.sources[0]
  assert.equal(entry.available, false)
  assert.equal(entry.status, 'unavailable')
  assert.equal(entry.lastSuccessAt, null)
  assert.equal(entry.error, 'download_failed')
  assert.equal('sha256' in entry, false)
  assert.doesNotMatch(JSON.stringify(result.manifest), /private|secret|root/)
})

test('legacy manifests are sanitized and last-good time is migrated only when bytes match', async (context) => {
  const root = await workspace(context)
  await run(root)
  const path = join(root, 'v1/manifest.json')
  await writeFile(path, JSON.stringify({ generatedAt: firstTime, root: '/srv/private', sources: [{
    id: csvSource.id, path: csvSource.mirrorPath, bytes: Buffer.byteLength(csv), sha256: sha256(csv), ok: true,
    secret: 'private-value', error: '/srv/private/details',
  }] }))
  const result = await run(root, { fetchImpl: async () => new Response('Invalid query: missing group'), now: () => nextTime })
  assert.equal(result.manifest.sources[0].lastSuccessAt, firstTime)
  assert.doesNotMatch(JSON.stringify(result.manifest), /private|secret/)
})

test('legacy failure without metadata can recover validated bytes but never invents a success time', async (context) => {
  const root = await workspace(context)
  await mkdir(join(root, 'v1/catalogs/satellites'), { recursive: true })
  await writeFile(join(root, csvSource.mirrorPath), csv)
  await writeFile(join(root, 'v1/manifest.json'), JSON.stringify({ generatedAt: firstTime, sources: [
    { id: csvSource.id, path: csvSource.mirrorPath, ok: false, error: 'HTTP 403' },
  ] }))
  const result = await run(root, { fetchImpl: async () => new Response('bad', { status: 403 }) })
  assert.equal(result.manifest.sources[0].available, true)
  assert.equal(result.manifest.sources[0].lastSuccessAt, null)
  assert.equal(result.manifest.sources[0].sha256, sha256(csv))
})

test('corrupt or hash-mismatched retained files are not advertised as last-good', async (context) => {
  const root = await workspace(context)
  for (const corrupt of ['Invalid query: missing group', csv.replace('51.6332', '51.6333')]) {
    await run(root)
    await writeFile(join(root, csvSource.mirrorPath), corrupt)
    const result = await run(root, { fetchImpl: async () => new Response('bad', { status: 403 }) })
    assert.equal(result.manifest.sources[0].available, false)
    assert.equal('sha256' in result.manifest.sources[0], false)
    await assert.rejects(readFile(join(root, csvSource.mirrorPath)), { code: 'ENOENT' })
  }
  const quarantined = await readdir(join(root, '.quarantine'))
  assert.equal(quarantined.length, 2)
})

test('validation-only migration isolates bad files without any upstream requests', async (context) => {
  const root = await workspace(context)
  await run(root, { sources: [csvSource, jsonSource] })
  await writeFile(join(root, csvSource.mirrorPath), 'Invalid query')
  const result = await run(root, { sources: [csvSource, jsonSource], validateOnly: true,
    fetchImpl: async () => assert.fail('validation must be offline') })
  assert.equal(result.exitCode, 1)
  assert.equal(result.manifest.sources[0].status, 'unavailable')
  assert.equal(result.manifest.sources[1].status, 'fresh')
  await assert.rejects(readFile(join(root, csvSource.mirrorPath)), { code: 'ENOENT' })
  const files = await readdir(join(root, '.quarantine'))
  assert.equal(files.length, 1)
  assert.equal(await readFile(join(root, '.quarantine', files[0]), 'utf8'), 'Invalid query')
})

test('partial failure publishes other valid sources and returns a failing exit code', async (context) => {
  const root = await workspace(context)
  const result = await run(root, { sources: [csvSource, jsonSource], fetchImpl: async (url) =>
    new Response(url.endsWith('.csv') ? 'Invalid query: missing group' : json) })
  assert.equal(result.exitCode, 1)
  assert.equal(result.manifest.sources[0].available, false)
  assert.equal(result.manifest.sources[1].ok, true)
})

test('--only preserves validated unselected entries; --dry-run writes nothing', async (context) => {
  const root = await workspace(context)
  await run(root, { sources: [csvSource, jsonSource] })
  const result = await run(root, { sources: [csvSource, jsonSource], only: 'catalog.', now: () => nextTime,
    fetchImpl: async (url) => { assert.equal(url, jsonSource.upstreamUrl); return new Response(json) } })
  assert.equal(result.manifest.sources.length, 2)
  assert.equal(result.manifest.sources[0].lastSuccessAt, firstTime)
  assert.equal(result.manifest.sources[0].ok, true)
  const absentRoot = join(root, 'dry-run')
  await run(absentRoot, { dryRun: true })
  await assert.rejects(readdir(absentRoot), { code: 'ENOENT' })
})

test('invalid registry paths, duplicate paths and empty selections fail before fetch or writes', async (context) => {
  const root = await workspace(context)
  const neverFetch = async () => assert.fail('unexpected fetch')
  for (const mirrorPath of ['/v1/catalogs/../secret', '/v1/catalogs/%2e%2e/secret', '/etc/passwd', '/v1/catalogs/.secret']) {
    await assert.rejects(run(root, { sources: [{ ...csvSource, mirrorPath }], fetchImpl: neverFetch }), /invalid_registry/)
  }
  await assert.rejects(run(root, { sources: [csvSource, { ...csvSource, id: 'duplicate' }], fetchImpl: neverFetch }), /invalid_registry/)
  await assert.rejects(run(root, { only: 'missing', fetchImpl: neverFetch }), /no_sources_selected/)
  assert.deepEqual(await readdir(root), [])
})

test('atomic replacement keeps the old manifest readable until rename and cleans up after failure', async (context) => {
  const root = await workspace(context)
  const destination = join(root, 'manifest.json')
  await writeFile(destination, '{"old":true}')
  await assert.rejects(atomicWrite(destination, '{"new":true}', { renameFile: async (temporary, target) => {
    assert.equal(await readFile(target, 'utf8'), '{"old":true}')
    assert.equal(await readFile(temporary, 'utf8'), '{"new":true}')
    throw new Error('rename failed')
  } }), /rename failed/)
  assert.deepEqual(await readdir(root), ['manifest.json'])
  assert.equal(await readFile(destination, 'utf8'), '{"old":true}')
  await atomicWrite(destination, '{"new":true}')
  assert.deepEqual(JSON.parse(await readFile(destination)), { new: true })
})

test('artifact publication errors retain last-good metadata and redact filesystem errors', async (context) => {
  const root = await workspace(context)
  await run(root)
  const result = await run(root, { publish: async (destination, payload, options) => {
    if (destination.endsWith('.csv')) throw new Error('EACCES /private/files')
    return atomicWrite(destination, payload, options)
  } })
  assert.equal(result.exitCode, 1)
  assert.equal(result.manifest.sources[0].status, 'stale')
  assert.equal(result.manifest.sources[0].error, 'publish_failed')
  assert.equal(await readFile(join(root, csvSource.mirrorPath), 'utf8'), csv)
})

test('manifest publication failure preserves the previous complete manifest and releases the lock', async (context) => {
  const root = await workspace(context)
  await run(root)
  const previous = await readFile(join(root, 'v1/manifest.json'), 'utf8')
  await assert.rejects(run(root, { now: () => nextTime, publish: (destination, payload, options) =>
    atomicWrite(destination, payload, { ...options, renameFile: async (temporary, target) => {
      if (target.endsWith('manifest.json')) throw new Error('manifest rename failed')
      return rename(temporary, target)
    } }) }), /manifest rename failed/)
  assert.equal(await readFile(join(root, 'v1/manifest.json'), 'utf8'), previous)
  assert.deepEqual(await readdir(root), ['v1'])
})

test('overlapping refreshes cannot publish concurrently', async (context) => {
  const root = await workspace(context)
  let release
  let entered
  const started = new Promise((resolve) => { entered = resolve })
  const active = run(root, { fetchImpl: async () => {
    entered()
    return new Promise((resolve) => { release = () => resolve(new Response(csv)) })
  } })
  await started
  try { await assert.rejects(run(root), /refresh_lock_unavailable/) }
  finally { release(); await active }
  assert.deepEqual(await readdir(root), ['v1'])
})

test('spaceflight-crew-json validates onboard astronaut payloads, strips external URLs, and rejects malformed records', async (context) => {
  const crewSource = {
    id: 'catalog.spaceflight.crew',
    format: 'spaceflight-crew-json',
    upstreamUrl: 'https://corquaid.github.io/international-space-station-APIs/JSON/people-in-space.json',
    mirrorPath: '/v1/catalogs/spaceflight/people-in-space.json',
  }
  const upstreamPayload = JSON.stringify({
    number: 2,
    iss_expedition: 75,
    expedition_url: 'https://en.wikipedia.org/wiki/Expedition_75',
    people: [
      {
        id: 1,
        name: 'Zhu Yangzhu',
        country: 'China',
        flag_code: 'cn',
        agency: 'CMSA',
        position: 'Commander',
        spacecraft: 'Shenzhou 23',
        iss: false,
        url: 'https://en.wikipedia.org/wiki/Zhu_Yangzhu',
        instagram: 'https://www.instagram.com/example/',
      },
      {
        id: 2,
        name: 'Pyotr Dubrov',
        country: 'Russia',
        flag_code: 'ru',
        agency: 'Roscosmos',
        position: 'Commander',
        spacecraft: 'Soyuz MS-29',
        iss: true,
        twitter: 'https://x.com/example',
      },
    ],
  })
  assert.equal(validatePayload(upstreamPayload, crewSource), 2)
  assert.throws(() => validatePayload(JSON.stringify({ people: [{ name: '', country: 'China', spacecraft: 'Shenzhou 23', iss: false }] }), crewSource), /invalid_payload/)
  assert.throws(() => validatePayload(JSON.stringify({ people: [{ name: 'Alice https://spam.example', country: 'USA', spacecraft: 'Dragon', iss: true }] }), crewSource), /invalid_payload/)
  assert.throws(() => validatePayload(JSON.stringify({ people: [{ name: 'Alice', country: 'USA', spacecraft: 'Dragon', iss: 'yes' }] }), crewSource), /invalid_payload/)
  const root = await workspace(context)
  const result = await run(root, {
    sources: [crewSource],
    fetchImpl: async () => new Response(upstreamPayload),
  })
  assert.equal(result.exitCode, 0)
  assert.equal(result.manifest.sources[0].id, 'catalog.spaceflight.crew')
  assert.equal(result.manifest.sources[0].status, 'fresh')
  const published = await readFile(join(root, crewSource.mirrorPath), 'utf8')
  assert.doesNotMatch(published, /https?:\/\/|instagram|twitter|facebook|wikipedia/i)
  const parsed = JSON.parse(published)
  assert.equal(parsed.people.length, 2)
  assert.equal(parsed.people[0].name, 'Zhu Yangzhu')
})

test('deriveFrom3le converts fetched 3LE to GP CSV locally without duplicate upstream requests', async (context) => {
  const active3le = {
    id: 'satellites.tle.active',
    upstreamUrl: 'https://celestrak.org/NORAD/elements/gp.php?GROUP=active&FORMAT=3LE',
    mirrorPath: '/v1/catalogs/satellites/active.3le',
    format: 'tle-3le',
  }
  const activeCsv = {
    id: 'satellites.csv.active',
    upstreamUrl: 'https://celestrak.org/NORAD/elements/gp.php?GROUP=active&FORMAT=CSV',
    mirrorPath: '/v1/catalogs/satellites/active.csv',
    format: 'csv',
    deriveFrom3le: 'satellites.tle.active',
  }
  const derivedText = convert3leToGpCsv(tle)
  assert.equal(validatePayload(derivedText, activeCsv), 1)
  const fetchedUrls = []
  const root = await workspace(context)
  const result = await run(root, {
    sources: [active3le, activeCsv],
    fetchImpl: async (url) => {
      fetchedUrls.push(String(url))
      return new Response(tle)
    },
  })
  assert.equal(result.exitCode, 0)
  assert.equal(fetchedUrls.length, 1)
  assert.equal(fetchedUrls[0], active3le.upstreamUrl)
  assert.equal(result.manifest.sources[1].id, 'satellites.csv.active')
  assert.equal(result.manifest.sources[1].status, 'fresh')
  const publishedCsv = await readFile(join(root, activeCsv.mirrorPath), 'utf8')
  assert.equal(validatePayload(publishedCsv, activeCsv), 1)
})

test('fallbackUrls recovers cleanly when primary upstream fails and rejects non-https fallbacks', async (context) => {
  const withFallback = {
    ...csvSource,
    fallbackUrls: ['https://cdn.example.test/mirror/stations.csv'],
  }
  const tried = []
  const root = await workspace(context)
  const result = await run(root, {
    sources: [withFallback],
    fetchImpl: async (url) => {
      tried.push(String(url))
      if (String(url) === withFallback.upstreamUrl) throw new Error('ECONNRESET')
      return new Response(csv)
    },
  })
  assert.equal(result.exitCode, 0)
  assert.deepEqual(tried, [withFallback.upstreamUrl, withFallback.fallbackUrls[0]])
  assert.equal(result.manifest.sources[0].status, 'fresh')

  await assert.rejects(run(await workspace(context), {
    sources: [{ ...csvSource, fallbackUrls: ['http://insecure.example.test/x.csv'] }],
    fetchImpl: mockFetch,
  }), /invalid_registry/)
})

test('bounded concurrency preserves manifest order and executes deriveFrom3le after primary sources', async (context) => {
  const s1 = { id: 'satellites.tle.stations', upstreamUrl: 'https://a.example.test/1', mirrorPath: '/v1/catalogs/satellites/stations.3le', format: 'tle-3le' }
  const s2 = { id: 'satellites.csv.stations', upstreamUrl: 'https://a.example.test/2', mirrorPath: '/v1/catalogs/satellites/stations.csv', format: 'csv', deriveFrom3le: 'satellites.tle.stations' }
  const s3 = { id: 'satellites.csv.weather', upstreamUrl: 'https://b.example.test/3', mirrorPath: '/v1/catalogs/satellites/weather.csv', format: 'csv' }
  const s4 = { id: 'satellites.csv.geo', upstreamUrl: 'https://c.example.test/4', mirrorPath: '/v1/catalogs/satellites/geo.csv', format: 'csv' }
  let inflight = 0
  let peakInflight = 0
  const root = await workspace(context)
  const result = await run(root, {
    sources: [s1, s2, s3, s4],
    concurrency: 3,
    fetchImpl: async (url) => {
      inflight++
      peakInflight = Math.max(peakInflight, inflight)
      await new Promise((r) => setTimeout(r, 15))
      inflight--
      return new Response(String(url).endsWith('/1') ? tle : csv)
    },
  })
  assert.equal(result.exitCode, 0)
  assert.ok(peakInflight >= 2, `expected concurrent fetches, got peak=${peakInflight}`)
  assert.deepEqual(result.manifest.sources.map((e) => e.id), [s1.id, s2.id, s3.id, s4.id])
  assert.ok(result.manifest.sources.every((e) => e.status === 'fresh'))
})

test('transient failure retries once when retryOnTransient is enabled', async (context) => {
  let calls = 0
  const root = await workspace(context)
  const result = await run(root, {
    sources: [{ ...csvSource, retryOnTransient: true }],
    fetchImpl: async () => {
      calls++
      if (calls === 1) throw new Error('temporary_socket_hangup')
      return new Response(csv)
    },
  })
  assert.equal(result.exitCode, 0)
  assert.equal(calls, 2)
  assert.equal(result.manifest.sources[0].status, 'fresh')
})
