#!/usr/bin/env python3
# AgentHarness eval builder (P1 acceptance, design doc §5):
# mirror the harness ArkTS closure to .ts, stub @kit leaves + CloudModelClient types,
# tsc->CJS, run in node. Same playbook as build_trip_harness.py.
import os, shutil, subprocess, sys, tempfile, time, re

ROOT = r"D:\000agent\DongniLife"
ETS = os.path.join(ROOT, "entry", "src", "main", "ets")
WORK = os.path.join(tempfile.gettempdir(), "harness-eval-h1")
SRC = os.path.join(WORK, "src")
OUT = os.path.join(WORK, "out")

if os.path.exists(WORK):
    try:
        shutil.rmtree(WORK)
    except PermissionError:
        WORK = os.path.join(tempfile.gettempdir(), "harness-eval-h1-" + str(int(time.time())))
        SRC = os.path.join(WORK, "src")
        OUT = os.path.join(WORK, "out")
os.makedirs(SRC)

# real files to mirror (pure TS, no @kit except where stubbed via tsconfig paths)
FILES = [
    "utils/JsonCompat.ets",
    "utils/DateUtils.ets",
    "utils/ChatToolRegistry.ets",
    "utils/ChatReactAgent.ets",
    "pages/chat/ChatSessionTypes.ets",
    "pages/chat/ChatPageTypes.ets",
    "pages/chat/VoiceInteractionTypes.ets",
    "agents/SubAgentSandbox.ets",
    "agents/SubAgentMemory.ets",
    "agents/SubAgentTypes.ets",
    "agents/SubAgentAudit.ets",
    "agents/SubAgentMemoryTools.ets",
    "harness/AgentHarnessTypes.ets",
    "harness/AgentEvents.ets",
    "harness/AgentHarness.ets",
    "harness/AgentEventLog.ets",
    "harness/AuditWriter.ets",
    "harness/AuditEventSubscriber.ets",
    "harness/SubAgentSessionStore.ets",
    "harness/AgentImageEncoder.ets",
    "harness/ScriptedModelPort.ets",
    "harness/AgentHarnessEvalCases.ets",
]

for rel in FILES:
    src = os.path.join(ETS, rel.replace("/", os.sep))
    dst = os.path.join(SRC, rel.replace(".ets", ".ts").replace("/", os.sep))
    os.makedirs(os.path.dirname(dst), exist_ok=True)
    with open(src, encoding="utf-8") as f:
        content = f.read()
    with open(dst, "w", encoding="utf-8", newline="\n") as f:
        f.write(content)

def write_stub(relpath, text):
    dst = os.path.join(SRC, relpath)
    os.makedirs(os.path.dirname(dst), exist_ok=True)
    with open(dst, "w", encoding="utf-8", newline="\n") as f:
        f.write(text)

