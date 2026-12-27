import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import { stripTypeScriptTypes } from 'node:module'
import test from 'node:test'

const contrastSource = readFileSync(
  new URL('../harmonyos/ets-source/common/derive/dockContrast.ets', import.meta.url), 'utf8')
const {
  DOCK_FALLBACK_OPACITY_DEFAULT,
  DOCK_LUMA_SMOOTH_ALPHA,
  DOCK_PRESS_GLOW_NIGHT_COLOR,
  DOCK_TONE_TRANSITION_MS,
  DockBackdropTone,
  DockContrastMode,
  blendDockColor,
  blendDockTabColors,
  clampDockLuminance,
  easeDockToneBlend,
  resolveDockBackdropTone,
  resolveDockDisplayTone,
  resolveDockFallbackBarColor,
  resolveDockPressGlowColor,
  resolveDockTabColors,
  smoothDockLuminance,
  stepDockTone
} = await import(`data:text/javascript,${encodeURIComponent(stripTypeScriptTypes(contrastSource, { mode: 'transform' }))}`)

const LIGHT = DockBackdropTone.Light
const DARK = DockBackdropTone.Dark
const AUTO = DockContrastMode.Auto
const FORCE_DARK = DockContrastMode.ForceDarkBackdrop
const FORCE_LIGHT = DockContrastMode.ForceLightBackdrop

test('luminance clamp and smoothing handle invalid samples', () => {
  assert.equal(clampDockLuminance(-5), 0)
  assert.equal(clampDockLuminance(120), 100)
  assert.equal(clampDockLuminance(Number.NaN), 0)
  assert.equal(smoothDockLuminance(-1, 60), 60)
  assert.equal(smoothDockLuminance(40, -1), 40)
  assert.equal(smoothDockLuminance(40, Number.NaN), 40)
  assert.equal(smoothDockLuminance(40, 60), 40 + (60 - 40) * DOCK_LUMA_SMOOTH_ALPHA)
})

test('tone resolution applies threshold hysteresis and forced modes', () => {
  // threshold 55, hysteresis 7 => light at >=62, dark at <=48
  assert.equal(resolveDockBackdropTone(62, DARK, 55, AUTO), LIGHT)
  assert.equal(resolveDockBackdropTone(61.9, DARK, 55, AUTO), DARK)
  assert.equal(resolveDockBackdropTone(48, LIGHT, 55, AUTO), DARK)
  assert.equal(resolveDockBackdropTone(48.1, LIGHT, 55, AUTO), LIGHT)
  assert.equal(resolveDockBackdropTone(55, LIGHT, 55, AUTO), LIGHT)
  assert.equal(resolveDockBackdropTone(55, DARK, 55, AUTO), DARK)
  // forced modes ignore luminance and previous tone
  assert.equal(resolveDockBackdropTone(100, LIGHT, 55, FORCE_DARK), DARK)
  assert.equal(resolveDockBackdropTone(0, DARK, 55, FORCE_LIGHT), LIGHT)
})

test('tone switching requires two consecutive crossings', () => {
  let state = { tone: DARK, pendingTone: DARK, pendingCount: 0 }
  state = stepDockTone(state, 80, 55, AUTO)
  assert.equal(state.tone, DARK)
  assert.equal(state.pendingTone, LIGHT)
  assert.equal(state.pendingCount, 1)
  // dropping back before the second sample resets the pending count
  state = stepDockTone(state, 50, 55, AUTO)
  assert.equal(state.tone, DARK)
  assert.equal(state.pendingCount, 0)
  state = stepDockTone(state, 80, 55, AUTO)
  state = stepDockTone(state, 80, 55, AUTO)
  assert.equal(state.tone, LIGHT)
  assert.equal(state.pendingCount, 0)
  // invalid sample or sample inside hysteresis keeps state untouched
  const held = stepDockTone(state, -1, 55, AUTO)
  assert.deepEqual(held, state)
  const inBand = stepDockTone(state, 55, 55, AUTO)
  assert.equal(inBand.tone, LIGHT)
  assert.equal(inBand.pendingCount, 0)
})

test('forced tone applies immediately and display tone follows mode', () => {
  const previous = { tone: DARK, pendingTone: DARK, pendingCount: 0 }
  const forcedLight = stepDockTone(previous, 0, 55, FORCE_LIGHT)
  assert.equal(forcedLight.tone, LIGHT)
  const forcedDark = stepDockTone(forcedLight, 100, 55, FORCE_DARK)
  assert.equal(forcedDark.tone, DARK)
  assert.equal(resolveDockDisplayTone(AUTO, LIGHT), LIGHT)
  assert.equal(resolveDockDisplayTone(FORCE_DARK, LIGHT), DARK)
  assert.equal(resolveDockDisplayTone(FORCE_LIGHT, DARK), LIGHT)
})

