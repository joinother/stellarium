import common from '@ohos.app.ability.common';
import fs from '@ohos.file.fs';
import hilog from '@ohos.hilog';
import i18n from '@ohos.i18n';
import { setEnv } from 'libentry.so';
import { LOG_DOMAIN, LOG_TAG } from '../common/QtAppConstants';
import { CONSTELLATION_MODEL_ASSETS, CONSTELLATION_MODEL_REVISION, ConstellationModelAsset } from '../common/config/ConstellationModelAssets';

const RAW_ROOT = 'stellarium';
const MARKER = 'stars/hip_gaia3/defaultStarsConfig.json';
const MULTILINGUAL_SEARCH_INDEX = 'data/search/multilingual-sky-aliases.tsv';
const CATALOG_MANIFEST = 'data/ohos/catalog-manifest.json';
const SKYCULTURE_ART_COMPAT_MARKER = 'data/ohos/skyculture_art_rgba_v1.txt';
// Stellarium 26.4 ships Skycultures 2.0 asterism narration in description.md;
// bump the upgrade marker so existing installs refresh the descriptions too.
const SKYCULTURE_EDITORIAL_MARKER = 'data/ohos/.skyculture_editorial_20261230_v6';
const DEEP_STAR_CATALOG = 'stars/hip_gaia3/stars_4_1v0_6.cat';
const DEEP_STAR_CATALOG_BYTES = 55759776;
const RAW_NEBULAE_ROOT = `${RAW_ROOT}/nebulae/default`
const LEGACY_OCCULTATION_CLEANUP_MARKER = 'data/ohos/.occultation_legacy_star_index_cleanup_20261220_v1';
const LEGACY_OCCULTATION_DATA_FILES: Array<string> = [
  'data/ohos/occultation/lunar-stars-v1.bin',
  'data/ohos/occultation/lunar-stars-v1.json',
  'data/ohos/occultation/sky-stars-v1.bin',
  'data/ohos/occultation/sky-stars-v1.json',
  'data/ohos/.occultation_data_20261217_v1'
];
const ASTEROID_PACK_MARKER = 'data/ohos/.occultation_asteroid_pack_20261217_v1';
const ASTEROID_PACK_FILES: Array<string> = [
  'data/ohos/occultation/asteroid-pack-v1.json',
  'data/ohos/occultation/asteroid-pack-v1.meta.json'
];;
// The old completion marker was created before the optional image collection
// became upgradeable. Use a new marker and verify the two prominent images so
// an existing filesDir cannot permanently hide an incomplete collection.
const DEEP_SKY_INSTALL_MARKER = '.ohos_complete_v3_starless';
const DEEP_SKY_MIGRATION_PURGE_MARKER = '.ohos_purged_v3_starless';
const DEEP_SKY_SENTINELS: Array<string> = ['m31.png', 'n2244.png'];
const DEEP_SKY_PRIORITY_IMAGES: Array<string> = [
  'm31.png', 'm42.png', 'm51-vasey.png', 'm1dumont.png', 'm13.png',
  'pleiades.png', 'n2244.png', 'm8.png', 'm20.png', 'm57dumont.png',
  'ic434.png', 'n7000.png', 'ic1805.png', 'barnard72.png',
];
const DEEP_SKY_INDEX_FILES: Array<string> = [
  'catalog.dat',
  'names.dat',
  'outlines.dat',
  'discovery.dat',
  'textures.json',
];
const DEEP_SKY_IMAGE_FILE = /^[a-z][a-z0-9_-]*\.png$/i;
const DETAIL_MEDIA_TEXTURE_PATH = /^textures\/[a-z0-9_.-]+\.(?:png|jpe?g|webp)$/i;
const DETAIL_MEDIA_NEBULA_PATH = /^nebulae\/default\/[a-z][a-z0-9_-]*\.png$/i;
const DETAIL_MEDIA_IMAGE_EXTENSION = /\.(?:png|jpe?g|webp)$/i;
const TEXTURE_COMPAT_MARKER = '.ohos_texture_compat_v1';
const TEXTURE_COMPAT_FILES: Array<string> = ['charon.png', 'neptune.png', 'sedna.png', 'uranus.png'];
const MILKYWAY_TEXTURE_MARKER = '.ohos_milkyway_gaia_4k_v4';
const SPECTRAL_4K_MARKER = '.ohos_spectral_4k_v3';
const SPECTRAL_4K_FILES: Array<string> = [
  'dss2-color_4k.jpg',
  'finkbeiner-ha_4k.jpg',
  '2mass-color_4k.jpg',
  'allwise-color_4k.jpg',
  'planck-lfi_4k.jpg',
  'haslam-radio_4k.jpg',
  'galex-nuv_4k.jpg',
  'rass-xray_4k.jpg',
  'fermi-gamma_4k.jpg',
];
const LEGACY_SPECTRAL_ALLSKY_FILES: Array<string> = [
  'dss2-color_allsky.jpg',
  'finkbeiner-ha_allsky.jpg',
  '2mass-color_allsky.jpg',
  'allwise-color_allsky.jpg',
  'planck-lfi_allsky.jpg',
  'haslam-radio_allsky.jpg',
  'galex-nuv_allsky.jpg',
  'rass-xray_allsky.jpg',
  'fermi-gamma_allsky.jpg',
  '.ohos_spectral_allsky_v1',
  '.ohos_spectral_4k_v2',
];
const STARTUP_CORE_REFRESH_MARKER = '.ohos_startup_core_v2';
const DETAIL_MODEL_TEXTURE_MARKER = '.ohos_detail_model_rgba_v2';
const DETAIL_MODEL_TEXTURE_FILES: Array<string> = [
  'sun.png', 'mercury.png', 'venus.png', 'earth_cmap.png', 'moon.png', 'mars.png', 'jupiter.png', 'saturn.png',
  'uranus.png', 'neptune.png', 'pluto.png', 'charon.png', 'ceres.png', 'vesta.png', 'eros.png', 'bennu.png',
  'gaspra.png', 'ida.png', 'sedna.png', 'eris.png', 'haumea.png', 'dysnomia.png', '2007OR10.png', 'phobos.png',
  'deimos.png', 'io.png', 'europa.png', 'ganymede.png', 'callisto.png', 'amalthea.png', 'mimas.png', 'enceladus.png',
  'tethys.png', 'dione.png', 'rhea.png', 'titan.png', 'hyperion.png', 'iapetus.png', 'phoebe.png', 'janus.png',
  'epimetheus.png', 'prometheus.png', 'ariel.png', 'umbriel.png', 'titania.png', 'oberon.png', 'miranda.png',
  'triton.png', 'nereid.png', 'proteus.png',
];
const DETAIL_MODEL_RING_TEXTURE_FILES: Array<string> = [
  'saturn_rings_radial.png', 'uranus_rings.png', 'neptune_rings.png'
];

export interface DeepSkyWarmupStatus {
  state: string
  installed: number
  total: number
  pending: number
  failed: number
  copied: number
  existing: number
  current: string
  foreground: boolean
}

let deepSkyExtractionStarted = false;
let deepSkyExtractionForeground = true;
let deepSkyExtractionTotal = 0;
let deepSkyExtractionFailed = 0;
let deepSkyExtractionCopied = 0;
let deepSkyExtractionExisting = 0;
let deepSkyExtractionCurrent = '';
let deepSkyPackagedTotal = 0;
const detailAssetJobs: Map<string, Promise<string>> = new Map();
const detailAssetPreparationFailures: Set<string> = new Set<string>();
let deepSkyImageNameCache: Array<string> = [];
let deepSkyImageNameCacheReady = false;

function isDeferredStartupAsset(rawPath: string): boolean {
  return rawPath === `${RAW_ROOT}/${DEEP_STAR_CATALOG}`;
}

function isApprovedDetailMediaPath(relativePath: string): boolean {
  if (DETAIL_MEDIA_TEXTURE_PATH.test(relativePath) || DETAIL_MEDIA_NEBULA_PATH.test(relativePath)) {
    return true;
  }
  if (/^models\/(?:ohos\/)?[A-Za-z0-9_.-]+\.(?:sbm|png|png\.model\.rgba)$/.test(relativePath)) {
    return true;
  }
  if (!relativePath.startsWith('skycultures/')) {
    return false;
  }
  const parts = relativePath.split('/');
  if (parts.length < 4 || parts[0] !== 'skycultures' || parts[2] !== 'illustrations') {
    return false;
  }
  // Official artwork contains spaces, '+', parentheses and other punctuation.
  // Reject traversal while preserving those bundled filenames exactly.
  for (const part of parts) {
    if (part.length === 0 || part === '.' || part === '..' || part.indexOf('\\') >= 0) {
      return false;
    }
  }
  return DETAIL_MEDIA_IMAGE_EXTENSION.test(parts[parts.length - 1]);
}

