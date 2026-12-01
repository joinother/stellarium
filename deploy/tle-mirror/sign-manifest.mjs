#!/usr/bin/env node
// Standalone Ed25519 detached manifest signer & verifier for https://skyinstrument.cn/v1/
// Usage:
//   node sign-manifest.mjs /srv/tle-mirror/v1/manifest.json [/srv/tle-mirror/v1/calendar/manifest.json ...]
//   node sign-manifest.mjs --verify --pub /etc/skyinstrument-manifest-signing/manifest-signing-k1.pub.pem /srv/tle-mirror/v1/manifest.json

import { createPrivateKey, createPublicKey, sign as cryptoSign, verify as cryptoVerify } from 'node:crypto'
import { access, chmod, readFile, rename, writeFile } from 'node:fs/promises'
import { constants as fsConstants } from 'node:fs'
import { pathToFileURL } from 'node:url'

export const DEFAULT_SIGN_KEY_PATH = process.env.MANIFEST_SIGN_KEY || '/etc/skyinstrument-manifest-signing/manifest-signing-k1.pem'
export const DEFAULT_SIGN_KEY_ID = process.env.MANIFEST_SIGN_KEY_ID || 'k1'

export async function signManifestFile(manifestPath, opts = {}) {
  const keyPath = opts.keyPath || DEFAULT_SIGN_KEY_PATH
  const keyId = opts.keyId || DEFAULT_SIGN_KEY_ID
  try {
    await access(keyPath, fsConstants.R_OK)
  } catch {
    return { signed: false, reason: 'key_not_available' }
  }
  const [manifestBytes, pem] = await Promise.all([
    readFile(manifestPath),
    readFile(keyPath, 'utf8'),
  ])
  const privateKey = createPrivateKey(pem)
  const sigBuf = cryptoSign(null, manifestBytes, privateKey)
  const publicKey = createPublicKey(privateKey)
  if (!cryptoVerify(null, manifestBytes, publicKey, sigBuf)) {
    throw new Error(`self-verify failed for ${manifestPath}`)
  }
  const envelope = `${JSON.stringify({
    alg: 'Ed25519',
    keyId,
    sig: sigBuf.toString('base64'),
  }, null, 2)}\n`
  const sigPath = `${manifestPath}.sig`
  const tmpPath = `${sigPath}.tmp-${process.pid}-${Date.now()}`
  await writeFile(tmpPath, envelope, { encoding: 'utf8', mode: 0o644 })
  await chmod(tmpPath, 0o644)
  await rename(tmpPath, sigPath)
  return { signed: true, sigPath, keyId }
}

export async function verifyManifestFile(manifestPath, pubKeyPath) {
  const [manifestBytes, sigText, pubPem] = await Promise.all([
    readFile(manifestPath),
    readFile(`${manifestPath}.sig`, 'utf8'),
    readFile(pubKeyPath, 'utf8'),
  ])
  const env = JSON.parse(sigText)
  if (env?.alg !== 'Ed25519' || typeof env?.sig !== 'string' || !env.sig) {
    return { ok: false, reason: 'malformed_envelope' }
  }
  const pubKey = createPublicKey(pubPem)
  const sigBuf = Buffer.from(env.sig, 'base64')
  const ok = sigBuf.length === 64 && cryptoVerify(null, manifestBytes, pubKey, sigBuf)
  return { ok, keyId: env.keyId || '' }
}

async function main(argv) {
  let verifyMode = false
  let keyPath = DEFAULT_SIGN_KEY_PATH
  let pubPath = '/etc/skyinstrument-manifest-signing/manifest-signing-k1.pub.pem'
  let keyId = DEFAULT_SIGN_KEY_ID
  const files = []
  for (let i = 0; i < argv.length; i++) {
    const a = argv[i]
    if (a === '--verify') verifyMode = true
    else if (a === '--key' && argv[i + 1]) keyPath = argv[++i]
    else if (a === '--pub' && argv[i + 1]) pubPath = argv[++i]
    else if (a === '--key-id' && argv[i + 1]) keyId = argv[++i]
    else files.push(a)
  }
  if (files.length === 0) {
    console.error('Usage: sign-manifest.mjs [--verify --pub <pub.pem>] [--key <priv.pem>] <manifest.json> ...')
    process.exit(2)
  }
  for (const file of files) {
    if (verifyMode) {
      const res = await verifyManifestFile(file, pubPath)
      console.log(`${res.ok ? 'VERIFIED' : 'INVALID'} ${file} (keyId=${res.keyId})`)
      if (!res.ok) process.exit(1)
    } else {
      const res = await signManifestFile(file, { keyPath, keyId })
      if (!res.signed) {
        console.error(`SKIPPED ${file}: ${res.reason}`)
        process.exit(1)
      }
      console.log(`SIGNED ${file} -> ${res.sigPath} (keyId=${res.keyId})`)
    }
  }
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  main(process.argv.slice(2)).catch((err) => {
    console.error(`[sign-manifest] ${err?.message || err}`)
    process.exit(1)
  })
}
