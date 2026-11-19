#!/usr/bin/env python3
# P3 trip eval harness builder: mirror ArkTS closure to .ts, swap @kit-backed
# DataManagerStorage for an fs+crypto stub, tsc->CJS, run in node.
import os, shutil, subprocess, sys, re, tempfile

ROOT = r"D:\000agent\DongniLife"
ETS = os.path.join(ROOT, "entry", "src", "main", "ets")
WORK = os.path.join(tempfile.gettempdir(), "trip-eval-h2")
SRC = os.path.join(WORK, "src")
OUT = os.path.join(WORK, "out")

if os.path.exists(WORK):
    try:
        shutil.rmtree(WORK)
    except PermissionError:
        import time
        WORK = os.path.join(tempfile.gettempdir(), "trip-eval-h2-" + str(int(time.time())))
        SRC = os.path.join(WORK, "src")
        OUT = os.path.join(WORK, "out")
os.makedirs(SRC)

# files to mirror (relative to ets/), preserving dir structure
FILES = [
    "recommend/RecTypes.ets",
    "recommend/RecTime.ets",
    "recommend/RecTags.ets",
    "recommend/RecEvidence.ets",
    "recommend/RecSafe.ets",
    "recommend/RecRanker.ets",
    "recommend/RecStore.ets",
    "recommend/RecService.ets",
    "recommend/RecSignals.ets",
    "recommend/LocationLabel.ets",
    "recommend/trip/TripScenario.ets",
    "recommend/trip/TripEvalCases.ets",
    "recommend/RecDecision.ets",
    "recommend/meal/MealScenario.ets",
    "recommend/meal/MealEvalCases.ets",
    "recommend/express/ExpressScenario.ets",
    "recommend/express/ExpressEvalCases.ets",
    "utils/JsonCompat.ets",
]

for rel in FILES:
    src = os.path.join(ETS, rel.replace("/", os.sep))
    dst = os.path.join(SRC, rel.replace(".ets", ".ts").replace("/", os.sep))
    os.makedirs(os.path.dirname(dst), exist_ok=True)
    with open(src, encoding="utf-8") as f:
        content = f.read()
    # redirect @kit.NetworkKit -> local stub (recommend/RecDecision.ts -> ../kits/NetworkKit)
    if rel == "recommend/RecDecision.ets":
        content = content.replace("from '@kit.NetworkKit'", "from '../kits/NetworkKit'")
    with open(dst, "w", encoding="utf-8", newline="\n") as f:
        f.write(content)

# Stub DataManagerStorage (fs + crypto backed) at datamanager/DataManagerStorage.ts
STORAGE_STUB = r'''
import * as fs from 'fs';
import * as path from 'path';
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
'''
os.makedirs(os.path.join(SRC, "datamanager"), exist_ok=True)
with open(os.path.join(SRC, "datamanager", "DataManagerStorage.ts"), "w", encoding="utf-8", newline="\n") as f:
    f.write(STORAGE_STUB)

# Stub SubAgentMemory (RecTypes imports only the SubAgentMemoryEntry interface)
os.makedirs(os.path.join(SRC, "agents"), exist_ok=True)
MEM_STUB = '''export interface SubAgentMemoryEntry {
  id: string;
  text: string;
  createdAt: string;
  source: string;
}
'''
with open(os.path.join(SRC, "agents", "SubAgentMemory.ts"), "w", encoding="utf-8", newline="\n") as f:
    f.write(MEM_STUB)

# Stub DataManagerUtils: faithful copies of the only functions the trip chain uses
UTILS_STUB = r'''
export function normalizeFreeText(value: Object | string | number | boolean | null | undefined): string {
  if (value === null || value === undefined) {
    return '';
  }
  return String(value).replace(/\s+/g, ' ').trim();
}

export function summarizeText(value: string, maxLength: number = 80): string {
  let text = normalizeFreeText(value);
  if (text.length <= maxLength) {
    return text;
  }
  return text.substring(0, maxLength) + '...';
}

type BooleanMap = Record<string, boolean>;

export function stableUnique(values: string[]): string[] {
  let result: string[] = [];
  let seen: BooleanMap = {};
  for (let value of values) {
    let text = normalizeFreeText(value);
    if (text.length > 0 && !seen[text]) {
      seen[text] = true;
      result.push(text);
    }
  }
  return result;
}
'''
os.makedirs(os.path.join(SRC, "datamanager"), exist_ok=True)
with open(os.path.join(SRC, "datamanager", "DataManagerUtils.ts"), "w", encoding="utf-8", newline="\n") as f:
    f.write(UTILS_STUB)