function stellariumSystemLocale(): string {
  let locale = 'zh_CN';
  try {
    locale = i18n.getSystemLocale();
  } catch (err) {
    hilog.warn(LOG_DOMAIN, LOG_TAG, `Unable to read system locale; using ${locale}: ${JSON.stringify(err)}`);
  }

  const normalized = locale.replace(/-/g, '_');
  const lower = normalized.toLowerCase();
  if (lower.startsWith('zh')) {
    if (lower.includes('hant') || lower.includes('_tw') || lower.includes('_hk') || lower.includes('_mo')) {
      return lower.includes('_hk') ? 'zh_HK' : 'zh_TW';
    }
    return 'zh_CN';
  }

  const parts = normalized.split('_');
  if (parts.length >= 2 && parts[0].length >= 2 && parts[1].length === 2) {
    return `${parts[0].toLowerCase()}_${parts[1].toUpperCase()}`;
  }
  return parts[0].toLowerCase() || 'zh_CN';
}

function exists(path: string): boolean {
  try {
    return fs.accessSync(path);
  } catch (_err) {
    return false;
  }
}

function fileSize(path: string): number {
  try {
    return fs.statSync(path).size;
  } catch (_err) {
    return 0;
  }
}

function deepSkyCollectionReady(imageRoot: string): boolean {
  if (!exists(`${imageRoot}/${DEEP_SKY_INSTALL_MARKER}`)) {
    return false;
  }
  for (const name of DEEP_SKY_SENTINELS) {
    if (fileSize(`${imageRoot}/${name}`) <= 0) {
      hilog.warn(LOG_DOMAIN, LOG_TAG, `Deep-sky completion marker present but ${name} is missing`);
      return false;
    }
  }
  return true;
}

function ensureDir(path: string): void {
  if (exists(path)) {
    return;
  }
  try {
    fs.mkdirSync(path, true);
  } catch (err) {
    hilog.error(LOG_DOMAIN, LOG_TAG, `Failed to create directory ${path}: ${JSON.stringify(err)}`);
    throw new Error(`Failed to create directory: ${path}`);
  }
}

function parentDir(path: string): string {
  const index = path.lastIndexOf('/');
  return index > 0 ? path.substring(0, index) : path;
}

function writeRawFile(appContext: common.ApplicationContext, rawPath: string, outputPath: string): void {
  ensureDir(parentDir(outputPath));
  let file: fs.File | undefined = undefined;
  try {
    const content = appContext.resourceManager.getRawFileContentSync(rawPath);
    file = fs.openSync(outputPath, fs.OpenMode.CREATE | fs.OpenMode.TRUNC | fs.OpenMode.WRITE_ONLY);
    const data = content.buffer.slice(content.byteOffset, content.byteOffset + content.byteLength);
    fs.writeSync(file.fd, data);
  } catch (err) {
    hilog.error(LOG_DOMAIN, LOG_TAG, `Failed to write raw resource ${rawPath}: ${JSON.stringify(err)}`);
    throw new Error(`Failed to write raw resource: ${rawPath}`);
  } finally {
    if (file !== undefined) {
      try {
        fs.closeSync(file);
      } catch (err) {
        hilog.error(LOG_DOMAIN, LOG_TAG, `Failed to close resource file ${outputPath}: ${JSON.stringify(err)}`);
      }
    }
  }
}

async function writeRawFileAsync(appContext: common.ApplicationContext, rawPath: string, outputPath: string): Promise<void> {
  ensureDir(parentDir(outputPath));
  const temporaryPath = `${outputPath}.part.${Date.now()}.${Math.floor(Math.random() * 100000)}`;
  let file: fs.File | undefined = undefined;
  try {
    const content = await appContext.resourceManager.getRawFileContent(rawPath);
    file = await fs.open(temporaryPath, fs.OpenMode.CREATE | fs.OpenMode.TRUNC | fs.OpenMode.WRITE_ONLY);
    const data = content.buffer.slice(content.byteOffset, content.byteOffset + content.byteLength) as ArrayBuffer;
    let written = 0;
    while (written < data.byteLength) {
      const count = await fs.write(file.fd, data.slice(written));
      if (count <= 0 || count > data.byteLength - written) {
        throw new Error('Resource write did not complete');
      }
      written += count;
    }
    await fs.close(file);
    file = undefined;
    await fs.rename(temporaryPath, outputPath);
  } catch (err) {
    hilog.error(LOG_DOMAIN, LOG_TAG, `Failed to asynchronously write raw resource ${rawPath}: ${JSON.stringify(err)}`);
    throw new Error(`Failed to write raw resource: ${rawPath}`);
  } finally {
    if (file !== undefined) {
      try {
        await fs.close(file);
      } catch (err) {
        hilog.error(LOG_DOMAIN, LOG_TAG, `Failed to close resource file ${outputPath}: ${JSON.stringify(err)}`);
      }
    }
    try {
      if (exists(temporaryPath)) {
        fs.unlinkSync(temporaryPath);
      }
    } catch (err) {
      hilog.warn(LOG_DOMAIN, LOG_TAG, `Failed to remove temporary resource file ${temporaryPath}: ${JSON.stringify(err)}`);
    }
  }
}

function writeMarker(path: string): void {
  ensureDir(parentDir(path));
  let file: fs.File | undefined = undefined;
  try {
    file = fs.openSync(path, fs.OpenMode.CREATE | fs.OpenMode.TRUNC | fs.OpenMode.WRITE_ONLY);
  } catch (err) {
    hilog.error(LOG_DOMAIN, LOG_TAG, `Failed to write resource marker ${path}: ${JSON.stringify(err)}`);
    throw new Error(`Failed to write resource marker: ${path}`);
  } finally {
    if (file !== undefined) {
      try {
        fs.closeSync(file);
      } catch (err) {
        hilog.error(LOG_DOMAIN, LOG_TAG, `Failed to close resource marker ${path}: ${JSON.stringify(err)}`);
      }
    }
  }
}

async function refreshTextureCompatibility(
  appContext: common.ApplicationContext,
  installRoot: string,
): Promise<void> {
  const textureRoot = `${installRoot}/textures`;
  const markerPath = `${textureRoot}/${TEXTURE_COMPAT_MARKER}`;
  if (exists(markerPath)) {
    return;
  }
  const startedAt = Date.now();
  hilog.info(LOG_DOMAIN, LOG_TAG, `[startup] refreshing ${TEXTURE_COMPAT_FILES.length} normalized planet textures`);
  for (const name of TEXTURE_COMPAT_FILES) {
    await writeRawFileAsync(appContext, `${RAW_ROOT}/textures/${name}`, `${textureRoot}/${name}`);
  }
  writeMarker(markerPath);
  hilog.info(LOG_DOMAIN, LOG_TAG,
    `[startup] normalized planet textures ready in ${Date.now() - startedAt} ms`);
}

async function refreshMilkyWayTexture(
  appContext: common.ApplicationContext,
  installRoot: string,
): Promise<void> {
  const textureRoot = `${installRoot}/textures`;
  const markerPath = `${textureRoot}/${MILKYWAY_TEXTURE_MARKER}`;
  const targetPath = `${textureRoot}/milkyway.png`;
  if (exists(markerPath) && fileSize(targetPath) > 0) {
    return;
  }
  const startedAt = Date.now();
  await writeRawFileAsync(appContext, `${RAW_ROOT}/textures/milkyway.png`, targetPath);
  writeMarker(markerPath);
  hilog.info(LOG_DOMAIN, LOG_TAG,
    `[startup] refreshed 4K AI Milky Way texture (${fileSize(targetPath)} bytes) in ${Date.now() - startedAt} ms`);
}

