import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';
import { indexArkJsonParseMatches, indexForbiddenBusinessTypes, indexForbiddenPlatformImport, isIndexImplementationImport, maskNonCode, scanImports } from './architecture-scan.mjs';

const fixture = "const url = 'http://example'; // new CloudModelClient()\n" +
  '/* camera */ const text = `new RecService() ${new MainVoiceService()} ${`inner ${new CloudModelClient()}`}`;';
const masked = maskNonCode(fixture);
assert.equal(masked.length, fixture.length);
assert.doesNotMatch(masked, /http|camera|new RecService/);
assert.match(masked, /new MainVoiceService\(\)/);
assert.match(masked, /new CloudModelClient\(\)/);
const regexFixture = `const matcher = /['"\\/]new CloudModelClient\\(\\)/g;\n` +
  `const ratio = total / count; const next = new MainVoiceService();\n` +
  `const nested = \`value \${ /[}\\/]/.test(x) ? new RecService() : 0 }\`;`;
const regexMasked = maskNonCode(regexFixture);
assert.doesNotMatch(regexMasked, /new CloudModelClient/);
assert.match(regexMasked, /total \/ count/);
assert.match(regexMasked, /new MainVoiceService\(\)/);
assert.match(regexMasked, /new RecService\(\)/);
assert.equal(isIndexImplementationImport('services/data/MainSourceSyncService'), true);
assert.equal(isIndexImplementationImport('utils/mail/MailStore'), true);
assert.equal(isIndexImplementationImport('utils/CollectionReminderService'), true);
assert.equal(isIndexImplementationImport('utils/ShareImageBridge'), true);
assert.equal(isIndexImplementationImport('utils/ProfileKnockShareService'), true);
assert.equal(isIndexImplementationImport('utils/ChatCloudConfig'), true);
assert.equal(isIndexImplementationImport('ports/model/MainCloudGateway'), true);
assert.equal(isIndexImplementationImport('ports/model/CloudModelConfig'), true);
assert.equal(isIndexImplementationImport('ports/model/CloudModelPort'), true);
assert.equal(isIndexImplementationImport('utils/ChatToolRegistry'), true);
assert.equal(isIndexImplementationImport('utils/AiServiceAccess'), true);
assert.equal(isIndexImplementationImport('components/AiLoginGuard'), true);
assert.equal(isIndexImplementationImport('datamanager/DataManagerTypes'), true);
assert.equal(isIndexImplementationImport('datamanager/ModelStreamActivity'), true);
assert.equal(isIndexImplementationImport('datamanager/avatar/AvatarTypes'), true);
assert.equal(isIndexImplementationImport('ports/agent/AgentWorkspacePort'), true);
assert.equal(isIndexImplementationImport('ports/data/DataSyncLifecyclePort'), false);
assert.equal(isIndexImplementationImport('services/home/MainHomeViewModel'), false);
assert.match("import { notificationManager } from '@kit.NotificationKit';", indexForbiddenPlatformImport);
const businessFixture = `// CloudModelConfig\nconst note = 'ChatToolRegistry';\n` +
  `import { CloudChatMessage as Message } from '../ports/model/CloudModelPort';`;
assert.deepEqual([...maskNonCode(businessFixture).matchAll(indexForbiddenBusinessTypes)].map(item => item[0]), ['CloudChatMessage']);
const indexViolations = [];
scanImports(businessFixture, maskNonCode(businessFixture), 'pages/Index.ets', indexViolations, true);
assert.deepEqual(indexViolations.map(item => item.rule), ['IDX-005']);
const aliasFixture = `import { JSON as ArkJSON } from '@kit.ArkTS';\n` +
  `// ArkJSON.parse('ignored')\nconst value = ArkJSON.parse(text);`;
assert.equal(indexArkJsonParseMatches(aliasFixture).length, 1);
assert.equal(indexArkJsonParseMatches(`// import { JSON as Fake } from '@kit.ArkTS';\nFake.parse(text);`).length, 0);
const coreFixture = `export { JsonCompat } from '../../utils/JsonCompat';\n` +
  `import { ManagedEventGate } from './ManagedEventGate';\n` +
  `// import { ignored } from '../../utils/JsonCompat.ets';`;
const coreViolations = [];
scanImports(coreFixture, maskNonCode(coreFixture), 'agent-core/runtime/Test.ts', coreViolations);
assert.deepEqual(coreViolations.map(item => item.rule), ['LAYER-002']);
const voiceFixture = `import { MimoVoiceClient } from '../../utils/voice/MimoVoiceClient';\n` +
  `import { abilityAccessCtrl } from '@kit.AbilityKit';\n` +
  `import { VoiceRecognitionPort } from '../../ports/voice/VoiceRecognitionPort';`;
const voiceViolations = [];
scanImports(voiceFixture, maskNonCode(voiceFixture), 'services/voice/ChatVoiceOrchestrator.ets', voiceViolations);
assert.deepEqual(voiceViolations.map(item => item.rule), ['LAYER-008', 'LAYER-008']);
// 架构约束：Capability 只经 agent-core/task 使用 Harness，不得直接依赖运行时实现或页面
const capabilityFixture = "import { TaskManager } from '../../agent-core/task/TaskManager';\n" +
  "import { ManagedOperation } from '../../agent-core/runtime/OperationLifecycle';\n" +
  "import { TaskPage } from '../../pages/task/TaskPage';\n";
const capabilityViolations = [];
scanImports(capabilityFixture, maskNonCode(capabilityFixture), 'capabilities/mobile/X.ets', capabilityViolations);
assert.deepEqual(capabilityViolations.map(item => item.rule), ['LAYER-009', 'LAYER-009']);

const scanner = fileURLToPath(new URL('./index_boundary_scan.mjs', import.meta.url));
const baseEnv = { ...process.env };
delete baseEnv.CI;

function run(args, env) {
  const result = spawnSync(process.execPath, [scanner, ...args], { encoding: 'utf8', env });
  assert.equal(result.error, undefined);
  return result;
}

const report = run(['--report'], baseEnv);
assert.equal(report.status, 0);
assert.match(report.stdout, /\d+ violations, \d+ allowlisted \(report mode\)/);
const strict = run(['--strict'], baseEnv);
assert.match(strict.stdout, /\d+ violations, \d+ allowlisted \(strict mode\)/);
const count = Number(strict.stdout.match(/Architecture scan: (\d+) violations/)?.[1]);
assert.ok(Number.isFinite(count));
assert.equal(strict.status, count === 0 ? 0 : 1);
const defaultMode = run([], baseEnv);
assert.match(defaultMode.stdout, /\(strict mode\)/);
assert.equal(defaultMode.status, count === 0 ? 0 : 1);
const ci = run(['--report'], { ...baseEnv, CI: 'true' });
assert.match(ci.stdout, /\(strict mode\)/);
assert.equal(ci.status, count === 0 ? 0 : 1);
console.log('Architecture gate mode checks passed');