test('tab colors distinguish night, dark/light backdrop and closed panels', () => {
  const args = ['#70C8FF', '#FFFFFF', '#245BAE', '#3A4657', '#E03030', '#8A3020']
  const dayDark = resolveDockTabColors(false, DARK, true, args[0], args[1], args[2], args[3])
  assert.deepEqual(dayDark, { selectedColor: '#70C8FF', unselectedColor: '#FFFFFF' })
  const dayLight = resolveDockTabColors(false, LIGHT, true, args[0], args[1], args[2], args[3])
  // dark-icon mode: unselected uses title-button gray-blue, selected uses finalized deep blue
  assert.deepEqual(dayLight, { selectedColor: '#245BAE', unselectedColor: '#3A4657' })
  const dayLightClosed = resolveDockTabColors(false, LIGHT, false, args[0], args[1], args[2], args[3])
  assert.deepEqual(dayLightClosed, { selectedColor: '#3A4657', unselectedColor: '#3A4657' })
  const dayDarkClosed = resolveDockTabColors(false, DARK, false, args[0], args[1], args[2], args[3])
  assert.deepEqual(dayDarkClosed, { selectedColor: '#FFFFFF', unselectedColor: '#FFFFFF' })
  // night stays on the red scale regardless of backdrop tone
  assert.deepEqual(resolveDockTabColors(true, LIGHT, true, args[4], args[5], args[2], args[3]),
    { selectedColor: '#E03030', unselectedColor: '#8A3020' })
  assert.deepEqual(resolveDockTabColors(true, DARK, true, args[4], args[5], args[2], args[3]),
    { selectedColor: '#E03030', unselectedColor: '#8A3020' })
  assert.deepEqual(resolveDockTabColors(true, LIGHT, false, args[4], args[5], args[2], args[3]),
    { selectedColor: '#8A3020', unselectedColor: '#8A3020' })
})

test('material press glow color follows night red palette', () => {
  assert.equal(DOCK_PRESS_GLOW_NIGHT_COLOR, '#B3261E')
  assert.equal(resolveDockPressGlowColor(false), '#FFFFFF')
  assert.equal(resolveDockPressGlowColor(true), '#B3261E')
})

test('material-off fallback bar color applies fixed 85% opacity and clamps', () => {
  assert.equal(DOCK_FALLBACK_OPACITY_DEFAULT, 85)
  assert.equal(resolveDockFallbackBarColor(true, 85), '#D9190604')
  assert.equal(resolveDockFallbackBarColor(false, 85), '#D90F141E')
  assert.equal(resolveDockFallbackBarColor(true, 85), resolveDockFallbackBarColor(true, DOCK_FALLBACK_OPACITY_DEFAULT))
  assert.equal(resolveDockFallbackBarColor(true, 100), '#FF190604')
  assert.equal(resolveDockFallbackBarColor(false, 100), '#FF0F141E')
  assert.equal(resolveDockFallbackBarColor(true, 0), '#00190604')
  assert.equal(resolveDockFallbackBarColor(true, -20), '#00190604')
  assert.equal(resolveDockFallbackBarColor(true, 150), '#FF190604')
  assert.equal(resolveDockFallbackBarColor(true, Number.NaN), '#D9190604')
})

test('palette switching blends colors smoothly over a transition window', () => {
  assert.equal(DOCK_TONE_TRANSITION_MS, 320)
  assert.equal(easeDockToneBlend(-1), 0)
  assert.equal(easeDockToneBlend(0), 0)
  assert.equal(easeDockToneBlend(0.5), 0.5)
  assert.equal(easeDockToneBlend(1), 1)
  assert.equal(easeDockToneBlend(2), 1)
  // hex RGB blending, including 8-digit ARGB alpha channels
  assert.equal(blendDockColor('#2658ED', '#102033', 0), '#2658ED')
  assert.equal(blendDockColor('#2658ED', '#102033', 1), '#102033')
  assert.equal(blendDockColor('#2658ED', '#102033', 0.5), '#1B3C90')
  assert.equal(blendDockColor('#FF000000', '#FFFFFFFF', 0.5), '#808080')
  // non-string colors fall back to the target without throwing
  assert.equal(blendDockColor('#FFFFFF', 0xff0000, 0.5), 0xff0000)
  const blended = blendDockTabColors(
    { selectedColor: '#FFFFFF', unselectedColor: '#E5FFFFFF' },
    { selectedColor: '#102033', unselectedColor: '#102033' }, 0.5)
  assert.equal(blended.selectedColor, '#889099')
  assert.equal(blended.unselectedColor, '#F2889099')
  // dark-icon palette: title-button gray-blue unselected + finalized deep blue selected
  const themeSource = readFileSync(
    new URL('../harmonyos/ets-source/state/StellariumTheme.ets', import.meta.url), 'utf8')
  assert.match(themeSource, /dockActiveOnLight:\s*'#245BAE'/)
  assert.match(themeSource, /dockIdleOnLight:\s*'#3A4657'/)
})