# ---- CloudModelClient: types-only stub (real file drags @kit.NetworkKit + http impl) ----
# Extract the type/interface/function declarations the mirrored closure needs.
CLOUD_STUB = r'''
export interface CloudModelConfig {
  plannerBaseUrl: string;
  plannerModel: string;
  plannerApiKey?: string;
  deciderBaseUrl: string;
  deciderApiKey?: string;
  apiKey: string;
  deciderModel: string;
}

export function cloudPlannerApiKey(config: CloudModelConfig): string {
  let plannerApiKey = config.plannerApiKey;
  if (plannerApiKey !== undefined) {
    return plannerApiKey.trim();
  }
  return config.apiKey.trim();
}

export function cloudDeciderApiKey(config: CloudModelConfig): string {
  let deciderApiKey = config.deciderApiKey;
  if (deciderApiKey !== undefined) {
    return deciderApiKey.trim();
  }
  return config.apiKey.trim();
}

export interface CloudImageUrl {
  url: string;
}

export interface CloudTextPart {
  type: string;
  text: string;
}

export interface CloudImagePart {
  type: string;
  image_url: CloudImageUrl;
}

export type CloudContentPart = CloudTextPart | CloudImagePart;

export interface CloudToolCallFunction {
  name: string;
  arguments: string;
}

export interface CloudToolCall {
  id: string;
  type: string;
  function: CloudToolCallFunction;
}

export interface CloudChatMessage {
  role: string;
  content: string | CloudContentPart[];
  tool_call_id?: string;
  tool_calls?: CloudToolCall[];
  name?: string;
  reasoning_content?: string;
}

export interface CloudChatTemplateKwargs {
  enable_thinking: boolean;
}

export interface CloudChatToolFunctionDefinition {
  name: string;
  description: string;
  parameters: Object;
  strict?: boolean;
}

export interface CloudChatToolDefinition {
  type: string;
  function: CloudChatToolFunctionDefinition;
}

export interface CloudChatCompletionOptions {
  baseUrl: string;
  apiKey: string;
  messages: CloudChatMessage[];
  temperature?: number;
  model?: string;
  maxTokens?: number;
  readTimeout?: number;
  logResponseContent?: boolean;
  separateReasoning?: boolean;
  chatTemplateKwargs?: CloudChatTemplateKwargs;
  top_p?: number;
  top_k?: number;
  min_p?: number;
  presence_penalty?: number;
  repetition_penalty?: number;
  tools?: CloudChatToolDefinition[];
  toolChoice?: string;
}

export type CloudChatStreamDeltaHandler = (delta: string) => void;

export interface CloudChatStreamProgress {
  phase: string;
  responseCode: number;
  receivedBytes: number;
  contentChars: number;
  reasoningChars: number;
  contentDelta: string;
  reasoningDelta: string;
  finishReason: string;
}

export interface CloudChatCompletionStreamCallbacks {
  onContentDelta?: CloudChatStreamDeltaHandler;
  onProgress?: (progress: CloudChatStreamProgress) => void;
}

export interface CloudChatCompletionResult {
  content: string;
  toolCalls: CloudToolCall[];
  finishReason: string;
  assistantMessage: CloudChatMessage;
}

export interface CloudModelPort {
  chatCompletion(options: CloudChatCompletionOptions): Promise<CloudChatCompletionResult>;
  chatCompletionStream(options: CloudChatCompletionOptions,
    callbacks: CloudChatCompletionStreamCallbacks): Promise<CloudChatCompletionResult>;
  cancelActiveRequests(): void;
}
'''
write_stub("utils/CloudModelClient.ts", CLOUD_STUB)

# ---- DataManagerStorage: fs+crypto backed (same stub as trip harness) ----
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
  writeText(p: string, content: string): void { this.writeTextAtomic(p, content); }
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
write_stub("datamanager/DataManagerStorage.ts", STORAGE_STUB)

# ---- AppLogger stub ----
APPLOGGER_STUB = '''export class AppModuleLogger {
  info(_msg: string): void {}
  warn(_msg: string): void {}
  error(_msg: string): void {}
}
export class AppLogger {
  static forModule(_m: string): AppModuleLogger { return new AppModuleLogger(); }
  static warn(_m: string, _msg: string): void {}
  static info(_m: string, _msg: string): void {}
  static error(_m: string, _msg: string): void {}
  static warnCause(_m: string, _msg: string, _e: Error): void {}
}
'''
write_stub("utils/AppLogger.ts", APPLOGGER_STUB)

