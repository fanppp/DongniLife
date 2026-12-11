import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const source = path.join(root, 'entry/src/main/ets');
const allowlistPath = path.join(root, 'tools/architecture-allowlist.json');

export function maskNonCode(text) {
  const chars = text.split('');
  const masked = chars.slice();
  const hide = (index) => { if (chars[index] !== '\n' && chars[index] !== '\r') masked[index] = ' '; };
  let i = 0;
  function quoted(quote) {
    hide(i++);
    while (i < chars.length) {
      const ch = chars[i];
      hide(i++);
      if (ch === '\\' && i < chars.length) { hide(i++); continue; }
      if (ch === quote) return;
    }
  }
  function template() {
    hide(i++);
    while (i < chars.length) {
      const ch = chars[i];
      if (ch === '\\') { hide(i++); if (i < chars.length) hide(i++); continue; }
      if (ch === '`') { hide(i++); return; }
      if (ch === '$' && chars[i + 1] === '{') {
        hide(i++); hide(i++); code(true); continue;
      }
      hide(i++);
    }
  }
  function canStartRegex() {
    let previous = i - 1;
    while (previous >= 0 && /\s/.test(masked[previous])) previous--;
    if (previous < 0) return true;
    if (/[=([{,:;!?&|+*%~<>^-]/.test(masked[previous])) return true;
    const prefix = masked.slice(0, previous + 1).join('');
    return /\b(?:return|throw|case|delete|void|typeof|instanceof|in|of|yield|await)$/.test(prefix);
  }
  function regexLiteral() {
    hide(i++);
    let inClass = false;
    while (i < chars.length && chars[i] !== '\n' && chars[i] !== '\r') {
      const ch = chars[i];
      hide(i++);
      if (ch === '\\' && i < chars.length) { hide(i++); continue; }
      if (ch === '[') inClass = true;
      else if (ch === ']') inClass = false;
      else if (ch === '/' && !inClass) {
        while (i < chars.length && /[a-z]/i.test(chars[i])) hide(i++);
        return;
      }
    }
  }
  function code(inTemplate) {
    let depth = 0;
    while (i < chars.length) {
      const ch = chars[i], next = chars[i + 1];
      if (inTemplate && ch === '}' && depth === 0) { hide(i++); return; }
      if (ch === "'" || ch === '"') { quoted(ch); continue; }
      if (ch === '`') { template(); continue; }
      if (ch === '/' && next === '/') {
        while (i < chars.length && chars[i] !== '\n' && chars[i] !== '\r') hide(i++);
        continue;
      }
      if (ch === '/' && next === '*') {
        hide(i++); hide(i++);
        while (i < chars.length) {
          if (chars[i] === '*' && chars[i + 1] === '/') { hide(i++); hide(i++); break; }
          hide(i++);
        }
        continue;
      }
      if (ch === '/' && canStartRegex()) { regexLiteral(); continue; }
      if (inTemplate && ch === '{') depth++;
      if (inTemplate && ch === '}') depth--;
      i++;
    }
  }
  code(false);
  return masked.join('');
}

function filesIn(directory) {
  if (!fs.existsSync(directory)) return [];
  return fs.readdirSync(directory, { withFileTypes: true }).flatMap((entry) => {
    const full = path.join(directory, entry.name);
    return entry.isDirectory() ? filesIn(full) : /\.(ets|ts)$/.test(entry.name) ? [full] : [];
  });
}

function readAllowlist() {
  const data = JSON.parse(fs.readFileSync(allowlistPath, 'utf8'));
  if (!Array.isArray(data.entries)) throw new Error('allowlist entries must be an array');
  for (const entry of data.entries) {
    for (const key of ['rule', 'file', 'owner', 'expiresAt', 'removalIssue', 'reason']) {
      if (typeof entry[key] !== 'string' || !entry[key].trim()) throw new Error(`allowlist entry missing ${key}`);
    }
    if (!/^\d{4}-\d{2}-\d{2}$/.test(entry.expiresAt) || Number.isNaN(Date.parse(entry.expiresAt)) ||
      new Date(entry.expiresAt).toISOString().slice(0, 10) !== entry.expiresAt ||
      entry.expiresAt < new Date().toISOString().slice(0, 10)) {
      throw new Error(`expired or invalid allowlist entry: ${entry.rule} ${entry.file}`);
    }
  }
  return data.entries;
}

export function isIndexImplementationImport(target) {
  return /(?:^|\/)services\/.*(?:Service|Coordinator)(?:\.ets)?$/i.test(target) ||
    /(?:^|\/)datamanager\/(?:DataManagerFacade|DataManagerQueryEventsTool|DataManagerTypes|ModelStreamActivity|SyncMetrics|avatar\/AvatarTypes)(?:\.ets)?$/i.test(target) ||
    /(?:^|\/)components\/AiLoginGuard(?:\.ets)?$/i.test(target) ||
    /(?:^|\/)utils\/AiServiceAccess(?:\.ets)?$/i.test(target) ||
    /(?:^|\/)utils\/(?:calendar\/CalendarMemoryStore|mail\/MailStore|StartupSourceSync|CollectionReminderService|ShareImageBridge|ProfileKnockShareService|ChatCloudConfig)(?:\.ets)?$/i.test(target) ||
    /(?:^|\/)utils\/ChatToolRegistry(?:\.ets)?$/i.test(target) ||
    /(?:^|\/)ports\/model\/(?:MainCloudGateway|CloudModelConfig|CloudModelPort)(?:\.ets)?$/i.test(target) ||
    /(?:^|\/)ports\/agent\/AgentWorkspacePort(?:\.ets)?$/i.test(target);
}

export function indexArkJsonParseMatches(text, code = maskNonCode(text)) {
  const aliases = new Set();
  const imports = /\bimport\s*\{([^}]*)\}\s*from\s*['"]@kit\.ArkTS['"]/g;
  for (const match of text.matchAll(imports)) {
    if (code[match.index] === ' ') continue;
    for (const item of match[1].split(',')) {
      const alias = item.trim().match(/^JSON(?:\s+as\s+([A-Za-z_$][\w$]*))?$/);
      if (alias && alias[1]) aliases.add(alias[1]);
    }
  }
  const matches = [];
  for (const alias of aliases) {
    const pattern = new RegExp(`\\b${alias.replace(/[$]/g, '\\$&')}\\s*\\.\\s*parse\\s*\\(`, 'g');
    matches.push(...code.matchAll(pattern));
  }
  return matches;
}

export const indexForbiddenPlatformImport = /(?:from\s*|import\s*)['"][^'"]*(?:\/adapters\/|\/providers\/|@kit\.(?:NetworkKit|CameraKit|ImageKit|CoreFileKit|CryptoArchitectureKit|NotificationKit))[^'"]*['"]/g;
export const indexForbiddenBusinessTypes = /\b(?:CloudModelConfig|CloudChatMessage|CloudModelPort|ChatToolRegistry|createDefaultChatToolRegistry|AgentWorkspacePort)\b/g;

const rules = {
  index: [
    ['IDX-001', /\b(?:CloudModelClient|DataManagerFacade|DataManagerStorage|fileIo|fileUri|camera|cameraPicker|cryptoFramework|http|fs)\b/g],
    ['IDX-002', /\bnew\s+(?:\w*(?:Service|Provider|Adapter|Client|Storage|Store|Facade|UseCase|ViewModel|Port))\s*\(/g],
    ['IDX-003', /\b(?:chatCompletion\w*|chatPlanner\w*|cancelActiveRequests|setInterval)\s*\(|\bJSON\s*\.\s*parse\s*\(/g],
    ['IDX-004', indexForbiddenPlatformImport],
    ['IDX-006', indexForbiddenBusinessTypes]
  ],
  layer: [],
  composition: [
    ['COMP-001', /\bnew\s+(?:MainDataManagerService|MainSourceSyncService|MainChatRunService|MainAvatarService|MainVoiceService|MainHomeViewModel|MainDataSyncViewModel|AgentCompositionService|CloudModelClient|RecService|ProfileShare\w*Service)\s*\(/g]
  ]
};

export function scanImports(text, code, relative, violations, checkIndex = false) {
  const imports = /(?:\bfrom\s*|\bimport\s*\(?)\s*['"]([^'"]+)['"]/g;
  for (const match of text.matchAll(imports)) {
    if (code[match.index] === ' ') continue;
    const target = match[1];
    const normalized = target.startsWith('.') ? path.posix.normalize(path.posix.join(path.posix.dirname(relative), target)) : target;
    let rule = '';
    if (checkIndex) {
      if (isIndexImplementationImport(normalized)) {
        violations.push({ rule: 'IDX-005', file: relative, line: text.slice(0, match.index).split('\n').length, detail: target });
      }
      continue;
    }
    if (relative.startsWith('services/') && /(?:^|\/)pages\/Index(?:\.ets)?$/.test(normalized)) rule = 'LAYER-001';
    else if (relative.startsWith('services/') && /(?:^|\/)pages(?:\/|$)/i.test(normalized)) rule = 'LAYER-007';
    if (relative.startsWith('agent-core/') && (/^@(?:kit|ohos)\./.test(target) || /(?:^|\/)(?:pages|adapters)(?:\/|$)/i.test(normalized) ||
      target.endsWith('.ets') || (target.startsWith('.') && !path.posix.extname(normalized) &&
        !fs.existsSync(path.join(source, normalized + '.ts')) && fs.existsSync(path.join(source, normalized + '.ets'))))) rule = 'LAYER-002';
    if (relative.startsWith('ports/') && /(?:^|\/)adapters(?:\/|$)/i.test(normalized)) rule = 'LAYER-003';
    if (relative.startsWith('adapters/') && /(?:^|\/)pages(?:\/|$)/i.test(normalized)) rule = 'LAYER-004';
    if ((relative.startsWith('usecases/') || relative.startsWith('domain/')) &&
      /(?:^|\/)pages(?:\/|$)/i.test(normalized)) rule = 'LAYER-005';
    if (relative.startsWith('domain/') && /(?:^|\/)CloudModelClient(?:\.ets)?$/i.test(normalized)) rule = 'LAYER-006';
    // 架构约束：Capability 不得自建与 Harness 平行的任务生命周期、资源锁和任务级审计。
    // capabilities/ 只能通过 agent-core/task/ 使用 Harness，不得直接依赖 agent-core 的运行时与端口实现，也不得依赖页面。
    if (relative.startsWith('capabilities/') &&
      (/(?:^|\/)agent-core\/(?!task(?:\/|$))/.test(normalized) || /(?:^|\/)pages(?:\/|$)/i.test(normalized))) rule = 'LAYER-009';
    if (relative === 'services/voice/ChatVoiceOrchestrator.ets' &&
      (/^@(?:kit|ohos)\./.test(target) || /(?:^|\/)utils\/(?:voice\/|PromptSafe(?:\.ets)?$)/i.test(normalized))) {
      rule = 'LAYER-008';
    }
    if (rule) violations.push({ rule, file: relative, line: text.slice(0, match.index).split('\n').length, detail: target });
  }
}

export function runScan(groups, strict = process.argv.includes('--strict') || Boolean(process.env.CI)) {
  try {
    const allowlist = readAllowlist();
    const violations = [];
    for (const full of filesIn(source)) {
      const relative = path.relative(source, full).replaceAll('\\', '/');
      const content = fs.readFileSync(full, 'utf8');
      const code = maskNonCode(content);
      for (const group of groups) {
        if (group === 'index' && relative !== 'pages/Index.ets') continue;
        if (group === 'composition' && relative === 'composition/MainCompositionRoot.ets') continue;
        for (const [rule, pattern] of rules[group]) {
          pattern.lastIndex = 0;
          const target = rule === 'IDX-004' ? content : code;
          for (const match of target.matchAll(pattern)) {
            if (rule === 'IDX-004' && code[match.index] === ' ') continue;
            violations.push({ rule, file: relative, line: content.slice(0, match.index).split('\n').length, detail: match[0] });
          }
        }
        if (group === 'layer') scanImports(content, code, relative, violations);
        if (group === 'index') {
          scanImports(content, code, relative, violations, true);
          for (const match of indexArkJsonParseMatches(content, code)) {
            violations.push({ rule: 'IDX-003', file: relative, line: content.slice(0, match.index).split('\n').length, detail: match[0] });
          }
        }
      }
    }
    let allowed = 0;
    const pending = violations.filter((item) => {
      const matched = allowlist.some((entry) => entry.rule === item.rule && entry.file === item.file);
      if (matched) allowed++;
      return !matched;
    });
    for (const item of pending) console.log(`${item.rule} ${item.file}:${item.line} ${item.detail}`);
    console.log(`Architecture scan: ${pending.length} violations, ${allowed} allowlisted (${strict ? 'strict' : 'report'} mode)`);
    if (strict && pending.length) process.exitCode = 1;
  } catch (error) {
    console.error(`Architecture scan failed: ${error.message}`);
    process.exitCode = 1;
  }
}