test('Dock contrast controller eases palettes and reverses without jumping', async () => {
  const controllerSource = readFileSync(
    new URL('../harmonyos/ets-source/capability/DockContrastController.ets', import.meta.url), 'utf8')
  const deriveJs = stripTypeScriptTypes(contrastSource, { mode: 'transform' })
  const controllerJs = stripTypeScriptTypes(controllerSource, { mode: 'transform' })
    .replace(/import\s+[\s\S]*?from\s+'[^']+'/g, '')
  const storage = new Map()
  const intervals = new Map()
  let nextTimerId = 1
  const originalSetInterval = globalThis.setInterval
  const originalClearInterval = globalThis.clearInterval
  const originalAppStorage = globalThis.AppStorage
  const originalDateNow = Date.now
  let now = 10000
  globalThis.AppStorage = {
    get: (key) => storage.get(key),
    setOrCreate: (key, value) => storage.set(key, value)
  }
  globalThis.setInterval = (callback, ms) => {
    const id = nextTimerId++
    intervals.set(id, { callback, ms })
    return id
  }
  globalThis.clearInterval = (id) => { intervals.delete(id) }
  Date.now = () => now
  try {
    const mod = await import(`data:text/javascript,${encodeURIComponent(deriveJs + '\n' + controllerJs)}`)
    let luma = -1
    const rects = []
    const controller = new mod.DockContrastController({
      readLuma: () => luma,
      setSampleRect: (left, top, width, height) => { rects.push([left, top, width, height]) }
    }, {
      skyWidth: () => 1000, skyHeight: () => 2000,
      dockLeft: () => 50, dockTop: () => 1700, dockWidth: () => 900, dockHeight: () => 66
    })
    controller.start()
    assert.deepEqual(rects[0], [0.05, 0.85, 0.9, 0.033])
    assert.equal(storage.get('dockToneFrom'), 0)
    assert.equal(storage.get('dockToneTo'), 0)
    assert.equal(storage.get('dockToneProgress'), 1)
    const pollTimer = [...intervals.values()].find((entry) => entry.ms === 250)
    assert.ok(pollTimer)

    // forced light backdrop starts a smooth dark -> light transition
    storage.set('dockContrastMode', 2)
    pollTimer.callback()
    assert.equal(storage.get('dockToneFrom'), 0)
    assert.equal(storage.get('dockToneTo'), 1)
    assert.equal(storage.get('dockToneProgress'), 0)
    const transitionTimer = [...intervals.values()].find((entry) => entry.ms === 16)
    assert.ok(transitionTimer)

    now += 160
    transitionTimer.callback()
    assert.ok(Math.abs(storage.get('dockToneProgress') - 0.5) < 0.002)

    // switching target mid-transition reverses from the current visual position
    storage.set('dockContrastMode', 1)
    pollTimer.callback()
    assert.equal(storage.get('dockToneFrom'), 1)
    assert.equal(storage.get('dockToneTo'), 0)
    assert.ok(Math.abs(storage.get('dockToneProgress') - 0.5) < 0.002)

    now += 80
    transitionTimer.callback()
    assert.ok(Math.abs(storage.get('dockToneProgress') - 0.844) < 0.002)

    now += 200
    transitionTimer.callback()
    assert.equal(storage.get('dockToneFrom'), 0)
    assert.equal(storage.get('dockToneTo'), 0)
    assert.equal(storage.get('dockToneProgress'), 1)
    assert.equal([...intervals.values()].some((entry) => entry.ms === 16), false)

    controller.stop()
    assert.equal(intervals.size, 0)
  } finally {
    globalThis.setInterval = originalSetInterval
    globalThis.clearInterval = originalClearInterval
    globalThis.AppStorage = originalAppStorage
    Date.now = originalDateNow
  }
})