# ---- @kit stubs (mapped via tsconfig paths) ----
write_stub("kits/CoreFileKit.ts", r'''
import * as fs from 'fs';
export namespace fileIo {
  export enum OpenMode { READ_ONLY = 0, CREATE = 1, WRITE_ONLY = 2, TRUNC = 4 }
  export interface File { fd: number; path?: string; }
  export function open(path: string, _mode: number): Promise<File> {
    return new Promise<File>((resolve, reject) => {
      try {
        let fd = fs.openSync(path, fs.constants.O_RDWR | fs.constants.O_CREAT);
        let f: File = { fd: fd, path: path };
        resolve(f);
      } catch (e) { reject(e as Error); }
    });
  }
  export function close(file: File): Promise<void> {
    return new Promise<void>((resolve) => { try { fs.closeSync(file.fd); } catch (e) {} resolve(); });
  }
  export function read(fd: number, buffer: ArrayBuffer): Promise<number> {
    return new Promise<number>((resolve, reject) => {
      try { resolve(fs.readSync(fd, Buffer.from(buffer))); } catch (e) { reject(e as Error); }
    });
  }
  export function write(fd: number, buffer: ArrayBuffer): Promise<number> {
    return new Promise<number>((resolve, reject) => {
      try { resolve(fs.writeSync(fd, Buffer.from(buffer))); } catch (e) { reject(e as Error); }
    });
  }
  export function stat(path: string | number): Promise<{ size: number }> {
    return new Promise<{ size: number }>((resolve, reject) => {
      try {
        if (typeof path === 'number') {
          let st = fs.fstatSync(path);
          resolve({ size: st.size });
          return;
        }
        let s = fs.statSync(path); resolve({ size: s.size });
      } catch (e) { reject(e as Error); }
    });
  }
}
''')
write_stub("kits/ImageKit.ts", '''export namespace image {
  export interface ImageSource { createPixelMap(): Promise<PixelMap>; release(): Promise<void>; }
  export interface PixelMap { release(): Promise<void>; }
  export interface ImagePacker { packToData(pm: PixelMap, opts: Object): Promise<ArrayBuffer>; release(): Promise<void>; }
  export function createImageSource(_fd: number): ImageSource { throw new Error('ImageKit not available in eval harness'); }
  export function createImagePacker(): ImagePacker { throw new Error('ImageKit not available in eval harness'); }
}
''')
write_stub("kits/ArkTS.ts", '''export namespace util {
  export class Base64Helper {
    encodeToStringSync(_v: Uint8Array): string { throw new Error('ArkTS not available in eval harness'); }
  }
}
''')

# map @kit imports in mirrored files -> kits/ stubs
for dirpath, _dirs, files in os.walk(SRC):
    for name in files:
        if not name.endswith(".ts"):
            continue
        fp = os.path.join(dirpath, name)
        with open(fp, encoding="utf-8") as f:
            content = f.read()
        orig = content
        rel_depth = os.path.relpath(dirpath, SRC).replace("\\", "/")
        prefix = "../" * (0 if rel_depth == "." else rel_depth.count("/") + 1)
        content = content.replace("from '@kit.CoreFileKit'", "from '" + prefix + "kits/CoreFileKit'")
        content = content.replace("from '@kit.ImageKit'", "from '" + prefix + "kits/ImageKit'")
        content = content.replace("from '@kit.ArkTS'", "from '" + prefix + "kits/ArkTS'")
        if content != orig:
            with open(fp, "w", encoding="utf-8", newline="\n") as f:
                f.write(content)

# ---- runner ----
RUNNER = r'''
import { runAllHarnessChecks, HarnessEvalFailure } from './harness/AgentHarnessEvalCases';

async function main(): Promise<void> {
  let failures: HarnessEvalFailure[] = await runAllHarnessChecks();
  for (let i = 0; i < failures.length; i++) {
    console.log('  FAIL ' + failures[i].caseName + ': ' + failures[i].reason);
  }
  console.log('TOTAL FAILURES: ' + failures.length.toString());
  process.exit(failures.length === 0 ? 0 : 1);
}
main();
'''
write_stub("runner.ts", RUNNER)

# ---- tsconfig (same flags as trip harness) ----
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

# ---- tsc ----
TSC = os.path.join(NODE_MODULES, "typescript", "bin", "tsc")
r = subprocess.run([sys.executable if False else "node", TSC, "-p", os.path.join(SRC, "tsconfig.json")],
                   capture_output=True, text=True, cwd=SRC)
print("TSC exit:", r.returncode)
if r.stdout:
    print(r.stdout[:8000])
if r.stderr:
    print(r.stderr[:4000])
if r.returncode != 0:
    sys.exit(1)

# ---- run ----
r2 = subprocess.run(["node", os.path.join(OUT, "runner.js")], capture_output=True, text=True, timeout=120)
print(r2.stdout)
if r2.stderr:
    print("STDERR:", r2.stderr[:2000])
sys.exit(r2.returncode)
