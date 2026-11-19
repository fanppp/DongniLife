#!/usr/bin/env python3
# Intent-routing eval harness: mirror ArkTS closure to .ts, stub @kit-backed
# DataManagerStorage / CloudModelClient, tsc->CJS, run in node.
import os, shutil, subprocess, sys, tempfile, time

ROOT = r"D:\000agent\DongniLife"
ETS = os.path.join(ROOT, "entry", "src", "main", "ets")
WORK = os.path.join(tempfile.gettempdir(), "intent-eval-h1")
if os.path.exists(WORK):
    try:
        shutil.rmtree(WORK)
    except PermissionError:
        WORK = os.path.join(tempfile.gettempdir(), "intent-eval-h1-" + str(int(time.time())))
SRC = os.path.join(WORK, "src")
OUT = os.path.join(WORK, "out")
os.makedirs(SRC)

FILES = [
    "utils/ShareInsightService.ets",
    "utils/ShareIntentRouter.ets",
    "utils/ShareIntentEvalCases.ets",
    "utils/JsonCompat.ets",
    "utils/gallery/GalleryTypes.ets",
    "agents/travel/TripSignalWriter.ets",
    "agents/SubAgentSandbox.ets",
    "agents/SubAgentMemory.ets",
    "recommend/RecTypes.ets",
    "recommend/RecTime.ets",
    "recommend/RecTags.ets",
    "recommend/RecEvidence.ets",
    "recommend/RecSignals.ets",
    "recommend/trip/TripScenario.ets",
    "recommend/meal/MealScenario.ets",
]

for rel in FILES:
    src = os.path.join(ETS, rel.replace("/", os.sep))
    dst = os.path.join(SRC, rel.replace(".ets", ".ts").replace("/", os.sep))
    os.makedirs(os.path.dirname(dst), exist_ok=True)
    with open(src, encoding="utf-8") as f:
        content = f.read()
    with open(dst, "w", encoding="utf-8", newline="\n") as f:
        f.write(content)

def stub(rel, content):
    p = os.path.join(SRC, rel.replace("/", os.sep))
    os.makedirs(os.path.dirname(p), exist_ok=True)
    with open(p, "w", encoding="utf-8", newline="\n") as f:
        f.write(content)

# fs+crypto backed storage (same as trip harness)
stub("datamanager/DataManagerStorage.ts", r'''
import * as fs from 'fs';
import * as crypto from 'crypto';

export class DataManagerStorage {
  join(...parts: string[]): string {
    let filtered = parts
      .filter((p: string) => p.length > 0)
      .map((p: string, i: number) => {
        let v = p.replace(/\\/g, '/');
        if (i === 0) { return v.replace(/\/+$/g, ''); }
        return v.replace(/^\/+/g, '').replace(/\/+$/g, '');
      });
    return filtered.join('/');
  }
  dirname(p: string): string { let n = p.replace(/\\/g, '/'); let i = n.lastIndexOf('/'); return i > 0 ? n.substring(0, i) : ''; }
  exists(p: string): boolean { try { return fs.existsSync(p); } catch (e) { return false; } }
  isDirectory(p: string): boolean { try { return fs.existsSync(p) && fs.statSync(p).isDirectory(); } catch (e) { return false; } }
  ensureDir(p: string): void { try { fs.mkdirSync(p, { recursive: true }); } catch (e) {} }
  listDir(p: string): string[] { try { return fs.readdirSync(p); } catch (e) { return []; } }
  readText(p: string, fallback: string = ''): string { try { return fs.readFileSync(p, 'utf-8'); } catch (e) { return fallback; } }
  writeText(p: string, content: string): void { this.writeTextAtomic(p, content); }
  writeTextAtomic(p: string, content: string): void {
    this.ensureDir(this.dirname(p));
    let tmp = p + '.tmp';
    fs.writeFileSync(tmp, content, 'utf-8');
    fs.renameSync(tmp, p);
  }
  readJson<T>(p: string, fallback: T): T {
    let c = this.readText(p, '');
    if (c.length === 0) { return fallback; }
    try { return JSON.parse(c) as T; } catch (e) { return fallback; }
  }
  writeJsonAtomic(p: string, payload: Object): void { this.writeTextAtomic(p, JSON.stringify(payload, null, 2) + '\n'); }
  removeFile(p: string): void { try { if (fs.existsSync(p)) { fs.unlinkSync(p); } } catch (e) {} }
  removeTree(p: string): void { try { if (fs.existsSync(p)) { fs.rmSync(p, { recursive: true, force: true }); } } catch (e) {} }
  sha256Text(value: string): string {
    if (value.length === 0) { return 'e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855'; }
    return crypto.createHash('sha256').update(value, 'utf-8').digest('hex');
  }
}
''')

