import assert from 'node:assert/strict';
import { createHash } from 'node:crypto';
import { readFileSync } from 'node:fs';

const read = path => readFileSync(new URL('../' + path, import.meta.url), 'utf8');
const file = readFileSync(new URL('../plugins/Exoplanets/resources/exoplanets.json', import.meta.url));
const data = JSON.parse(file.toString('utf8'));
assert.equal(Object.keys(data.stars).length, 5867);
const sha = createHash('sha256').update(file).digest('hex');
const manifest = JSON.parse(read('data/ohos/catalog-manifest.json'));
const exo = manifest.catalogs['catalog.exoplanets'];
assert.ok(exo, 'exoplanets entry exists in catalog manifest');
assert.equal(exo.entries, 5867);
assert.equal(exo.bytes, file.length);
assert.equal(exo.sha256, sha);
assert.equal(exo.sourceMode, 'upstream');
// Existing installs keep a sandbox copy created from the compiled-in resource;
// the offline plugin must refresh it when the bundled catalog changes.
const cpp = read('plugins/Exoplanets/src/Exoplanets.cpp');
assert.match(cpp, /#if defined\(__OHOS__\) \|\| defined\(OHOS_PLATFORM\)/);
assert.match(cpp, /bundled\.readAll\(\) != existing\.readAll\(\)/);
assert.match(cpp, /restoreDefaultJsonFile\(\);/);
console.log('Exoplanets catalog: manifest matches 5867-star JSON and offline upgrade refresh is wired');
