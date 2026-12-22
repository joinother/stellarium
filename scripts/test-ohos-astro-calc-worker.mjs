import assert from 'node:assert/strict';
import { existsSync, readFileSync } from 'node:fs';
import { test } from 'node:test';

const read = (path) => readFileSync(new URL('../' + path, import.meta.url), 'utf8');
const manifestPath = 'scripts/fixtures/occultation-star-catalog-v1.json';

const workerCpp = read('src/StelOhosAstroWorker.cpp');
const workerHpp = read('src/StelOhosAstroWorker.hpp');
const jobsCpp = read('src/StelOhosAstroJobs.cpp');
const jobsHpp = read('src/StelOhosAstroJobs.hpp');
const contextCpp = read('src/core/astro/AstroCalcContext.cpp');
const contextHpp = read('src/core/astro/AstroCalcContext.hpp');
const eclipseGeometry = read('src/core/astro/AstroEclipseGeometry.cpp');
const transitGeometry = read('src/core/astro/AstroTransitGeometry.cpp');
const mainView = read('src/StelMainView.cpp');
const occultationEngine = read('src/core/occultation/OccultationEngine.cpp');
const occultationAdapter = read('src/StelOhosOccultationEngine.cpp');
const starIndexCpp = read('src/core/occultation/StarCatalogIndex.cpp');
const starIndexHpp = read('src/core/occultation/StarCatalogIndex.hpp');
const precession = read('src/core/planetsephems/precession.c');
const ephemCaches = ['vsop87.c', 'elp82b.c', 'gust86.c', 'marssat.c', 'tass17.c']
  .map((name) => read('src/core/planetsephems/' + name));