async function refreshSpectralAllskyAssets(
  appContext: common.ApplicationContext,
  installRoot: string,
): Promise<void> {
  const surveyRoot = `${installRoot}/data/surveys`;
  const markerPath = `${surveyRoot}/${SPECTRAL_4K_MARKER}`;
  if (exists(markerPath) &&
    SPECTRAL_4K_FILES.every((name: string) => fileSize(`${surveyRoot}/${name}`) > 0)) {
    return;
  }
  const startedAt = Date.now();
  ensureDir(surveyRoot);
  let copied = 0;
  for (const name of SPECTRAL_4K_FILES) {
    try {
      await writeRawFileAsync(appContext, `${RAW_ROOT}/data/surveys/${name}`, `${surveyRoot}/${name}`);
      copied += 1;
    } catch (err) {
      hilog.warn(LOG_DOMAIN, LOG_TAG, `[startup] skip spectral 4K panorama ${name}: ${JSON.stringify(err)}`);
    }
  }
  for (const oldName of LEGACY_SPECTRAL_ALLSKY_FILES) {
    const oldPath = `${surveyRoot}/${oldName}`;
    if (exists(oldPath)) {
      try {
        fs.unlinkSync(oldPath);
      } catch (_) {
        // ignore cleanup failure
      }
    }
  }
  if (copied === SPECTRAL_4K_FILES.length) {
    writeMarker(markerPath);
  }
  hilog.info(LOG_DOMAIN, LOG_TAG,
    `[startup] refreshed ${copied}/${SPECTRAL_4K_FILES.length} seamless 4K spectral panoramas in ${Date.now() - startedAt} ms`);
}

function cleanupLegacyOccultationStarIndexes(installRoot: string): void {
  const markerPath = `${installRoot}/${LEGACY_OCCULTATION_CLEANUP_MARKER}`;
  if (exists(markerPath)) {
    return;
  }
  let removed = 0;
  for (const path of LEGACY_OCCULTATION_DATA_FILES) {
    const fullPath = `${installRoot}/${path}`;
    if (!exists(fullPath)) {
      continue;
    }
    try {
      fs.unlinkSync(fullPath);
      removed += 1;
    } catch (err) {
      hilog.warn(LOG_DOMAIN, LOG_TAG,
        `[startup] failed to remove legacy occultation file ${path}: ${JSON.stringify(err)}`);
    }
  }
  writeMarker(markerPath);
  hilog.info(LOG_DOMAIN, LOG_TAG,
    `[startup] removed ${removed} legacy occultation star index files; runtime StarCatalogIndex uses bundled hip_gaia3 catalogs`);
}

async function refreshAsteroidPack(appContext: common.ApplicationContext, installRoot: string): Promise<void> {
  const markerPath = `${installRoot}/${ASTEROID_PACK_MARKER}`;
  const allPresent = ASTEROID_PACK_FILES.every((path: string) => fileSize(`${installRoot}/${path}`) > 0);
  if (exists(markerPath) && allPresent) {
    return;
  }
  const startedAt = Date.now();
  for (const path of ASTEROID_PACK_FILES) {
    await writeRawFileAsync(appContext, `${RAW_ROOT}/${path}`, `${installRoot}/${path}`);
  }
  writeMarker(markerPath);
  hilog.info(LOG_DOMAIN, LOG_TAG,
    `[startup] asteroid occultation pack refreshed in ${Date.now() - startedAt} ms`);
}

async function refreshObjectTypeTranslations(appContext: common.ApplicationContext, installRoot: string): Promise<void> {
  const markerPath = `${installRoot}/data/ohos/.object_type_translations_20260906_v1`;
  const languages: string[] = ['zh_CN', 'zh_HK', 'zh_TW'];
  const paths = languages.map((language: string) => `translations/stellarium/${language}.qm`);
  if (exists(markerPath) && paths.every((path: string) => fileSize(`${installRoot}/${path}`) > 0)) {
    return;
  }
  for (const path of paths) {
    await writeRawFileAsync(appContext, `${RAW_ROOT}/${path}`, `${installRoot}/${path}`);
  }
  writeMarker(markerPath);
  hilog.info(LOG_DOMAIN, LOG_TAG, `[startup] object type translations refreshed: ${paths.length}`);
}

async function refreshSkyCultureEditorialResources(appContext: common.ApplicationContext, installRoot: string): Promise<void> {
  const markerPath = `${installRoot}/${SKYCULTURE_EDITORIAL_MARKER}`;
  const descriptionDomain = 'translations/stellarium-skycultures-descriptions';
  const paths: Array<string> = [
    'data/skyculture_editorial_context.json',
  ];
  const cultures = await appContext.resourceManager.getRawFileList(`${RAW_ROOT}/skycultures`);
  for (const culture of cultures) {
    if (!/^[A-Za-z0-9_-]+$/.test(culture)) {
      continue;
    }
    const files = await appContext.resourceManager.getRawFileList(`${RAW_ROOT}/skycultures/${culture}`);
    if (files.includes('description.md')) {
      paths.push(`skycultures/${culture}/description.md`);
    }
  }
  const catalogs = await appContext.resourceManager.getRawFileList(`${RAW_ROOT}/${descriptionDomain}`);
  for (const name of catalogs) {
    if (/^[A-Za-z0-9_@-]+\.qm$/.test(name)) {
      paths.push(`${descriptionDomain}/${name}`);
    }
  }
  if (exists(markerPath) && paths.every((path: string) => fileSize(`${installRoot}/${path}`) > 0)) {
    return;
  }
  for (const path of paths) {
    await writeRawFileAsync(appContext, `${RAW_ROOT}/${path}`, `${installRoot}/${path}`);
  }
  writeMarker(markerPath);
  hilog.info(LOG_DOMAIN, LOG_TAG, `[startup] sky-culture editorial resources refreshed: ${paths.length}`);
}

async function refreshConstellationModels(appContext: common.ApplicationContext, installRoot: string): Promise<void> {
  const relativeRoot = 'skycultures/modern/models';
  const markerPath = `${installRoot}/${relativeRoot}/.bundled_${CONSTELLATION_MODEL_REVISION}`;
  if (exists(markerPath) && CONSTELLATION_MODEL_ASSETS.every((asset: ConstellationModelAsset) =>
    fileSize(`${installRoot}/${relativeRoot}/${asset.name}`) === asset.bytes)) {
    return;
  }
  try {
    for (const asset of CONSTELLATION_MODEL_ASSETS) {
      await writeRawFileAsync(appContext, `${RAW_ROOT}/${relativeRoot}/${asset.name}`, `${installRoot}/${relativeRoot}/${asset.name}`);
    }
    writeMarker(markerPath);
  } catch (err) {
    hilog.warn(LOG_DOMAIN, LOG_TAG, `Optional constellation models unavailable; using illustrations: ${JSON.stringify(err)}`);
  }
}

// 26.3 首次引入新的星空文化。旧安装的 one-time marker 仍在，异步准备原本会
// 提前返回；这里只补抽这一个目录，避免为了 21 个文件重走整棵资源树。
// 若补抽中断，三项哨兵仍缺失，下次启动重试；hasStartupResourceFiles 也把
// 它们列为必需资源，作为整树重抽的兜底。
async function refreshNewSkyCultures(
  appContext: common.ApplicationContext,
  installRoot: string,
): Promise<void> {
  const culture = 'potawatomi';
  const cultureRoot = `${installRoot}/skycultures/${culture}`;
  const sentinels = ['index.json', 'description.md', 'territory.geojson'];
  // 全新安装由后面的整树抽取处理，这里只服务“旧资源树 + 新 HAP”的升级路径。
  if (!exists(installRoot) || sentinels.every((name: string) => exists(`${cultureRoot}/${name}`))) {
    return;
  }
  const startedAt = Date.now();
  hilog.info(LOG_DOMAIN, LOG_TAG, `[startup] installing new sky culture: ${culture}`);
  await extractRawTreeAsync(appContext, `${RAW_ROOT}/skycultures/${culture}`,
    `${installRoot}/skycultures/${culture}`);
  hilog.info(LOG_DOMAIN, LOG_TAG,
    `[startup] new sky culture ${culture} ready in ${Date.now() - startedAt} ms`);
}

