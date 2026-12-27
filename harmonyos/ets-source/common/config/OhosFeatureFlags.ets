// Build-time feature flags for the HarmonyOS shell.
//
// METERED_MAP_APIS_ENABLED gates only the Map Kit server APIs that are metered
// per call on the HMS Core pricing sheet:
//   1. site.searchByText       (online place search in the full-screen picker)
//   2. site.reverseGeocode     (city lookup used to resolve altitude)
//
// The online Petal basemap, terrain/satellite layers (including the read-only
// terrain preview inside the location panel), GPS and all offline data are
// free and deliberately NOT gated by this switch.
//
// The tracked value is `true` and is authoritative when no build override is
// given. Packaging scripts may rewrite this constant in the generated build
// tree (see scripts/apply-ohos-feature-flags.mjs) without touching the working
// tree; `=1` forces the APIs on:
//   Windows: powershell scripts/build-ohos-hap-windows.ps1 -DisableMeteredMapApis
//   Bash:    OHOS_METERED_MAP_APIS=0 bash scripts/sync-ohos-build-sources.sh
export const METERED_MAP_APIS_ENABLED: boolean = true

// DEV_TOOLS_ENABLED gates the "Development & testing" panel (virtual pointer
// test and watch gyro simulator) and its More-menu entry. The tracked value is
// authoritative unless packaging explicitly overrides it; unset build flags
// leave this value unchanged, while `=1` forces the panel on for a local build:
//   Windows: powershell scripts/build-ohos-hap-windows.ps1 -DisableDevTools
//   Bash:    OHOS_DEV_TOOLS=0 bash scripts/sync-ohos-build-sources.sh
export const DEV_TOOLS_ENABLED: boolean = false  // official release default

// AR_FEATURE_ENABLED gates the AR live-sky camera fusion feature, QuickPanel AR pill,
// full-screen AR floating bar, AR panel, and camera permission UI.
export const AR_FEATURE_ENABLED: boolean = false

// WIDGETS_FEATURE_ENABLED gates Desktop Widgets (WidgetStudioPanel, More/DataHub/Settings
// entries, background FormKit snapshot syncing, and card route consumption).
export const WIDGETS_FEATURE_ENABLED: boolean = false

// ROCKET_LAUNCH_FEATURE_ENABLED gates rocket launch & spaceflight entries in Astronomy Calendar
// (category filter, built-in/remote launch cards, trajectory/NOTAM simulator) and Notifications
// (rocket push topic switch & cloud push subscription).
export const ROCKET_LAUNCH_FEATURE_ENABLED: boolean = false

// XIAOYI_ASSISTANT_ENABLED gates the optional "Ask Xiaoyi (online)" section in Help.
// Deferred for now: keep it off while app association, signing, and the privacy
// notice are still being verified. The agent ID lives in
// common/config/XiaoyiAssistantConfig.ets.
export const XIAOYI_ASSISTANT_ENABLED: boolean = false
