#!/usr/bin/env python3
"""Build the offline asteroid occultation data pack from bundled Stellarium data.

Sources (all already in the repository, no network):
  * data/ssystem_minor.ini        Keplerian elements (epoch JD, a/e/i/node/argperi/M/n), H/G,
                                  and physical radius where bundled.
  * data/asteroid_elements.json   Multi-epoch JPL Horizons snapshots for Ceres/Pallas/Juno/Vesta.

Outputs:
  * data/ohos/occultation/asteroid-pack-v1.json
  * data/ohos/occultation/asteroid-pack-v1.meta.json (sha256 + provenance + coverage)

The pack is intentionally honest: diameters taken from ssystem_minor.ini radius are
marked diameterKnown=true; otherwise an equivalent diameter is estimated from H with an
assumed geometric albedo 0.15 and flagged diameterKnown=false. No uncertainty sigma or
Rank is fabricated.
"""
from __future__ import annotations

import configparser
import datetime as _dt
import hashlib
import json
import math
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
MINOR_INI = ROOT / 'data' / 'ssystem_minor.ini'
ELEMENTS_JSON = ROOT / 'data' / 'asteroid_elements.json'
OUT_DIR = ROOT / 'data' / 'ohos' / 'occultation'
PACK_PATH = OUT_DIR / 'asteroid-pack-v1.json'
META_PATH = OUT_DIR / 'asteroid-pack-v1.meta.json'

ASSUMED_ALBEDO = 0.15
MULTI_EPOCH_MIN_JD = 2460000.5  # 2023-02; keep the modern snapshots for the big four
MULTI_EPOCH_MAX_JD = 2463000.5  # 2028-12


def parse_ssystem_minor():
    cp = configparser.ConfigParser(strict=False, comment_prefixes=('#',))
    cp.optionxform = str
    cp.read(MINOR_INI, encoding='utf-8')
    by_number = {}
    by_designation = {}
    for sec in cp.sections():
        d = dict(cp[sec])
        if d.get('type') != 'asteroid':
            continue
        number_raw = d.get('minor_planet_number')
        number = int(number_raw) if number_raw else None
        designation = (d.get('iau_designation') or '').strip() or None
        name = (d.get('name') or '').strip() or None
        try:
            elements = {
                'epochJd': float(d['orbit_Epoch']),
                'semiMajorAxisAu': float(d['orbit_SemiMajorAxis']),
                'eccentricity': float(d['orbit_Eccentricity']),
                'inclinationDeg': float(d['orbit_Inclination']),
                'ascendingNodeDeg': float(d['orbit_AscendingNode']),
                'argPericenterDeg': float(d['orbit_ArgOfPericenter']),
                'meanAnomalyDeg': float(d['orbit_MeanAnomaly']),
                'meanMotionDegPerDay': float(d['orbit_MeanMotion']),
                'source': 'ssystem_minor.ini'
            }
            h = float(d.get('absolute_magnitude', d.get('absolute_magnitude', 'nan')))
            g = float(d.get('slope_parameter', '0.15'))
            radius = float(d['radius']) if d.get('radius') else None
        except (KeyError, ValueError):
            continue
        if not all(math.isfinite(float(elements[k])) for k in (
                'epochJd', 'semiMajorAxisAu', 'eccentricity', 'inclinationDeg',
                'ascendingNodeDeg', 'argPericenterDeg', 'meanAnomalyDeg', 'meanMotionDegPerDay')):
            continue
        entry = {
            'number': number,
            'name': name,
            'designation': designation,
            'absoluteMagnitude': h if math.isfinite(h) else None,
            'slopeParameter': g,
            'radiusKmIni': radius,
            'elements': [elements]
        }
        if number is not None:
            by_number[number] = entry
        key = designation or name or sec
        by_designation[key.lower()] = entry
    return by_number, by_designation


def load_multi_epoch():
    if not ELEMENTS_JSON.exists():
        return {}
    doc = json.loads(ELEMENTS_JSON.read_text(encoding='utf-8'))
    extra = {}
    for ast in doc.get('asteroids', []):
        number = int(ast.get('number', 0))
        snaps = []
        for e in ast.get('elements', []):
            epoch = float(e.get('epoch_jde', 0.0))
            if epoch < MULTI_EPOCH_MIN_JD or epoch > MULTI_EPOCH_MAX_JD:
                continue
            snaps.append({
                'epochJd': epoch,
                'semiMajorAxisAu': float(e['semi_major_axis']),
                'eccentricity': float(e['eccentricity']),
                'inclinationDeg': float(e['inclination']),
                'ascendingNodeDeg': float(e['ascending_node']),
                'argPericenterDeg': float(e['arg_of_pericenter']),
                'meanAnomalyDeg': float(e['mean_anomaly']),
                'meanMotionDegPerDay': float(e['mean_motion']),
                'source': 'asteroid_elements.json'
            })
        if snaps:
            snaps.sort(key=lambda s: s['epochJd'])
            extra[number] = {
                'h': ast.get('absolute_magnitude'),
                'g': ast.get('slope_parameter'),
                'elements': snaps
            }
    return extra