async function refreshDetailModelTextures(
  appContext: common.ApplicationContext,
  installRoot: string,
): Promise<void> {
  const textureRoot = `${installRoot}/textures`;
  const markerPath = `${textureRoot}/${DETAIL_MODEL_TEXTURE_MARKER}`;
  if (exists(markerPath)) {
    return;
  }
  const startedAt = Date.now();
  hilog.info(LOG_DOMAIN, LOG_TAG,
    `[startup] installing ${DETAIL_MODEL_TEXTURE_FILES.length} CPU-readable detail-model textures`);
  for (const name of DETAIL_MODEL_TEXTURE_FILES) {
    await writeRawFileAsync(appContext, `${RAW_ROOT}/textures/${name}.model.rgba`, `${textureRoot}/${name}.model.rgba`);
  }
  for (const name of DETAIL_MODEL_RING_TEXTURE_FILES) {
    await writeRawFileAsync(appContext, `${RAW_ROOT}/textures/${name}.model.rgba`, `${textureRoot}/${name}.model.rgba`);
  }
  writeMarker(markerPath);
  hilog.info(LOG_DOMAIN, LOG_TAG,
    `[startup] detail-model textures ready in ${Date.now() - startedAt} ms`);
}

async function refreshMinorBodyModels(
  appContext: common.ApplicationContext,
  installRoot: string,
): Promise<void> {
  const modelsRoot = `${installRoot}/models`;
  const markerPath = `${modelsRoot}/.minor_models_v1`;
  if (exists(markerPath) && exists(`${modelsRoot}/ohos/manifest.json`) && exists(`${modelsRoot}/4vesta_21_MLfix.obj`)) {
    return;
  }
  const startedAt = Date.now();
  hilog.info(LOG_DOMAIN, LOG_TAG, '[startup] installing 3D minor-body OBJ/SBM1 models');
  await extractRawTreeAsync(appContext, `${RAW_ROOT}/models`, modelsRoot);
  writeMarker(markerPath);
  hilog.info(LOG_DOMAIN, LOG_TAG,
    `[startup] 3D minor-body models ready in ${Date.now() - startedAt} ms`);
}

// Listing a raw path succeeds only for directories and the resource manager has no
// stat-like probe, so "is this entry a directory?" can only be answered by the
// listing call itself. It is therefore wrapped so that a failure is reported as
// "not a directory" instead of an exception, which previously unwound out of the
// whole walk and left every remaining file uncopied.
function tryListRawDir(appContext: common.ApplicationContext, rawPath: string): Array<string> | undefined {
  try {
    return appContext.resourceManager.getRawFileListSync(rawPath);
  } catch (_err) {
    return undefined;
  }
}

async function tryListRawDirAsync(appContext: common.ApplicationContext, rawPath: string): Promise<Array<string> | undefined> {
  try {
    return await appContext.resourceManager.getRawFileList(rawPath);
  } catch (_err) {
    return undefined;
  }
}

function extractRawTree(appContext: common.ApplicationContext, rawDir: string, outputDir: string): void {
  ensureDir(outputDir);
  let entries: Array<string>;
  try {
    entries = appContext.resourceManager.getRawFileListSync(rawDir);
  } catch (err) {
    hilog.error(LOG_DOMAIN, LOG_TAG, `Failed to list raw resource directory ${rawDir}: ${JSON.stringify(err)}`);
    throw new Error(`Failed to list raw resource directory: ${rawDir}`);
  }
  for (const entry of entries) {
    // Deep-sky PNGs are intentionally copied after the first rendered frame.
    // Copying their 140 MiB tree here blocks the API 22 ability startup long
    // enough for the watchdog to terminate the process.
    if (rawDir === RAW_ROOT && entry === 'nebulae') {
      continue;
    }
    const rawPath = rawDir.length > 0 ? `${rawDir}/${entry}` : entry;
    const outputPath = `${outputDir}/${entry}`;
    if (isDeferredStartupAsset(rawPath)) {
      continue;
    }
    if (tryListRawDir(appContext, rawPath) !== undefined) {
      extractRawTree(appContext, rawPath, outputPath);
      continue;
    }
    try {
      writeRawFile(appContext, rawPath, outputPath);
    } catch (err) {
      // One unreadable or unwritable entry must not abandon the rest of the walk.
      // Previously it did: every later file silently stayed missing while the
      // completion guard (which samples only a handful of paths) could still pass
      // on the next launch, so the full extraction was never re-run and assets the
      // renderer needs - planet shaders, planet textures - were lost permanently.
      hilog.error(LOG_DOMAIN, LOG_TAG, `[startup] skipped raw resource ${rawPath}: ${JSON.stringify(err)}`);
    }
  }
}

async function extractRawTreeAsync(appContext: common.ApplicationContext, rawDir: string, outputDir: string): Promise<void> {
  ensureDir(outputDir);
  let entries: Array<string>;
  try {
    entries = await appContext.resourceManager.getRawFileList(rawDir);
  } catch (err) {
    hilog.error(LOG_DOMAIN, LOG_TAG, `Failed to list raw resource directory ${rawDir}: ${JSON.stringify(err)}`);
    throw new Error(`Failed to list raw resource directory: ${rawDir}`);
  }

  for (const entry of entries) {
    if (rawDir === RAW_ROOT && entry === 'nebulae') {
      continue;
    }
    const rawPath = rawDir.length > 0 ? `${rawDir}/${entry}` : entry;
    const outputPath = `${outputDir}/${entry}`;
    if (isDeferredStartupAsset(rawPath)) {
      continue;
    }
    const nested = await tryListRawDirAsync(appContext, rawPath);
    if (nested !== undefined) {
      await extractRawTreeAsync(appContext, rawPath, outputPath);
      continue;
    }
    try {
      await writeRawFileAsync(appContext, rawPath, outputPath);
    } catch (err) {
      hilog.error(LOG_DOMAIN, LOG_TAG, `[startup] skipped raw resource ${rawPath}: ${JSON.stringify(err)}`);
    }
  }
}

function hasStartupResourceFiles(installRoot: string): boolean {
  // Evidence files written by the syncer: their mere presence is the contract, and
  // they are intentionally tiny (skyculture_art_rgba_v1.txt is 24 bytes), so they
  // are checked for existence rather than size.
  const requiredMarkers: Array<string> = [MARKER, SKYCULTURE_ART_COMPAT_MARKER];
  // Assets the engine actually loads. The markers above say nothing about the
  // renderer, so before this list covered them a first-run extraction that died
  // partway through `data/` could leave the planet shaders - or the planet
  // textures - uncopied while still satisfying the guard. Planet::initShader()
  // would then fail and every planet disk would stay missing for the whole life of
  // that sandbox, because this predicate is the only thing that decides whether the
  // full-tree extraction ever runs again: it is re-run on the next launch when this
  // returns false, so listing the real assets here is also what makes a partially
  // extracted sandbox self-heal instead of staying broken until a reinstall.
  const requiredAssets: Array<string> = [
    'data/ssystem_major.ini', 'data/ssystem_minor.ini', 'data/default_cfg.ini',
    'data/shaders/planet.vert', 'data/shaders/planet.frag',
    'textures/sun.png', 'textures/moon.png', 'textures/jupiter.png',
    'textures/saturn.png', 'textures/saturn_rings_radial.png',
    'skycultures/modern/index.json', 'skycultures/modern/illustrations/andromeda.png',
    // 26.3 新增文化。必须放在这个“是否重抽全树”的闸门上，否则旧安装
    // 异步准备会提前返回，随后 prepareStellariumResources 的检查抛错，
    // Qt 永远不会初始化（表现为安装后进程起不来）。description / territory
    // 一并检查，避免只复制到 index.json 的半成品目录被当成已安装。
    'skycultures/potawatomi/index.json',
    'skycultures/potawatomi/description.md',
    'skycultures/potawatomi/territory.geojson',
    // 26.x 物理大气模型；旧安装的 extraction marker 仍在时，async 准备必须
    // 因它缺失而重抽全树，否则随后同步检查抛错，Qt 永远不初始化。
    'atmosphere/default/params.atmo',
    'scripts/constellations_tour.ssc',
    'translations/stellarium/zh_CN.qm', 'translations/stellarium-sky/zh_CN.qm',
    'translations/stellarium-skycultures/zh_CN.qm', 'translations/stellarium-scripts/zh_CN.qm'
  ];
  const missingMarkers = requiredMarkers.filter((path: string) => !exists(`${installRoot}/${path}`));
  const missingAssets = requiredAssets.filter((path: string) => fileSize(`${installRoot}/${path}`) <= 0);
  if (missingMarkers.length > 0 || missingAssets.length > 0) {
    // Report what is actually absent: without this the skipped repair pass was
    // completely silent, which is why a broken sandbox could survive unnoticed.
    hilog.warn(LOG_DOMAIN, LOG_TAG,
      `[startup] resource verification failed: markers=[${missingMarkers.join(',')}] assets=[${missingAssets.join(',')}]`);
    return false;
  }
  return true;
}