test('astronomy worker keeps single active job, latest-wins ordering and non-blocking cancellation', () => {
  assert.match(workerHpp, /class JobControl/);
  assert.match(workerHpp, /std::atomic<bool> cancel\{false\}/);
  assert.match(workerHpp, /submitOrPoll/);
  assert.match(workerHpp, /void shutdown\(\)/);
  assert.match(workerCpp, /std::thread\(\[this\]\(\) \{ run\(\); \}\)/);
  assert.match(workerCpp, /if \(d\.active && d\.active->key == key\)/);
  assert.match(workerCpp, /if \(d\.active->completed\)/);
  assert.match(workerCpp, /Latest-wins: cancel whatever is active/);
  assert.match(workerCpp, /job->active && !job->control->isCancelled\(\)/);
  assert.match(workerCpp, /active->control->cancel\.store\(true/);
  assert.match(workerCpp, /thread\.detach\(\)/);
  assert.doesNotMatch(workerCpp, /\.join\(\)/);
  assert.match(workerCpp, /result = std::move\(result\);/);
});

test('pure worker jobs avoid StelCore, StelApp and desktop GUI state', () => {
  for (const forbidden of ['StelApp', 'StelCore', 'GETSTELMODULE', 'setJD(', 'update(0)', 'StelMainView', 'QWidget']) {
    assert.ok(!jobsCpp.includes(forbidden), `StelOhosAstroJobs.cpp must not use ${forbidden}`);
  }
  assert.ok(jobsHpp.includes('ohosBuildEarthEclipsesJob'));
  assert.ok(jobsHpp.includes('ohosBuildOffEarthEclipsesJob'));
  assert.ok(jobsHpp.includes('ohosBuildEarthPlanetaryTransitsJob'));
  assert.ok(jobsHpp.includes('ohosBuildOffEarthPlanetaryTransitsJob'));
  assert.ok(jobsHpp.includes('ohosBuildEclipseAtLocationJob'));
  assert.ok(jobsHpp.includes('ohosBuildEarthEclipseMapJob'));
  assert.match(jobsCpp, /ohosBuildOffEarthEclipsesJob/);
  assert.match(jobsCpp, /ohosBuildOffEarthPlanetaryTransitsJob/);
  assert.match(jobsCpp, /contextDirectionFrom/);
  assert.match(jobsCpp, /contextTopocentricAlt/);
  assert.match(jobsCpp, /solarJDofMinimumDistance/);
  assert.match(jobsCpp, /lunarEclipseMaximumAt/);
  assert.match(jobsCpp, /lunarEclipseContactJd/);
  assert.match(jobsCpp, /refineLocalTransit/);
  assert.match(jobsCpp, /localTransitVisibilityMinutes/);
  assert.match(jobsCpp, /computeDesktopLocalSolar/);
  assert.match(jobsCpp, /control\.setProgress/);
  assert.match(jobsCpp, /control\.isCancelled\(\)/);
  assert.ok(!jobsCpp.includes('refinePhase'));
  assert.match(mainView, /ohosBuildEarthEclipsesJob\(ctx, options, control\)/);
  assert.match(mainView, /ohosBuildOffEarthEclipsesJob\(ctx, options, control\)/);
  assert.match(mainView, /ohosBuildOffEarthPlanetaryTransitsJob\(ctx, workerOptions, control\)/);
  assert.match(mainView, /ohosBuildEarthPlanetaryTransitsJob\(ctx, workerOptions, control\)/);
  assert.match(mainView, /ohosBuildEarthEclipseMapJob\(ctx, options\)/);
  assert.match(mainView, /ohosBuildEclipseAtLocationJob\(ctx, jo\)/);
  assert.match(mainView, /AstroCalcContext ctx = astro::createAstroCalcContext\(core, observerPlanet\)/);
  assert.match(mainView, /AstroCalcWorker::instance\(\)\.submitOrPoll/);
});

test('desktop truth formulas are ported into pure context and geometry helpers', () => {
  assert.match(contextHpp, /topocentricCoordinates = true/);
  assert.match(contextHpp, /topocentricOffsetEquinox/);
  assert.match(contextHpp, /topocentricOffsetVsop/);
  assert.match(contextHpp, /earthShadowRadiiAtLunarDistance/);
  assert.match(contextHpp, /siderealTimeDeg/);
  assert.match(contextHpp, /observerSiderealTimeDeg/);
  assert.match(contextHpp, /geometricAltitudeDeg/);
  assert.match(contextCpp, /observerRotation/);
  assert.match(contextCpp, /RotationElements::updatePlanetCorrections/);
  assert.match(contextCpp, /refractionPressure/);
  assert.match(contextCpp, /refractionTemperature/);
  assert.match(contextCpp, /atmosphereRefraction/);
  assert.match(contextCpp, /1\.02 \/ std::tan\(\(altitudeDeg \+ 10\.3 \/ \(altitudeDeg \+ 5\.11\)\)/);
  assert.match(eclipseGeometry, /SolarBesselElements solarBesselAt/);
  assert.match(eclipseGeometry, /LunarEclipseMaximum lunarEclipseMaximumAt/);
  assert.match(eclipseGeometry, /LunarEclipseContact lunarEclipseContactAt/);
  assert.match(eclipseGeometry, /abs\(dt\) > 0\.00002/);
  assert.match(eclipseGeometry, /abs\(dt\) > \(0\.1 \/ 86400\.0\)/);
  assert.match(transitGeometry, /TransitElements transitElementsAt/);
  assert.match(transitGeometry, /refineLocalTransit/);
  assert.match(transitGeometry, /transitElongationRad/);
  assert.match(transitGeometry, /transitSkyDirection/);
});

test('mutable ephemeris interpolation caches are thread-local for main + worker concurrency', () => {
  assert.match(precession, /_Thread_local|ASTRO_TLS/);
  assert.match(read('src/core/modules/RotationElements.hpp'), /static thread_local PlanetCorrections planetCorrections/);
  assert.match(read('src/core/modules/RotationElements.cpp'), /thread_local RotationElements::PlanetCorrections/);
  for (const source of ephemCaches) {
    assert.match(source, /ASTRO_TLS/, 'ephemeris cache header');
    assert.match(source, /vsop87_jd0|t_0|tass17_jd0|gust86_jd0|marssat_jd0|r_0/, 'thread-local cache member');
  }
  assert.match(occultationEngine, /thread_local const astro::AstroCalcContext\* t_occultationContext/);
  assert.match(occultationEngine, /thread_local const std::atomic<bool>\* t_occultationCancel/);
  assert.match(occultationEngine, /setWorkerCalculationContext/);
  assert.match(occultationAdapter, /ScopedOccultationContext/);
  assert.match(occultationAdapter, /AstroCalcWorker::instance\(\)\.submitOrPoll/);
  assert.match(occultationAdapter, /control\.setProgress/);
  assert.match(occultationEngine, /g_lastLocalPredictionsMutex/);
  assert.match(occultationEngine, /StarCatalogIndex/);
});

test('runtime star catalog index is fixture-locked and ships no prebuilt star bins', () => {
  const fixture = JSON.parse(read(manifestPath));
  assert.equal(fixture.expectedRuntimeCounts.lunar, 244494);
  assert.equal(fixture.expectedRuntimeCounts.sky, 932359);
  assert.equal(fixture.oldIndexes.lunar.count, fixture.expectedRuntimeCounts.lunar);
  assert.equal(fixture.oldIndexes.sky.count, fixture.expectedRuntimeCounts.sky);
  for (const stale of [
    'data/ohos/occultation/lunar-stars-v1.bin',
    'data/ohos/occultation/lunar-stars-v1.json',
    'data/ohos/occultation/sky-stars-v1.bin',
    'data/ohos/occultation/sky-stars-v1.json',
    'scripts/build-occultation-star-index.py'
  ]) {
    assert.equal(existsSync(new URL('../' + stale, import.meta.url)), false, stale);
  }
  assert.ok(existsSync(new URL('../data/ohos/occultation/asteroid-pack-v1.json', import.meta.url)));
  assert.match(starIndexCpp, /defaultStarsConfig\.json/);
  assert.match(starIndexCpp, /kLunarBandDeg/);
  assert.match(starIndexHpp, /kLunarMagLimitCenti = 1200/);
  assert.match(starIndexHpp, /kSkyMagLimitCenti = 1100/);
  assert.match(starIndexCpp, /cancelFlag/);
  assert.match(starIndexCpp, /runtime-bundled-catalogs/);
  assert.ok(!starIndexCpp.includes('OCCLSTAR'));
  assert.ok(!starIndexCpp.includes('lunar-stars-v1'));
  assert.ok(!starIndexCpp.includes('sky-stars-v1'));
  assert.match(starIndexHpp, /bool load\(const std::atomic<bool>\* cancelFlag = nullptr\)/);
  assert.ok(!jobsCpp.includes('lunar-stars-v1') && !jobsCpp.includes('sky-stars-v1'));
  assert.ok(!mainView.includes('lunar-stars-v1') && !mainView.includes('sky-stars-v1'));
});
