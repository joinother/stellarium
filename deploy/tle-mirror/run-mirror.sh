#!/usr/bin/env bash
set -euo pipefail
root=/srv/tle-mirror
exec 9>"$root/.runner.lock"
flock -n 9 || exit 75
if [[ -d "$root/.refresh.lock" ]]; then rmdir "$root/.refresh.lock"; fi

# 即使个别上游 TLE 源异常（如 56/60 返回 1），仍继续执行 SATCAT 富集与空间站 OEM 抓取，
# 避免下游高质量静态产物被上游坏源连带阻断停更。
fetch_rc=0
/usr/bin/node /opt/tle-mirror/fetch-mirror.mjs --root "$root" "$@" || fetch_rc=$?
/usr/bin/node /opt/tle-mirror/build-satcat-enrichment.mjs --root "$root" || true
/usr/bin/node /opt/tle-mirror/build-station-oem.mjs --root "$root" || true
exit "$fetch_rc"