test('Dock shell uses Tabs immersive material with elastic bottom allowance', () => {
  const compactShell = readFileSync(
    new URL('../harmonyos/ets-source/panels/shell/CompactShell.ets', import.meta.url), 'utf8')
  const nav = readFileSync(
    new URL('../harmonyos/ets-source/panels/shell/nav/SystemBottomNav.ets', import.meta.url), 'utf8')
  const settings = readFileSync(
    new URL('../harmonyos/ets-source/panels/panels/SettingsPanel.ets', import.meta.url), 'utf8')
  const devTools = readFileSync(
    new URL('../harmonyos/ets-source/panels/panels/DevToolsPanel.ets', import.meta.url), 'utf8')
  const host = readFileSync(
    new URL('../harmonyos/ets-source/pages/MainWindowNativeNode.ets', import.meta.url), 'utf8')
  const ability = readFileSync(
    new URL('../harmonyos/ets-source/qability/QAbility.ets', import.meta.url), 'utf8')

  const navCode = nav.replace(/\/\/.*$/gm, '')
  assert.match(host, /WithTheme\(\{\s*theme:\s*stellariumTheme\(this\.nightModeStore\.nightMode\),\s*colorMode:\s*ThemeColorMode\.DARK\s*\}\)/)
  assert.match(ability, /setColorMode\(ConfigurationConstant\.ColorMode\.COLOR_MODE_DARK\)/)
  assert.match(navCode, /@StorageLink\('dockNightImmersiveEnabled'\) nightImmersiveEnabled: boolean = false/)
  assert.match(settings, /@StorageLink\('dockNightImmersiveEnabled'\) dockNightImmersiveEnabled: boolean = false/)
  assert.match(settings, /Text\('夜间模式开启沉浸光感'\)/)
  assert.match(settings, /Toggle\(\{\s*type:\s*ToggleType\.Switch,\s*isOn:\s*this\.dockNightImmersiveEnabled\s*\}\)/)
  assert.doesNotMatch(navCode + settings, /dockNightDisableImmersive|夜间关闭沉浸光感/)
  assert.doesNotMatch(devTools, /DockMaterialDebugSection/)
  assert.doesNotMatch(compactShell, /colorMode:\s*ThemeColorMode\.SYSTEM/)
  assert.match(compactShell, /bottomMargin:\s*this\.dockBottomAllowance\(\)/)
  assert.match(compactShell, /\.height\(this\.dockContainerHeight\(\)\)/)
  assert.match(navCode, /barBottomMargin:\s*this\.bottomMargin/)
  assert.match(navCode, /responseRegion\(\{\s*x:\s*0,\s*y:\s*0,\s*width:\s*'100%',\s*height:\s*this\.isExpanded \? '100%' : 66\s*\}\)/)
  assert.match(navCode, /\.barBackgroundBlurStyle\(BlurStyle\.NONE\)/)
  assert.doesNotMatch(navCode, /pendingTabIndex|displayedIndex|onActivePanelChanged|activeIndex\(\)/)
  assert.match(navCode, /@Prop selectedTabIndex: number/)
  assert.match(navCode, /Tabs\(\{\s*barPosition:\s*BarPosition\.End,\s*index:\s*this\.selectedTabIndex\s*\}\)/)
  assert.match(navCode, /ForEach\(this\.actions,\s*\(item: ShellAction,\s*index: number\) => \{/)
  assert.match(navCode, /const tabColor = index === this\.selectedTabIndex \? colors\.selectedColor : colors\.unselectedColor/)
  assert.match(navCode, /\.tabBar\(this\.tabBarStyle\(item,\s*index\)\)/)
  assert.match(navCode, /selectedColor: tabColor,\s*unselectedColor: tabColor/)
  assert.match(compactShell, /@Prop selectedDockTabIndex: number/)
  assert.match(compactShell, /selectedTabIndex:\s*this\.selectedDockTabIndex/)
  assert.match(host, /@State private dockSelectedPanel: string = 'more'/)
  assert.match(host, /@State private dockSelectedTabIndex: number = 4/)
  assert.match(host, /private dockTabIndexForPanel\(panel: string\): number \{/)
  assert.match(host, /private setDockSelectedPanel\(panel: string\): void \{\s*this\.dockSelectedPanel = panelRouteRoot\(panel\)\s*this\.dockSelectedTabIndex = this\.dockTabIndexForPanel\(panel\)\s*\}/)
  assert.match(host, /private dockDisplayPanel\(\): string \{\s*return this\.dockSelectedPanel\.length > 0 \? this\.dockSelectedPanel : this\.dockActivePanel\(\)\s*\}/)
  assert.match(host, /if \(this\.activePanel\.length > 0\) \{\s*this\.setDockSelectedPanel\(this\.activePanel\)\s*\}/)
  assert.match(host, /const nextVisible = [^\n]+\n\s*if \(nextVisible\) \{\s*this\.setDockSelectedPanel\(panel\)\s*\}/)
  assert.match(host, /this\.setDockSelectedPanel\(item\.panel\)/)
  assert.match(host, /selectedDockTabIndex:\s*this\.dockSelectedTabIndex/)
  assert.doesNotMatch(host, /activePanel:\s*this\.dockActivePanel\(\)/)
  assert.equal((host.match(/activePanel:\s*this\.dockDisplayPanel\(\)/g) ?? []).length, 3)
  assert.doesNotMatch(navCode, /dockActiveOnLightOverride|dockIdleOnLightOverride|resolveDockLightModeColor/)
  assert.match(navCode, /this\.c\.dockActiveOnLight,\s*this\.c\.dockIdleOnLight/)
  assert.doesNotMatch(devTools, /DockColorDebugSection/)
  assert.match(navCode, /uiMaterial\.isImmersiveMaterialSupported\(\)/)
  assert.match(navCode, /uiMaterial\.isImmersiveMaterialSupported\(\)/)
  assert.match(navCode, /new uiMaterial\.ImmersiveMaterial\(\{\s*style:\s*uiMaterial\.ImmersiveStyle\.THIN,\s*applyShadow:\s*true,\s*interactive:\s*true,\s*lightEffect:\s*\{ color: resolveDockPressGlowColor\(this\.c\.isNight\) \}\s*\}\)/)
  assert.match(navCode, /const key = this\.c\.isNight \? 'night' : 'day'/)
  assert.match(navCode, /return this\.immersiveMaterialSupported && \(!this\.c\.isNight \|\| this\.nightImmersiveEnabled\)/)
  assert.match(navCode, /maskColor:\s*'#00000000'/)
  assert.match(navCode, /systemMaterial:\s*this\.materialOn\(\) \? this\.currentMaterial\(\) : undefined/)
  assert.match(navCode, /\.barBackgroundColor\(this\.materialOn\(\) \? Color\.Transparent : resolveDockFallbackBarColor\(this\.c\.isNight, DOCK_FALLBACK_OPACITY_DEFAULT\)\)/)
  assert.match(navCode, /\.onTabBarClick\(/)
  assert.doesNotMatch(navCode, /HdsTabs|lightColor|barOpacity|barBackgroundStyle|gradientMask|getSystemMaterialTypes|MaterialLevel/)
  assert.doesNotMatch(navCode, /dockImmersiveEnabled|dockMaterialStyle|dockLightEffectEnabled|dockInteractiveEnabled|dockFallbackBarOpacity|dockContrastMode|dockContrastThreshold/)
  assert.match(navCode, /resolveDockTabColors\(/)
  assert.match(navCode, /blendDockTabColors\(/)
  assert.match(navCode, /@StorageProp\('dockToneFrom'\)/)
  assert.match(navCode, /@StorageProp\('dockToneTo'\)/)
  assert.match(navCode, /@StorageProp\('dockToneProgress'\)/)
  assert.match(navCode, /labelStyle\(/)
  assert.match(navCode, /iconStyle\(/)
  assert.doesNotMatch(host, /dockProbeBackground|probeBackground/)
})

test('native sampler is low frequency and runs before zero-copy return', () => {
  const view = readFileSync(new URL('../src/StelMainView.cpp', import.meta.url), 'utf8')
  const entry = readFileSync(new URL('../harmonyos/cpp-source/hello.cpp', import.meta.url), 'utf8')
  const dts = readFileSync(new URL('../harmonyos/cpp-source/types/libentry/index.d.ts', import.meta.url), 'utf8')

  const submit = view.slice(view.indexOf('submitOhosFramebuffer('))
  const callIndex = submit.indexOf('sampleOhosDockBackdropLuma(')
  const zeroCopyIndex = submit.indexOf('if (tryZeroCopy)')
  assert.ok(callIndex > 0 && zeroCopyIndex > 0 && callIndex < zeroCopyIndex)
  assert.match(view, /QElapsedTimer[\s\S]{0,400}300/)
  assert.match(view, /glReadPixels\(/)
  assert.match(view, /StellariumEntry_setDockBackdropLuma/)
  assert.match(view, /StellariumEntry_getDockBackdropSampleRect/)
  assert.match(entry, /StellariumEntry_setDockBackdropLuma/)
  assert.match(entry, /StellariumEntry_getDockBackdropSampleRect/)
  assert.match(entry, /GetDockBackdropLuma/)
  assert.match(entry, /SetDockBackdropSampleRect/)
  assert.match(dts, /getDockBackdropLuma/)
  assert.match(dts, /setDockBackdropSampleRect/)
})
