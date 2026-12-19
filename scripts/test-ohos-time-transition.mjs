import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import test from 'node:test';

// The smooth astronomy jump now lives in capability/TimeTransitionController.ets;
// the time wheel keeps the upstream gesture-step controller.
const read = path => readFileSync(new URL('../harmonyos/ets-source/' + path, import.meta.url), 'utf8');
const ctl = read('capability/TimeTransitionController.ets');
const duration = ctl.slice(ctl.indexOf('private durationMs('), ctl.indexOf('// 停过渡并（可选）恢复原速率'));
const astro = ctl.slice(ctl.indexOf('animate(targetJd'), ctl.indexOf('private finish('));
const wheel = read('state/TimeWheelController.ets');

test('long astronomy jumps use distance-aware eased timing', () => {
  assert.match(duration, /Math\.log10/);
  assert.match(duration, /Math\.pow\(normalized, 1\.45\)/);
  assert.match(duration, /Math\.max\(900, Math\.min\(7000/);
  assert.match(astro, /const distanceDays = distanceSeconds \/ 86400\.0/);
  assert.match(astro, /this\.durationMs\(distanceDays\)/);
  assert.match(astro, /distanceDays >= 30 \? 32 : 48/);
  assert.match(astro, /const useNativeRate = distanceDays >= 3\.0/);
  assert.match(astro, /this\.usesNativeRate = true/);
  assert.match(astro, /this\.hooks\.setTimeRate\(travelRate\)/);
  assert.match(astro, /if \(useNativeRate\)/);
});

test('the time wheel advances through gesture steps with a bounded velocity multiplier', () => {
  assert.match(wheel, /velocityMultiplier\(/);
  assert.match(wheel, /this\.store\.timeWheelUnit = unit/);
  assert.match(wheel, /dateAtFraction\(/);
});

test('time wheel haptic attempts are gated by speed and inertia cadence', () => {
  assert.match(wheel, /const hapticGap = speed < 0\.35 \? 70 : \(speed < 0\.8 \? 100 : 140\)/);
  assert.match(wheel, /now - this\.lastInertiaHapticMs >= 100/);
});
test('eclipse star-trail pre-roll lands one day before target and skips multi-year native rate', () => {
  assert.match(astro, /animate\(targetJd: number, label: string, onFinished\?: \(\) => void, preRollDays: number = 0,\s*holdPaused: boolean = false\)/);
  assert.match(astro, /const preJd = targetJd - preRollDays/);
  assert.match(astro, /if \(preJd > 0 && \(startJd <= preJd \|\| startJd >= targetJd\)\)/);
  assert.match(astro, /animationStartJd = preJd/);
  assert.match(astro, /this\.port\.fire\('setTimeToJD', animationStartJd\.toFixed\(8\)\)/);
  assert.match(astro, /const distanceDays = distanceSeconds \/ 86400\.0/);
  assert.match(astro, /const durationMs = this\.durationMs\(distanceDays\)/);
  assert.match(astro, /const jd = animationStartJd \+ \(targetJd - animationStartJd\) \* eased/);
  // 一日星轨沿用 <3 天的 eased 路径而非原生高速推进。
  assert.match(astro, /const useNativeRate = distanceDays >= 3\.0/);
  // Event views can hold time paused after landing instead of restoring the old rate.
  assert.match(ctl, /holdPaused: boolean = false/);
  assert.match(ctl, /if \(holdPaused\) \{\s*\r?\n\s*this\.hooks\.setTimeRate\(0\)/);
});