def build_pack():
    by_number, by_designation = parse_ssystem_minor()
    multi = load_multi_epoch()
    entries = []
    # Ordered numbered objects first, then unnumbered designations.
    ordered = sorted(by_number.items(), key=lambda kv: kv[0])
    unnamed = [(key, val) for key, val in by_designation.items()
               if val.get('number') is None and (val.get('designation') or val.get('name'))]
    seen_designations = set()
    for number, entry in ordered:
        if number in multi:
            entry['elements'] = multi[number]['elements']
            if multi[number].get('h') is not None:
                entry['absoluteMagnitude'] = multi[number]['h']
            if multi[number].get('g') is not None:
                entry['slopeParameter'] = multi[number]['g']
            entry['orbitSource'] = 'asteroid_elements.json'
        else:
            entry['orbitSource'] = 'ssystem_minor.ini'
        entries.append(entry)
    for key, entry in unnamed:
        design = (entry.get('designation') or entry.get('name') or '').lower()
        if design in seen_designations:
            continue
        seen_designations.add(design)
        entry['orbitSource'] = 'ssystem_minor.ini'
        entries.append(entry)

    pack_entries = []
    for entry in entries:
        number = entry.get('number')
        designation = entry.get('designation')
        name = entry.get('name')
        h = entry.get('absoluteMagnitude')
        g = entry.get('slopeParameter')
        radius = entry.get('radiusKmIni')
        if radius is not None and math.isfinite(radius) and radius > 0:
            diameter = 2.0 * radius
            diameter_known = True
            diameter_source = 'ssystem_minor.ini radius'
        elif h is not None and math.isfinite(h):
            diameter = 1329.0 / math.sqrt(ASSUMED_ALBEDO) * (10.0 ** (-h / 5.0))
            diameter_known = False
            diameter_source = f'estimated from H with assumed albedo {ASSUMED_ALBEDO}'
        else:
            diameter = None
            diameter_known = False
            diameter_source = 'unknown'
        if number is not None:
            ident = f'ast-{number}'
            label = f'{number} {name}' if name else (f'{number} {designation}' if designation else f'Asteroid {number}')
        else:
            ident = 'ast-' + (designation or name or 'unnamed').lower().replace(' ', '-').replace('/', '-')
            label = designation or name or ident
        pack_entries.append({
            'id': ident,
            'number': number,
            'name': name or (designation or label),
            'designation': designation,
            'label': label,
            'type': 'asteroid',
            'binary': False,
            'absoluteMagnitude': h,
            'slopeParameter': g if g is not None else 0.15,
            'diameterKm': round(diameter, 3) if diameter is not None else None,
            'diameterKnown': bool(diameter_known),
            'diameterSource': diameter_source,
            'diameterSigmaKm': None,
            'elements': entry['elements'],
            'orbitSource': entry.get('orbitSource', 'ssystem_minor.ini')
        })

    epochs = [e['epochJd'] for p in pack_entries for e in p['elements']]
    pack = {
        'schemaVersion': 1,
        'kind': 'asteroid-pack',
        'format': 'occultation-asteroid-pack-v1',
        'generatedAt': '2026-12-17T00:00:00Z',
        'count': len(pack_entries),
        'entries': pack_entries
    }
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    body = json.dumps(pack, ensure_ascii=False, separators=(',', ':'), sort_keys=True)
    PACK_PATH.write_text(body + '\n', encoding='utf-8')
    sha = hashlib.sha256(PACK_PATH.read_bytes()).hexdigest()
    meta = {
        'schemaVersion': 1,
        'kind': 'asteroid-pack',
        'format': 'occultation-asteroid-pack-v1',
        'file': PACK_PATH.name,
        'count': len(pack_entries),
        'knownDiameterCount': sum(1 for p in pack_entries if p['diameterKnown']),
        'estimatedDiameterCount': sum(1 for p in pack_entries if not p['diameterKnown']),
        'epochJdMin': min(epochs),
        'epochJdMax': max(epochs),
        'coverageFromJd': 2460000.5,
        'coverageToJd': 2463000.5,
        'generatedAt': pack['generatedAt'],
        'sha256': sha,
        'source': {
            'provider': 'bundled-ssystem-minor',
            'product': 'data/ssystem_minor.ini + data/asteroid_elements.json (JPL Horizons snapshots for 1-4)',
            'version': 'asteroid-pack-v1',
            'license': 'bundled Stellarium data terms; JPL Horizons public data for 1-4 snapshots; verify before redistribution',
            'attribution': 'Stellarium ssystem_minor.ini contributors; NASA/JPL Solar System Dynamics (Horizons) for 1-4 multi-epoch elements'
        },
        'notes': 'Offline pack for local asteroid occultation screening. No uncertainty sigma or rank is provided; diameters without bundled radius are H/albedo estimates and marked diameterKnown=false. Elements are osculating and should be propagated with N-body perturbations on device; old epochs degrade confidence.'
    }
    META_PATH.write_text(json.dumps(meta, ensure_ascii=False, indent=2) + '\n', encoding='utf-8')
    print(json.dumps({
        'entries': len(pack_entries),
        'knownDiameter': meta['knownDiameterCount'],
        'estimatedDiameter': meta['estimatedDiameterCount'],
        'bytes': PACK_PATH.stat().st_size,
        'sha256': sha,
        'epochJdMin': meta['epochJdMin'],
        'epochJdMax': meta['epochJdMax']
    }, indent=2))


if __name__ == '__main__':
    build_pack()