export async function prepareStellariumResourcesAsync(appContext: common.ApplicationContext): Promise<void> {
  const installRoot = `${appContext.filesDir}/stellarium`;
  const manifestPath = `${installRoot}/${CATALOG_MANIFEST}`;
  const deepStarPath = `${installRoot}/${DEEP_STAR_CATALOG}`;
  await refreshNewSkyCultures(appContext, installRoot);
  if (hasStartupResourceFiles(installRoot)) {
    await writeRawFileAsync(appContext, `${RAW_ROOT}/${CATALOG_MANIFEST}`, manifestPath);
    await writeRawFileAsync(appContext, `${RAW_ROOT}/data/ssystem_minor.ini`,
      `${installRoot}/data/ssystem_minor.ini`);
    await writeRawFileAsync(appContext, `${RAW_ROOT}/data/shaders/planet.vert`,
      `${installRoot}/data/shaders/planet.vert`);
    await writeRawFileAsync(appContext, `${RAW_ROOT}/data/shaders/planet.frag`,
      `${installRoot}/data/shaders/planet.frag`);
    await writeRawFileAsync(appContext, `${RAW_ROOT}/translations/stellarium-scripts/zh_CN.qm`,
      `${installRoot}/translations/stellarium-scripts/zh_CN.qm`);
    hilog.info(LOG_DOMAIN, LOG_TAG, '[startup] refreshed bundled catalogue manifest, minor bodies, planet shaders, and script translation');
    const indexPath = `${installRoot}/${MULTILINGUAL_SEARCH_INDEX}`;
    if (!exists(indexPath)) {
      await writeRawFileAsync(appContext, `${RAW_ROOT}/${MULTILINGUAL_SEARCH_INDEX}`, indexPath);
      hilog.info(LOG_DOMAIN, LOG_TAG, '[startup] installed multilingual search index for existing resources');
    }
    if (fileSize(deepStarPath) !== DEEP_STAR_CATALOG_BYTES) {
      const startedAt = Date.now();
      hilog.info(LOG_DOMAIN, LOG_TAG, '[startup] installing upgraded stars_4 catalogue asynchronously');
      await writeRawFileAsync(appContext, `${RAW_ROOT}/${DEEP_STAR_CATALOG}`, deepStarPath);
      if (fileSize(deepStarPath) !== DEEP_STAR_CATALOG_BYTES) {
        throw new Error(`Deep star catalogue size mismatch: ${fileSize(deepStarPath)}`);
      }
      hilog.info(LOG_DOMAIN, LOG_TAG,
        `[startup] installed upgraded stars_4 catalogue in ${Date.now() - startedAt} ms`);
    }
    return;
  }

  const startedAt = Date.now();
  hilog.info(LOG_DOMAIN, LOG_TAG, '[startup] asynchronous Stellarium resource extraction started');
  await extractRawTreeAsync(appContext, RAW_ROOT, installRoot);
  await writeRawFileAsync(appContext, `${RAW_ROOT}/${DEEP_STAR_CATALOG}`, deepStarPath);
  if (fileSize(deepStarPath) !== DEEP_STAR_CATALOG_BYTES) {
    throw new Error(`Deep star catalogue size mismatch: ${fileSize(deepStarPath)}`);
  }
  if (!hasStartupResourceFiles(installRoot)) {
    throw new Error('Startup resources are incomplete after asynchronous extraction');
  }
  hilog.info(LOG_DOMAIN, LOG_TAG,
    `[startup] asynchronous Stellarium resource extraction completed in ${Date.now() - startedAt} ms`);
}

async function copyDeepSkyIndexes(appContext: common.ApplicationContext, installRoot: string): Promise<void> {
  for (const name of DEEP_SKY_INDEX_FILES) {
    await writeRawFileAsync(appContext, `${RAW_NEBULAE_ROOT}/${name}`, `${installRoot}/nebulae/default/${name}`);
  }
}

/**
 * Resource extraction is application work, so it must stop while the ability
 * is backgrounded. QAbility keeps this flag in sync with its lifecycle.
 */
export function setDeepSkyImageExtractionForeground(foreground: boolean): void {
  deepSkyExtractionForeground = foreground;
}

/**
 * Makes one verified detail image available immediately after the user selects
 * its object. This reads only the packaged rawfile and does not wait for the
 * optional background collection pass to reach the requested image.
 */
export async function ensureDeepSkyDetailImage(
  appContext: common.ApplicationContext,
  imageName: string,
): Promise<boolean> {
  if (!DEEP_SKY_IMAGE_FILE.test(imageName)) {
    hilog.warn(LOG_DOMAIN, LOG_TAG, `[detail-media] rejected invalid image name: ${imageName}`);
    return false;
  }
  return ensureStellariumDetailMediaAsset(appContext, `nebulae/default/${imageName}`);
}

function packagedDeepSkyImageNames(appContext: common.ApplicationContext): Array<string> {
  if (deepSkyImageNameCacheReady) {
    return deepSkyImageNameCache;
  }
  try {
    deepSkyImageNameCache = appContext.resourceManager.getRawFileListSync(RAW_NEBULAE_ROOT)
      .filter((name: string) => DEEP_SKY_IMAGE_FILE.test(name));
    deepSkyPackagedTotal = deepSkyImageNameCache.length;
    deepSkyImageNameCacheReady = true;
    hilog.info(LOG_DOMAIN, LOG_TAG, `[detail-media] indexed packaged deep-sky images=${deepSkyPackagedTotal}`);
    return deepSkyImageNameCache;
  } catch (err) {
    hilog.warn(LOG_DOMAIN, LOG_TAG, `[detail-media] unable to list packaged deep-sky images: ${JSON.stringify(err)}`);
    return [];
  }
}

export function getDeepSkyResourceWarmupStatus(appContext: common.ApplicationContext): DeepSkyWarmupStatus {
  const imageRoot = `${appContext.filesDir}/stellarium/nebulae/default`;
  let installed = 0;
  try {
    installed = fs.listFileSync(imageRoot).filter((name: string) =>
      DEEP_SKY_IMAGE_FILE.test(name) && fileSize(`${imageRoot}/${name}`) > 0).length;
  } catch (_err) {
    installed = 0;
  }
  if (deepSkyPackagedTotal === 0) {
    packagedDeepSkyImageNames(appContext);
  }
  const total = deepSkyExtractionTotal > 0
    ? deepSkyExtractionTotal
    : (deepSkyPackagedTotal > 0 ? deepSkyPackagedTotal : installed);
  const pending = Math.max(0, total - installed);
  return {
    state: deepSkyExtractionStarted ? 'warming' :
      (pending === 0 && total > 0 && deepSkyExtractionFailed === 0
        ? 'ready'
        : (deepSkyExtractionFailed > 0 ? 'failed' : 'partial')),
    installed: installed,
    total: total,
    pending: pending,
    failed: deepSkyExtractionFailed,
    copied: deepSkyExtractionCopied,
    existing: deepSkyExtractionExisting,
    current: deepSkyExtractionCurrent,
    foreground: deepSkyExtractionForeground,
  };
}

function resolvePackagedDeepSkyPath(
  appContext: common.ApplicationContext,
  relativePath: string,
): string {
  const prefix = 'nebulae/default/';
  if (!relativePath.startsWith(prefix)) {
    if (!DETAIL_MEDIA_TEXTURE_PATH.test(relativePath)) {
      return '';
    }
    try {
      appContext.resourceManager.getRawFileContentSync(`${RAW_ROOT}/${relativePath}`);
      return relativePath;
    } catch (err) {
      hilog.warn(LOG_DOMAIN, LOG_TAG,
        `[detail-media] packaged texture missing requested=${relativePath}: ${JSON.stringify(err)}`);
      return '';
    }
  }

  const requestedName = relativePath.substring(prefix.length);
  const requestedLower = requestedName.toLowerCase();
  const imageNames = packagedDeepSkyImageNames(appContext);
  if (imageNames.length === 0) {
    return '';
  }

  const exactName = imageNames.find((name: string) => name.toLowerCase() === requestedLower);
  if (exactName !== undefined) {
    return `${prefix}${exactName}`;
  }

  const requestedStem = requestedLower.substring(0, requestedLower.length - '.png'.length);
  const candidates = imageNames.filter((name: string) => {
    const lower = name.toLowerCase();
    const stem = lower.substring(0, lower.length - '.png'.length);
    if (!stem.startsWith(requestedStem) || stem.length === requestedStem.length) {
      return false;
    }
    const suffixFirst = stem.charAt(requestedStem.length);
    return suffixFirst < '0' || suffixFirst > '9';
  }).sort((left: string, right: string) => left.length - right.length || left.localeCompare(right));
  return candidates.length > 0 ? `${prefix}${candidates[0]}` : '';
}

