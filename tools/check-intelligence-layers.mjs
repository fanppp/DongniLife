import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

// 个人智能闭环的分层依赖门禁（docs/PersonalIntelligenceModuleDesign.md §3）。
// 依赖只能向内指向契约：contracts ← domains ← datacore ← memorycore ← proactive ← 平台层。
// 任一层都不得依赖页面、服务、Agent 运行时或平台 API；agent-core 也不得反向依赖闭环。

const source = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '../entry/src/main/ets');

const loopLayer = /^(?:contracts|domains|datacore|memorycore|proactive)$/;
const layerRules = {
  contracts: [/^intelligence\/contracts\//],
  domains: [/^intelligence\/contracts\//, /^intelligence\/domains\//, /^intelligence\/proactive\/PiScoring$/],
  datacore: [/^intelligence\/(?:contracts|domains|datacore)\//],
  memorycore: [/^intelligence\/(?:contracts|domains|datacore|memorycore)\//],
  proactive: [/^intelligence\/(?:contracts|domains|datacore|memorycore|proactive)\//, /^recommend\/RecTypes$/]
};
const forbidden = /^(?:pages|services|adapters|utils|datamanager|agents|agent-core)\//;
const har = '@personal-intelligence/core';

function filesIn(directory) {
  return fs.readdirSync(directory, { withFileTypes: true }).flatMap((entry) => {
    const full = path.join(directory, entry.name);
    if (entry.isDirectory()) return filesIn(full);
    return /\.(ets|ts)$/.test(entry.name) ? [full] : [];
  });
}

function importsOf(text) {
  const targets = [];
  for (const match of text.matchAll(/(?:\bfrom\s+|\bimport\s*\(?)\s*['"]([^'"]+)['"]/g)) targets.push(match[1]);
  return targets;
}

const relative = (full) => path.relative(source, full).replaceAll('\\', '/');
const violations = [];
const checked = new Set();

function check(file) {
  const name = relative(file);
  if (!name.startsWith('intelligence/') || checked.has(name)) return;
  checked.add(name);
  const text = fs.readFileSync(file, 'utf8');
  const layer = name.split('/')[1];
  const isLayered = loopLayer.test(layer);
  for (const target of importsOf(text)) {
    const resolved = target.startsWith('.') ? path.posix.normalize(path.posix.join(path.posix.dirname(name), target)) : target;
    if (resolved === har) {
      if (isLayered && layer !== 'datacore' && layer !== 'memorycore') {
        violations.push(`PI-LAYER-002 ${name} -> ${target} (only the HAR gateway, Data Core and Memory Core talk to the core)`);
      }
      continue;
    }
    if (!isLayered) {
      if (/^pages\//.test(resolved)) violations.push(`PI-LAYER-003 ${name} -> ${target} (intelligence platform layer must not import pages)`);
      continue;
    }
    if (/^@(?:kit|ohos)\./.test(target) || forbidden.test(resolved)) {
      violations.push(`PI-LAYER-001 ${name} -> ${target} (loop layers stay free of host, agent and platform code)`);
      continue;
    }
    if (!layerRules[layer].some((rule) => rule.test(resolved))) {
      violations.push(`PI-LAYER-004 ${name} -> ${target} (layer "${layer}" may depend only on ${layerRules[layer].join(' | ')})`);
    }
  }
}

for (const file of filesIn(source)) check(file);

// Agent 模块只经公共发布入口写入认知链路，不直接访问 HAR。
for (const file of filesIn(path.join(source, 'agents'))) {
  const name = relative(file);
  for (const target of importsOf(fs.readFileSync(file, 'utf8'))) {
    if (target === har) violations.push(`PI-LAYER-005 ${name} -> ${target} (agents publish through intelligence/PiDomainEventPublisher)`);
  }
}

// 业务服务不直接依赖认知链路的写入入口：它们只依赖端口（如 HealthMealRecordObserver），由组合根接线。
for (const file of filesIn(path.join(source, 'services'))) {
  const name = relative(file);
  for (const target of importsOf(fs.readFileSync(file, 'utf8'))) {
    if (/(?:^|\/)intelligence\//.test(target) && !/intelligence\/IntelligenceSession$/.test(target)) {
      violations.push(`PI-LAYER-006 ${name} -> ${target} (services reach the loop through ports wired in the composition root)`);
    }
  }
}

for (const violation of violations) console.log(violation);
console.log(`Intelligence layer scan: ${violations.length} violations, ${checked.size} intelligence files checked`);
if (violations.length) process.exitCode = 1;
