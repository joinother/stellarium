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
  // 统一跳转：>10 天先收缩到目标前 10 天，再交给原生高速推进；3~10 天按实际天数推进。
  assert.match(astro, /const maxFastForwardDays = 10\.0/);
  assert.match(astro, /Math\.abs\(targetJd - animationStartJd\) > maxFastForwardDays && targetJd > maxFastForwardDays/);
  assert.match(astro, /animationStartJd = targetJd - maxFastForwardDays/);
  assert.match(astro, /const useNativeRate = distanceDays >= 3\.0/);
  assert.match(astro, /this\.usesNativeRate = true/);
  assert.match(astro, /this\.hooks\.setTimeRate\(travelRate\)/);
  assert.match(astro, /if \(useNativeRate\) \{\s*\r?\n\s*if \(progress < 1\) return\s*\r?\n\s*this\.finish\(targetJd, label, onFinished\)/);
  assert.match(astro, /this\.port\.fire\('setJD', animationStartJd\.toFixed\(8\)\)/);
  assert.doesNotMatch(astro, /this\.port\.fire\('setTimeToJD', animationStartJd\.toFixed\(8\)\)/);
  assert.ok(astro.indexOf('const maxFastForwardDays = 10.0') < astro.indexOf('const useNativeRate = distanceDays >= 3.0'),
    '10-day cap must run before the native fast-forward branch');
  assert.match(ctl, /private usesNativeRate: boolean = false/);
  assert.match(ctl, /if \(this\.usesNativeRate\) \{\s*\r?\n\s*this\.hooks\.setTimeRate\(0\)/);
  assert.doesNotMatch(ctl, /preRollDays/);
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
test('all event views share the unified jump without a one-day pre-roll', () => {
  assert.match(astro, /animate\(targetJd: number, label: string, onFinished\?: \(\) => void,\s*holdPaused: boolean = false\)/);
  assert.doesNotMatch(astro, /preRollDays/);
  assert.match(astro, /const distanceSeconds = Math\.abs\(targetJd - animationStartJd\) \* 86400\.0/);
  assert.match(astro, /if \(distanceSeconds < 1\.0\)/);
  assert.match(astro, /const jd = animationStartJd \+ \(targetJd - animationStartJd\) \* eased/);
  assert.match(astro, /if \(preRollJump\) \{\s*\r?\n\s*\/\/[^\n]*\r?\n\s*\/\/[^\n]*\r?\n\s*this\.port\.fire\('setJD', animationStartJd\.toFixed\(8\)\)/);
  assert.match(astro, /const useNativeRate = distanceDays >= 3\.0/);
  assert.match(astro, /const eased = progress \* progress \* \(3 - 2 \* progress\)/);
  // Event views can hold time paused after landing instead of restoring the old rate.
  assert.match(ctl, /holdPaused: boolean = false/);
  assert.match(ctl, /if \(holdPaused\) \{\s*\r?\n\s*this\.hooks\.setTimeRate\(0\)/);
});
