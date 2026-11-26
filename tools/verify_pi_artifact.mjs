import { createHash } from 'node:crypto';
import { readFile, readdir, writeFile } from 'node:fs/promises';
import { fileURLToPath, pathToFileURL } from 'node:url';
import path from 'node:path';
const manifestUrl = new URL('../entry/libs/personal-intelligence-provenance.json', import.meta.url);
export const coreSourceRoot = process.env.PI_CORE_SOURCE || 'D:/0work/PersonalIntelligence/personal-intelligence-core';
const digest = bytes => createHash('sha256').update(bytes).digest('hex');
async function sourceDigest(root) {
  const files = ['Index.ets', 'oh-package.json5', 'src/main/module.json5'];
  async function walk(dir) {
    for (const entry of await readdir(path.join(root, dir), { withFileTypes: true })) {
      const relative = `${dir}/${entry.name}`;
      if (entry.isDirectory()) await walk(relative);
      else if (/\.(ts|ets)$/.test(entry.name)) files.push(relative);
    }
  }
  await walk('src/main/ets');
  const hashes = [];
  for (const file of files.sort()) hashes.push(`${file}\0${digest(await readFile(path.join(root, file)))}`);
  return digest(hashes.join('\n'));
}
export async function verifyPersonalIntelligenceArtifact(record = false) {
  const actual = { package: '@personal-intelligence/core', version: '1.0.2+dongnilife.feedback-undo',
    harSha256: digest(await readFile(new URL('../entry/libs/personal_intelligence_core-1.0.2.har', import.meta.url))),
    sourceSha256: await sourceDigest(coreSourceRoot),
    patches: ['tools/patches/personal-intelligence-source-recorded.patch', 'tools/patches/personal-intelligence-feedback-undo.patch'] };
  if (record) await writeFile(manifestUrl, JSON.stringify(actual, null, 2) + '\n');
  else {
    const expected = JSON.parse(await readFile(manifestUrl, 'utf8'));
    if (expected.harSha256 !== actual.harSha256 || expected.sourceSha256 !== actual.sourceSha256) {
      throw new Error('PersonalIntelligence HAR/source mismatch: rebuild and record provenance before running integration tests');
    }
  }
  return actual;
}
if (process.argv[1] && pathToFileURL(path.resolve(process.argv[1])).href === import.meta.url) {
  const result = await verifyPersonalIntelligenceArtifact(process.argv.includes('--record'));
  console.log(`PersonalIntelligence artifact and source verified: ${result.harSha256}`);
}
