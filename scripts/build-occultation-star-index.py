#!/usr/bin/env python3
"""Build compact star indexes for local occultation prediction (V1).

Reads the bundled Stellarium hip_gaia3 star catalogs (stars_0..stars_4) and
writes binary indexes under data/ohos/occultation/:

  lunar-stars-v1.bin  |beta| <= 7.5 deg ecliptic band, mag <= --lunar-mag
  sky-stars-v1.bin    all sky, mag <= --sky-mag

Record format (24 bytes, little endian):
  uint32 ra_unit     RA J2000 in 0.01 arcsec (0 .. 129,600,000)
  int32  dec_unit    Dec J2000 in 0.01 arcsec (-32,400,000 .. 32,400,000)
  int16  pm_ra_mas   proper motion mu_alpha* = dRA/dt*cos(dec), mas/yr
  int16  pm_dec_mas  proper motion dDec/dt, mas/yr
  uint16 mag_centi   V magnitude * 100
  uint16 flags       bit0=HIP id, bit1=Gaia DR3 id
  uint64 id          HIP number or Gaia DR3 source_id

Header (40 bytes):
  char[8] magic = "OCCLSTAR"
  uint32 version = 1
  uint32 record_size = 24
  uint32 count
  uint32 reserved = 0
  double epoch_jd = 2457389.0
  double mag_limit

The index is derived from the catalog files already bundled with the
application; attribution: ESA/Gaia/DPAC and Hipparcos (see metadata JSON).
"""
from __future__ import annotations

import argparse
import hashlib
import json
import math
import struct
from pathlib import Path

EPOCH_JD = 2457389.0
MAGIC = b"OCCLSTAR"
HEADER = struct.Struct("<8sIIII dd")
RECORD = struct.Struct("<IihhHHQ")
DEG2RAD = math.pi / 180.0
OBLIQUITY = 23.439291111 * DEG2RAD
MAG_UNIT = 100.0


def read_catalog(path: Path):
    data = path.read_bytes()
    magic, typ, major, minor, level, mag_min, epoch = struct.unpack_from("<IIIIIIf", data, 0)
    if magic != 0x835F040A:
        raise ValueError(f"{path.name}: unsupported star catalog magic {magic:#x}")
    if abs(epoch - EPOCH_JD) > 1e-6:
        raise ValueError(f"{path.name}: unexpected epoch {epoch}")
    zones = 20 * (4 ** level) + 1
    counts = struct.unpack_from(f"<{zones}I", data, 28)
    count = sum(counts)
    if typ == 0:
        rec_size = 48
    elif typ == 1:
        rec_size = 32
    elif typ == 2:
        rec_size = 16
    else:
        raise ValueError(f"{path.name}: unsupported catalog type {typ}")
    offset = 28 + 4 * zones
    if offset + count * rec_size != len(data):
        raise ValueError(f"{path.name}: size mismatch offset={offset} count={count} rec={rec_size} len={len(data)}")
    return typ, rec_size, count, offset, data