stub("datamanager/DataManagerUtils.ts", r'''
export function normalizeFreeText(value: Object | string | number | boolean | null | undefined): string {
  if (value === null || value === undefined) { return ''; }
  return String(value).replace(/\s+/g, ' ').trim();
}
export function summarizeText(value: string, maxLength: number = 80): string {
  let text = normalizeFreeText(value);
  if (text.length <= maxLength) { return text; }
  return text.substring(0, maxLength) + '...';
}
type BooleanMap = Record<string, boolean>;
export function stableUnique(values: string[]): string[] {
  let result: string[] = [];
  let seen: BooleanMap = {};
  for (let value of values) {
    let text = normalizeFreeText(value);
    if (text.length > 0 && !seen[text]) { seen[text] = true; result.push(text); }
  }
  return result;
}
''')

stub("datamanager/DataManagerLog.ts", '''export function dataManagerInfo(message: string): void {}
export function dataManagerWarn(message: string): void {}
export function dataManagerError(message: string): void {}
''')

stub("utils/AppLogger.ts", '''export class AppLogger {
  static forModule(_m: string): AppLogger { return new AppLogger(); }
  static warn(_m: string, _msg: string): void {}
  static warnCause(_m: string, _msg: string, _e: Error): void {}
  static info(_m: string, _msg: string): void {}
  static error(_m: string, _msg: string): void {}
  static errorCause(_m: string, _msg: string, _e: Error): void {}
  info(_msg: string): void {}
  warn(_msg: string): void {}
  error(_msg: string): void {}
}
export type AppModuleLogger = AppLogger;
''')

# CloudModelClient stub: eval never calls the model (parseIntents is pure)
stub("utils/CloudModelClient.ts", '''export interface CloudModelConfig {
  plannerBaseUrl: string;
  plannerModel: string;
  plannerApiKey: string;
  deciderBaseUrl: string;
  deciderModel: string;
  apiKey: string;
}
export class CloudModelClient {
  async chatPlanner(_prompt: string, _config: CloudModelConfig): Promise<string> {
    throw new Error('model not available in eval harness');
  }
}
''')

RUNNER = r'''
import { DataManagerStorage } from './datamanager/DataManagerStorage';
import { shareIntentPureChecks, shareIntentIntegrationChecks } from './utils/ShareIntentEvalCases';
import * as os from 'os';
import * as path from 'path';
import * as fs from 'fs';

interface SuiteResult { name: string; failures: any[]; }

async function main(): Promise<void> {
  let storage = new DataManagerStorage();
  let filesDir = fs.mkdtempSync(path.join(os.tmpdir(), 'intent-eval-'));
  let suites: SuiteResult[] = [];
  suites.push({ name: 'pure-share-intent', failures: shareIntentPureChecks() });
  suites.push({ name: 'integration-share-intent', failures: await shareIntentIntegrationChecks(storage, filesDir) });
  let total = 0;
  for (let i = 0; i < suites.length; i++) {
    let s = suites[i];
    total += s.failures.length;
    console.log('=== ' + s.name + ' : ' + (s.failures.length === 0 ? 'PASS' : 'FAIL ' + s.failures.length) + ' ===');
    for (let j = 0; j < s.failures.length; j++) {
      console.log('  FAIL ' + s.failures[j].caseName + ': ' + s.failures[j].reason);
    }
  }
  console.log('TOTAL FAILURES: ' + total.toString());
  try { fs.rmSync(filesDir, { recursive: true, force: true }); } catch (e) {}
  process.exit(total === 0 ? 0 : 1);
}
main();
'''
stub("runner.ts", RUNNER)

NODE_MODULES = r"D:\soft_installed\DevEco Studio\plugins\codelinter\arkPerfCheck\node_modules"
TSCONFIG = '''{
  "compilerOptions": {
    "target": "ES2020",
    "module": "commonjs",
    "moduleResolution": "node10",
    "ignoreDeprecations": "6.0",
    "strict": false,
    "esModuleInterop": true,
    "skipLibCheck": true,
    "outDir": "%s",
    "rootDir": "%s",
    "typeRoots": ["%s"],
    "types": ["node"]
  },
  "include": ["**/*.ts"]
}''' % (OUT.replace("\\", "/"), SRC.replace("\\", "/"),
        os.path.join(NODE_MODULES, "@types").replace("\\", "/"))
with open(os.path.join(SRC, "tsconfig.json"), "w", encoding="utf-8", newline="\n") as f:
    f.write(TSCONFIG)

TSC = os.path.join(NODE_MODULES, "typescript", "bin", "tsc")
r = subprocess.run(["node", TSC, "-p", os.path.join(SRC, "tsconfig.json")],
                   capture_output=True, text=True)
print(r.stdout[-6000:] if r.stdout else "")
print(r.stderr[-3000:] if r.stderr else "")
if r.returncode != 0:
    print("TSC FAILED")
    sys.exit(1)
r2 = subprocess.run(["node", os.path.join(OUT, "runner.js")], capture_output=True, text=True)
print(r2.stdout)
print(r2.stderr[-2000:] if r2.stderr else "")
sys.exit(r2.returncode)
