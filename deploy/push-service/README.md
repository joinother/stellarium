# Sky Instrument Push Kit V3 & Receipt Service (`skyinstrument-push`)

HarmonyOS Push Kit V3 subscription, event dispatch, and delivery receipt backend for 《星象仪》 (`com.joinother.skyinstrument`), deployed on `skyinstrument.cn` behind `/push/`.

## Components

- `server.mjs` — HTTP API (`127.0.0.1:8095`), device token subscription store, HMAC-SHA256 receipt verifier (auto-prunes invalid tokens on Huawei receipt codes `2`, `5`, `27`), and 1-minute event & satellite-pass dispatcher.
- `huawei-push.mjs` — Huawei Push Kit V3 OAuth2 PS256 JWT signer (`service-account.json`) and `SUBSCRIPTION` push sender with `clickAction.data` routing payload.
- `satellite-pass.mjs` — Zero-dependency WGS84 SGP4 near-Earth propagator & sunlit pass solver reading `/srv/tle-mirror/v1/catalogs/satellites/{stations.3le,visual.3le,starlink.csv,last-30-days.csv}`. Groups `satellite`-subscribed tokens into `0.05°` (~5 km) fuzzed grid cells, tracks ISS (`25544`) & Tiangong/CSS (`48274`), plus freshly launched tightly-clustered Starlink Trains (`minRev <= 160`, `>= 8` co-planar sats within a `<= 45°` common-epoch arc, capped at 2 active trains, strict `visible && maxEl >= 20°`, max 1 best pass per batch per 16h night window), respects user quiet hours & lead time, and skips passes already covered by the client's 48h offline local agent reminders (`localSatelliteCoveredUntilMs`).
- `event-sources.mjs` — Real-time event aggregators:
  - `rocket`: Launch Library 2 upcoming orbital launches (filtered for Chinese launches and major global milestones, excluding routine Starlink noise), localized in Chinese, aligned with `calendar/feed.json` IDs (`remote:rocket:ll2:<id>`).
  - `transient`: `/srv/tle-mirror/v1/calendar/feed.json` bright comets (MPC) & NOAA SWPC `Kp >= 5` geomagnetic/aurora alerts.
  - `meteor`: Annual major meteor shower peak calendar (cloud fallback when client lacks `PUBLISH_AGENT_REMINDER`).
  - `curated`: Optional manual breaking events in `/var/lib/skyinstrument-push/curated-events.json` (curated events intended for both Calendar & Push should be added to `/opt/tle-mirror/calendar-feed/curated-events.json`).
- `skyinstrument-push.service` — Hardened systemd unit (`ProtectSystem=strict`, dedicated `skyinstrument-push` user).
- `receipt.env.example` — Environment template (never commit live `/etc/skyinstrument-push/receipt.env` or `service-account.json`).

## Public & Internal Endpoints

- `GET /push/v1/health` — Minimal public liveness probe (`{"ok":true,"service":"skyinstrument-push"}`, zero internal metrics).
- `GET /push/v1/events/upcoming` — Aggregated upcoming cloud push events.
- `POST /push/v1/subscription` — Register or update a device Push Token & subscribed topics (strict 64–384 char token validation, per-IP write/token quota via ephemeral salted HMAC, 20k global cap, 2s debounced atomic flush, 24h source-IP circuit breaker on repeated Huawei `80300007` invalid tokens).
- `DELETE /push/v1/subscription` / `POST /push/v1/subscription/unsubscribe` — Unsubscribe a device token.
- `POST /push/v1/receipt` — Huawei Push Kit V2 HMAC-SHA256 delivery receipt callback.
- `GET /internal/health` & `GET /internal/satellite-passes?lat=...&lon=...` — Loopback-only diagnostics (blocked with 404 at Nginx `/push/internal/`, requires `127.0.0.1` + `X-Admin-Token`).
- `POST /internal/{dispatch,test-push,revoke}` — Loopback-only (`127.0.0.1`, no `X-Forwarded-For`, requires `X-Admin-Token`).