# Stub DataManagerLog (console-backed, keeps function signatures)
LOG_STUB = '''export function dataManagerInfo(message: string): void { /* eval: silent */ }
export function dataManagerWarn(message: string): void { /* eval: silent */ }
export function dataManagerError(message: string): void { /* eval: silent */ }
'''
with open(os.path.join(SRC, "datamanager", "DataManagerLog.ts"), "w", encoding="utf-8", newline="\n") as f:
    f.write(LOG_STUB)

# Stub AppLogger (RecDecision dependency; eval never hits network path)
os.makedirs(os.path.join(SRC, "utils"), exist_ok=True)
APPLOGGER_STUB = '''export class AppLogger {
  static forModule(_m: string): AppLogger { return new AppLogger(); }
  static warn(_m: string, _msg: string): void {}
  static info(_m: string, _msg: string): void {}
  static error(_m: string, _msg: string): void {}
  info(_msg: string): void {}
  warn(_msg: string): void {}
  error(_msg: string): void {}
}
export type AppModuleLogger = AppLogger;
'''
with open(os.path.join(SRC, "utils", "AppLogger.ts"), "w", encoding="utf-8", newline="\n") as f:
    f.write(APPLOGGER_STUB)

# Stub AppRequests (http factory; unused in eval decision path)
APPREQUESTS_STUB = '''export class AppRequests {
  static createHttp(): any { throw new Error('network not available in eval harness'); }
  static destroyHttp(_req: any): void {}
}
'''
with open(os.path.join(SRC, "utils", "AppRequests.ts"), "w", encoding="utf-8", newline="\n") as f:
    f.write(APPREQUESTS_STUB)

# Stub @kit.NetworkKit (RecDecision imports { http }); map via tsconfig paths
os.makedirs(os.path.join(SRC, "kits"), exist_ok=True)
NETWORKKIT_STUB = '''export namespace http {
  export enum RequestMethod { GET = 'GET', POST = 'POST' }
  export enum HttpDataType { STRING = 'string' }
}
'''
with open(os.path.join(SRC, "kits", "NetworkKit.ts"), "w", encoding="utf-8", newline="\n") as f:
    f.write(NETWORKKIT_STUB)

# runner
RUNNER = r'''
import { DataManagerStorage } from './datamanager/DataManagerStorage';
import { tripPureChecks, tripIntegrationChecks } from './recommend/trip/TripEvalCases';
import { recPureChecks, recIntegrationChecks } from './recommend/meal/MealEvalCases';
import { expressIntegrationChecks } from './recommend/express/ExpressEvalCases';
import * as os from 'os';
import * as path from 'path';
import * as fs from 'fs';

interface SuiteResult { name: string; failures: any[]; }

async function main(): Promise<void> {
  let storage = new DataManagerStorage();
  let filesDir = fs.mkdtempSync(path.join(os.tmpdir(), 'rec-eval-'));
  let suites: SuiteResult[] = [];

  // P1 meal (pure + integration) — regression
  suites.push({ name: 'pure-meal', failures: recPureChecks() });
  suites.push({ name: 'integration-meal', failures: await recIntegrationChecks(storage, filesDir + '/meal') });
  // P2 express — regression (shared RecSignals/RecTypes changed in P3)
  suites.push({ name: 'integration-express', failures: await expressIntegrationChecks(storage, filesDir + '/express') });
  // P3 trip (pure + integration) — new
  suites.push({ name: 'pure-trip', failures: tripPureChecks() });
  suites.push({ name: 'integration-trip', failures: await tripIntegrationChecks(storage, filesDir + '/trip') });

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
with open(os.path.join(SRC, "runner.ts"), "w", encoding="utf-8", newline="\n") as f:
    f.write(RUNNER)

# tsconfig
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

print("WORKDIR", WORK)
print("SRC files:", len(FILES) + 3)