def decode_star(data: bytes, offset: int, typ: int):
    if typ == 0:
        gaia_id, x0, x1, x2, dx0, dx1, dx2 = struct.unpack_from("<qiiiiii", data, offset)
        b_v, vmag, plx, plx_err, rv, sp_int, objtype = struct.unpack_from("<hhHHhHB", data, offset + 32)
        hip_raw = data[offset + 45] | (data[offset + 46] << 8) | (data[offset + 47] << 16)
        hip = hip_raw >> 5
        norm = math.sqrt(x0 * x0 + x1 * x1 + x2 * x2)
        if norm <= 0:
            return None
        ra = math.atan2(x1, x0)
        if ra < 0:
            ra += 2 * math.pi
        dec = math.asin(max(-1.0, min(1.0, x2 / norm)))
        cos_dec = math.cos(dec)
        sin_ra, cos_ra = math.sin(ra), math.cos(ra)
        sin_dec = math.sin(dec)
        # 3D proper motion vector (mas/yr) projected onto local east/north.
        pm0, pm1, pm2 = dx0 / 1000.0, dx1 / 1000.0, dx2 / 1000.0
        # p2 = (-sinRA, cosRA, 0) = east direction (length 1; physical arc = mu_alpha*).
        pm_ra_cosdec = -sin_ra * pm0 + cos_ra * pm1
        # q2 = (-sinDec cosRA, -sinDec sinRA, cosDec)
        pm_dec = -sin_dec * cos_ra * pm0 - sin_dec * sin_ra * pm1 + cos_dec * pm2
        if gaia_id != 0:
            star_id = gaia_id & 0xFFFFFFFFFFFFFFFF
            flags = 2
        elif hip != 0:
            star_id = hip
            flags = 1
        else:
            return None
        mag = vmag / 1000.0
        return ra, dec, pm_ra_cosdec, pm_dec, mag, flags, star_id
    if typ == 1:
        gaia_id, x0, x1, dx0, dx1, b_v, vmag, plx, plx_err = struct.unpack_from("<qiiii hhhh", data, offset)
        ra = (x0 / 1000.0) * (math.pi / (180.0 * 3600.0 * 1000.0))
        dec = (x1 / 1000.0) * (math.pi / (180.0 * 3600.0 * 1000.0))
        # x0/x1 are in mas (see Star2::getX0/getX1); dx0 is dRA/dt in mas/yr
        # per Star::getFull6DSolution, so convert to mu_alpha* = dRA/dt*cos(dec).
        ra = x0 * (math.pi / (180.0 * 3600.0 * 1000.0))
        dec = x1 * (math.pi / (180.0 * 3600.0 * 1000.0))
        pm_ra_raw = dx0 / 1000.0
        pm_dec = dx1 / 1000.0
        pm_ra_cosdec = pm_ra_raw * math.cos(dec)
        mag = vmag / 1000.0
        if gaia_id == 0:
            return None
        return ra, dec, pm_ra_cosdec, pm_dec, mag, 2, gaia_id & 0xFFFFFFFFFFFFFFFF
    if typ == 2:
        gaia_id = struct.unpack_from("<q", data, offset)[0]
        x0 = data[offset + 8] | (data[offset + 9] << 8) | (data[offset + 10] << 16)
        x1 = data[offset + 11] | (data[offset + 12] << 8) | (data[offset + 13] << 16)
        vmag_raw = data[offset + 15]
        ra = x0 * 100.0 * (math.pi / (180.0 * 3600.0 * 1000.0 * 1000.0))
        dec = (x1 - 90.0 * 36000.0) * 100.0 * (math.pi / (180.0 * 3600.0 * 1000.0 * 1000.0))
        mag = vmag_raw * 0.02 + 16.0
        if gaia_id == 0:
            return None
        return ra, dec, 0.0, 0.0, mag, 2, gaia_id & 0xFFFFFFFFFFFFFFFF
    return None


def ecliptic_latitude_rad(ra: float, dec: float) -> float:
    sin_b = math.sin(dec) * math.cos(OBLIQUITY) - math.cos(dec) * math.sin(OBLIQUITY) * math.sin(ra)
    return math.asin(max(-1.0, min(1.0, sin_b)))


def quantize(ra: float, dec: float, pm_ra: float, pm_dec: float, mag: float):
    ra_unit = int(round((ra / (2.0 * math.pi)) * 129600000.0)) % 129600000
    dec_unit = int(round(dec * (180.0 / math.pi) * 3600.0 * 100.0))
    dec_unit = max(-32400000, min(32400000, dec_unit))
    pm_ra_i = int(round(max(-32767.0, min(32767.0, pm_ra))))
    pm_dec_i = int(round(max(-32767.0, min(32767.0, pm_dec))))
    mag_c = int(round(max(0.0, min(65535.0, mag * MAG_UNIT))))
    return ra_unit, dec_unit, pm_ra_i, pm_dec_i, mag_c