/**
 * Resolves and installs one approved detail asset, returning the actual path.
 * Some bundled deep-sky filenames carry a source suffix (for example
 * m51-vasey.png), so callers must use this result instead of the requested
 * catalogue stem.
 */
export async function resolveStellariumDetailMediaAsset(
  appContext: common.ApplicationContext,
  relativePath: string,
): Promise<string> {
  if (!isApprovedDetailMediaPath(relativePath)) {
    hilog.warn(LOG_DOMAIN, LOG_TAG, `[detail-media] rejected invalid asset path: ${relativePath}`);
    return '';
  }
  const resolvedPath = resolvePackagedDeepSkyPath(appContext, relativePath);
  if (resolvedPath.length === 0) {
    hilog.warn(LOG_DOMAIN, LOG_TAG, `[detail-media] package missing requested=${relativePath}`);
    return '';
  }
  const jobKey = `${appContext.filesDir}/stellarium/${resolvedPath}`;
  const existingJob = detailAssetJobs.get(jobKey);
  if (existingJob !== undefined) {
    return existingJob;
  }
  const job = resolveStellariumDetailMediaAssetInternal(appContext, relativePath, resolvedPath);
  detailAssetJobs.set(jobKey, job);
  job.then(() => {
    detailAssetJobs.delete(jobKey);
  }, () => {
    detailAssetJobs.delete(jobKey);
  });
  return job;
}

async function resolveStellariumDetailMediaAssetInternal(
  appContext: common.ApplicationContext,
  relativePath: string,
  resolvedPath: string,
): Promise<string> {
  const outputPath = `${appContext.filesDir}/stellarium/${resolvedPath}`;
  const jobKey = outputPath;
  if (fileSize(outputPath) > 0) {
    detailAssetPreparationFailures.delete(jobKey);
    hilog.info(LOG_DOMAIN, LOG_TAG,
      `[detail-media] requested=${relativePath} resolved=${resolvedPath} source=filesDir`);
    return resolvedPath;
  }
  try {
    await writeRawFileAsync(appContext, `${RAW_ROOT}/${resolvedPath}`, outputPath);
    if (fileSize(outputPath) <= 0) {
      hilog.warn(LOG_DOMAIN, LOG_TAG,
        `[detail-media] requested=${relativePath} resolved=${resolvedPath} source=package result=empty`);
      throw new Error(`Detail media file is empty: ${resolvedPath}`);
    }
    hilog.info(LOG_DOMAIN, LOG_TAG,
      `[detail-media] requested=${relativePath} resolved=${resolvedPath} source=package result=copied`);
    detailAssetPreparationFailures.delete(jobKey);
    return resolvedPath;
  } catch (err) {
    detailAssetPreparationFailures.add(jobKey);
    hilog.warn(LOG_DOMAIN, LOG_TAG,
      `[detail-media] requested=${relativePath} resolved=${resolvedPath} source=package result=unavailable: ${JSON.stringify(err)}`);
    throw new Error(`Failed to install detail media: ${resolvedPath}`);
  }
}

/**
 * Copies one approved object-detail asset from the package into filesDir. The
 * caller may only request deep-sky images or culture illustration paths; this
 * keeps UI-provided paths inside the read-only resource bundle.
 */
export async function ensureStellariumDetailMediaAsset(
  appContext: common.ApplicationContext,
  relativePath: string,
): Promise<boolean> {
  return (await resolveStellariumDetailMediaAsset(appContext, relativePath)).length > 0;
}

export function isStellariumDetailMediaPreparationFailed(
  appContext: common.ApplicationContext,
  relativePath: string,
): boolean {
  const resolvedPath = resolvePackagedDeepSkyPath(appContext, relativePath);
  return resolvedPath.length > 0 && detailAssetPreparationFailures.has(
    `${appContext.filesDir}/stellarium/${resolvedPath}`);
}

/**
 * Install the optional deep-sky image collection without delaying startup.
 * The catalogue indexes are already present when this runs. One image per
 * turn keeps the ArkUI thread responsive on API 22 and permits an interrupted
 * installation to resume on the next foreground session.
 */
export function scheduleDeepSkyImageExtraction(
  appContext: common.ApplicationContext,
  onComplete: () => void,
): void {
  const installRoot = `${appContext.filesDir}/stellarium`;
  const imageRoot = `${installRoot}/nebulae/default`;
  const completeMarker = `${imageRoot}/${DEEP_SKY_INSTALL_MARKER}`;
  if (deepSkyCollectionReady(imageRoot)) {
    hilog.info(LOG_DOMAIN, LOG_TAG, 'Deep-sky image collection already installed');
    return;
  }
  if (deepSkyExtractionStarted) {
    return;
  }

  let imageNames: Array<string>;
  try {
    const availableImageNames = packagedDeepSkyImageNames(appContext);
    const priorityNames: Array<string> = [];
    for (const priorityName of DEEP_SKY_PRIORITY_IMAGES) {
      const match = availableImageNames.find((name: string) => name.toLowerCase() === priorityName.toLowerCase());
      if (match !== undefined && !priorityNames.includes(match)) {
        priorityNames.push(match);
      }
    }
    imageNames = priorityNames.concat(
      availableImageNames.filter((name: string) => !priorityNames.includes(name)));
  } catch (err) {
    hilog.error(LOG_DOMAIN, LOG_TAG, `Unable to list deep-sky images: ${JSON.stringify(err)}`);
    return;
  }
  if (imageNames.length === 0) {
    hilog.error(LOG_DOMAIN, LOG_TAG, 'Deep-sky image list is empty; collection will not be marked complete');
    deepSkyExtractionTotal = 0;
    deepSkyExtractionFailed = 1;
    return;
  }

  deepSkyExtractionTotal = imageNames.length;
  deepSkyExtractionFailed = 0;
  deepSkyExtractionCopied = 0;
  deepSkyExtractionExisting = 0;
  deepSkyExtractionCurrent = '';
  deepSkyExtractionStarted = true;
  ensureDir(imageRoot);
  const purgeMarker = `${imageRoot}/${DEEP_SKY_MIGRATION_PURGE_MARKER}`;
  if (!exists(purgeMarker)) {
    try {
      const staleFiles = fs.listFileSync(imageRoot);
      let purged = 0;
      for (const f of staleFiles) {
        if (DEEP_SKY_IMAGE_FILE.test(f)) {
          try {
            fs.unlinkSync(`${imageRoot}/${f}`);
            purged++;
          } catch (_) {
          }
        }
      }
      writeMarker(purgeMarker);
      hilog.info(LOG_DOMAIN, LOG_TAG,
        `[deep-sky-warmup] purged ${purged} legacy PNGs prior to v3 starless refresh`);
    } catch (err) {
      hilog.warn(LOG_DOMAIN, LOG_TAG,
        `[deep-sky-warmup] purge scan failed: ${JSON.stringify(err)}`);
    }
  }
  let nextIndex = 0;
  let copiedCount = 0;
  let skippedCount = 0;
  let failedCount = 0;
  let priorityReloadRequested = false;
  const priorityCount = Math.min(DEEP_SKY_PRIORITY_IMAGES.length, imageNames.length);
  const copyNext = async (): Promise<void> => {
    if (!deepSkyExtractionForeground) {
      setTimeout(copyNext, 1000);
      return;
    }
    if (nextIndex >= imageNames.length) {
      deepSkyExtractionStarted = false;
      deepSkyExtractionCurrent = '';
      deepSkyExtractionFailed = failedCount;
      if (failedCount === 0) {
        writeMarker(completeMarker);
      }
      hilog.info(LOG_DOMAIN, LOG_TAG,
        `[deep-sky-warmup] finished copied=${copiedCount}, existing=${skippedCount}, ` +
        `failed=${failedCount}, total=${imageNames.length}`);
      onComplete();
      return;
    }

    const name = imageNames[nextIndex++];
    deepSkyExtractionCurrent = name;
    const outputPath = `${imageRoot}/${name}`;
    try {
      if (fileSize(outputPath) > 0) {
        skippedCount++;
        deepSkyExtractionExisting = skippedCount;
        hilog.info(LOG_DOMAIN, LOG_TAG,
          `[deep-sky-warmup] file=${name} result=existing index=${nextIndex}/${imageNames.length}`);
      } else {
        const installed = await ensureStellariumDetailMediaAsset(
          appContext, `nebulae/default/${name}`);
        if (!installed) {
          throw new Error(`Deep-sky image was not installed: ${name}`);
        }
        copiedCount++;
        deepSkyExtractionCopied = copiedCount;
        hilog.info(LOG_DOMAIN, LOG_TAG,
          `[deep-sky-warmup] file=${name} result=success index=${nextIndex}/${imageNames.length}`);
      }
    } catch (err) {
      // Keep processing the collection: one corrupt/missing optional image
      // should not make catalogue browsing or the rest of the sky unusable.
      failedCount++;
      deepSkyExtractionFailed = failedCount;
      hilog.warn(LOG_DOMAIN, LOG_TAG,
        `[deep-sky-warmup] file=${name} result=failure index=${nextIndex}/${imageNames.length}: ${JSON.stringify(err)}`);
    }
    if ((nextIndex % 25) === 0 || nextIndex === imageNames.length) {
      hilog.info(LOG_DOMAIN, LOG_TAG,
        `Deep-sky image extraction progress ${nextIndex}/${imageNames.length}`);
    }
    if (!priorityReloadRequested && nextIndex >= priorityCount) {
      priorityReloadRequested = true;
      hilog.info(LOG_DOMAIN, LOG_TAG,
        `Priority deep-sky images ready: ${priorityCount}; requesting an early texture reload`);
      onComplete();
    }
    setTimeout(() => { void copyNext(); }, 16);
  };

  hilog.info(LOG_DOMAIN, LOG_TAG, `Scheduling ${imageNames.length} deep-sky images after first frame`);
  setTimeout(() => { void copyNext(); }, 250);
}