def build_index(name: str, catalogs, mag_limit: float, band_deg: float | None, out_dir: Path, source_dir: Path):
    records = []
    total_scanned = 0
    band_rad = None if band_deg is None else band_deg * DEG2RAD
    for typ, rec_size, count, base, data in catalogs:
        for i in range(count):
            star = decode_star(data, base + i * rec_size, typ)
            total_scanned += 1
            if star is None:
                continue
            ra, dec, pm_ra, pm_dec, mag, flags, star_id = star
            if mag > mag_limit:
                continue
            if band_rad is not None and abs(ecliptic_latitude_rad(ra, dec)) > band_rad:
                continue
            ra_unit, dec_unit, pm_ra_i, pm_dec_i, mag_c = quantize(ra, dec, pm_ra, pm_dec, mag)
            records.append((ra_unit, dec_unit, pm_ra_i, pm_dec_i, mag_c, flags, star_id))
    records.sort(key=lambda r: (r[0], r[1], r[6]))
    bin_path = out_dir / f"{name}-v1.bin"
    with bin_path.open("wb") as fp:
        fp.write(HEADER.pack(MAGIC, 1, RECORD.size, len(records), 0, EPOCH_JD, mag_limit))
        for rec in records:
            fp.write(RECORD.pack(*rec))
    digest = hashlib.sha256(bin_path.read_bytes()).hexdigest()
    meta = {
        "schemaVersion": 1,
        "kind": name,
        "format": "occultation-star-index-v1",
        "file": bin_path.name,
        "recordSize": RECORD.size,
        "epochJd": EPOCH_JD,
        "magLimit": mag_limit,
        "eclipticBandDeg": band_deg,
        "count": len(records),
        "scanned": total_scanned,
        "sha256": digest,
        "generatedAt": "2026-12-17T00:00:00Z",
        "source": {
            "provider": "bundled-stars",
            "product": "stars/hip_gaia3 catalogs 0-4",
            "version": "v27 (defaultStarsConfig.json)",
            "license": "bundled catalog terms (ESA/Gaia/DPAC; Hipparcos)",
            "attribution": "ESA/Gaia/DPAC; Hipparcos (via Stellarium hip_gaia3 catalog)"
        },
        "fields": "raUnit(0.01 arcsec), decUnit(0.01 arcsec), pmRaCosDec(mas/yr), pmDec(mas/yr), magCenti, flags, id",
        "notes": "Derived offline from the application's bundled star catalogs; no network used."
    }
    (out_dir / f"{name}-v1.json").write_text(json.dumps(meta, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    print(f"{bin_path}: {len(records)} stars ({bin_path.stat().st_size / 1048576:.2f} MiB), sha256={digest[:16]}…")
    return meta


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--repo", default=str(Path(__file__).resolve().parent.parent))
    parser.add_argument("--kind", choices=["lunar", "sky", "all"], default="all")
    parser.add_argument("--lunar-mag", type=float, default=12.0)
    parser.add_argument("--sky-mag", type=float, default=11.0)
    parser.add_argument("--band-deg", type=float, default=7.5)
    args = parser.parse_args()
    repo = Path(args.repo)
    source_dir = repo / "stars" / "hip_gaia3"
    out_dir = repo / "data" / "ohos" / "occultation"
    out_dir.mkdir(parents=True, exist_ok=True)
    config = json.loads((source_dir / "defaultStarsConfig.json").read_text(encoding="utf-8"))
    catalogs = []
    for entry in config["catalogs"]:
        path = source_dir / entry["fileName"]
        if not path.exists():
            print(f"skip missing catalog {path.name}")
            continue
        typ, rec_size, count, base, data = read_catalog(path)
        catalogs.append((typ, rec_size, count, base, data))
        print(f"loaded {path.name}: type={typ} level-count={count} rec={rec_size}")
    if args.kind in ("lunar", "all"):
        build_index("lunar-stars", catalogs, args.lunar_mag, args.band_deg, out_dir, source_dir)
    if args.kind in ("sky", "all"):
        build_index("sky-stars", catalogs, args.sky_mag, None, out_dir, source_dir)


if __name__ == "__main__":
    main()