export async function prepareStellariumResources(appContext: common.ApplicationContext): Promise<string> {
  const installRoot = `${appContext.filesDir}/stellarium`;
  const markerPath = `${installRoot}/${MARKER}`;
  const userDir = `${appContext.filesDir}/stellarium_userdir`;
  const userConfigPath = `${userDir}/config.ini`;
  const userStarsConfigPath = `${userDir}/stars/hip_gaia3/starsConfig.json`;
  const translationsDir = `${installRoot}/translations`;
  // Star/UI names live in these per-domain .qm files. The one-time extraction
  // is gated only by the marker file; if a previous run was interrupted, the
  // marker can exist while the translations tree is missing/partial. Without
  // this extra check, localization silently never works and no error is raised.
  const keyQmStellarium = `${translationsDir}/stellarium/zh_CN.qm`;
  const keyQmSky = `${translationsDir}/stellarium-sky/zh_CN.qm`;
  const keyQmSkyCultures = `${translationsDir}/stellarium-skycultures/zh_CN.qm`;
  const keyQmScripts = `${translationsDir}/stellarium-scripts/zh_CN.qm`;

  // Constellation lines / art are driven by skyculture data. If it was
  // missing from a previously extracted build, the toggles report success but
  // draw nothing — force a re-extract so the device actually has the data.
  const skycultureMarker = `${installRoot}/skycultures/modern/index.json`;
  const skycultureArtworkMarker = `${installRoot}/skycultures/modern/illustrations/andromeda.png`;
  const skycultureArtCompatibilityMarker = `${installRoot}/${SKYCULTURE_ART_COMPAT_MARKER}`;
  // 26.3 新增星空文化；旧安装的 extraction marker 存在时也必须补抽，
  // 否则 Potawatomi 会留在 HAP rawfile 而不会进入 filesDir。
  const potawatomiRoot = `${installRoot}/skycultures/potawatomi`;
  const potawatomiSentinels = ['index.json', 'description.md', 'territory.geojson'];
  // Sky-tour scripts. Builds made before the scripts/ rawfile fix shipped zero
  // .ssc files, so an upgraded install would keep an empty Scripts panel forever
  // unless the missing directory itself forces a re-extract.
  const scriptMarker = `${installRoot}/scripts/constellations_tour.ssc`;
  // The deep-sky indexes are startup-critical because Browse Categories use
  // them immediately. The PNG collection is deliberately installed later.
  const nebulaeMarker = `${installRoot}/nebulae/default/catalog.dat`;
  // Qt creates the user config by copying this file during its own startup.
  // A HAP update preserves filesDir, so a previously interrupted extraction
  // can leave the generic marker behind while this mandatory source file is
  // missing. Qt treats that copy failure as fatal and aborts the process.
  const defaultConfigPath = `${installRoot}/data/default_cfg.ini`;

  let needExtract = !exists(markerPath);
  if (!needExtract && (!exists(keyQmStellarium) || !exists(keyQmSky) || !exists(keyQmSkyCultures) || !exists(keyQmScripts))) {
    hilog.warn(LOG_DOMAIN, LOG_TAG,
      `Marker present but translations incomplete ` +
      `(stellarium=${exists(keyQmStellarium)} sky=${exists(keyQmSky)} ` +
      `skycultures=${exists(keyQmSkyCultures)} scripts=${exists(keyQmScripts)}); forcing re-extract`);
    needExtract = true;
  }
  if (!needExtract && !exists(skycultureMarker)) {
    hilog.warn(LOG_DOMAIN, LOG_TAG,
      `Marker present but skyculture data missing ` +
      `(${skycultureMarker}); forcing re-extract`);
    needExtract = true;
  }
  if (!needExtract && !exists(skycultureArtworkMarker)) {
    hilog.warn(LOG_DOMAIN, LOG_TAG,
      `Marker present but skyculture artwork is missing (${skycultureArtworkMarker}); forcing re-extract`);
    needExtract = true;
  }
  if (!needExtract && !exists(skycultureArtCompatibilityMarker)) {
    hilog.warn(LOG_DOMAIN, LOG_TAG,
      `Marker present but skyculture artwork compatibility is outdated ` +
      `(${skycultureArtCompatibilityMarker}); forcing re-extract`);
    needExtract = true;
  }
  const missingPotawatomi = potawatomiSentinels.filter((name: string) => !exists(`${potawatomiRoot}/${name}`));
  if (!needExtract && missingPotawatomi.length > 0) {
    hilog.warn(LOG_DOMAIN, LOG_TAG,
      `Marker present but 26.3 skyculture is incomplete ` +
      `(${potawatomiRoot}/${missingPotawatomi.join(',')}); forcing re-extract`);
    needExtract = true;
  }
  if (!needExtract && !exists(scriptMarker)) {
    hilog.warn(LOG_DOMAIN, LOG_TAG,
      `Marker present but sky-tour scripts missing ` +
      `(${scriptMarker}); forcing re-extract`);
    needExtract = true;
  }
  // 26.x 新增物理大气散射模型（atmosphere/default/params.atmo + LUT）。
  // 旧安装的 extraction marker 存在时不会补抽，结果是天空渲染全黑：
  // 地景和太阳照常显示，但大气层、黄昏渐变、夜间天光全部缺失。
  const atmosphereMarker = `${installRoot}/atmosphere/default/params.atmo`;
  if (!needExtract && !exists(atmosphereMarker)) {
    hilog.warn(LOG_DOMAIN, LOG_TAG,
      `Marker present but atmosphere model is missing (${atmosphereMarker}); forcing re-extract`);
    needExtract = true;
  }
  if (!needExtract && !exists(defaultConfigPath)) {
    hilog.warn(LOG_DOMAIN, LOG_TAG,
      `Marker present but default configuration is missing (${defaultConfigPath}); forcing re-extract`);
    needExtract = true;
  }

  if (needExtract) {
    throw new Error('Startup resources require asynchronous repair before Qt initialization');
  }

  await refreshSkyCultureEditorialResources(appContext, installRoot);
  await refreshConstellationModels(appContext, installRoot);
  await refreshObjectTypeTranslations(appContext, installRoot);
  cleanupLegacyOccultationStarIndexes(installRoot);
  await refreshAsteroidPack(appContext, installRoot);

  // HAP updates preserve filesDir. Refresh startup-critical indexes & core textures
  // once per revision marker instead of rewriting ~8MB on every cold launch.
  const startupCoreMarker = `${installRoot}/${STARTUP_CORE_REFRESH_MARKER}`;
  const startupCoreIntact = exists(startupCoreMarker) &&
    fileSize(nebulaeMarker) > 0 &&
    fileSize(defaultConfigPath) > 0 &&
    fileSize(`${installRoot}/data/ssystem_major.ini`) > 0 &&
    fileSize(`${installRoot}/textures/moon.png`) > 0 &&
    fileSize(keyQmScripts) > 0;
  if (!startupCoreIntact) {
    try {
      await copyDeepSkyIndexes(appContext, installRoot);
    } catch (err) {
      hilog.error(LOG_DOMAIN, LOG_TAG, `Failed to refresh deep-sky indexes: ${JSON.stringify(err)}`);
    }
    try {
      await writeRawFileAsync(appContext, `${RAW_ROOT}/data/default_cfg.ini`, defaultConfigPath);
      await writeRawFileAsync(appContext, `${RAW_ROOT}/data/ssystem_major.ini`, `${installRoot}/data/ssystem_major.ini`);
      await writeRawFileAsync(appContext, `${RAW_ROOT}/textures/moon.png`, `${installRoot}/textures/moon.png`);
      await writeRawFileAsync(appContext, `${RAW_ROOT}/textures/moon_normals.png`, `${installRoot}/textures/moon_normals.png`);
      await writeRawFileAsync(appContext, `${RAW_ROOT}/textures/moon_horizon.png`, `${installRoot}/textures/moon_horizon.png`);
      await writeRawFileAsync(appContext, `${RAW_ROOT}/translations/stellarium-scripts/zh_CN.qm`, keyQmScripts);
      writeMarker(startupCoreMarker);
    } catch (err) {
      hilog.error(LOG_DOMAIN, LOG_TAG, `Failed to refresh Moon resources: ${JSON.stringify(err)}`);
    }
  }
  hilog.info(LOG_DOMAIN, LOG_TAG,
    `Deep-sky catalogue on disk: ${nebulaeMarker}, size=${fileSize(nebulaeMarker)}, fastPath=${startupCoreIntact}`);

  try {
    await refreshTextureCompatibility(appContext, installRoot);
  } catch (err) {
    hilog.error(LOG_DOMAIN, LOG_TAG, `Failed to refresh normalized planet textures: ${JSON.stringify(err)}`);
  }

  try {
    await refreshMilkyWayTexture(appContext, installRoot);
  } catch (err) {
    hilog.error(LOG_DOMAIN, LOG_TAG, `Failed to refresh Milky Way texture: ${JSON.stringify(err)}`);
  }

  try {
    await refreshSpectralAllskyAssets(appContext, installRoot);
  } catch (err) {
    hilog.error(LOG_DOMAIN, LOG_TAG, `Failed to refresh spectral allsky assets: ${JSON.stringify(err)}`);
  }

  try {
    await refreshDetailModelTextures(appContext, installRoot);
  } catch (err) {
    hilog.error(LOG_DOMAIN, LOG_TAG, `Failed to refresh detail-model textures: ${JSON.stringify(err)}`);
  }

  try {
    await refreshMinorBodyModels(appContext, installRoot);
  } catch (err) {
    hilog.error(LOG_DOMAIN, LOG_TAG, `Failed to refresh 3D minor-body models: ${JSON.stringify(err)}`);
  }

  // On API 24, Qt can locate default_cfg.ini but QFile::copy() fails when it
  // creates the first config.ini across the HarmonyOS sandbox file layer. Do
  // the one-time copy through ArkUI's file API before Qt starts instead.
  ensureDir(userDir);
  if (!exists(userConfigPath)) {
    await writeRawFileAsync(appContext, `${RAW_ROOT}/data/default_cfg.ini`, userConfigPath);
    hilog.info(LOG_DOMAIN, LOG_TAG, `Created initial user configuration at ${userConfigPath}`);
  }

  // StarMgr creates this writable configuration with QFile::copy() on its
  // first startup. That operation can silently fail on API 24, leaving the
  // primary star catalog empty and consequently disabling constellation and
  // named-star lookup. Create it through ArkUI before Qt initializes.
  if (!exists(userStarsConfigPath)) {
    await writeRawFileAsync(appContext, `${RAW_ROOT}/stars/hip_gaia3/defaultStarsConfig.json`, userStarsConfigPath);
    hilog.info(LOG_DOMAIN, LOG_TAG, `Created initial star catalog configuration at ${userStarsConfigPath}`);
  }

  // Observable proof that localization data is on disk, so "star names don't
  // translate" can be diagnosed from logs instead of being invisible.
  hilog.info(LOG_DOMAIN, LOG_TAG,
    `Translations on disk: dir=${exists(translationsDir)} ` +
    `stellarium/zh_CN.qm=${exists(keyQmStellarium)} ` +
    `stellarium-sky/zh_CN.qm=${exists(keyQmSky)} ` +
    `stellarium-skycultures/zh_CN.qm=${exists(keyQmSkyCultures)} ` +
    `stellarium-scripts/zh_CN.qm=${exists(keyQmScripts)}`);

  // setEnv comes from the native libentry.so module, whose return type is not
  // visible to ArkTS; annotate it explicitly so the value is not inferred as any.
  const envSet: boolean = setEnv('STELLARIUM_DATA_ROOT', installRoot);
  hilog.info(LOG_DOMAIN, LOG_TAG, `STELLARIUM_DATA_ROOT=${installRoot}, setEnv=${envSet}`);
  // Qt's default home directory is not a stable writable app-data location on
  // every HarmonyOS release. The star manager stores starsConfig.json there;
  // when that copy silently fails it starts with zero HIP stars and therefore
  // no constellations. Keep it in the app sandbox on every supported API.
  const userDirSet: boolean = setEnv('STEL_USERDIR', userDir);
  hilog.info(LOG_DOMAIN, LOG_TAG, `STEL_USERDIR=${userDir}, setEnv=${userDirSet}`);
  const cacheDir = `${appContext.cacheDir}/stellarium_http_cache`;
  ensureDir(cacheDir);
  const cacheDirSet: boolean = setEnv('STELLARIUM_CACHE_DIR', cacheDir);
  const xdgCacheSet: boolean = setEnv('XDG_CACHE_HOME', appContext.cacheDir);
  hilog.info(LOG_DOMAIN, LOG_TAG, `STELLARIUM_CACHE_DIR=${cacheDir}, setEnv=${cacheDirSet}, XDG_CACHE_HOME=${xdgCacheSet}`);
  const frameDirSet: boolean = setEnv('STELLARIUM_OHOS_FRAME_DIR', appContext.filesDir);
  hilog.info(LOG_DOMAIN, LOG_TAG, `STELLARIUM_OHOS_FRAME_DIR=${appContext.filesDir}, setEnv=${frameDirSet}`);
  const locale = stellariumSystemLocale();
  const localeSet: boolean = setEnv('STELLARIUM_OHOS_LOCALE', locale);
  hilog.info(LOG_DOMAIN, LOG_TAG, `STELLARIUM_OHOS_LOCALE=${locale}, setEnv=${localeSet}`);
  const widgetsRhiSet: boolean = setEnv('QT_WIDGETS_RHI', '0');
  hilog.info(LOG_DOMAIN, LOG_TAG, `QT_WIDGETS_RHI=0, setEnv=${widgetsRhiSet}`);
  const childRhiSet: boolean = setEnv('QT_WIDGETS_NO_CHILD_RHI', '1');
  hilog.info(LOG_DOMAIN, LOG_TAG, `QT_WIDGETS_NO_CHILD_RHI=1, setEnv=${childRhiSet}`);
  const glBackingStoreSet: boolean = setEnv('io.qt.experimental.enableGlBackingStore', '1');
  hilog.info(LOG_DOMAIN, LOG_TAG, `io.qt.experimental.enableGlBackingStore=1, setEnv=${glBackingStoreSet}`);
  const vsyncSoftwareBackingStoreSet: boolean = setEnv('io.qt.experimental.enableVsyncOnSoftwareBackingStore', '1');
  hilog.info(LOG_DOMAIN, LOG_TAG, `io.qt.experimental.enableVsyncOnSoftwareBackingStore=1, setEnv=${vsyncSoftwareBackingStoreSet}`);
  const onscreenPaintSet: boolean = setEnv('QT_ONSCREEN_PAINT', '1');
  hilog.info(LOG_DOMAIN, LOG_TAG, `QT_ONSCREEN_PAINT=1, setEnv=${onscreenPaintSet}`);
  return installRoot;
}
