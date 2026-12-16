import assert from 'node:assert/strict';
import fs from 'node:fs/promises';
import { stripTypeScriptTypes } from 'node:module';

const sourceUrl = new URL('../entry/src/main/ets/agent-core/runtime/OperationLifecycle.ts', import.meta.url);
const lifecycleSource = await fs.readFile(sourceUrl, 'utf8');
const eventGateSource = await fs.readFile(new URL('../entry/src/main/ets/agent-core/runtime/ManagedEventGate.ts', import.meta.url), 'utf8');
const source = eventGateSource + '\n' + lifecycleSource.replace(/^(?:import|export) \{[^}]*\} from '\.\/ManagedEventGate';\s*/gm, '');
const code = stripTypeScriptTypes(source, { mode: 'strip' });
// 共享：ChatActionCard 真实模块（卡片协议解析 + 转发层盖章）。多个被测文件引用其符号，
// harness 剥 import 后需显式注入；这里加载真代码而非 stub，stamp/latest 行为一并被验证。
let actionCardSource = await fs.readFile(new URL('../entry/src/main/ets/domain/chat/ChatActionCard.ets', import.meta.url), 'utf8');
actionCardSource = actionCardSource.replace(/import\s*\{[^}]*\}\s*from\s*['"][^'"]+['"];\s*/g, '');
// 共享：MCP 工具访问策略（默认拒绝 + glob 匹配），真模块加载供策略测试与 Runtime 切片复用。
let mcpPolicySource = await fs.readFile(new URL('../entry/src/main/ets/agent-core/plugins/mcp/McpToolPolicy.ts', import.meta.url), 'utf8');
const __mcpPolicy = await import(`data:text/javascript;base64,${Buffer.from(stripTypeScriptTypes(mcpPolicySource, { mode: 'strip' })).toString('base64')}`);
globalThis.__mcpPolicy = __mcpPolicy;

const __actionCard = await import(`data:text/javascript;base64,${Buffer.from(stripTypeScriptTypes('const parseJsonCompat = JSON.parse, stringifyJsonCompat = JSON.stringify;\n' + actionCardSource, { mode: 'strip' })).toString('base64')}`);
const ACTION_CARD_PRELUDE = 'const CHAT_ACTION_CARD_PROTOCOL_PROMPT = globalThis.__actionCard.CHAT_ACTION_CARD_PROTOCOL_PROMPT, ' +
  'buildChatActionCardBlock = globalThis.__actionCard.buildChatActionCardBlock, ' +
  'stampChatActionCardAgent = globalThis.__actionCard.stampChatActionCardAgent, ' +
  'latestChatActionCardAgent = globalThis.__actionCard.latestChatActionCardAgent, ' +
  'parseChatActionCards = globalThis.__actionCard.parseChatActionCards, stripChatActionCardBlocks = globalThis.__actionCard.stripChatActionCardBlocks;\n';
globalThis.__actionCard = __actionCard;

const { ManagedOperation, ManagedResourceRegistry, ManagedEventGate } = await import(`data:text/javascript;base64,${Buffer.from(code).toString('base64')}`);
let agentScopeSource = await fs.readFile(new URL('../entry/src/main/ets/agent-core/runtime/AgentScope.ts', import.meta.url), 'utf8');
agentScopeSource = agentScopeSource.replace(/import\s*\{[^}]*\}\s*from\s*['"][^'"]+['"];\s*/g, '');
const { ResourceScope } = await import(`data:text/javascript;base64,${Buffer.from(stripTypeScriptTypes(agentScopeSource, { mode: 'strip' })).toString('base64')}`);
const pageCleanupSource = await fs.readFile(new URL('../entry/src/main/ets/domain/home/PageCleanup.ets', import.meta.url), 'utf8');
let audioPlaybackSource = await fs.readFile(new URL('../entry/src/main/ets/utils/voice/HarmonyAudioPlayback.ets', import.meta.url), 'utf8');
audioPlaybackSource = audioPlaybackSource.replace(/import\s*\{[^}]*\}\s*from\s*['"][^'"]+['"];\s*/g, '');
audioPlaybackSource = audioPlaybackSource.replace(/export\s*\{[^}]*\}\s*from\s*['"][^'"]+['"];\s*/g, '');
globalThis.__audioMedia = {}; globalThis.__audioFiles = {};
const { HarmonyAudioPlayback } = await import(`data:text/javascript;base64,${Buffer.from(stripTypeScriptTypes(
  `const media = globalThis.__audioMedia, fileIo = globalThis.__audioFiles, AppLogger = { warnCause() {} };\n` + audioPlaybackSource, { mode: 'strip' })).toString('base64')}`);
let pcmPlaybackSource = await fs.readFile(new URL('../entry/src/main/ets/utils/voice/HarmonyPcmStreamPlayback.ets', import.meta.url), 'utf8');
pcmPlaybackSource = pcmPlaybackSource.replace(/import\s*\{[^}]*\}\s*from\s*['"][^'"]+['"];\s*/g, '');
pcmPlaybackSource = pcmPlaybackSource.replace(/export\s*\{[^}]*\}\s*from\s*['"][^'"]+['"];\s*/g, '');
globalThis.__pcmAudio = { AudioSamplingRate: { SAMPLE_RATE_24000: 1 }, AudioChannel: { CHANNEL_1: 1 },
  AudioSampleFormat: { SAMPLE_FORMAT_S16LE: 1 }, AudioEncodingType: { ENCODING_TYPE_RAW: 1 }, StreamUsage: { STREAM_USAGE_MUSIC: 1 } };
const { HarmonyPcmStreamPlayback } = await import(`data:text/javascript;base64,${Buffer.from(stripTypeScriptTypes(
  `const audio = globalThis.__pcmAudio, AppLogger = { warnCause() {} };\n` + pcmPlaybackSource, { mode: 'strip' })).toString('base64')}`);
let asrSource = await fs.readFile(new URL('../entry/src/main/ets/utils/voice/HarmonySpeechRecognizerAsrProvider.ets', import.meta.url), 'utf8');
asrSource = asrSource.replace(/import\s*\{[^}]*\}\s*from\s*['"][^'"]+['"];\s*/g, '');
asrSource = asrSource.replace(/export\s*\{[^}]*\}\s*from\s*['"][^'"]+['"];\s*/g, '');
globalThis.__asrRecognizer = {};
const { HarmonySpeechRecognizerAsrProvider } = await import(`data:text/javascript;base64,${Buffer.from(stripTypeScriptTypes(
  `const speechRecognizer = globalThis.__asrRecognizer, AppLogger = { warnCause() {} };\n` + asrSource, { mode: 'strip' })).toString('base64')}`);
let mimoSource = await fs.readFile(new URL('../entry/src/main/ets/utils/voice/MimoVoiceClient.ets', import.meta.url), 'utf8');
mimoSource = mimoSource.replace(/import\s*\{[^}]*\}\s*from\s*['"][^'"]+['"];\s*/g, '');
mimoSource = mimoSource.replace(/export\s*\{[^}]*\}\s*from\s*['"][^'"]+['"];\s*/g, '');
globalThis.__mimoRequests = {};
const { MimoVoiceClient } = await import(`data:text/javascript;base64,${Buffer.from(stripTypeScriptTypes(
  `const AppRequests = globalThis.__mimoRequests, AiServiceAccess = { requireAllowed() {}, isAllowed: () => true }, AI_LOGIN_REQUIRED_MESSAGE = 'login';\n` +
  `const http = { RequestMethod: { POST: 'POST' }, HttpDataType: { STRING: 1 } }, ArkJSON = JSON, util = { TextDecoder: { create: () => ({}) }, Base64Helper: class {} };\n` +
  `const normalizeVoiceTtsPreset = value => value, parseJsonCompat = JSON.parse, decodeUtf8Compat = () => '';\n` + mimoSource,
  { mode: 'strip' })).toString('base64')}`);
const voiceOrchestratorSource = await fs.readFile(new URL('../entry/src/main/ets/services/voice/ChatVoiceOrchestrator.ets', import.meta.url), 'utf8');
const permissionStart = voiceOrchestratorSource.indexOf('  private async ensureMicrophonePermission():');
const permissionEnd = voiceOrchestratorSource.indexOf('  private async startVoiceInput():', permissionStart);
assert.ok(permissionStart >= 0 && permissionEnd > permissionStart);
const { VoicePermissionTest } = await import(`data:text/javascript;base64,${Buffer.from(stripTypeScriptTypes(
  `const showToastSafely = message => globalThis.__voicePermissionMessages.push(message); class VoicePermissionTest {\n` +
  `constructor(port) { this.microphonePermission = port; this.host = { showMessage: showToastSafely }; }\n` + voiceOrchestratorSource.slice(permissionStart, permissionEnd) +
  '\n} export { VoicePermissionTest };', { mode: 'strip' })).toString('base64')}`);
let voiceAssetSource = await fs.readFile(new URL('../entry/src/main/ets/adapters/voice/VoiceTtsAssetAdapter.ets', import.meta.url), 'utf8');
voiceAssetSource = voiceAssetSource.replace(/import\s+(?:\{[^}]*\}|\w+)\s+from\s+['"][^'"]+['"];\s*/g, '');
globalThis.__voiceAssetDeps = { fs: {}, ChatSessionStorage: {}, util: { Base64Helper: class {
  decodeSync() { return new Uint8Array([1]); }
} }, buildPcm16WavBytes: () => new Uint8Array([1]), concatPcmChunks: () => new Uint8Array([1]) };
const { VoiceTtsAssetAdapter } = await import(`data:text/javascript;base64,${Buffer.from(stripTypeScriptTypes(
  `const { fs, ChatSessionStorage, util, buildPcm16WavBytes, concatPcmChunks } = globalThis.__voiceAssetDeps;\n` + voiceAssetSource,
  { mode: 'strip' })).toString('base64')}`);
const voiceInputStart = voiceOrchestratorSource.indexOf('  private async startVoiceInput():');
const voiceInputEnd = voiceOrchestratorSource.indexOf('  private voiceTurnActive(', voiceInputStart);
assert.ok(voiceInputStart >= 0 && voiceInputEnd > voiceInputStart);
const { VoiceAuthorizationTest } = await import(`data:text/javascript;base64,${Buffer.from(stripTypeScriptTypes(
  `const nextVoiceInputStartGeneration = value => value + 1; class VoiceAuthorizationTest {\n` +
  `constructor(authorization, permission) { this.authorization = authorization; this.ensureMicrophonePermission = permission; this.voiceInputStartGeneration = 0; }\n` +
  `clearVoiceInputStopFallbackTimer() {} voiceInputStartActive() { throw new Error('recording started'); }\n` +
  voiceOrchestratorSource.slice(voiceInputStart, voiceInputEnd) + '\n} export { VoiceAuthorizationTest };',
  { mode: 'strip' })).toString('base64')}`);
const voiceFallbackStart = voiceOrchestratorSource.indexOf('  private clearVoiceInputStopFallbackTimer():');
const voiceFallbackEnd = voiceOrchestratorSource.indexOf('  private shouldHandleVoiceTranscriptComplete(', voiceFallbackStart);
assert.ok(voiceFallbackStart >= 0 && voiceFallbackEnd > voiceFallbackStart);
const { VoiceFallbackTest } = await import(`data:text/javascript;base64,${Buffer.from(stripTypeScriptTypes(
  `const VOICE_INPUT_STOP_FALLBACK_MS = 1500; class VoiceFallbackTest {\n` +
  `constructor(scheduler) { this.scheduler = scheduler; this.voiceInputStopFallbackTimer = null; ` +
  `this.voiceInputStopFallbackGeneration = 0; this.voiceController = { snapshot: () => this.current }; this.finished = 0; }\n` +
  `finishVoiceInputWithoutTranscript() { this.finished++; }\n` + voiceOrchestratorSource.slice(voiceFallbackStart, voiceFallbackEnd) +
  '\n} export { VoiceFallbackTest };', { mode: 'strip' })).toString('base64')}`);
const voiceStreamStart = voiceOrchestratorSource.indexOf('  private async playStreamingVoiceAudio(');
const voiceStreamEnd = voiceOrchestratorSource.indexOf('  private handleVoicePlaybackCompleted(', voiceStreamStart);
assert.ok(voiceStreamStart >= 0 && voiceStreamEnd > voiceStreamStart);
const { VoiceStreamStartTest } = await import(`data:text/javascript;base64,${Buffer.from(stripTypeScriptTypes(
  `const createTtsVoiceMetadata = () => ({}); class VoiceStreamStartTest {\n` +
  `constructor() { this.clock = { nowMs: () => 123 }; }\n` +
  voiceOrchestratorSource.slice(voiceStreamStart, voiceStreamEnd) + '\n} export { VoiceStreamStartTest };',
  { mode: 'strip' })).toString('base64')}`);
const { runPageCleanup } = await import(`data:text/javascript;base64,${Buffer.from(stripTypeScriptTypes(pageCleanupSource, { mode: 'strip' })).toString('base64')}`);
let pageResourceSource = await fs.readFile(new URL('../entry/src/main/ets/services/home/PageResourceCoordinator.ets', import.meta.url), 'utf8');
pageResourceSource = pageResourceSource.replace(/import\s*\{[^}]*\}\s*from\s*['"][^'"]+['"];\s*/g, '');
const { PageResourceCoordinator } = await import(`data:text/javascript;base64,${Buffer.from(stripTypeScriptTypes(
  pageCleanupSource + '\n' + pageResourceSource, { mode: 'strip' })).toString('base64')}`);
globalThis.__makePageResources = page => new PageResourceCoordinator({
  readiness: () => page.mainDataSyncViewModel.invalidateReadiness(), syncInvalidate: () => page.mainDataSyncViewModel.invalidateCurrent(),
  mail: () => page.mainSourceSyncService.cancelMail(), dataSync: () => page.mainDataManagerService.cancelSync(),
  avatar: () => { if (page.mainAvatarService) page.mainAvatarService.cancel(); }, profileCancel: () => page.cancelProfileShareAnalysis(),
  homeCancel: () => page.invalidateHomeAi(), chatCancel: () => page.cancelCurrentCloudChat(),
  chatRevoke: () => page.mainChatRunState.revokeAll(), voice: () => page.mainVoiceService.release('main-index'),
  async settleChat() { return true; }, async settleSync() { return true; }, async settleAvatar() { return true; },
  async settleVoice() { return true; }, async settleShare() { return true; }, async settleHome() { return true; },
  async settleRecommendation() { return true; }, agentCancel() {}, async settleAgent() { return true; }, report() {} });
let agentScopeFactorySource = await fs.readFile(new URL('../entry/src/main/ets/agent-core/module/AgentScopeFactory.ts', import.meta.url), 'utf8');
agentScopeFactorySource = agentScopeFactorySource.replace(/import\s*\{[^}]*\}\s*from\s*['"][^'"]+['"];\s*/g, '');
const { AgentScopeFactory: TestAgentScopeFactory } = await import(`data:text/javascript;base64,${Buffer.from(stripTypeScriptTypes(agentScopeSource + '\n' + agentScopeFactorySource, { mode: 'strip' })).toString('base64')}`);
let atomicWriterSource = await fs.readFile(new URL('../entry/src/main/ets/adapters/agent/AtomicTextWriter.ets', import.meta.url), 'utf8');
atomicWriterSource = atomicWriterSource.replace(/^import .*;\s*$/gm, '');
const atomicWriterCode = stripTypeScriptTypes(`const fs = { AtomicFile: class { constructor(path) { return globalThis.__atomicWriterTest.create(path); } } };\n` + atomicWriterSource, { mode: 'strip' });
const { AtomicTextWriter } = await import(`data:text/javascript;base64,${Buffer.from(atomicWriterCode).toString('base64')}`);
const dataStorageSource = await fs.readFile(new URL('../entry/src/main/ets/datamanager/DataManagerStorage.ets', import.meta.url), 'utf8');
const strictReadStart = dataStorageSource.indexOf('  readTextForUpdate(');
const strictReadEnd = dataStorageSource.indexOf('  writeText(', strictReadStart);
assert.ok(strictReadStart >= 0 && strictReadEnd > strictReadStart);
const strictReadCode = stripTypeScriptTypes(`const fs = globalThis.__strictReadFs; class StrictReadTest { decodeText(bytes) { return new TextDecoder().decode(bytes); }\n` +
  dataStorageSource.slice(strictReadStart, strictReadEnd) + `}\nexport { StrictReadTest };`, { mode: 'strip' });
globalThis.__strictReadFs = { OpenMode: { READ_ONLY: 0 } };
const { StrictReadTest } = await import(`data:text/javascript;base64,${Buffer.from(strictReadCode).toString('base64')}`);
const promptDateSource = await fs.readFile(new URL('../entry/src/main/ets/utils/DateUtils.ets', import.meta.url), 'utf8');
let promptPortSource = await fs.readFile(new URL('../entry/src/main/ets/ports/chat/ChatSystemPromptPort.ets', import.meta.url), 'utf8');
let promptTemplateSource = await fs.readFile(new URL('../entry/src/main/ets/usecases/chat/MainChatPromptService.ets', import.meta.url), 'utf8');
let promptUseCaseSource = await fs.readFile(new URL('../entry/src/main/ets/usecases/chat/ChatSystemPromptUseCase.ets', import.meta.url), 'utf8');
promptPortSource = promptPortSource.replace(/import\s*\{[^}]*\}\s*from\s*['"][^'"]+['"];\s*/g, '');
promptTemplateSource = promptTemplateSource.replace(/import\s*\{[^}]*\}\s*from\s*['"][^'"]+['"];\s*/g, '');
promptUseCaseSource = promptUseCaseSource.replace(/import\s*\{[^}]*\}\s*from\s*['"][^'"]+['"];\s*/g, '');
const promptCode = stripTypeScriptTypes(ACTION_CARD_PRELUDE + promptDateSource + '\n' + promptPortSource + '\n' + promptTemplateSource + '\n' + promptUseCaseSource, { mode: 'strip' });
const { ChatSystemPromptUseCase } = await import(`data:text/javascript;base64,${Buffer.from(promptCode).toString('base64')}`);
let configuredSourceUseCase = await fs.readFile(new URL('../entry/src/main/ets/usecases/data/ConfiguredSourceSyncUseCase.ets', import.meta.url), 'utf8');
configuredSourceUseCase = configuredSourceUseCase.replace(/import\s*\{[^}]*\}\s*from\s*['"][^'"]+['"];\s*/g, '');
configuredSourceUseCase = `class ConfiguredSourceSyncPort {} class SyncCancelledError extends Error { constructor() { super('cancelled'); } }\n` + configuredSourceUseCase;
const configuredSourceCode = stripTypeScriptTypes(configuredSourceUseCase, { mode: 'strip' });
const { ConfiguredSourceSyncUseCase } = await import(`data:text/javascript;base64,${Buffer.from(configuredSourceCode).toString('base64')}`);
let memoryRefreshSource = await fs.readFile(new URL('../entry/src/main/ets/usecases/data/MemoryRefreshUseCase.ets', import.meta.url), 'utf8');
memoryRefreshSource = memoryRefreshSource.replace(/import\s*\{[^}]*\}\s*from\s*['"][^'"]+['"];\s*/g, '');
const memoryRefreshCode = stripTypeScriptTypes(`class MemorySyncStagePort {} class SyncCancelledError extends Error { constructor() { super('cancelled'); } }\n` + memoryRefreshSource, { mode: 'strip' });
const { MemoryRefreshUseCase } = await import(`data:text/javascript;base64,${Buffer.from(memoryRefreshCode).toString('base64')}`);
let sourceMemoryUseCase = await fs.readFile(new URL('../entry/src/main/ets/usecases/data/SourceMemoryRefreshUseCase.ets', import.meta.url), 'utf8');
sourceMemoryUseCase = sourceMemoryUseCase.replace(/import\s*\{[^}]*\}\s*from\s*['"][^'"]+['"];\s*/g, '');
const sourceMemoryUseCaseCode = stripTypeScriptTypes(`class SourceMemoryRefreshPort {} class SyncCancelledError extends Error { constructor() { super('cancelled'); } }\n` + sourceMemoryUseCase, { mode: 'strip' });
const { SourceMemoryRefreshUseCase } = await import(`data:text/javascript;base64,${Buffer.from(sourceMemoryUseCaseCode).toString('base64')}`);
let startupActionsSource = await fs.readFile(new URL('../entry/src/main/ets/usecases/data/StartupSourceActionsUseCase.ets', import.meta.url), 'utf8');
startupActionsSource = startupActionsSource.replace(/import\s*\{[^}]*\}\s*from\s*['"][^'"]+['"];\s*/g, '');
const startupActionsCode = stripTypeScriptTypes(`class SyncCancelledError extends Error { constructor() { super('cancelled'); } }\n` + startupActionsSource, { mode: 'strip' });
const { StartupSourceActionsUseCase } = await import(`data:text/javascript;base64,${Buffer.from(startupActionsCode).toString('base64')}`);
let manualOutcomeSource = await fs.readFile(new URL('../entry/src/main/ets/services/data/DataSyncManualOutcomePolicy.ets', import.meta.url), 'utf8');
manualOutcomeSource = manualOutcomeSource.replace(/import\s*\{[^}]*\}\s*from\s*['"][^'"]+['"];\s*/g, '');
const { DataSyncManualOutcomePolicy } = await import(`data:text/javascript;base64,${Buffer.from(stripTypeScriptTypes(manualOutcomeSource, { mode: 'strip' })).toString('base64')}`);
let startupPreparationSource = await fs.readFile(new URL('../entry/src/main/ets/usecases/data/StartupSourcePreparationUseCase.ets', import.meta.url), 'utf8');
startupPreparationSource = startupPreparationSource.replace(/import\s*\{[^}]*\}\s*from\s*['"][^'"]+['"];\s*/g, '');
const { StartupSourcePreparationUseCase } = await import(`data:text/javascript;base64,${Buffer.from(stripTypeScriptTypes(startupPreparationSource, { mode: 'strip' })).toString('base64')}`);
let singleSourceSyncSource = await fs.readFile(new URL('../entry/src/main/ets/usecases/data/SingleSourceSyncUseCase.ets', import.meta.url), 'utf8');
singleSourceSyncSource = singleSourceSyncSource.replace(/import\s*\{[^}]*\}\s*from\s*['"][^'"]+['"];\s*/g, '');
const singleSourceSyncCode = stripTypeScriptTypes(`class SyncCancelledError extends Error { constructor() { super('cancelled'); } }\n` + singleSourceSyncSource, { mode: 'strip' });
const { SingleSourceSyncUseCase } = await import(`data:text/javascript;base64,${Buffer.from(singleSourceSyncCode).toString('base64')}`);
let startupConsentSource = await fs.readFile(new URL('../entry/src/main/ets/usecases/data/StartupConsentUseCase.ets', import.meta.url), 'utf8');
startupConsentSource = startupConsentSource.replace(/import\s*\{[^}]*\}\s*from\s*['"][^'"]+['"];\s*/g, '');
const { StartupConsentUseCase } = await import(`data:text/javascript;base64,${Buffer.from(stripTypeScriptTypes(startupConsentSource, { mode: 'strip' })).toString('base64')}`);
let startupConsentBindingsSource = await fs.readFile(new URL('../entry/src/main/ets/ports/data/StartupConsentPort.ets', import.meta.url), 'utf8');
startupConsentBindingsSource = startupConsentBindingsSource.replace(/import\s*\{[^}]*\}\s*from\s*['"][^'"]+['"];\s*/g, '');
const { StartupConsentBindings } = await import(`data:text/javascript;base64,${Buffer.from(stripTypeScriptTypes(startupConsentBindingsSource, { mode: 'strip' })).toString('base64')}`);
const indexConsentSource = await fs.readFile(new URL('../entry/src/main/ets/pages/Index.ets', import.meta.url), 'utf8');
assert.equal(/mainChat\.(sendWithPreflight|cancel)\(/.test(indexConsentSource), false);
assert.equal(/chatAttachments\.(takePhoto|pickPhotos)\(/.test(indexConsentSource), false);
assert.equal(/profileShareViewModel\.receive\(/.test(indexConsentSource), false);
assert.equal(/recommendation\.(initialize|refresh|feedback|expressDetected)\(/.test(indexConsentSource), false);
assert.equal(/mainAgentViewModel\.(detail|history|clear|pickImages|send)\(/.test(indexConsentSource), false);
assert.equal(/mainAvatar\.invalidate\(/.test(indexConsentSource), false);
assert.equal(/chatAttachments\.(invalidateSelection|clear)\(/.test(indexConsentSource), false);
assert.equal(/mainVoice\.release\(/.test(indexConsentSource), false);
assert.equal(/mainVoice\.snapshot\(/.test(indexConsentSource), false);
assert.equal(/mainHomeViewModel\.(executeSuggestionRefresh|executeComfortRefresh|replyToCurrentConcern|setRecommendationCompleted|load|refreshProfileForDate|startDateRefresh|seedHomeProjection)\(/.test(indexConsentSource), false);
let chatVoiceActionsSource = await fs.readFile(new URL('../entry/src/main/ets/services/chat/ChatVoiceActions.ets', import.meta.url), 'utf8');
chatVoiceActionsSource = chatVoiceActionsSource.replace(/import\s*\{[^}]*\}\s*from\s*['"][^'"]+['"];\s*/g, '');
const { ChatVoiceActions } = await import(`data:text/javascript;base64,${Buffer.from(stripTypeScriptTypes(chatVoiceActionsSource, { mode: 'strip' })).toString('base64')}`);
let chatAttachmentActionsSource = await fs.readFile(new URL('../entry/src/main/ets/services/chat/ChatAttachmentActions.ets', import.meta.url), 'utf8');
chatAttachmentActionsSource = chatAttachmentActionsSource.replace(/import\s*\{[^}]*\}\s*from\s*['"][^'"]+['"];\s*/g, '');
const { ChatAttachmentActions } = await import(`data:text/javascript;base64,${Buffer.from(stripTypeScriptTypes(chatAttachmentActionsSource, { mode: 'strip' })).toString('base64')}`);
let chatConversationActionsSource = await fs.readFile(new URL('../entry/src/main/ets/services/chat/ChatConversationActions.ets', import.meta.url), 'utf8');
chatConversationActionsSource = chatConversationActionsSource.replace(/import\s*\{[^}]*\}\s*from\s*['"][^'"]+['"];\s*/g, '');
const { ChatConversationActions } = await import(`data:text/javascript;base64,${Buffer.from(stripTypeScriptTypes(chatConversationActionsSource, { mode: 'strip' })).toString('base64')}`);
let profileShareActionsSource = await fs.readFile(new URL('../entry/src/main/ets/services/share/ProfileShareActions.ets', import.meta.url), 'utf8');
profileShareActionsSource = profileShareActionsSource.replace(/import\s*\{[^}]*\}\s*from\s*['"][^'"]+['"];\s*/g, '');
const { ProfileShareActions } = await import(`data:text/javascript;base64,${Buffer.from(stripTypeScriptTypes(profileShareActionsSource, { mode: 'strip' })).toString('base64')}`);
let agentNavigationActionsSource = await fs.readFile(new URL('../entry/src/main/ets/services/agent/AgentNavigationActions.ets', import.meta.url), 'utf8');
agentNavigationActionsSource = agentNavigationActionsSource.replace(/import\s*\{[^}]*\}\s*from\s*['"][^'"]+['"];\s*/g, '');
const { AgentNavigationActions } = await import(`data:text/javascript;base64,${Buffer.from(stripTypeScriptTypes(agentNavigationActionsSource, { mode: 'strip' })).toString('base64')}`);
let agentPageActionsSource = await fs.readFile(new URL('../entry/src/main/ets/services/agent/AgentPageActions.ets', import.meta.url), 'utf8');
agentPageActionsSource = agentPageActionsSource.replace(/import\s*\{[^}]*\}\s*from\s*['"][^'"]+['"];\s*/g, '');
const { AgentPageActions } = await import(`data:text/javascript;base64,${Buffer.from(stripTypeScriptTypes(agentPageActionsSource, { mode: 'strip' })).toString('base64')}`);
let recommendationPageActionsSource = await fs.readFile(new URL('../entry/src/main/ets/services/recommend/RecommendationPageActions.ets', import.meta.url), 'utf8');
recommendationPageActionsSource = recommendationPageActionsSource.replace(/import\s*\{[^}]*\}\s*from\s*['"][^'"]+['"];\s*/g, '');
const { RecommendationPageActions } = await import(`data:text/javascript;base64,${Buffer.from(stripTypeScriptTypes(recommendationPageActionsSource, { mode: 'strip' })).toString('base64')}`);
let settingsPageActionsSource = await fs.readFile(new URL('../entry/src/main/ets/services/settings/SettingsPageActions.ets', import.meta.url), 'utf8');
settingsPageActionsSource = settingsPageActionsSource.replace(/import\s*\{[^}]*\}\s*from\s*['"][^'"]+['"];\s*/g, '');
const { SettingsPageActions } = await import(`data:text/javascript;base64,${Buffer.from(stripTypeScriptTypes(settingsPageActionsSource, { mode: 'strip' })).toString('base64')}`);
let homePageActionsSource = await fs.readFile(new URL('../entry/src/main/ets/services/home/HomePageActions.ets', import.meta.url), 'utf8');
homePageActionsSource = homePageActionsSource.replace(/import\s*\{[^}]*\}\s*from\s*['"][^'"]+['"];\s*/g, '');
const { HomePageActions } = await import(`data:text/javascript;base64,${Buffer.from(stripTypeScriptTypes(homePageActionsSource, { mode: 'strip' })).toString('base64')}`);
let avatarPageActionsSource = await fs.readFile(new URL('../entry/src/main/ets/services/avatar/AvatarPageActions.ets', import.meta.url), 'utf8');
avatarPageActionsSource = avatarPageActionsSource.replace(/import\s*\{[^}]*\}\s*from\s*['"][^'"]+['"];\s*/g, '');
const { AvatarPageActions } = await import(`data:text/javascript;base64,${Buffer.from(stripTypeScriptTypes(avatarPageActionsSource, { mode: 'strip' })).toString('base64')}`);
let syncProgressActionsSource = await fs.readFile(new URL('../entry/src/main/ets/services/data/SyncProgressActions.ets', import.meta.url), 'utf8');
syncProgressActionsSource = syncProgressActionsSource.replace(/import\s*\{[^}]*\}\s*from\s*['"][^'"]+['"];\s*/g, '');
const { SyncProgressActions } = await import(`data:text/javascript;base64,${Buffer.from(stripTypeScriptTypes(syncProgressActionsSource, { mode: 'strip' })).toString('base64')}`);
let startupSyncActionsSource = await fs.readFile(new URL('../entry/src/main/ets/services/data/StartupSyncActions.ets', import.meta.url), 'utf8');
startupSyncActionsSource = startupSyncActionsSource.replace(/import\s*\{[^}]*\}\s*from\s*['"][^'"]+['"];\s*/g, '');
const { StartupSyncActions } = await import(`data:text/javascript;base64,${Buffer.from(stripTypeScriptTypes(startupSyncActionsSource, { mode: 'strip' })).toString('base64')}`);
let sourceSyncPageActionsSource = await fs.readFile(new URL('../entry/src/main/ets/services/data/SourceSyncPageActions.ets', import.meta.url), 'utf8');
sourceSyncPageActionsSource = sourceSyncPageActionsSource.replace(/import\s*\{[^}]*\}\s*from\s*['"][^'"]+['"];\s*/g, '');
const { SourceSyncPageActions } = await import(`data:text/javascript;base64,${Buffer.from(stripTypeScriptTypes(sourceSyncPageActionsSource, { mode: 'strip' })).toString('base64')}`);
let chatSessionActionsSource = await fs.readFile(new URL('../entry/src/main/ets/services/chat/ChatSessionActions.ets', import.meta.url), 'utf8');
chatSessionActionsSource = chatSessionActionsSource.replace(/import\s*\{[^}]*\}\s*from\s*['"][^'"]+['"];\s*/g, '');
const { ChatSessionActions } = await import(`data:text/javascript;base64,${Buffer.from(stripTypeScriptTypes(chatSessionActionsSource, { mode: 'strip' })).toString('base64')}`);
const calendarConsentStart = indexConsentSource.indexOf('  private async offerCalendarConsent(');
const calendarConsentEnd = indexConsentSource.indexOf('  private openCollectionReminderTask(', calendarConsentStart);
assert.ok(calendarConsentStart >= 0 && calendarConsentEnd > calendarConsentStart);
const calendarConsentCode = stripTypeScriptTypes(`const showCalendarConsentDialog = (...args) => globalThis.__calendarConsentTest.dialog(...args);\n` +
  `class CalendarConsentTest { constructor(service) { this.mainSourceSyncService = service; this.sourceSyncActions = service; this.filesDir = '/files'; this.pageLifecycleState = { visible: true }; this.pageLifecycle = { disposed: false, generation: 1, instance: 1 }; } getUIContext() { return {}; }\n` +
  indexConsentSource.slice(calendarConsentStart, calendarConsentEnd) + `}\nexport { CalendarConsentTest };`, { mode: 'strip' });
const { CalendarConsentTest } = await import(`data:text/javascript;base64,${Buffer.from(calendarConsentCode).toString('base64')}`);
const syncCallbacksStart = indexConsentSource.indexOf('  private dataSyncLifecycleCallbacks(');
const syncCallbacksEnd = indexConsentSource.indexOf('  private async retryMemoryOperation(', syncCallbacksStart);
assert.ok(syncCallbacksStart >= 0 && syncCallbacksEnd > syncCallbacksStart);
const pageSyncCode = stripTypeScriptTypes(`class PageSyncTest { constructor(viewModel) { this.mainDataSyncViewModel = viewModel; this.pageLifecycleState = { visible: true }; this.refreshes = 0; this.stops = 0; }\n` +
  `stopMemoryProgressTimer() { this.stops++; } startMemoryProgressTimer() {} refreshModelActivities() { this.refreshes++; }\n` +
  indexConsentSource.slice(syncCallbacksStart, syncCallbacksEnd) + `}\nexport { PageSyncTest };`, { mode: 'strip' });
const { PageSyncTest } = await import(`data:text/javascript;base64,${Buffer.from(pageSyncCode).toString('base64')}`);
const startupPageStart = indexConsentSource.indexOf('  private async syncDailyStartupSources(');
const startupPageEnd = indexConsentSource.indexOf('  private updateStartupSourceProgress(', startupPageStart);
assert.ok(startupPageStart >= 0 && startupPageEnd > startupPageStart);
const startupPageCode = stripTypeScriptTypes(`const AiServiceAccess = { isAllowed: () => true }; class SyncCancelledError extends Error {}\n` +
  `class StartupPageTest { constructor(preparation, vm) { this.aiAccess = { isAllowed: () => true }; this.mainDataSyncViewModel = vm; vm.prepareStartupSync = preparation.prepare.bind(preparation); this.mainDataManagerService = { isReady: () => true }; this.dataManagerActions = { isReady: () => true }; this.pageLifecycleState = { visible: true }; this.dataSyncState = { running: false, failed: false }; this.filesDir = '/files'; this.pageLifecycle = { instance: 0, generation: 0, accountGeneration: 0, foregroundGuard: () => { const instance = this.pageLifecycle.instance, generation = this.pageLifecycle.generation, account = this.pageLifecycle.accountGeneration; return () => this.pageLifecycleState.visible && instance === this.pageLifecycle.instance && generation === this.pageLifecycle.generation && account === this.pageLifecycle.accountGeneration; } }; this.starts = 0; this.reloads = 0; }\n` +
  `dataSyncLifecycleCallbacks() { return {}; } reloadDataManagerViewModels() { this.reloads++; }\n` +
  indexConsentSource.slice(startupPageStart, startupPageEnd) + `}\nexport { StartupPageTest };`, { mode: 'strip' });
const { StartupPageTest } = await import(`data:text/javascript;base64,${Buffer.from(startupPageCode).toString('base64')}`);
const accountWatcherStart = indexConsentSource.indexOf('  private onAiAccountSessionChanged(');
const accountWatcherEnd = indexConsentSource.indexOf('  private async initializeProfileKnockShare(', accountWatcherStart);
assert.ok(accountWatcherStart >= 0 && accountWatcherEnd > accountWatcherStart);
const accountWatcherCode = stripTypeScriptTypes(`const AiServiceAccess = { isAllowed: () => globalThis.__accountAllowed !== false };\n` +
  `const runPageCleanup = globalThis.__runPageCleanup, AppLogger = { warnCause() {} }, MAIN_VOICE_OWNER_ID = 'main-index';\n` +
  `class AccountWatcherTest { constructor(vm) { this.aiAccess = { isAllowed: () => globalThis.__accountAllowed !== false }; this.mainDataSyncViewModel = vm; this.homeStartup = { resetAutoStart() {} }; this.avatarActions = { invalidate() {} }; this.travelJourneys = ['stale']; this.refreshTravelJourneys = () => { this.travelRefreshes = (this.travelRefreshes ?? 0) + 1; }; this.mainAvatar = this.avatarActions; this.agentCancels = 0; this.mobileCapability = { cancelActive: (reason) => { this.agentCancels++; this.cancelReason = reason; } }; this.pageLifecycle = { accountGeneration: 0, accountChanged: (allowed, before) => { this.pageLifecycle.accountGeneration++; before(); this.resources().accountChanged(allowed); } }; this.starts = 0; } resources() { return globalThis.__makePageResources(this); } initializeStartupServices() { this.starts++; }\n` +
  indexConsentSource.slice(accountWatcherStart, accountWatcherEnd) + `}\nexport { AccountWatcherTest };`, { mode: 'strip' });
globalThis.__runPageCleanup = runPageCleanup;
const { AccountWatcherTest } = await import(`data:text/javascript;base64,${Buffer.from(accountWatcherCode).toString('base64')}`);
// 手机 GUI 工具（参考上游 MobileGuiTaskTool）：纯模块，依赖只有 JSON 兼容层和千问交接句的领域函数。
const stripImports = (source) => source.replace(/import\s*\{[^}]*\}\s*from\s*['"][^'"]+['"];\s*/g, '');
let phoneGuiToolSource = stripImports(await fs.readFile(new URL('../entry/src/main/ets/agents/phone/PhoneGuiTaskTool.ets', import.meta.url), 'utf8'));
const handoffDomainSource = stripImports(await fs.readFile(new URL('../entry/src/main/ets/domain/home/HomeTaskSuggestion.ets', import.meta.url), 'utf8'));
const { createPhoneGuiTaskTool, normalizePhoneGuiTaskArguments, phoneGuiTaskTerminalResultMessage, phoneGuiTaskRunResult,
  buildPhoneGuiRoutingPromptBlock, PHONE_GUI_TASK_CONFIRM_WAIT_MS } = await import(`data:text/javascript;base64,${Buffer.from(stripTypeScriptTypes('const parseJsonCompat = JSON.parse, stringifyJsonCompat = JSON.stringify;\n' +
  handoffDomainSource + '\n' + phoneGuiToolSource, { mode: 'strip' })).toString('base64')}`);
let phoneRunnerSource = await fs.readFile(new URL('../entry/src/main/ets/capabilities/mobile/PhoneGuiEngine.ets', import.meta.url), 'utf8');
phoneRunnerSource = phoneRunnerSource.slice(phoneRunnerSource.indexOf('export function classifyPhoneGuiTaskFailure('));
const { classifyPhoneGuiTaskFailure } = await import(`data:text/javascript;base64,${Buffer.from(stripTypeScriptTypes(phoneRunnerSource, { mode: 'strip' })).toString('base64')}`);
// Harness 统一任务入口：加载真实的 TaskManager + 具名资源调度 + 操作生命周期 + 运行标识（剥 import 后同处一个模块作用域）。
let resourceSchedulerSource = stripImports(await fs.readFile(new URL('../entry/src/main/ets/agent-core/runtime/OperationConcurrency.ts', import.meta.url), 'utf8'));
let scopeFactorySource = stripImports(await fs.readFile(new URL('../entry/src/main/ets/agent-core/module/AgentScopeFactory.ts', import.meta.url), 'utf8'));
let taskManagerModuleSource = stripImports(await fs.readFile(new URL('../entry/src/main/ets/agent-core/task/TaskManager.ts', import.meta.url), 'utf8'));
const { TaskManager, TaskAbortedError, taskDeadlineMs, TASK_DEVICE_BUSY_MESSAGE, TASK_NOT_CONFIRMED_MESSAGE, PHONE_DEVICE_RESOURCE,
  TRAVEL_PLAN_RESOURCE, TASK_TRAVEL_BUSY_MESSAGE, taskResource, ManagedResourceScheduler } =
  await import(`data:text/javascript;base64,${Buffer.from(stripTypeScriptTypes(
    [source, resourceSchedulerSource, agentScopeSource, scopeFactorySource, taskManagerModuleSource].join('\n'), { mode: 'strip' })).toString('base64')}`);
const compositionSource = await fs.readFile(new URL('../entry/src/main/ets/composition/MainCompositionRoot.ets', import.meta.url), 'utf8');
const modelBundleStart = compositionSource.indexOf('export class MainModelBundle {');
const modelBundleEnd = compositionSource.indexOf('export class MainPageDependencies', modelBundleStart);
assert.ok(modelBundleStart >= 0 && modelBundleEnd > modelBundleStart);
const modelBundleCode = stripTypeScriptTypes(`const MainCompositionRoot = globalThis.__modelBundleRoot; const cloudPlannerApiKey = config => config.plannerApiKey;\n` +
  compositionSource.slice(modelBundleStart, modelBundleEnd), { mode: 'strip' });
globalThis.__modelBundleRoot = {};
const { MainModelBundle } = await import(`data:text/javascript;base64,${Buffer.from(modelBundleCode).toString('base64')}`);
const pageDependenciesStart = compositionSource.indexOf('export class MainPageDependencies');
const pageDependenciesEnd = compositionSource.indexOf('export class MainCompositionRoot', pageDependenciesStart);
const pageDependenciesCode = stripTypeScriptTypes(`class DataManagerStorage {} const createDefaultChatToolRegistry = () => ({});\n` +
  compositionSource.slice(pageDependenciesStart, pageDependenciesEnd), { mode: 'strip' });
const { MainPageDependencies: TestMainPageDependencies } = await import(`data:text/javascript;base64,${Buffer.from(pageDependenciesCode).toString('base64')}`);
let manualSyncSource = await fs.readFile(new URL('../entry/src/main/ets/usecases/data/ManualMemorySyncUseCase.ets', import.meta.url), 'utf8');
manualSyncSource = manualSyncSource.replace(/import\s*\{[^}]*\}\s*from\s*['"][^'"]+['"];\s*/g, '');
const manualSyncCode = stripTypeScriptTypes(`class ManualMemorySyncPort {} class SyncCancelledError extends Error { constructor() { super('cancelled'); } }\n` + manualSyncSource, { mode: 'strip' });
const { ManualMemorySyncUseCase } = await import(`data:text/javascript;base64,${Buffer.from(manualSyncCode).toString('base64')}`);
const facadeSource = await fs.readFile(new URL('../entry/src/main/ets/datamanager/DataManagerFacade.ets', import.meta.url), 'utf8');
const sourceRefreshStart = facadeSource.indexOf('  async refreshSourceMemory(');
const sourceRefreshEnd = facadeSource.indexOf('  private async refreshInternal(', sourceRefreshStart);
const activeCheckStart = facadeSource.indexOf('  private ensureSyncActive(');
const activeCheckEnd = facadeSource.indexOf('  async regroup(', activeCheckStart);
assert.ok(sourceRefreshStart >= 0 && sourceRefreshEnd > sourceRefreshStart && activeCheckStart >= 0 && activeCheckEnd > activeCheckStart);
const sourceRefreshCode = stripTypeScriptTypes(`class SyncCancelledError extends Error { constructor() { super('cancelled'); } }\n` +
  `class SyncMetrics { mark() {} finish() {} } const dataManagerInfo = () => {}; const DataManagerFacade = { nextSyncId: 0 };\n` +
  `class SourceRefreshTest { constructor(deps) { Object.assign(this, deps); this.syncRunning = false; } ensureReady() {} emitProgress() {}\n` +
  facadeSource.slice(sourceRefreshStart, sourceRefreshEnd) + facadeSource.slice(activeCheckStart, activeCheckEnd) +
  `}\nexport { SourceRefreshTest };`, { mode: 'strip' });
const { SourceRefreshTest } = await import(`data:text/javascript;base64,${Buffer.from(sourceRefreshCode).toString('base64')}`);
const indexServiceSource = await fs.readFile(new URL('../entry/src/main/ets/datamanager/IndexService.ets', import.meta.url), 'utf8');
const indexBuildStart = indexServiceSource.indexOf('  async build(modelConfig:');
const indexBuildEnd = indexServiceSource.indexOf('  private async buildPrepared(', indexBuildStart);
assert.ok(indexBuildStart >= 0 && indexBuildEnd > indexBuildStart);
const indexBuildCode = stripTypeScriptTypes(`class SyncCancelledError extends Error { constructor() { super('cancelled'); } }\n` +
  `class IndexWriteBatch { constructor() {} commit() { globalThis.__indexBuildTest.commits++; } }\n` +
  `class IndexService { constructor(paths, storage, model) { this.paths = paths; this.storage = storage; this.modelClient = model; this.readScope = false; this.syncEvents = null; }\n` +
  `ensureCommitted() {} buildPrepared() { return globalThis.__indexBuildTest.build(); }\n` +
  indexServiceSource.slice(indexBuildStart, indexBuildEnd) + `}\nexport { IndexService };`, { mode: 'strip' });
const { IndexService: TestIndexBuild } = await import(`data:text/javascript;base64,${Buffer.from(indexBuildCode).toString('base64')}`);
const groupingSource = await fs.readFile(new URL('../entry/src/main/ets/datamanager/CollectionGroupingService.ets', import.meta.url), 'utf8');
const groupingStart = groupingSource.indexOf('  async buildAll(');
const groupingEnd = groupingSource.indexOf('  loadGroupsDocument(', groupingStart);
assert.ok(groupingStart >= 0 && groupingEnd > groupingStart);
const groupingCode = stripTypeScriptTypes(`class SyncCancelledError extends Error { constructor() { super('cancelled'); } }\n` +
  `const collectionTabSpecs = () => [{ tabId: 'one', title: 'One', query: {} }]; const DEFAULT_COLLECTION_TAB_CONCURRENCY = 1;\n` +
  `const runLimitedTasks = tasks => Promise.all(tasks.map(task => task())); const nowIsoLocal = () => 'today'; const dataManagerInfo = () => {};\n` +
  `class GroupingTest { constructor(deps) { Object.assign(this, deps); } emitProgress() {} inputHash() { return 'new'; }\n` +
  `loadGroupsDocumentBySpec() { return { input_hash: 'old', groups: [] }; } buildGroupsForTab() { return globalThis.__groupingTest.build(); }\n` +
  groupingSource.slice(groupingStart, groupingEnd) + `}\nexport { GroupingTest };`, { mode: 'strip' });
const { GroupingTest } = await import(`data:text/javascript;base64,${Buffer.from(groupingCode).toString('base64')}`);
const recommendationsSource = await fs.readFile(new URL('../entry/src/main/ets/datamanager/HomeRecommendationService.ets', import.meta.url), 'utf8');
const recommendationsStart = recommendationsSource.indexOf('  async build(modelConfig:');
const recommendationsEnd = recommendationsSource.indexOf('  loadDocument()', recommendationsStart);
assert.ok(recommendationsStart >= 0 && recommendationsEnd > recommendationsStart);
const recommendationsCode = stripTypeScriptTypes(`class SyncCancelledError extends Error { constructor() { super('cancelled'); } }\n` +
  `const normalizeFreeText = value => value || ''; const pruneHomeRecommendationsDocument = document => ({ document, prunedCount: 0 });\n` +
  `const nowIsoLocal = () => 'today'; const dataManagerInfo = () => {};\n` +
  `class RecommendationsTest { constructor(deps) { Object.assign(this, deps); } emitProgress() {} planningContext() { return { candidateEventIds: ['1'] }; }\n` +
  `inputHash() { return 'new'; } loadDocument() { return { generated_at: '', input_hash: 'old', recommendations: [] }; }\n` +
  `buildIncrementalRecommendations() { return globalThis.__recommendationsTest.build(); }\n` +
  recommendationsSource.slice(recommendationsStart, recommendationsEnd) + `}\nexport { RecommendationsTest };`, { mode: 'strip' });
const { RecommendationsTest } = await import(`data:text/javascript;base64,${Buffer.from(recommendationsCode).toString('base64')}`);
const chatMemorySource = await fs.readFile(new URL('../entry/src/main/ets/datamanager/ChatMemorySync.ets', import.meta.url), 'utf8');
const chatMemorySyncStart = chatMemorySource.indexOf('  async sync(config:');
const chatMemorySyncEnd = chatMemorySource.indexOf('  static dailyLogRelativePaths(', chatMemorySyncStart);
assert.ok(chatMemorySyncStart >= 0 && chatMemorySyncEnd > chatMemorySyncStart);
const chatMemorySyncCode = stripTypeScriptTypes(`class SyncCancelledError extends Error { constructor() { super('cancelled'); } }\n` +
  `class ChatMemoryResponseError extends Error {} const ArkJSON = JSON; const dataManagerWarn = () => {};\n` +
  `const chatMemoryBatches = inputs => [inputs]; const createDataManagerProgress = () => ({});\n` +
  `class MemoryChangeJournal { pending() { return []; } ready() { return false; } mark() {} setReady() { globalThis.__chatSyncTest.ready++; } acknowledge() { globalThis.__chatSyncTest.acknowledged++; } }\n` +
  `class ChatMemorySync { constructor(paths, storage, model) { this.paths = paths; this.storage = storage; this.modelClient = model; }\n` +
  `static readState() { return { version: 1, receipts: [] }; } static statePath() { return '/state'; } static exports() { return []; }\n` +
  `pendingInputs() { return [{ source_ref: 'one', source_date: 'today', mode: 'cloud' }]; } exportLogs() { globalThis.__chatSyncTest.exports++; }\n` +
  chatMemorySource.slice(chatMemorySyncStart, chatMemorySyncEnd) + `}\nexport { ChatMemorySync };`, { mode: 'strip' });
const { ChatMemorySync: TestChatMemorySync } = await import(`data:text/javascript;base64,${Buffer.from(chatMemorySyncCode).toString('base64')}`);
const consolidationSource = await fs.readFile(new URL('../entry/src/main/ets/datamanager/ConsolidationService.ets', import.meta.url), 'utf8');
const consolidationStart = consolidationSource.indexOf('  private async consolidateGroup(');
const consolidationEnd = consolidationSource.indexOf('  private emitProgress(', consolidationStart);
assert.ok(consolidationStart >= 0 && consolidationEnd > consolidationStart);
const consolidationCode = stripTypeScriptTypes(`class SyncCancelledError extends Error { constructor() { super('cancelled'); } }\n` +
  `class ConsolidationTest { constructor(deps) { Object.assign(this, deps); } readConsolidatedState() { return { records: [] }; }\n` +
  `requiresGroupRebuild() { return false; } nextRecordId() { return 1; } pendingEntries(entries) { return entries; } emitProgress() {}\n` +
  consolidationSource.slice(consolidationStart, consolidationEnd) + `}\nexport { ConsolidationTest };`, { mode: 'strip' });
const { ConsolidationTest } = await import(`data:text/javascript;base64,${Buffer.from(consolidationCode).toString('base64')}`);
const calendarServiceSource = await fs.readFile(new URL('../entry/src/main/ets/utils/calendar/CalendarMemoryService.ets', import.meta.url), 'utf8');
const calendarReadStart = calendarServiceSource.indexOf('  private static async read(context:');
const calendarReadEnd = calendarServiceSource.indexOf('  private static async readCalendar(', calendarReadStart);
assert.ok(calendarReadStart >= 0 && calendarReadEnd > calendarReadStart);
const calendarReadCode = stripTypeScriptTypes(`class SyncCancelledError extends Error { constructor() { super('cancelled'); } }\n` +
  `const READ_PERMISSION = 'permission'; const stringifyJsonCompat = JSON.stringify; const dataManagerInfo = () => {}; const dataManagerWarn = () => {};\n` +
  `const abilityAccessCtrl = { GrantStatus: { PERMISSION_GRANTED: 1 }, createAtManager: () => ({ checkAccessToken: () => globalThis.__calendarReadTest.permission ? globalThis.__calendarReadTest.permission() : Promise.resolve(1) }) };\n` +
  `const calendarManager = { getCalendarManager: () => ({ getAllCalendars: () => globalThis.__calendarReadTest.query() }) };\n` +
  `const calendarReadWithDeadline = (scope, promise, phase) => { if (globalThis.__calendarReadTest.onDeadline) globalThis.__calendarReadTest.onDeadline(scope, phase); return promise; }; const calendarWindow = () => [0, 1];\n` +
  `class CalendarMemoryStore { settings() { return { enabled: true, pastDays: 1 }; } snapshot() { return { available: true, error: '', completedKeys: [] }; } save() { globalThis.__calendarReadTest.saves++; } }\n` +
  `class CalendarMemoryService { static ensureActive(check) { if (check && !check()) throw new SyncCancelledError(); } static report(progress) { if (progress) progress({}); }\n` +
  calendarServiceSource.slice(calendarReadStart, calendarReadEnd) + `}\nexport { CalendarMemoryService };`, { mode: 'strip' });
const { CalendarMemoryService: TestCalendarRead } = await import(`data:text/javascript;base64,${Buffer.from(calendarReadCode).toString('base64')}`);
const calendarRecheckStart = calendarServiceSource.indexOf('  private static async recheckMissing(');
assert.ok(calendarRecheckStart >= 0);
const calendarRecheckCode = stripTypeScriptTypes(`class SyncCancelledError extends Error { constructor() { super('cancelled'); } }\n` +
  `const DEFINITION_BATCH_SIZE = 50; const dataManagerWarn = () => {};\n` +
  `class CalendarMemoryService { static ensureActive(check) { if (check && !check()) throw new SyncCancelledError(); } static report(progress) { if (progress) progress({}); }\n` +
  calendarServiceSource.slice(calendarRecheckStart, calendarServiceSource.lastIndexOf('\n}')) + `}\nexport { CalendarMemoryService };`, { mode: 'strip' });
const { CalendarMemoryService: TestCalendarRecheck } = await import(`data:text/javascript;base64,${Buffer.from(calendarRecheckCode).toString('base64')}`);
const calendarScopeStart = calendarServiceSource.indexOf('class CalendarReadScope {');
const calendarScopeEnd = calendarServiceSource.indexOf('async function calendarReadWithDeadline', calendarScopeStart);
const calendarRefreshStart = calendarServiceSource.indexOf('  static async refresh(context:');
const calendarRefreshEnd = calendarServiceSource.indexOf('  private static ensureActive(', calendarRefreshStart);
assert.ok(calendarScopeStart >= 0 && calendarScopeEnd > calendarScopeStart && calendarRefreshStart >= 0 && calendarRefreshEnd > calendarRefreshStart);
const calendarRefreshCode = stripTypeScriptTypes(calendarServiceSource.slice(calendarScopeStart, calendarScopeEnd) +
  `class CalendarMemoryService { static running = null; static nextOperationId = 0; static ensureActive() {}\n` +
  `static read(_context, scope) { scope.track(globalThis.__calendarDrainTest.provider); return Promise.reject(new Error('timeout')); }\n` +
  calendarServiceSource.slice(calendarRefreshStart, calendarRefreshEnd) + `}\nexport { CalendarMemoryService };`, { mode: 'strip' });
const { CalendarMemoryService: TestCalendarRefresh } = await import(`data:text/javascript;base64,${Buffer.from(calendarRefreshCode).toString('base64')}`);
const calendarDeadlineEnd = calendarServiceSource.indexOf('export class CalendarMemoryService', calendarScopeEnd);
assert.ok(calendarDeadlineEnd > calendarScopeEnd);
const calendarDeadlineCode = stripTypeScriptTypes(`const dataManagerInfo = () => {}; const dataManagerWarn = () => {};\n` +
  `const setTimeout = callback => { globalThis.__calendarTimeoutTest.timer = callback; return 1; }; const clearTimeout = () => {};\n` +
  calendarServiceSource.slice(calendarScopeStart, calendarDeadlineEnd) +
  `\nexport { CalendarReadScope, calendarReadWithDeadline };`, { mode: 'strip' });
const { CalendarReadScope: TestCalendarScope, calendarReadWithDeadline: testCalendarDeadline } = await import(`data:text/javascript;base64,${Buffer.from(calendarDeadlineCode).toString('base64')}`);
const readinessStart = calendarServiceSource.indexOf('  static async canAutoRefresh(');
const readinessEnd = calendarServiceSource.indexOf('  private static async readinessPermission(', readinessStart);
assert.ok(readinessStart >= 0 && readinessEnd > readinessStart);
const readinessCode = stripTypeScriptTypes(`const stringifyJsonCompat = JSON.stringify; const abilityAccessCtrl = { GrantStatus: { PERMISSION_GRANTED: 1 } };\n` +
  `class CalendarMemoryStore { settings() { return globalThis.__calendarReadinessTest.settings; } snapshot() { return { available: true, error: '' }; }\n` +
  `save(snapshot) { globalThis.__calendarReadinessTest.saved.push(snapshot); } }\n` +
  `class CalendarMemoryService { static readinessPermission() { return globalThis.__calendarReadinessTest.check(); }\n` +
  calendarServiceSource.slice(readinessStart, readinessEnd) + `}\nexport { CalendarMemoryService };`, { mode: 'strip' });
const { CalendarMemoryService: TestCalendarReadiness } = await import(`data:text/javascript;base64,${Buffer.from(readinessCode).toString('base64')}`);
const readinessPermissionEnd = calendarServiceSource.indexOf('  static async requestAccess(', readinessEnd);
assert.ok(readinessPermissionEnd > readinessEnd);
const readinessSharedCode = stripTypeScriptTypes(calendarServiceSource.slice(calendarScopeStart, calendarScopeEnd) +
  `const stringifyJsonCompat = JSON.stringify; const READ_PERMISSION = 'permission';\n` +
  `const abilityAccessCtrl = { GrantStatus: { PERMISSION_GRANTED: 1 }, createAtManager: () => ({ checkAccessToken: () => globalThis.__readinessSharedTest.check() }) };\n` +
  `const calendarReadWithDeadline = (scope, promise) => { scope.track(promise); return promise; };\n` +
  `class CalendarMemoryStore { settings() { return { enabled: true }; } snapshot() { return { available: true, error: '' }; }\n` +
  `save(snapshot) { globalThis.__readinessSharedTest.saved.push(snapshot); } }\n` +
  `class CalendarMemoryService { static readinessRunning = null; static nextOperationId = 0;\n` +
  calendarServiceSource.slice(readinessStart, readinessPermissionEnd) + `}\nexport { CalendarMemoryService };`, { mode: 'strip' });
const { CalendarMemoryService: TestSharedReadiness } = await import(`data:text/javascript;base64,${Buffer.from(readinessSharedCode).toString('base64')}`);
const recommendationServiceSource = await fs.readFile(new URL('../entry/src/main/ets/recommend/RecService.ets', import.meta.url), 'utf8');
const recommendationTriggerStart = recommendationServiceSource.indexOf('  async onTrigger(trigger:');
const recommendationTriggerEnd = recommendationServiceSource.indexOf('  private async runPipeline(', recommendationTriggerStart);
assert.ok(recommendationTriggerStart >= 0 && recommendationTriggerEnd > recommendationTriggerStart);
const recommendationTriggerCode = stripTypeScriptTypes(`class RecommendationTriggerTest { constructor(store, scenarios) { this.store = store; this.scenarios = scenarios; this.inFlight = []; }\n` +
  `findScenario(trigger) { return this.scenarios[trigger.kind]; } depsProvider() { return {}; } clock() { return 1000; }\n` +
  `noRun(reason) { return { reason }; } hasLiveItemsForScenario() { return false; }\n` +
  `async runPipeline(scenario, _ctx, _matched, _key, pool) { pool.items.push(scenario.id); this.store.save(pool); return { id: scenario.id }; }\n` +
  recommendationServiceSource.slice(recommendationTriggerStart, recommendationTriggerEnd) + `}\nexport { RecommendationTriggerTest };`, { mode: 'strip' });
const { RecommendationTriggerTest } = await import(`data:text/javascript;base64,${Buffer.from(recommendationTriggerCode).toString('base64')}`);
const locationSource = await fs.readFile(new URL('../entry/src/main/ets/utils/RecLocationService.ets', import.meta.url), 'utf8');
const locationProbeStart = locationSource.indexOf('  static async probe(opts:');
const locationProbeEnd = locationSource.indexOf('  /** 有未过期', locationProbeStart);
const locationProviderStart = locationSource.indexOf('class RecLocationProviderResource');
const locationProviderEnd = locationSource.indexOf('export interface RecProbeResult', locationProviderStart);
assert.ok(locationProbeStart >= 0 && locationProbeEnd > locationProbeStart);
const locationProbeCode = stripTypeScriptTypes(`const PROBE_THROTTLE_MS = 600000, LOCATE_TIMEOUT_MS = 8000, STATE_FILE = 'state', APPROX_PERMISSION = 'permission', MODULE = 'location';\n` +
  `const RecLocationCache = { generation: () => 0, lastSuccessProbeAt: () => 0, cachedLabel: () => '', isCurrent: () => globalThis.__recLocationTest.current !== false, commitIfCurrent() { globalThis.__recLocationTest.cache++; } };\n` +
  `const abilityAccessCtrl = { GrantStatus: { PERMISSION_GRANTED: 1 }, createAtManager: () => ({ checkAccessToken: () => globalThis.__recLocationTest.permission ? globalThis.__recLocationTest.permission() : Promise.resolve(1) }) };\n` +
  `const geoLocationManager = { isLocationEnabled: () => true, getCurrentLocation: () => globalThis.__recLocationTest.locate(), LocationRequestPriority: { FIRST_FIX: 1 }, LocationRequestScenario: { UNSET: 1 } };\n` +
  `const dataManagerWarn = () => {}; const dataManagerInfo = () => {};\n` +
  `const UserProfileStore = { load: () => ({}) }, recFenceLabel = () => '', recApplyFenceObservation = () => ({ state: {}, transition: null }), REC_LOC_HOME = 'home', REC_LOC_WORK = 'work';\n` +
  `class GalleryReverseGeocoder { reverse() { return globalThis.__recLocationTest.reverse(); } }\n` +
  locationSource.slice(locationProviderStart, locationProviderEnd) +
  `class RecLocationService { static storage = { join: () => '/state', readJson: () => null, writeJsonAtomic() { globalThis.__recLocationTest.writes++; } };\n` +
  `static isEnabled() { return true; } static failed() { return { ok: false }; } static placePoint() { return null; }\n` +
  locationSource.slice(locationProbeStart, locationProbeEnd) + `}\nexport { RecLocationService };`, { mode: 'strip' });
const { RecLocationService: TestRecLocation } = await import(`data:text/javascript;base64,${Buffer.from(locationProbeCode).toString('base64')}`);
const pipelineSource = await fs.readFile(new URL('../entry/src/main/ets/datamanager/DataPipelineModelClient.ets', import.meta.url), 'utf8');
const pipelineCallStart = pipelineSource.indexOf('  private async callJson(');
const pipelineCallEnd = pipelineSource.indexOf('  private modelRequestLabel(', pipelineCallStart);
const pipelineScopeStart = pipelineSource.indexOf('  startSyncScope(');
const pipelineScopeEnd = pipelineSource.indexOf('  async extractChatMemory(', pipelineScopeStart);
assert.ok(pipelineCallStart >= 0 && pipelineCallEnd > pipelineCallStart);
assert.ok(pipelineScopeStart >= 0 && pipelineScopeEnd > pipelineScopeStart);
const pipelineCallSource = `const SYNC_MODEL_READ_TIMEOUT_MS = 1000, PROFILE_SYNC_MAX_TOKENS = 1000;\n` +
  `const dataManagerInfo = message => globalThis.__pipelineLogTest.logs.push(message);\n` +
  `const dataManagerError = message => globalThis.__pipelineLogTest.logs.push(message);\n` +
  `class EventStreamParser { append(value) { return [JSON.parse(value)]; } } class ProfileResponseError extends Error {} class ChatMemoryResponseError extends Error {} class SyncCancelledError extends Error { constructor() { super('cancelled'); } }\n` +
  `class PipelineCallTest { constructor(client) { this.cloudClient = client; this.requestSequence = 0; this.syncOperationId = ''; this.syncCancelled = false; this.syncCalls = 0; this.syncInputChars = 0; this.syncWaitMs = 0; this.streamActivities = { begin() {}, finish() {}, update() { return false; } }; }\n` +
  pipelineSource.slice(pipelineScopeStart, pipelineScopeEnd) +
  pipelineSource.slice(pipelineCallStart, pipelineCallEnd) +
  `modelRequestLabel() { return 'test'; } parseJsonObject(content) { return JSON.parse(content); } }\nexport { PipelineCallTest };`;
const pipelineCallCode = stripTypeScriptTypes(pipelineCallSource, { mode: 'strip' });
const { PipelineCallTest } = await import(`data:text/javascript;base64,${Buffer.from(pipelineCallCode).toString('base64')}`);
const cloudTransportSource = await fs.readFile(new URL('../entry/src/main/ets/utils/CloudModelClient.ets', import.meta.url), 'utf8');
const streamMethodStart = cloudTransportSource.indexOf('  async chatCompletionStream(');
const streamMethodEnd = cloudTransportSource.indexOf('  async chatCompletionText(', streamMethodStart);
assert.ok(streamMethodStart >= 0 && streamMethodEnd > streamMethodStart);
const streamHarnessSource = `const AiServiceAccess = { requireAllowed() {}, isAllowed() { return true; } };\n` +
  `const cloudApiProvider = () => ''; const http = { RequestMethod: { POST: 1 } }; const ArkJSON = JSON;\n` +
  `const util = { TextDecoder: { create: () => ({ decodeWithStream: bytes => new TextDecoder().decode(bytes) }) } };\n` +
  `const AppLogger = { info() {}, warn() {}, warnCause() {} }; const AI_LOGIN_REQUIRED_MESSAGE = 'login required';\n` +
  `const AppRequests = { createHttp: () => globalThis.__streamTransportTest.request, destroyHttp: request => request.destroy(), onHttpCancel() {} };\n` +
  `class CloudModelClient { static buildChatRequestBody() { return {}; } static messageTextChars() { return 0; } static messagesContainImage() { return false; }\n` +
  `static compactStreamToolCalls(calls) { return calls; } static formatStreamDiagnosticsForLog() { return ''; } static previewTextForLog() { return ''; }\n` +
  `static errorMessageFromNonSsePayload(text) { try { return JSON.parse(text).error.message; } catch { return ''; } }\n` +
  `static parseChatCompletionStreamDataLine(line) { return { done: false, finishReason: '', toolCallDeltas: [], reasoningDelta: '', contentDelta: line.startsWith('data:') ? line.slice(5) : '' }; }\n` +
  `static parseNonSseStreamFallbackResponse(text) { return { content: text, toolCalls: [], finishReason: 'stop', assistantMessage: {} }; }\n` +
  `normalizeChatUrl(url) { return url; } registerActiveRequest() {}\n` + cloudTransportSource.slice(streamMethodStart, streamMethodEnd) +
  `}\nexport { CloudModelClient };`;
const streamHarnessCode = stripTypeScriptTypes(streamHarnessSource, { mode: 'strip' });
const { CloudModelClient: TestCloudTransport } = await import(`data:text/javascript;base64,${Buffer.from(streamHarnessCode).toString('base64')}`);
let avatarForegroundSource = await fs.readFile(new URL('../entry/src/main/ets/services/avatar/AvatarForegroundViewModel.ets', import.meta.url), 'utf8');
avatarForegroundSource = avatarForegroundSource.replace(/import\s*\{[^}]*\}\s*from\s*['"][^'"]+['"];\s*/g, '');
const avatarForegroundCode = stripTypeScriptTypes(avatarForegroundSource, { mode: 'strip' });
const { AvatarForegroundViewModel } = await import(`data:text/javascript;base64,${Buffer.from(avatarForegroundCode).toString('base64')}`);
let operationTimingSource = await fs.readFile(new URL('../entry/src/main/ets/adapters/platform/OperationTimingAdapter.ets', import.meta.url), 'utf8');
operationTimingSource = operationTimingSource.replace(/import\s*\{[^}]*\}\s*from\s*['"][^'"]+['"];\s*/g, '');
operationTimingSource = `const systemDateTime = { TimeType: { STARTUP: 7 }, getUptime: (type, nanos) => globalThis.__operationTimingTest.getUptime(type, nanos) };\n` +
  `const setTimeout = (fn, delay) => globalThis.__operationTimingTest.schedule(fn, delay);\n` +
  `const clearTimeout = id => globalThis.__operationTimingTest.clear(id);\n` + operationTimingSource;
globalThis.__operationTimingTest = {};
const operationTimingCode = stripTypeScriptTypes(operationTimingSource, { mode: 'strip' });
const { OperationMonotonicClock, OperationScheduler } = await import(`data:text/javascript;base64,${Buffer.from(operationTimingCode).toString('base64')}`);
let operationAlertSource = await fs.readFile(new URL('../entry/src/main/ets/adapters/platform/OperationResourceAlertAdapter.ets', import.meta.url), 'utf8');
operationAlertSource = operationAlertSource.replace(/import\s*\{[^}]*\}\s*from\s*['"][^'"]+['"];\s*/g, '');
operationAlertSource = `const hilog = { error: (...args) => globalThis.__operationAlertTest.log(...args) };\n` +
  `const appLogOperation = (...args) => globalThis.__operationAlertTest.operation(...args);\n` + operationAlertSource;
const operationAlertCode = stripTypeScriptTypes(operationAlertSource, { mode: 'strip' });
const { OperationResourceAlertAdapter } = await import(`data:text/javascript;base64,${Buffer.from(operationAlertCode).toString('base64')}`);
const migrationSource = await fs.readFile(new URL('../entry/src/main/ets/agent-core/orchestration/SchemaMigration.ts', import.meta.url), 'utf8');
let versionedStoreSource = await fs.readFile(new URL('../entry/src/main/ets/agent-core/orchestration/VersionedDocumentStore.ts', import.meta.url), 'utf8');
versionedStoreSource = versionedStoreSource.replace(/import\s*\{[^}]*\}\s*from\s*['"][^'"]+['"];\s*/g, '');
const migrationCode = stripTypeScriptTypes(migrationSource + '\n' + versionedStoreSource, { mode: 'strip' });
const { MigrationChain, VersionedDocumentStore } = await import(`data:text/javascript;base64,${Buffer.from(migrationCode).toString('base64')}`);
let checkpointStoreSource = await fs.readFile(new URL('../entry/src/main/ets/adapters/agent/SandboxCheckpointStore.ets', import.meta.url), 'utf8');
checkpointStoreSource = checkpointStoreSource.replace(/import\s*\{[^}]*\}\s*from\s*['"][^'"]+['"];\s*/g, '');
const checkpointStoreCode = stripTypeScriptTypes(`const stringifyJsonCompat = JSON.stringify, parseJsonCompat = JSON.parse; const AtomicTextWriter = { write: (storage, path, content) => storage.writeAtomic(path, content) };\n` + checkpointStoreSource, { mode: 'strip' });
const { SandboxCheckpointStore } = await import(`data:text/javascript;base64,${Buffer.from(checkpointStoreCode).toString('base64')}`);
const agentRuntimeTypesSource = await fs.readFile(new URL('../entry/src/main/ets/agent-core/runtime/AgentRuntimeTypes.ts', import.meta.url), 'utf8');
const finishReasonsStart = agentRuntimeTypesSource.indexOf('export const FINISH_REASON_LIMIT');
const finishReasonsEnd = agentRuntimeTypesSource.indexOf('export interface AgentConcurrencyPort');
assert.ok(finishReasonsStart >= 0 && finishReasonsEnd > finishReasonsStart);
globalThis.__finishReasons = await import(`data:text/javascript;base64,${Buffer.from(stripTypeScriptTypes(agentRuntimeTypesSource.slice(finishReasonsStart, finishReasonsEnd), { mode: 'strip' })).toString('base64')}`);
const finishReasonsPrelude = `const FINISH_REASON_LIMIT = ${JSON.stringify(globalThis.__finishReasons.FINISH_REASON_LIMIT)}, ` +
  `FINISH_REASON_LOOP_DETECTED = ${JSON.stringify(globalThis.__finishReasons.FINISH_REASON_LOOP_DETECTED)}, ` +
  `isInconclusiveFinishReason = ${globalThis.__finishReasons.isInconclusiveFinishReason.toString()};\n`;
let agentLoopSource = await fs.readFile(new URL('../entry/src/main/ets/agent-core/runtime/AgentLoop.ts', import.meta.url), 'utf8');
agentLoopSource = agentLoopSource.replace(/import\s*\{[^}]*\}\s*from\s*['"][^'"]+['"];\s*/g, '');
const loopGuardSource = await fs.readFile(new URL('../entry/src/main/ets/agent-core/runtime/LoopGuard.ts', import.meta.url), 'utf8');
let runtimeCancellationSource = await fs.readFile(new URL('../entry/src/main/ets/agent-core/runtime/CancellationToken.ts', import.meta.url), 'utf8');
let retrySource = await fs.readFile(new URL('../entry/src/main/ets/agent-core/orchestration/RetryPolicy.ts', import.meta.url), 'utf8');
retrySource = retrySource.replace(/import\s*\{[^}]*\}\s*from\s*['"][^'"]+['"];\s*/g, '');
const timeoutSource = await fs.readFile(new URL('../entry/src/main/ets/agent-core/orchestration/Timeout.ts', import.meta.url), 'utf8');
const agentLoopCode = stripTypeScriptTypes(finishReasonsPrelude + runtimeCancellationSource + '\n' + retrySource + '\n' + timeoutSource + '\n' + loopGuardSource +
  `\nconst DEFAULT_CHECKPOINT_TTL_MS = 86400000; const runtimeToolDefinitions = tools => tools.map(tool => tool.definition);\n` +
  `const toolByName = (tools, name) => tools.find(tool => tool.definition.name === name) || null;\n` + agentLoopSource, { mode: 'strip' });
const { AgentLoop, AgentPausedError, RunCancellationToken: LoopCancellationToken, withRetry, DefaultRetryPolicy,
  LoopGuard: TestLoopGuard, LOOP_CALL_BLOCKED_MESSAGE } = await import(`data:text/javascript;base64,${Buffer.from(agentLoopCode).toString('base64')}`);
let runRecorderSource = await fs.readFile(new URL('../entry/src/main/ets/agent-core/observability/RunRecorder.ts', import.meta.url), 'utf8');
runRecorderSource = runRecorderSource.replace(/import\s*\{[^}]*\}\s*from\s*['"][^'"]+['"];\s*/g, '');
const { InMemoryRunRecorder: TestRunRecorder, ReplayModelPort: TestReplayModelPort } = await import(`data:text/javascript;base64,${Buffer.from(stripTypeScriptTypes(runRecorderSource, { mode: 'strip' })).toString('base64')}`);
const agentRuntimeSource = await fs.readFile(new URL('../entry/src/main/ets/agent-core/runtime/AgentRuntime.ts', import.meta.url), 'utf8');
const resumeStart = agentRuntimeSource.indexOf('  async resume(checkpointId:');
const resumeEnd = agentRuntimeSource.indexOf('  pause(): void', resumeStart);
assert.ok(resumeStart >= 0 && resumeEnd > resumeStart);
const resumeCode = stripTypeScriptTypes(`const DEFAULT_CHECKPOINT_TTL_MS = 86400000; class ResumeTest { constructor(store, run) { if (!store.claim) store.claim = async () => true; this.deps = { checkpointStore: store, eventClock: { nowMs: () => 1000 } }; this.runPrepared = run; this.controller = { isRunning: false }; this.resumeLoading = false; this.consumedCheckpoints = []; }\n` +
  agentRuntimeSource.slice(resumeStart, resumeEnd) + `}\nexport { ResumeTest };`, { mode: 'strip' });
const { ResumeTest } = await import(`data:text/javascript;base64,${Buffer.from(resumeCode).toString('base64')}`);
let runControllerSource = await fs.readFile(new URL('../entry/src/main/ets/agent-core/runtime/RunController.ts', import.meta.url), 'utf8');
runControllerSource = runControllerSource.replace(/import\s*\{[^}]*\}\s*from\s*['"][^'"]+['"];\s*/g, '');
const runtimeWithoutImports = agentRuntimeSource.replace(/import\s*\{[^}]*\}\s*from\s*['"][^'"]+['"];\s*/g, '');
globalThis.__runtimeEventGate = ManagedEventGate;
const runtimeTestCode = stripTypeScriptTypes(runtimeCancellationSource + '\n' + runControllerSource +
  `\nconst DEFAULT_CHECKPOINT_TTL_MS = 86400000; const ManagedEventGate = globalThis.__runtimeEventGate; class AgentContextComposer { constructor() {} } class AgentPausedError extends Error {}\n` +
  `class AgentLoop { constructor(deps) { this.deps = deps; } async run(...args) { return globalThis.__runtimeLoopRun ? globalThis.__runtimeLoopRun(this.deps, ...args) : { content: 'ok' }; } async drainModelWork() {} }\n` +
  `const withScopeTrace = event => event, stableTextHash = () => '';\n` + runtimeWithoutImports, { mode: 'strip' });
const { AgentRuntime: LifecycleTestRuntime } = await import(`data:text/javascript;base64,${Buffer.from(runtimeTestCode).toString('base64')}`);
const recoveryRegistrySource = await fs.readFile(new URL('../entry/src/main/ets/agent-core/runtime/AgentRecoveryRegistry.ts', import.meta.url), 'utf8');
const { AgentRecoveryRegistry: TestAgentRecoveryRegistry } = await import(`data:text/javascript;base64,${Buffer.from(stripTypeScriptTypes(recoveryRegistrySource, { mode: 'strip' })).toString('base64')}`);
const realLoopRuntimeCode = stripTypeScriptTypes(finishReasonsPrelude + runtimeCancellationSource + '\n' + retrySource + '\n' + timeoutSource + '\n' +
  loopGuardSource + '\n' + runControllerSource + `\nconst DEFAULT_CHECKPOINT_TTL_MS = 86400000; const ManagedEventGate = globalThis.__runtimeEventGate; class AgentContextComposer { constructor() {} }\n` +
  `const runtimeToolDefinitions = tools => tools.map(tool => tool.definition), toolByName = () => null;\n` +
  `const withScopeTrace = event => event, stableTextHash = () => '';\n` + agentLoopSource + '\n' + runtimeWithoutImports, { mode: 'strip' });
const { AgentRuntime: RealLoopTestRuntime } = await import(`data:text/javascript;base64,${Buffer.from(realLoopRuntimeCode).toString('base64')}`);
let cloudAdapterSource = await fs.readFile(new URL('../entry/src/main/ets/adapters/agent/AgentRuntimeAdapters.ets', import.meta.url), 'utf8');
cloudAdapterSource = cloudAdapterSource.slice(cloudAdapterSource.indexOf('export class CloudModelPortAdapter'),
  cloudAdapterSource.indexOf('export class ChatToolRuntimeAdapter'));
const { CloudModelPortAdapter: TestCloudModelPortAdapter } = await import(`data:text/javascript;base64,${Buffer.from(stripTypeScriptTypes(cloudAdapterSource, { mode: 'strip' })).toString('base64')}`);
let chatToolRegistrySource = await fs.readFile(new URL('../entry/src/main/ets/utils/ChatToolRegistry.ets', import.meta.url), 'utf8');
chatToolRegistrySource = chatToolRegistrySource.replace(/import\s*\{[^}]*\}\s*from\s*['"][^'"]+['"];\s*/g, '');
const testChatToolRegistry = await import(`data:text/javascript;base64,${Buffer.from(stripTypeScriptTypes('const parseJsonCompat = JSON.parse, stringifyJsonCompat = JSON.stringify;\n' + chatToolRegistrySource, { mode: 'strip' })).toString('base64')}`);
globalThis.__chatToolRegistry = testChatToolRegistry;
let runtimeToolSource = await fs.readFile(new URL('../entry/src/main/ets/adapters/agent/AgentRuntimeAdapters.ets', import.meta.url), 'utf8');
runtimeToolSource = runtimeToolSource.slice(runtimeToolSource.indexOf('export class ChatToolRuntimeAdapter'),
  runtimeToolSource.indexOf('export class AgentSessionRuntimeAdapter'));
const chatToolAdapterPrelude = 'const normalizeToolArguments = globalThis.__chatToolRegistry.normalizeToolArguments, ' +
  'chatToolErrorPayload = globalThis.__chatToolRegistry.chatToolErrorPayload, ' +
  'normalizeChatToolOutcome = globalThis.__chatToolRegistry.normalizeChatToolOutcome;\n';
const { ChatToolRuntimeAdapter: TestChatToolRuntimeAdapter } = await import(`data:text/javascript;base64,${Buffer.from(stripTypeScriptTypes(chatToolAdapterPrelude + runtimeToolSource, { mode: 'strip' })).toString('base64')}`);
let askAgentSource = await fs.readFile(new URL('../entry/src/main/ets/agents/AgentHostTool.ets', import.meta.url), 'utf8');
askAgentSource = askAgentSource.replace(/import\s*\{[^}]*\}\s*from\s*['"][^'"]+['"];\s*/g, '');
// 共享：mealSavedInFacts 真实现（AgentHostTool 转交路径用它算 meal_saved；Index 直达链路同源）。
let mealToolsSource = await fs.readFile(new URL('../entry/src/main/ets/agents/health/HealthMealTools.ets', import.meta.url), 'utf8');
const msStart = mealToolsSource.indexOf('export function mealSavedInFacts(');
let msDepth = 0, msEnd = -1;
for (let k = mealToolsSource.indexOf('{', msStart); k < mealToolsSource.length; k++) { if (mealToolsSource[k] === '{') msDepth++; else if (mealToolsSource[k] === '}') { msDepth--; if (msDepth === 0) { msEnd = k + 1; break; } } }
const mealSavedInFactsCode = stripTypeScriptTypes(mealToolsSource.slice(msStart, msEnd).replace('export ', '') + '\nexport { mealSavedInFacts };', { mode: 'strip' });
globalThis.__mealSavedInFacts = (await import(`data:text/javascript;base64,${Buffer.from(mealSavedInFactsCode).toString('base64')}`)).mealSavedInFacts;
const mealNotePrefix = name => { const matched = new RegExp(`export const ${name}: string = '([^']+)';`).exec(mealToolsSource); assert.ok(matched !== null, `${name} is declared once in the meal tools`); return matched[1]; };
const askAgentCode = stripTypeScriptTypes(ACTION_CARD_PRELUDE + `const parseJsonCompat = JSON.parse, stringifyJsonCompat = JSON.stringify;\nconst mealSavedInFacts = globalThis.__mealSavedInFacts;\n` +
  `const MEAL_RECEIPT_PREFIX = ${JSON.stringify(mealNotePrefix('MEAL_RECEIPT_PREFIX'))}, MEAL_PENDING_PREFIX = ${JSON.stringify(mealNotePrefix('MEAL_PENDING_PREFIX'))};\n` +
  `const isInconclusiveFinishReason = globalThis.__finishReasons.isInconclusiveFinishReason;\n` + askAgentSource, { mode: 'strip' });
const { createAskAgentTool, buildAgentRoutingPromptBlock } = await import(`data:text/javascript;base64,${Buffer.from(askAgentCode).toString('base64')}`);
let agentTargetSource = await fs.readFile(new URL('../entry/src/main/ets/adapters/agent/RuntimeAgentTarget.ets', import.meta.url), 'utf8');
let workspaceSource = await fs.readFile(new URL('../entry/src/main/ets/services/agent/AgentWorkspaceService.ets', import.meta.url), 'utf8');
let mainChatVmSource = await fs.readFile(new URL('../entry/src/main/ets/services/chat/MainChatViewModel.ets', import.meta.url), 'utf8');
mainChatVmSource = mainChatVmSource.replace(/import\s*\{[^}]*\}\s*from\s*['"][^'"]+['"];\s*/g, '');
const mainChatVmFakes = "const CHAT_MESSAGE_KIND_CHAT = 'chat', CHAT_MESSAGE_KIND_CONTEXT_NOTICE = 'context_notice', CHAT_CONTEXT_COMPRESSION_NOTICE = 'notice'; const normalizeChatImageAttachments = paths => paths.filter(Boolean); const createChatMessage = (id, role, kind, content) => ({ id, role, kind, content });\n";
const { MainChatViewModel: TestMainChatViewModel } = await import(`data:text/javascript;base64,${Buffer.from(stripTypeScriptTypes(mainChatVmFakes + mainChatVmSource, { mode: 'strip' })).toString('base64')}`);
let chatExecutionSource = await fs.readFile(new URL('../entry/src/main/ets/adapters/chat/MainChatExecutionAdapter.ets', import.meta.url), 'utf8');
chatExecutionSource = chatExecutionSource.replace(/import\s*\{[^}]*\}\s*from\s*['"][^'"]+['"];\s*/g, '');
const chatExecutionFakes = "const CHAT_HANDOFF_TOOL_NAME = 'ask_sub_agent'; const announcedHandoffAgent = () => ''; const unhandledMealRecordAgent = () => '';\nconst RunCancellationToken = class { constructor() { this.cancelled = false; } cancel() { this.cancelled = true; } throwIfCancelled() { if (this.cancelled) throw new Error('Agent run cancelled.'); } onCancel() { return () => {}; } };\n";
const { MainChatExecutionAdapter: TestMainChatExecutionAdapter } = await import(`data:text/javascript;base64,${Buffer.from(stripTypeScriptTypes(chatExecutionFakes + chatExecutionSource, { mode: 'strip' })).toString('base64')}`);
let chatPreparationSource = await fs.readFile(new URL('../entry/src/main/ets/usecases/chat/ChatRequestPreparationUseCase.ets', import.meta.url), 'utf8');
chatPreparationSource = chatPreparationSource.replace(/import\s*\{[^}]*\}\s*from\s*['"][^'"]+['"];\s*/g, '');
const { ChatRequestPreparationUseCase: TestChatRequestPreparationUseCase } = await import(`data:text/javascript;base64,${Buffer.from(stripTypeScriptTypes(chatPreparationSource, { mode: 'strip' })).toString('base64')}`);
let mainVoiceVmSource = await fs.readFile(new URL('../entry/src/main/ets/services/voice/MainVoiceViewModel.ets', import.meta.url), 'utf8');
mainVoiceVmSource = mainVoiceVmSource.replace(/import\s*\{[^}]*\}\s*from\s*['"][^'"]+['"];\s*/g, '');
const { MainVoiceViewModel: TestMainVoiceViewModel } = await import(`data:text/javascript;base64,${Buffer.from(stripTypeScriptTypes(mainVoiceVmSource, { mode: 'strip' })).toString('base64')}`);
let plannerVmSource = await fs.readFile(new URL('../entry/src/main/ets/services/chat/PlannerTestViewModel.ets', import.meta.url), 'utf8');
plannerVmSource = plannerVmSource.replace(/import\s*\{[^}]*\}\s*from\s*['"][^'"]+['"];\s*/g, '');
const { PlannerTestViewModel: TestPlannerTestViewModel } = await import(`data:text/javascript;base64,${Buffer.from(stripTypeScriptTypes(plannerVmSource, { mode: 'strip' })).toString('base64')}`);
let avatarVmSource = await fs.readFile(new URL('../entry/src/main/ets/services/avatar/MainAvatarViewModel.ets', import.meta.url), 'utf8');
avatarVmSource = avatarVmSource.replace(/import\s*\{[^}]*\}\s*from\s*['"][^'"]+['"];\s*/g, '');
const { MainAvatarViewModel: TestMainAvatarViewModel } = await import(`data:text/javascript;base64,${Buffer.from(stripTypeScriptTypes(avatarVmSource, { mode: 'strip' })).toString('base64')}`);
const chatRunProjectionSource = (await fs.readFile(new URL('../entry/src/main/ets/services/chat/ChatRunProjection.ets', import.meta.url), 'utf8'))
  .replace(/import\s*\{[^}]*\}\s*from\s*['"][^'"]+['"];\s*/g, '');
const { cancelledChatContent, chatSnapshotImageFromLog, unfinishedChatContent } = await import(`data:text/javascript;base64,${Buffer.from(stripTypeScriptTypes('const buildChatActionCardBlock = globalThis.__actionCard.buildChatActionCardBlock;\n' + chatRunProjectionSource, { mode: 'strip' })).toString('base64')}`);
let agentVmSource = await fs.readFile(new URL('../entry/src/main/ets/services/agent/MainAgentViewModel.ets', import.meta.url), 'utf8');
agentVmSource = agentVmSource.replace(/import\s*\{[^}]*\}\s*from\s*['"][^'"]+['"];\s*/g, '');
const agentCancelledSource = await fs.readFile(new URL('../entry/src/main/ets/domain/agent/AgentOperationCancelledError.ets', import.meta.url), 'utf8');
const { MainAgentViewModel: TestMainAgentViewModel } = await import(`data:text/javascript;base64,${Buffer.from(stripTypeScriptTypes(agentCancelledSource + '\n' + agentVmSource, { mode: 'strip' })).toString('base64')}`);
let recommendationVmSource = await fs.readFile(new URL('../entry/src/main/ets/services/recommend/MainRecommendationViewModel.ets', import.meta.url), 'utf8');
recommendationVmSource = recommendationVmSource.replace(/import\s*\{[^}]*\}\s*from\s*['"][^'"]+['"];\s*/g, '');
// 共享：copyRecCandidate 真实现（RecCandidate 唯一拷贝点；VM 的 copyItem 依赖它）
if (!globalThis.__copyRecCandidate) {
  const recTypesSrc = (await fs.readFile(new URL('../entry/src/main/ets/recommend/RecTypes.ets', import.meta.url), 'utf8')).replace(/^import .*$/mg, '');
  const ca = recTypesSrc.indexOf('export function copyRecCandidate(');
  let cd = 0, cs = recTypesSrc.indexOf('{', ca), ce = -1;
  for (let k = cs; k < recTypesSrc.length; k++) { if (recTypesSrc[k] === '{') cd++; else if (recTypesSrc[k] === '}') { cd--; if (cd === 0) { ce = k + 1; break; } } }
  globalThis.__copyRecCandidate = (await import(`data:text/javascript;base64,${Buffer.from(stripTypeScriptTypes(recTypesSrc.slice(ca, ce), { mode: 'strip' })).toString('base64')}`)).copyRecCandidate;
}
const { MainRecommendationViewModel: TestMainRecommendationViewModel } = await import(`data:text/javascript;base64,${Buffer.from(stripTypeScriptTypes("const REC_TRIGGER_EXPRESS_DETECTED = 'express_detected', EXPRESS_SCENARIO_ID = 'express';\nconst copyRecCandidate = globalThis.__copyRecCandidate;\n" + recommendationVmSource, { mode: 'strip' })).toString('base64')}`);
let attachmentVmSource = await fs.readFile(new URL('../entry/src/main/ets/services/chat/ChatAttachmentViewModel.ets', import.meta.url), 'utf8');
let attachmentPolicySource = await fs.readFile(new URL('../entry/src/main/ets/domain/chat/ChatImagePolicy.ets', import.meta.url), 'utf8');
attachmentVmSource = attachmentVmSource.replace(/import\s*\{[^}]*\}\s*from\s*['"][^'"]+['"];\s*/g, '');
attachmentPolicySource = attachmentPolicySource.replace(/import\s*\{[^}]*\}\s*from\s*['"][^'"]+['"];\s*/g, '');
const { ChatAttachmentViewModel: TestChatAttachmentViewModel } = await import(`data:text/javascript;base64,${Buffer.from(stripTypeScriptTypes(attachmentPolicySource + '\n' + attachmentVmSource, { mode: 'strip' })).toString('base64')}`);
const agentsPageSource = await fs.readFile(new URL('../entry/src/main/ets/pages/agents/AgentsPage.ets', import.meta.url), 'utf8');
const agentMessageRequestSource = await fs.readFile(new URL('../entry/src/main/ets/domain/agent/AgentMessageRequest.ets', import.meta.url), 'utf8');
const agentPageMethodsStart = agentsPageSource.indexOf('  private onInitialAgentIdChanged(');
const agentPageMethodsEnd = agentsPageSource.indexOf('  @Builder PageHeader()', agentPageMethodsStart);
assert.ok(agentPageMethodsStart >= 0 && agentPageMethodsEnd > agentPageMethodsStart);
const { AgentPageLifecycleTest, buildAgentMessageRequest } = await import(`data:text/javascript;base64,${Buffer.from(stripTypeScriptTypes(
  agentMessageRequestSource + '\n' +
  `const AGENT_ICON_TEXT = {}, SUB_AGENT_CHAT_IMAGE_MAX = 4, showToastSafely = () => {};\n` +
  `class AgentPageLifecycleTest { constructor() { this.initialAgentId = ''; this.handledInitialAgentId = ''; this.isActive = true; this.selectedAgentId = 'health'; this.chatGeneration = 0; this.chatBusy = false; this.chatTurns = []; this.chatInput = 'draft'; this.pendingImageUris = ['image']; this.onCancelPending = () => {}; this.pageScroller = { scrollTo() {} }; this.messageRequest = ''; this.handledMessageRequest = ''; }\n` +
  agentsPageSource.slice(agentPageMethodsStart, agentPageMethodsEnd) + '\n} export { AgentPageLifecycleTest };',
  { mode: 'strip' })).toString('base64')}`);
workspaceSource = workspaceSource.replace(/import\s*\{[^}]*\}\s*from\s*['"][^'"]+['"];\s*/g, '');
const { AgentWorkspaceService } = await import(`data:text/javascript;base64,${Buffer.from(stripTypeScriptTypes(
  `class AgentWorkspacePort {} class DailyNutritionAnalysisService { constructor(gateway, config) { this.gateway = gateway; this.config = config; } async analyse(records, date) { return globalThis.__dailyAnalysis ? globalThis.__dailyAnalysis(records, date, this) : null; } } const CHAT_MESSAGE_KIND_CHAT = 'chat', AppLogger = { warnCause() {} };\n` + workspaceSource,
  { mode: 'strip' })).toString('base64')}`);
agentTargetSource = agentTargetSource.replace(/import\s*\{[^}]*\}\s*from\s*['"][^'"]+['"];\s*/g, '');
const agentTargetCode = stripTypeScriptTypes(`const AgentImageEncoder = { encodeUri: uri => globalThis.__agentTargetTest.encode(uri) };\n` +
  `const makeAgentStart = () => ({kind:'start'}), makeAgentEnd = () => ({kind:'end'}), makeAgentError = () => ({kind:'error'}), makeTurnStart = () => ({}), makeTurnEnd = () => ({}), makeToolStart = () => ({}), makeToolEnd = () => ({});\n` + agentTargetSource, { mode: 'strip' });
const { RuntimeAgentTarget: TestRuntimeAgentTarget } = await import(`data:text/javascript;base64,${Buffer.from(agentTargetCode).toString('base64')}`);
let agentConcurrencyAdapterSource = await fs.readFile(new URL('../entry/src/main/ets/adapters/agent/AgentConcurrencyAdapter.ets', import.meta.url), 'utf8');
agentConcurrencyAdapterSource = agentConcurrencyAdapterSource.replace(/import\s*\{[^}]*\}\s*from\s*['"][^'"]+['"];\s*/g, '');
const { AgentConcurrencyAdapter: TestAgentConcurrencyAdapter } = await import(`data:text/javascript;base64,${Buffer.from(stripTypeScriptTypes(agentConcurrencyAdapterSource, { mode: 'strip' })).toString('base64')}`);
let agentSessionStoreSource = await fs.readFile(new URL('../entry/src/main/ets/adapters/agent/AgentSessionStore.ets', import.meta.url), 'utf8');
agentSessionStoreSource = agentSessionStoreSource.replace(/import\s*\{[^}]*\}\s*from\s*['"][^'"]+['"];\s*/g, '');
const agentSessionStoreCode = stripTypeScriptTypes(`const CHAT_MESSAGE_KIND_CHAT = 'chat', fileIo = {}, parseJsonCompat = JSON.parse, stringifyJsonCompat = JSON.stringify;\n` +
  `const AtomicTextWriter = { write: (storage, path, content) => storage.writeAtomic(path, content) };\n` + agentSessionStoreSource, { mode: 'strip' });
const { SandboxSessionStore: TestSandboxSessionStore } = await import(`data:text/javascript;base64,${Buffer.from(agentSessionStoreCode).toString('base64')}`);
let observabilitySource = await fs.readFile(new URL('../entry/src/main/ets/agent-core/observability/RuntimeObservability.ts', import.meta.url), 'utf8');
observabilitySource = observabilitySource.replace(/import\s*\{[^}]*\}\s*from\s*['"][^'"]+['"];\s*/g, '');
const observabilityCode = stripTypeScriptTypes(`class RuntimeMetricsSink {} class RuntimeTraceSink { constructor() { this.events = []; } onEvent(event) { this.events.push(event); } } class RuntimeAlertSink { constructor() { this.events = []; } onEvent(event) { this.events.push(event); } }\n` +
  `class RuntimeEventFanout { constructor(sinks) { this.sinks = sinks; } onEvent(event) { for (const sink of this.sinks) if (sink.onEvent) sink.onEvent(event); } } class OmitSensitiveRedactor { redact(value) { return value ? '[redacted]' : ''; } } const withScopeTrace = event => ({ ...event });\n` + observabilitySource, { mode: 'strip' });
const { RuntimeObservability: TestRuntimeObservability } = await import(`data:text/javascript;base64,${Buffer.from(observabilityCode).toString('base64')}`);
let fileRecorderSource = await fs.readFile(new URL('../entry/src/main/ets/agent-core/observability/FileRunRecorder.ts', import.meta.url), 'utf8');
fileRecorderSource = fileRecorderSource.replace(/import\s*\{[^}]*\}\s*from\s*['"][^'"]+['"];\s*/g, '');
const { FileRunRecorder } = await import(`data:text/javascript;base64,${Buffer.from(stripTypeScriptTypes(fileRecorderSource, { mode: 'strip' })).toString('base64')}`);
let auditWriterSource = await fs.readFile(new URL('../entry/src/main/ets/adapters/agent/AuditWriter.ets', import.meta.url), 'utf8');
let auditSubscriberSource = await fs.readFile(new URL('../entry/src/main/ets/adapters/agent/AuditEventSubscriber.ets', import.meta.url), 'utf8');
auditWriterSource = auditWriterSource.replace(/import\s*\{[^}]*\}\s*from\s*['"][^'"]+['"];\s*/g, '');
auditSubscriberSource = auditSubscriberSource.replace(/import\s*\{[^}]*\}\s*from\s*['"][^'"]+['"];\s*/g, '');
const auditCode = stripTypeScriptTypes(`const AGENT_EVENT_START = 'agent_start', AGENT_EVENT_TOOL_END = 'tool_end', AGENT_EVENT_END = 'agent_end';\n` +
  `const AppLogger = { forModule: () => ({ error() {} }) }, stringifyJsonCompat = JSON.stringify, parseJsonCompat = JSON.parse;\n` +
  `const AtomicTextWriter = { async writeChecked(storage, path, text, check) { if (!check()) throw new Error('check failed'); await storage.writeAtomic(path, text); } };\n` +
  `const normalizeAgentAuditRecord = (...args) => globalThis.__normalizeAgentAudit(...args);\n` + auditWriterSource + '\n' + auditSubscriberSource, { mode: 'strip' });
const { SandboxAuditWriter, AuditEventSubscriber } = await import(`data:text/javascript;base64,${Buffer.from(auditCode).toString('base64')}`);
let auditMigrationSource = await fs.readFile(new URL('../entry/src/main/ets/domain/agent/AgentAuditMigration.ets', import.meta.url), 'utf8');
auditMigrationSource = auditMigrationSource.replace(/import\s*\{[^}]*\}\s*from\s*['"][^'"]+['"];\s*/g, '');
const { normalizeAgentAuditRecord } = await import(`data:text/javascript;base64,${Buffer.from(stripTypeScriptTypes(auditMigrationSource, { mode: 'strip' })).toString('base64')}`);
globalThis.__normalizeAgentAudit = normalizeAgentAuditRecord;
let agentTraceSource = await fs.readFile(new URL('../entry/src/main/ets/services/chat/AgentTraceFormatter.ets', import.meta.url), 'utf8');
agentTraceSource = agentTraceSource.replace(/import\s*\{[^}]*\}\s*from\s*['"][^'"]+['"];\s*/g, '');
const { formatAgentTraceLog } = await import(`data:text/javascript;base64,${Buffer.from(stripTypeScriptTypes('const ArkJSON = JSON;\n' + agentTraceSource, { mode: 'strip' })).toString('base64')}`);
let shareNavigationSource = await fs.readFile(new URL('../entry/src/main/ets/services/share/ShareImageNavigationCoordinator.ets', import.meta.url), 'utf8');
let settingsBootstrapSource = await fs.readFile(new URL('../entry/src/main/ets/adapters/platform/MainSettingsBootstrap.ets', import.meta.url), 'utf8');
settingsBootstrapSource = settingsBootstrapSource.replace(/import\s*\{[^}]*\}\s*from\s*['"][^'"]+['"];\s*/g, '');
const settingsBootstrapCode = stripTypeScriptTypes(`const PersistentStorage = globalThis.__settingsBootstrapStorage;\n` +
  `const FIRST_LAUNCH_ONBOARDING_STORAGE_KEY = 'firstLaunchOnboardingVersion', SYNC_REMINDER_SUPPRESSED_KEY = 'syncReminderSuppressed', SYNC_REMINDER_FIRST_OPENED_AT_KEY = 'syncReminderFirstOpenedAt';\n` +
  `const DEFAULT_ENDPOINT_CONFIG = globalThis.__settingsBootstrapDefaults; const CHAT_CONTEXT_COMPRESSION_THRESHOLD_PERCENT_DEFAULT = 80, CHAT_CONTEXT_RECENT_ROUNDS_DEFAULT = 6;\n` +
  `const initializeChatCloudConfigStorage = () => globalThis.__settingsBootstrapCloud();\n` + settingsBootstrapSource, { mode: 'strip' });
globalThis.__settingsBootstrapStorage = { persistProp(key, value) { globalThis.__settingsBootstrapCalls.push([key, value]); } };
globalThis.__settingsBootstrapDefaults = new Proxy({}, { get: (_target, key) => String(key) });
globalThis.__settingsBootstrapCloud = () => globalThis.__settingsBootstrapCalls.push(['cloud-init']);
const { initializeMainSettingsStorage: testSettingsBootstrap } = await import(`data:text/javascript;base64,${Buffer.from(settingsBootstrapCode).toString('base64')}`);
let mainSettingsSource = await fs.readFile(new URL('../entry/src/main/ets/adapters/platform/MainSettingsAdapter.ets', import.meta.url), 'utf8');
mainSettingsSource = mainSettingsSource.replace(/import\s*\{[^}]*\}\s*from\s*['"][^'"]+['"];\s*/g, '');
const mainSettingsCode = stripTypeScriptTypes(`const AppStorage = globalThis.__mainSettingsStorage, DEFAULT_ENDPOINT_CONFIG = globalThis.__mainSettingsDefaults;\n` +
  `const configuredEndpointValueOrDefault = (value, fallback) => value.trim() || fallback;\n` +
  `const configuredEndpointSecretOrDefault = (value, fallback) => value.trim() || fallback; const normalizeVoiceTtsPreset = value => value;\n` +
  `const CHAT_CONTEXT_COMPRESSION_THRESHOLD_PERCENT_DEFAULT = 85, CHAT_CONTEXT_RECENT_ROUNDS_DEFAULT = 8;\n` +
  `const buildChatContextBudgetSettings = (threshold, rounds) => ({ threshold, rounds });\n` + mainSettingsSource, { mode: 'strip' });
globalThis.__mainSettingsStorage = { values: new Map(), get(key) { return this.values.get(key); } };
globalThis.__mainSettingsDefaults = { voiceTtsBaseUrl: 'voice-url', voiceTtsApiKey: 'voice-key', voiceTtsModel: 'voice-model',
  voiceTtsVoice: 'voice', voiceTtsStylePrompt: 'style', voiceTtsStreamingEnabled: true, avatarImageModel: 'avatar-model',
  avatarImageBaseUrl: 'avatar-url', avatarImageApiKey: 'avatar-key', avatarImageSize: 'size',
  avatarImageResponseFormat: 'response', avatarImageOutputFormat: 'output', avatarImageWatermark: true };
const { MainSettingsAdapter: TestMainSettingsAdapter } = await import(`data:text/javascript;base64,${Buffer.from(mainSettingsCode).toString('base64')}`);
shareNavigationSource = shareNavigationSource.replace(/import\s*\{[^}]*\}\s*from\s*['"][^'"]+['"];\s*/g, '');
const { ShareImageNavigationCoordinator } = await import(`data:text/javascript;base64,${Buffer.from(stripTypeScriptTypes('class ShareImageNavigationPort {}\n' + shareNavigationSource, { mode: 'strip' })).toString('base64')}`);
let knockAdapterSource = await fs.readFile(new URL('../entry/src/main/ets/adapters/platform/ProfileKnockShareAdapter.ets', import.meta.url), 'utf8');
knockAdapterSource = knockAdapterSource.replace(/import\s*\{[^}]*\}\s*from\s*['"][^'"]+['"];\s*/g, '');
const knockAdapterCode = stripTypeScriptTypes(`const window = globalThis.__knockWindow;\n` + knockAdapterSource, { mode: 'strip' });
globalThis.__knockWindow = { getLastWindow: () => globalThis.__knockWindowPending() };
const { ProfileKnockShareAdapter: TestKnockAdapter } = await import(`data:text/javascript;base64,${Buffer.from(knockAdapterCode).toString('base64')}`);
let shareBridgeSource = await fs.readFile(new URL('../entry/src/main/ets/utils/ShareImageBridge.ets', import.meta.url), 'utf8');
shareBridgeSource = shareBridgeSource.replace(/import\s*\{[^}]*\}\s*from\s*['"][^'"]+['"];\s*/g, '');
shareBridgeSource = shareBridgeSource.replace(/export\s*\{[^}]*\}\s*from\s*['"][^'"]+['"];\s*/g, '');
const shareBridgeCode = stripTypeScriptTypes(`const AppStorage = globalThis.__shareBridgeStorage, AppLogger = { info() {}, warnCause() {} };\n` +
  `const PENDING_SHARE_IMAGE_REQUEST_KEY = 'pendingShareImageRequest';\n` +
  `const parseJsonCompat = JSON.parse, stringifyJsonCompat = JSON.stringify, systemShare = {}, wantConstant = {};\n` + shareBridgeSource, { mode: 'strip' });
globalThis.__shareBridgeStorage = { values: new Map(), get(key) { return this.values.get(key); }, setOrCreate(key, value) { this.values.set(key, value); } };
const { ShareImageBridge: TestShareImageBridge } = await import(`data:text/javascript;base64,${Buffer.from(shareBridgeCode).toString('base64')}`);
let shareRouteSource = await fs.readFile(new URL('../entry/src/main/ets/adapters/platform/ShareImageRouteAdapter.ets', import.meta.url), 'utf8');
shareRouteSource = shareRouteSource.replace(/import\s*\{[^}]*\}\s*from\s*['"][^'"]+['"];\s*/g, '');
const shareRouteCode = stripTypeScriptTypes(`const AppStorage = globalThis.__shareBridgeStorage; const PENDING_SHARE_IMAGE_REQUEST_KEY = 'pendingShareImageRequest';\n` +
  `const ShareImageBridge = globalThis.__shareRouteBridge, router = globalThis.__shareRouteRouter, AppLogger = { errorCause() {} };\n` + shareRouteSource, { mode: 'strip' });
globalThis.__shareRouteBridge = TestShareImageBridge;
globalThis.__shareRouteRouter = { pushUrl: async () => {} };
const { ShareImageRouteAdapter: TestShareImageRoute } = await import(`data:text/javascript;base64,${Buffer.from(shareRouteCode).toString('base64')}`);
let agentConcurrencySource = await fs.readFile(new URL('../entry/src/main/ets/agent-core/orchestration/ConcurrencyController.ts', import.meta.url), 'utf8');
agentConcurrencySource = agentConcurrencySource.replace(/import\s*\{[^}]*\}\s*from\s*['"][^'"]+['"];\s*/g, '');
const agentConcurrencyCode = stripTypeScriptTypes(runtimeCancellationSource + '\n' + agentConcurrencySource, { mode: 'strip' });
const { ConcurrencyController: TestAgentConcurrency, RunCancellationToken: TestRunCancellationToken } =
  await import(`data:text/javascript;base64,${Buffer.from(agentConcurrencyCode).toString('base64')}`);
let sourceSyncSource = await fs.readFile(new URL('../entry/src/main/ets/services/data/MainSourceSyncService.ets', import.meta.url), 'utf8');
sourceSyncSource = sourceSyncSource.replace(/import\s*\{[^}]*\}\s*from\s*['"][^'"]+['"];\s*/g, '');
sourceSyncSource = `class CalendarMemoryStore { constructor(dir) { globalThis.__sourceSyncTest.reads.push(['calendar', dir]); } settings() { return globalThis.__sourceSyncTest.calendar; } snapshot() { return globalThis.__sourceSyncTest.snapshot; } shouldOfferConsent() { return globalThis.__sourceSyncTest.offer; } markConfigured() { globalThis.__sourceSyncTest.configured++; } consentChoice() { return { ...globalThis.__sourceSyncTest.choice }; } saveConsentChoice(choice) { globalThis.__sourceSyncTest.choice = choice; } saveSettings(settings) { globalThis.__sourceSyncTest.calendar = settings; } }\n` +
  `class SyncCancelledError extends Error { constructor() { super('同步已取消'); } }\n` +
  `class MailStore { constructor(dir) { globalThis.__sourceSyncTest.reads.push(['mail', dir]); } settings() { return globalThis.__sourceSyncTest.mail; } }\n` +
  `class StartupSourceSync { constructor(dir) { this.dir = dir; } markSynced(source, at) { globalThis.__sourceSyncTest.marks.push([this.dir, source, at]); } markAttempted(source) { globalThis.__sourceSyncTest.attempts.push(source); } markFailed(source) { globalThis.__sourceSyncTest.failures.push(source); } }\n` +
  `const MailService = { refresh: (...args) => globalThis.__sourceSyncTest.refresh(...args) }; const CalendarMemoryService = { refresh: (...args) => globalThis.__sourceSyncTest.calendarRefresh(...args) }; const MAIL_SOCKET_CLOSE_FAILED = 'mail_socket_close_failed';\n` + sourceSyncSource;
const sourceSyncCode = stripTypeScriptTypes(sourceSyncSource, { mode: 'strip' });
const { MainSourceSyncService } = await import(`data:text/javascript;base64,${Buffer.from(sourceSyncCode).toString('base64')}`);
let startupSyncSource = await fs.readFile(new URL('../entry/src/main/ets/utils/StartupSourceSync.ets', import.meta.url), 'utf8');
startupSyncSource = startupSyncSource.replace(/import\s*\{[^}]*\}\s*from\s*['"][^'"]+['"];\s*/g, '');
startupSyncSource = startupSyncSource.replace(/export\s*\{[^}]*\}\s*from\s*['"][^'"]+['"];\s*/g, '');
startupSyncSource = `export class SyncCancelledError extends Error { constructor() { super('同步已取消'); } }\n` +
  `class DataManagerStorage { join(...parts) { return parts.join('/'); } exists() { return false; } readJson(path, fallback) { return globalThis.__startupSyncTest[path] || fallback; } writeJsonAtomic(path, value) { globalThis.__startupSyncTest[path] = structuredClone(value); } }\n` +
  `const dataManagerInfo = () => {}; const dataManagerWarn = () => {};\n` + startupSyncSource;
const startupSyncCode = stripTypeScriptTypes(startupSyncSource, { mode: 'strip' });
const { StartupSourceSync: TestStartupSourceSync, SyncCancelledError: TestSyncCancelledError } = await import(`data:text/javascript;base64,${Buffer.from(startupSyncCode).toString('base64')}`);
let mailAnalysisSource = await fs.readFile(new URL('../entry/src/main/ets/utils/mail/MailAnalysis.ets', import.meta.url), 'utf8');
mailAnalysisSource = mailAnalysisSource.replace(/import\s*\{[^}]*\}\s*from\s*['"][^'"]+['"];\s*/g, '');
mailAnalysisSource = `const AppLogger = { info() {} }; const AI_LOGIN_REQUIRED_MESSAGE = 'login required';\n` + mailAnalysisSource;
const mailAnalysisCode = stripTypeScriptTypes(mailAnalysisSource, { mode: 'strip' });
const { MailAnalysis } = await import(`data:text/javascript;base64,${Buffer.from(mailAnalysisCode).toString('base64')}`);
const collectionSceneSource = await fs.readFile(new URL('../entry/src/main/ets/utils/WorkflowSceneConfig.ets', import.meta.url), 'utf8');
let collectionSpecSource = await fs.readFile(new URL('../entry/src/main/ets/domain/collection/CollectionTabSpec.ets', import.meta.url), 'utf8');
let collectionInitialSource = await fs.readFile(new URL('../entry/src/main/ets/domain/collection/CollectionInitialState.ets', import.meta.url), 'utf8');
collectionSpecSource = collectionSpecSource.replace(/import\s*\{[^}]*\}\s*from\s*['"][^'"]+['"];\s*/g, '');
collectionInitialSource = collectionInitialSource.replace(/import\s*\{[^}]*\}\s*from\s*['"][^'"]+['"];\s*/g, '');
const collectionInitialCode = stripTypeScriptTypes(collectionSceneSource + '\n' + collectionSpecSource + '\n' + collectionInitialSource, { mode: 'strip' });
const { collectionTabSpecs, createEmptyCollectionViewModels, collectionViewModelByTabIndex } = await import(`data:text/javascript;base64,${Buffer.from(collectionInitialCode).toString('base64')}`);
let imapSource = await fs.readFile(new URL('../entry/src/main/ets/utils/mail/MailImapClient.ets', import.meta.url), 'utf8');
imapSource = imapSource.replace(/import\s*\{[^}]*\}\s*from\s*['"][^'"]+['"];\s*/g, '');
imapSource = `const socket = { constructTLSSocketInstance: () => globalThis.__imapTest.socket, Protocol: { TLSv12: 1, TLSv13: 2 } }; class ImapFrames {}\n` +
  `const AppRequests = { registerExternalRequest: () => () => {} }; const AppLogger = { info() {}, warn() {} };\n` + imapSource;
const imapCode = stripTypeScriptTypes(imapSource, { mode: 'strip' });
const { MailImapClient } = await import(`data:text/javascript;base64,${Buffer.from(imapCode).toString('base64')}`);
let mailServiceSource = await fs.readFile(new URL('../entry/src/main/ets/utils/mail/MailService.ets', import.meta.url), 'utf8');
mailServiceSource = mailServiceSource.replace(/import\s*\{[^}]*\}\s*from\s*['"][^'"]+['"];\s*/g, '');
mailServiceSource = `const AppLogger = { info() {}, warn() {} }; const mailDay = () => 'today';\n` +
  `const MAIL_SOCKET_CLOSE_FAILED = 'mail_socket_close_failed'; class MailStore { settings() { return { enabled: false }; } }\n` +
  `const mailAnalysisFailure = () => ({ code: 'failed', message: 'failed' });\n` +
  `const MailAnalysis = { analyze: (...args) => globalThis.__mailCancelTest.analyze(...args) };\n` + mailServiceSource;
const mailServiceCode = stripTypeScriptTypes(mailServiceSource, { mode: 'strip' });
const { MailService } = await import(`data:text/javascript;base64,${Buffer.from(mailServiceCode).toString('base64')}`);
let voiceServiceSource = await fs.readFile(new URL('../entry/src/main/ets/services/voice/MainVoiceService.ets', import.meta.url), 'utf8');
voiceServiceSource = voiceServiceSource.replace(/import\s*\{[^}]*\}\s*from\s*['"][^'"]+['"];\s*/g, '');
voiceServiceSource = `class MainVoicePort {}\n` + voiceServiceSource;
const voiceServiceCode = stripTypeScriptTypes(voiceServiceSource, { mode: 'strip' });
const { MainVoiceService } = await import(`data:text/javascript;base64,${Buffer.from(voiceServiceCode).toString('base64')}`);
let shareInsightSource = await fs.readFile(new URL('../entry/src/main/ets/utils/ShareInsightService.ets', import.meta.url), 'utf8');
shareInsightSource = shareInsightSource.replace(/import\s*\{[^}]*\}\s*from\s*['"][^'"]+['"];\s*/g, '');
shareInsightSource = `const AppLogger = { warn() {}, warnCause() {} }; const parseJsonCompat = JSON.parse;\n` + shareInsightSource;
const shareInsightCode = stripTypeScriptTypes(shareInsightSource, { mode: 'strip' });
const { ShareInsightService } = await import(`data:text/javascript;base64,${Buffer.from(shareInsightCode).toString('base64')}`);
let galleryAnalyzerSource = await fs.readFile(new URL('../entry/src/main/ets/utils/gallery/GalleryAnalyzer.ets', import.meta.url), 'utf8');
galleryAnalyzerSource = galleryAnalyzerSource.replace(/import\s*\{[^}]*\}\s*from\s*['"][^'"]+['"];\s*/g, '');
const galleryQueueSource = await fs.readFile(new URL('../entry/src/main/ets/utils/gallery/GalleryWorkQueue.ets', import.meta.url), 'utf8');
galleryAnalyzerSource = `class GalleryOcrService { async release() {} } class GalleryReverseGeocoder {} const fileIo = { OpenMode: { READ_ONLY: 0 }, open: (...args) => globalThis.__galleryAnalyzerTest.open(...args), close: (...args) => globalThis.__galleryAnalyzerTest.close(...args) }; const image = { createImageSource: (...args) => globalThis.__galleryAnalyzerTest.imageSource(...args) }; const GalleryExifUtils = { isValidLocation: () => true }; const GalleryImageStore = { persist: (...args) => globalThis.__galleryAnalyzerTest.persist(...args) }; const GalleryStorage = { loadResults: () => [], loadResult: () => null, formatDate: () => '2026-01-01', locationCacheKey: () => 'location', loadLocationCache: () => ({}), saveLocationCacheRecord: (...args) => globalThis.__galleryAnalyzerTest.saveLocation(...args) };\n` + galleryQueueSource + '\n' + galleryAnalyzerSource;
const galleryAnalyzerCode = stripTypeScriptTypes(galleryAnalyzerSource, { mode: 'strip' });
const { GalleryAnalyzer } = await import(`data:text/javascript;base64,${Buffer.from(galleryAnalyzerCode).toString('base64')}`);
let avatarServiceSource = await fs.readFile(new URL('../entry/src/main/ets/services/avatar/MainAvatarService.ets', import.meta.url), 'utf8');
avatarServiceSource = avatarServiceSource.replace(/import\s*\{[^}]*\}\s*from\s*['"][^'"]+['"];\s*/g, '');
const avatarServiceCode = stripTypeScriptTypes(`const MANAGED_CONCURRENCY_BUSY = 'operation_busy'; const AVATAR_ROLLBACK_FAILED = 'avatar_rollback_failed'; class AvatarCommandPort {}\n` + source + '\n' + avatarServiceSource, { mode: 'strip' });
const { MainAvatarService } = await import(`data:text/javascript;base64,${Buffer.from(avatarServiceCode).toString('base64')}`);
let avatarDomainSource = await fs.readFile(new URL('../entry/src/main/ets/datamanager/avatar/AvatarService.ets', import.meta.url), 'utf8');
avatarDomainSource = avatarDomainSource.replace(/import\s*\{[^}]*\}\s*from\s*['"][^'"]+['"];\s*/g, '');
avatarDomainSource = `class AvatarStorage {} class AvatarForegroundService {} class AvatarPromptBuilder {} class SeedreamAvatarProvider {} const nowIsoLocal = () => 'now'; const AVATAR_ROLLBACK_FAILED = 'avatar_rollback_failed';\n` + avatarDomainSource;
const avatarDomainCode = stripTypeScriptTypes(avatarDomainSource, { mode: 'strip' });
const { AvatarService } = await import(`data:text/javascript;base64,${Buffer.from(avatarDomainCode).toString('base64')}`);
let knockSource = await fs.readFile(new URL('../entry/src/main/ets/utils/ProfileKnockShareService.ets', import.meta.url), 'utf8');
knockSource = knockSource.slice(knockSource.indexOf('export class ProfileKnockShareService'));
knockSource = `const harmonyShare = globalThis.__knockTest.platform; const AppLogger = { info() {}, warnCause() {} }; const PROFILE_KNOCK_SHARE_UTD = 'profile'; const ProfileShareLaunchBridge = { removeListener() {} };\n` + knockSource;
globalThis.__knockTest = { platform: {} };
const knockCode = stripTypeScriptTypes(knockSource, { mode: 'strip' });
const { ProfileKnockShareService } = await import(`data:text/javascript;base64,${Buffer.from(knockCode).toString('base64')}`);

const chatSourceUrl = new URL('../entry/src/main/ets/usecases/home/HomeComfortChatUseCase.ets', import.meta.url);
const comfortRulesUrl = new URL('../entry/src/main/ets/usecases/home/HomeEmotionalSupport.ets', import.meta.url);
let comfortRules = await fs.readFile(comfortRulesUrl, 'utf8');
comfortRules = comfortRules.replace(/import\s*\{[^}]*\}\s*from\s*['"][^'"]+['"];\s*/g, '');
let chatSource = await fs.readFile(chatSourceUrl, 'utf8');
chatSource = chatSource.replace(/import\s*\{[^}]*\}\s*from\s*['"][^'"]+['"];\s*/g, '');
chatSource = `const cachedUserProfilePromptBlock = () => '';\n` +
  `const stringifyJsonCompat = (value, space) => JSON.stringify(value, null, space);\n` +
  `const parseJsonCompat = text => JSON.parse(text);\n` +
  `const unexpectedAttribution = () => { throw new Error('unexpected attribution dependency'); };\n` +
  `const chatAttributionFingerprint = unexpectedAttribution, chatPersonTitle = unexpectedAttribution, chatSubjectKinds = unexpectedAttribution, verifiedChatPersonName = unexpectedAttribution;\n` +
  comfortRules + '\n' + chatSource;
const chatCode = stripTypeScriptTypes(chatSource, { mode: 'strip' });
const { HomeComfortChatUseCase } = await import(`data:text/javascript;base64,${Buffer.from(chatCode).toString('base64')}`);
const summaryUrl = new URL('../entry/src/main/ets/usecases/chat/ChatContextSummaryUseCase.ets', import.meta.url);
let summarySource = await fs.readFile(summaryUrl, 'utf8');
summarySource = summarySource.replace(/import\s*\{[^}]*\}\s*from\s*['"][^'"]+['"];\s*/g, '');
const summaryCode = stripTypeScriptTypes(summarySource, { mode: 'strip' });
const { ChatContextSummaryUseCase } = await import(`data:text/javascript;base64,${Buffer.from(summaryCode).toString('base64')}`);
const plannerTestUrl = new URL('../entry/src/main/ets/usecases/model/PlannerConnectionTestUseCase.ets', import.meta.url);
let plannerTestSource = await fs.readFile(plannerTestUrl, 'utf8');
plannerTestSource = plannerTestSource.replace(/import\s*\{[^}]*\}\s*from\s*['"][^'"]+['"];\s*/g, '');
const plannerTestCode = stripTypeScriptTypes(plannerTestSource, { mode: 'strip' });
const { PlannerConnectionTestUseCase } = await import(`data:text/javascript;base64,${Buffer.from(plannerTestCode).toString('base64')}`);
const chatRunStateUrl = new URL('../entry/src/main/ets/services/chat/MainChatRunStateService.ets', import.meta.url);
let chatRunStateSource = await fs.readFile(chatRunStateUrl, 'utf8');
chatRunStateSource = chatRunStateSource.replace(/import\s*\{[^}]*\}\s*from\s*['"][^'"]+['"];\s*/g, '');
const chatRunStateCode = stripTypeScriptTypes(source + '\nclass ChatRunStatePort {}\n' + chatRunStateSource, { mode: 'strip' });
const { MainChatRunStateService } = await import(`data:text/javascript;base64,${Buffer.from(chatRunStateCode).toString('base64')}`);
let chatSessionVmSource = await fs.readFile(new URL('../entry/src/main/ets/services/chat/MainChatSessionViewModel.ets', import.meta.url), 'utf8');
chatSessionVmSource = chatSessionVmSource.replace(/import\s*\{[^}]*\}\s*from\s*['"][^'"]+['"];\s*/g, '');
let chatSnapshotSource = await fs.readFile(new URL('../entry/src/main/ets/domain/chat/ChatSessionSnapshot.ets', import.meta.url), 'utf8');
chatSnapshotSource = chatSnapshotSource.replace(/import\s*\{[^}]*\}\s*from\s*['"][^'"]+['"];\s*/g, '');
const chatSessionVmCode = stripTypeScriptTypes("const CHAT_MESSAGE_KIND_CHAT = 'chat', CHAT_MESSAGE_KIND_TASK_RESULT = 'task_result', CHAT_IMAGE_ATTACHMENT_ONLY_PROMPT = '请分析这张图片。'; const normalizeChatMode = mode => mode === 'local_inference' ? 'local_inference' : 'cloud_agent'; const normalizeChatImageAttachments = paths => [...new Set(paths.map(p => p.trim()).filter(Boolean))].slice(0, 9); const createChatMessage = (id, role, kind, content, createdAt, trace, imagePath, imagePaths, voice) => ({ id, role, kind, content, createdAt, trace, imagePath, imagePaths, voice });\n" + chatSnapshotSource + '\n' + chatSessionVmSource, { mode: 'strip' });
const { MainChatSessionViewModel } = await import(`data:text/javascript;base64,${Buffer.from(chatSessionVmCode).toString('base64')}`);
const scriptedModelUrl = new URL('../entry/src/main/ets/adapters/agent/ScriptedModelPort.ets', import.meta.url);
let scriptedModelSource = await fs.readFile(scriptedModelUrl, 'utf8');
scriptedModelSource = scriptedModelSource.replace(/import\s*\{[^}]*\}\s*from\s*['"][^'"]+['"];\s*/g, '');
const scriptedModelCode = stripTypeScriptTypes(scriptedModelSource, { mode: 'strip' });
const { ScriptedModelPort, scriptedToolCall } = await import(`data:text/javascript;base64,${Buffer.from(scriptedModelCode).toString('base64')}`);
const appRequestsUrl = new URL('../entry/src/main/ets/utils/AppRequests.ets', import.meta.url);
let appRequestsSource = await fs.readFile(appRequestsUrl, 'utf8');
appRequestsSource = appRequestsSource.replace(/import\s*\{[^}]*\}\s*from\s*['"][^'"]+['"];\s*/g, '');
appRequestsSource = `const http = { createHttp: () => ({ destroy() { this.destroyCount = (this.destroyCount || 0) + 1; } }) };\n` + appRequestsSource;
const appRequestsCode = stripTypeScriptTypes(appRequestsSource, { mode: 'strip' });
const { AppRequests } = await import(`data:text/javascript;base64,${Buffer.from(appRequestsCode).toString('base64')}`);
let geocoderSource = await fs.readFile(new URL('../entry/src/main/ets/utils/gallery/GalleryReverseGeocoder.ets', import.meta.url), 'utf8');
geocoderSource = geocoderSource.replace(/import\s*\{[^}]*\}\s*from\s*['"][^'"]+['"];\s*/g, '');
geocoderSource = `const AppRequests = globalThis.__geocoderRequests; const http = { RequestMethod: { GET: 'GET' }, HttpDataType: { STRING: 1 } }; const ArkJSON = JSON;\n` + geocoderSource;
globalThis.__geocoderRequests = AppRequests;
const geocoderCode = stripTypeScriptTypes(geocoderSource, { mode: 'strip' });
const { GalleryReverseGeocoder } = await import(`data:text/javascript;base64,${Buffer.from(geocoderCode).toString('base64')}`);
let poiSource = await fs.readFile(new URL('../entry/src/main/ets/utils/AmapPoiSearch.ets', import.meta.url), 'utf8');
poiSource = poiSource.replace(/import\s*\{[^}]*\}\s*from\s*['"][^'"]+['"];\s*/g, '');
poiSource = `const AppRequests = globalThis.__geocoderRequests; const http = { RequestMethod: { GET: 'GET' }, HttpDataType: { STRING: 1 } }; const ArkJSON = JSON;\n` + poiSource;
const { AmapPoiSearch } = await import(`data:text/javascript;base64,${Buffer.from(stripTypeScriptTypes(poiSource, { mode: 'strip' })).toString('base64')}`);
let seedreamSource = await fs.readFile(new URL('../entry/src/main/ets/datamanager/avatar/SeedreamAvatarProvider.ets', import.meta.url), 'utf8');
seedreamSource = seedreamSource.slice(seedreamSource.indexOf('class AvatarHttpResource'));
seedreamSource = `const AppRequests = globalThis.__seedreamTest.requests; const AiServiceAccess = { requireAllowed() {} }; const http = { RequestMethod: { GET: 'GET', POST: 'POST' }, HttpDataType: { ARRAY_BUFFER: 1, STRING: 2 } }; const createSeedreamRequestBody = () => ({}); const ArkJSON = JSON;\n` + seedreamSource;
globalThis.__seedreamTest = { requests: AppRequests };
const seedreamCode = stripTypeScriptTypes(seedreamSource, { mode: 'strip' });
const { SeedreamAvatarProvider } = await import(`data:text/javascript;base64,${Buffer.from(seedreamCode).toString('base64')}`);
const requestGroupsUrl = new URL('../entry/src/main/ets/ports/model/RequestGroupRegistry.ets', import.meta.url);
const requestGroupsCode = stripTypeScriptTypes(await fs.readFile(requestGroupsUrl, 'utf8'), { mode: 'strip' });
const { RequestGroupRegistry } = await import(`data:text/javascript;base64,${Buffer.from(requestGroupsCode).toString('base64')}`);
const pacerUrl = new URL('../entry/src/main/ets/domain/chat/ChatStreamDisplayPacer.ets', import.meta.url);
const flushPolicyUrl = new URL('../entry/src/main/ets/domain/chat/ChatStreamUpdatePolicy.ets', import.meta.url);
const persistenceUrl = new URL('../entry/src/main/ets/services/chat/MainChatStreamPersistenceService.ets', import.meta.url);
const pacerSource = await fs.readFile(pacerUrl, 'utf8');
const flushPolicySource = await fs.readFile(flushPolicyUrl, 'utf8');
let persistenceSource = await fs.readFile(persistenceUrl, 'utf8');
persistenceSource = persistenceSource.replace(/import\s*\{[^}]*\}\s*from\s*['"][^'"]+['"];\s*/g, '');
const streamSource =
  pacerSource + '\n' + flushPolicySource + '\nclass ChatStreamPersistencePort {}\n' + persistenceSource;
const streamCode = stripTypeScriptTypes(streamSource, { mode: 'strip' });
const { MainChatStreamPersistenceService } = await import(`data:text/javascript;base64,${Buffer.from(streamCode).toString('base64')}`);
const sessionMutationPolicySource = await fs.readFile(new URL('../entry/src/main/ets/domain/chat/ChatSessionMutationPolicy.ets', import.meta.url), 'utf8');
const { chatSessionMutationIsBusy } = await import(`data:text/javascript;base64,${Buffer.from(stripTypeScriptTypes(sessionMutationPolicySource, { mode: 'strip' })).toString('base64')}`);
let cloudLogVmSource = await fs.readFile(new URL('../entry/src/main/ets/services/chat/CloudLogViewModel.ets', import.meta.url), 'utf8');
cloudLogVmSource = cloudLogVmSource.replace(/import\s*\{[^}]*\}\s*from\s*['"][^'"]+['"];\s*/g, '');
let traceFormatterSource = await fs.readFile(new URL('../entry/src/main/ets/services/chat/AgentTraceFormatter.ets', import.meta.url), 'utf8');
traceFormatterSource = traceFormatterSource.replace(/import\s*\{[^}]*\}\s*from\s*['"][^'"]+['"];\s*/g, '');
const cloudOutputSource = await fs.readFile(new URL('../entry/src/main/ets/utils/CloudLogOutput.ets', import.meta.url), 'utf8');
const cloudLogCode = stripTypeScriptTypes('const ArkJSON = JSON;\n' + cloudOutputSource + '\n' + traceFormatterSource + '\n' + cloudLogVmSource, { mode: 'strip' });
const { CloudLogViewModel } = await import(`data:text/javascript;base64,${Buffer.from(cloudLogCode).toString('base64')}`);
let startupSettingSource = await fs.readFile(new URL('../entry/src/main/ets/services/data/StartupSyncSettingViewModel.ets', import.meta.url), 'utf8');
startupSettingSource = startupSettingSource.replace(/import\s*\{[^}]*\}\s*from\s*['"][^'"]+['"];\s*/g, '');
const { StartupSyncSettingViewModel } = await import(`data:text/javascript;base64,${Buffer.from(stripTypeScriptTypes(startupSettingSource, { mode: 'strip' })).toString('base64')}`);
let syncReminderSource = await fs.readFile(new URL('../entry/src/main/ets/services/data/SyncReminderViewModel.ets', import.meta.url), 'utf8');
syncReminderSource = syncReminderSource.replace(/import\s*\{[^}]*\}\s*from\s*['"][^'"]+['"];\s*/g, '');
const { SyncReminderViewModel } = await import(`data:text/javascript;base64,${Buffer.from(stripTypeScriptTypes(syncReminderSource, { mode: 'strip' })).toString('base64')}`);
let pageWindowSource = await fs.readFile(new URL('../entry/src/main/ets/services/home/PageWindowViewModel.ets', import.meta.url), 'utf8');
pageWindowSource = pageWindowSource.replace(/import\s*\{[^}]*\}\s*from\s*['"][^'"]+['"];\s*/g, '');
const { PageWindowViewModel } = await import(`data:text/javascript;base64,${Buffer.from(stripTypeScriptTypes(pageWindowSource, { mode: 'strip' })).toString('base64')}`);
const agentRouteTargetSource = await fs.readFile(new URL('../entry/src/main/ets/domain/agent/AgentRouteTarget.ets', import.meta.url), 'utf8');
let agentRouteVmSource = await fs.readFile(new URL('../entry/src/main/ets/services/agent/AgentRouteViewModel.ets', import.meta.url), 'utf8');
agentRouteVmSource = agentRouteVmSource.replace(/import\s*\{[^}]*\}\s*from\s*['"][^'"]+['"];\s*/g, '');
const { AgentRouteViewModel } = await import(`data:text/javascript;base64,${Buffer.from(stripTypeScriptTypes(agentRouteTargetSource + '\n' + agentRouteVmSource, { mode: 'strip' })).toString('base64')}`);
const streamTestClock = { nowMs: () => Date.now() };
const streamTestScheduler = { schedule(delay, callback) {
  const id = globalThis.__streamTestTimers.schedule(callback, delay);
  return { cancel() { globalThis.__streamTestTimers.clear(id); } };
} };
let shareStreamSource = await fs.readFile(new URL('../entry/src/main/ets/services/share/ProfileShareStreamService.ets', import.meta.url), 'utf8');
shareStreamSource = shareStreamSource.replace(/import\s*\{[^}]*\}\s*from\s*['"][^'"]+['"];\s*/g, '');
const shareStreamCode = stripTypeScriptTypes(`class ProfileShareStreamPort {}\n` + streamSource + '\n' + shareStreamSource, { mode: 'strip' });
const { ProfileShareStreamService } = await import(`data:text/javascript;base64,${Buffer.from(shareStreamCode).toString('base64')}`);
const chatDomainRoot = new URL('../entry/src/main/ets/domain/chat/', import.meta.url);
const chatModeSource = await fs.readFile(new URL('ChatMode.ets', chatDomainRoot), 'utf8');
const voiceTypesSource = await fs.readFile(new URL('VoiceInteractionTypes.ets', chatDomainRoot), 'utf8');
let sessionTypesSource = await fs.readFile(new URL('ChatSessionTypes.ets', chatDomainRoot), 'utf8');
sessionTypesSource = sessionTypesSource.replace(/import\s*\{[^}]*\}\s*from\s*['"][^'"]+['"];\s*/g, '')
  .replace(/export\s*\{\s*CHAT_MODE_CLOUD_AGENT\s*,\s*CHAT_MODE_LOCAL_INFERENCE\s*\};/, '');
const chatDomainCode = stripTypeScriptTypes(chatModeSource + '\n' + voiceTypesSource + '\n' + sessionTypesSource, { mode: 'strip' });
const { createChatMessage, CHAT_MESSAGE_KIND_CHAT, buildCloudContextMessages, buildChatToolTraceLine,
  parseChatToolTraceLine, chatMessageContextText } = await import(`data:text/javascript;base64,${Buffer.from(chatDomainCode).toString('base64')}`);
let chatStorageSource = await fs.readFile(new URL('../entry/src/main/ets/utils/ChatSessionStorage.ets', import.meta.url), 'utf8');
chatStorageSource = chatStorageSource.replace(/import\s+fs\s+from\s+['"][^'"]+['"];\s*/g, '')
  .replace(/import\s*\{[^}]*\}\s*from\s*['"][^'"]+['"];\s*/g, '');
const chatStorageFakes = `const fs = {}; class DataManagerStorage {} class MemoryChangeJournal { mark() {} }\n` +
  `const parseJsonCompat = JSON.parse; const stringifyJsonCompat = (value, spaces) => JSON.stringify(value, null, spaces);\n`;
const chatStorageCode = stripTypeScriptTypes(chatStorageFakes + chatModeSource + '\n' + voiceTypesSource + '\n' +
  sessionTypesSource + '\n' + chatStorageSource, { mode: 'strip' });
const { ChatSessionStorage: TestChatSessionStorage } = await import(`data:text/javascript;base64,${Buffer.from(chatStorageCode).toString('base64')}`);
let streamViewModelSource = await fs.readFile(new URL('../entry/src/main/ets/services/chat/MainChatStreamViewModel.ets', import.meta.url), 'utf8');
let projectionSource = await fs.readFile(new URL('../entry/src/main/ets/services/chat/ChatMessageProjection.ets', import.meta.url), 'utf8');
let avatarImageSource = await fs.readFile(new URL('../entry/src/main/ets/usecases/avatar/PrepareAvatarImageUseCase.ets', import.meta.url), 'utf8');
const homeStartupSource = await fs.readFile(new URL('../entry/src/main/ets/services/home/HomeStartupViewModel.ets', import.meta.url), 'utf8');
const pageLifecycleSource = await fs.readFile(new URL('../entry/src/main/ets/services/home/MainPageLifecycleViewModel.ets', import.meta.url), 'utf8');
const { MainPageLifecycleViewModel } = await import(`data:text/javascript;base64,${Buffer.from(stripTypeScriptTypes(pageLifecycleSource, { mode: 'strip' })).toString('base64')}`);
let mainPageVmSource = await fs.readFile(new URL('../entry/src/main/ets/services/home/MainPageViewModel.ets', import.meta.url), 'utf8');
mainPageVmSource = mainPageVmSource.replace(/import\s*\{[^}]*\}\s*from\s*['"][^'"]+['"];\s*/g, '');
const mainTabSource = await fs.readFile(new URL('../entry/src/main/ets/domain/home/MainTabIndex.ets', import.meta.url), 'utf8');
const { MainPageViewModel: TestMainPageViewModel } = await import(`data:text/javascript;base64,${Buffer.from(stripTypeScriptTypes(mainTabSource + '\n' + pageLifecycleSource + '\n' + mainPageVmSource, { mode: 'transform' })).toString('base64')}`);
let concernCacheSource = await fs.readFile(new URL('../entry/src/main/ets/adapters/home/HomeComfortConcernStore.ets', import.meta.url), 'utf8');
concernCacheSource = concernCacheSource.replace(/import\s*\{[^}]*\}\s*from\s*['"][^'"]+['"];\s*/g, '');
const { HomeComfortConcernStore } = await import(`data:text/javascript;base64,${Buffer.from(stripTypeScriptTypes(
  `const homeComfortConcernTitle = title => title;\n` + concernCacheSource, { mode: 'strip' })).toString('base64')}`);
const settingsNavigationSource = await fs.readFile(new URL('../entry/src/main/ets/services/settings/MainSettingsNavigationViewModel.ets', import.meta.url), 'utf8');
const settingsPolicySource = await fs.readFile(new URL('../entry/src/main/ets/domain/settings/SettingsNavigationPolicy.ets', import.meta.url), 'utf8');
const settingsPolicy = await import(`data:text/javascript;base64,${Buffer.from(stripTypeScriptTypes(settingsPolicySource, { mode: 'transform' })).toString('base64')}`);
const { MainSettingsNavigationViewModel } = await import(`data:text/javascript;base64,${Buffer.from(stripTypeScriptTypes(settingsNavigationSource, { mode: 'strip' })).toString('base64')}`);
const { HomeStartupViewModel } = await import(`data:text/javascript;base64,${Buffer.from(stripTypeScriptTypes(homeStartupSource.replace(/import\s*\{[^}]*\}\s*from\s*['"][^'"]+['"];\s*/g, ''), { mode: 'strip' })).toString('base64')}`);
let chatImageSource = await fs.readFile(new URL('../entry/src/main/ets/usecases/chat/ChatImageContextUseCase.ets', import.meta.url), 'utf8');
let chatImagePolicySource = await fs.readFile(new URL('../entry/src/main/ets/domain/chat/ChatImagePolicy.ets', import.meta.url), 'utf8');
const chatCopyStorageSource = await fs.readFile(new URL('../entry/src/main/ets/utils/ChatSessionStorage.ets', import.meta.url), 'utf8');
const copyFileMethod = chatCopyStorageSource.slice(chatCopyStorageSource.indexOf('  private static copyFile('),
  chatCopyStorageSource.indexOf('  private static childPath(')).replace('private static', 'static');
globalThis.__chatCopyFs = {};
const { CopyFileTest } = await import(`data:text/javascript;base64,${Buffer.from(stripTypeScriptTypes(
  `const fs = globalThis.__chatCopyFs; export class CopyFileTest {\n${copyFileMethod}\n}`, { mode: 'strip' })).toString('base64')}`);
chatImagePolicySource = chatImagePolicySource.replace(/import\s*\{[^}]*\}\s*from\s*['"][^'"]+['"];\s*/g, '');
chatImageSource = chatImageSource.replace(/import\s*\{[^}]*\}\s*from\s*['"][^'"]+['"];\s*/g, '');
const { ChatImageContextUseCase } = await import(`data:text/javascript;base64,${Buffer.from(stripTypeScriptTypes(
  `const chatMessageImagePaths = message => message.imagePaths || (message.imagePath ? [message.imagePath] : []);\n` + chatImagePolicySource + chatImageSource, { mode: 'strip' })).toString('base64')}`);
avatarImageSource = avatarImageSource.replace(/import\s*\{[^}]*\}\s*from\s*['"][^'"]+['"];\s*/g, '');
const { PrepareAvatarImageUseCase } = await import(`data:text/javascript;base64,${Buffer.from(stripTypeScriptTypes(avatarImageSource, { mode: 'strip' })).toString('base64')}`);
projectionSource = projectionSource.replace(/import\s*\{[^}]*\}\s*from\s*['"][^'"]+['"];\s*/g, '');
const projectionCode = stripTypeScriptTypes(`const createEmptyChatStreamDisplaySnapshot = () => ({ sessionId: '', messageId: '', active: false });\n` +
  `const chatMessageImagePaths = message => message.imagePaths || [];\n` +
  `const splitAssistantThinkingContent = text => ({ content: text, thinkingContent: '' });\n` + projectionSource, { mode: 'strip' });
const { projectChatMessages, ChatDisplayViewModel } = await import(`data:text/javascript;base64,${Buffer.from(projectionCode).toString('base64')}`);
streamViewModelSource = streamViewModelSource.replace(/import\s*\{[^}]*\}\s*from\s*['"][^'"]+['"];\s*/g, '');
const streamViewModelCode = stripTypeScriptTypes(ACTION_CARD_PRELUDE +
  'const FINISH_REASON_LOOP_DETECTED = globalThis.__finishReasons.FINISH_REASON_LOOP_DETECTED, ' +
  'isInconclusiveFinishReason = globalThis.__finishReasons.isInconclusiveFinishReason;\n' +
  chatModeSource + '\n' + voiceTypesSource + '\n' + sessionTypesSource + '\n' + chatRunProjectionSource + '\n' + streamViewModelSource, { mode: 'strip' });
const { MainChatStreamViewModel, MainChatStreamRun } = await import(`data:text/javascript;base64,${Buffer.from(streamViewModelCode).toString('base64')}`);
let contextBudgetSource = await fs.readFile(new URL('../entry/src/main/ets/domain/chat/ChatContextBudget.ets', import.meta.url), 'utf8');
contextBudgetSource = contextBudgetSource.replace(/import\s*\{[^}]*\}\s*from\s*['"][^'"]+['"];\s*/g, '');
let composerSource = await fs.readFile(new URL('../entry/src/main/ets/services/chat/ChatContextComposer.ets', import.meta.url), 'utf8');
composerSource = composerSource.replace(/import\s*\{[^}]*\}\s*from\s*['"][^'"]+['"];\s*/g, '');
const composerCode = stripTypeScriptTypes(chatModeSource + '\n' + voiceTypesSource + '\n' + sessionTypesSource + '\n' + contextBudgetSource + '\n' + composerSource, { mode: 'strip' });
const { ChatContextComposer, normalizeChatContextBudgetSettings } = await import(`data:text/javascript;base64,${Buffer.from(composerCode).toString('base64')}`);
let summaryFallbackSource = await fs.readFile(new URL('../entry/src/main/ets/usecases/chat/ChatContextSummaryFallbackUseCase.ets', import.meta.url), 'utf8');
summaryFallbackSource = summaryFallbackSource.replace(/import\s*\{[^}]*\}\s*from\s*['"][^'"]+['"];\s*/g, '');
const summaryFallbackCode = stripTypeScriptTypes(chatModeSource + '\n' + voiceTypesSource + '\n' + sessionTypesSource + '\n' + contextBudgetSource + '\n' + summaryFallbackSource, { mode: 'strip' });
const { ChatContextSummaryFallbackUseCase } = await import(`data:text/javascript;base64,${Buffer.from(summaryFallbackCode).toString('base64')}`);
let sessionControllerSource = await fs.readFile(new URL('../entry/src/main/ets/adapters/chat/ChatSessionController.ets', import.meta.url), 'utf8');
sessionControllerSource = sessionControllerSource.replace(/import\s*\{[^}]*\}\s*from\s*['"][^'"]+['"];\s*/g, '')
  .replace(/export\s*\{[^}]*\}\s*from\s*['"][^'"]+['"];\s*/g, '');
globalThis.__sessionControllerStorage = {};
const sessionControllerFakes = `const ChatSessionStorage = globalThis.__sessionControllerStorage;\n` +
  `const DebugSettings = { isEnabled: () => true };\n`;
const sessionControllerCode = stripTypeScriptTypes(sessionControllerFakes + chatModeSource + '\n' + voiceTypesSource + '\n' +
  sessionTypesSource + '\n' + sessionControllerSource, { mode: 'strip' });
const { ChatSessionController } = await import(`data:text/javascript;base64,${Buffer.from(sessionControllerCode).toString('base64')}`);
const cloudConfigUrl = new URL('../entry/src/main/ets/ports/model/CloudModelConfig.ets', import.meta.url);
const cloudConfigCode = stripTypeScriptTypes(await fs.readFile(cloudConfigUrl, 'utf8'), { mode: 'strip' });
const { cloudPlannerApiKey, cloudDeciderApiKey } = await import(`data:text/javascript;base64,${Buffer.from(cloudConfigCode).toString('base64')}`);
let cloudConfigAdapterSource = await fs.readFile(new URL('../entry/src/main/ets/adapters/model/CloudConfigAdapter.ets', import.meta.url), 'utf8');
cloudConfigAdapterSource = cloudConfigAdapterSource.replace(/import\s*\{[^}]*\}\s*from\s*['"][^'"]+['"];\s*/g, '');
const cloudConfigAdapterCode = stripTypeScriptTypes(`const readChatCloudConfig = () => globalThis.__cloudConfigAdapterValue;\n` +
  cloudConfigCode + '\n' + cloudConfigAdapterSource, { mode: 'strip' });
const { CloudConfigAdapter: TestCloudConfigAdapter } = await import(`data:text/javascript;base64,${Buffer.from(cloudConfigAdapterCode).toString('base64')}`);
let cloudSettingsSource = await fs.readFile(new URL('../entry/src/main/ets/utils/CloudSettingsConfig.ets', import.meta.url), 'utf8');
cloudSettingsSource = cloudSettingsSource.replace(/import\s*\{[^}]*\}\s*from\s*['"][^'"]+['"];\s*/g, '');
const endpointDefaultsSource = await fs.readFile(new URL('../entry/src/main/ets/config/DefaultEndpointConfig.ets', import.meta.url), 'utf8');
const endpointHelpers = endpointDefaultsSource.slice(endpointDefaultsSource.indexOf('export function configuredEndpointValueOrDefault'));
const sensitiveSource = await fs.readFile(new URL('../entry/src/main/ets/utils/SensitiveValueUtils.ets', import.meta.url), 'utf8');
const visibilitySource = await fs.readFile(new URL('../entry/src/main/ets/utils/DefaultSettingVisibility.ets', import.meta.url), 'utf8');
const cloudApiSource = await fs.readFile(new URL('../entry/src/main/ets/utils/CloudApiCompatibility.ets', import.meta.url), 'utf8');
const cloudSettingsCode = stripTypeScriptTypes(sensitiveSource + '\n' + endpointHelpers + '\n' + visibilitySource + '\n' + cloudApiSource + '\n' + cloudSettingsSource, { mode: 'strip' });
const { resolveCloudSettings: testResolveCloudSettings, updateUnifiedCloudSetting: testUpdateUnifiedCloudSetting } = await import(`data:text/javascript;base64,${Buffer.from(cloudSettingsCode).toString('base64')}`);
const syncViewModelUrl = new URL('../entry/src/main/ets/services/home/MainDataSyncViewModel.ets', import.meta.url);
let syncViewModelSource = await fs.readFile(syncViewModelUrl, 'utf8');
syncViewModelSource = syncViewModelSource.replace(/import\s*\{[^}]*\}\s*from\s*['"][^'"]+['"];\s*/g, '');
const syncViewModelCode = stripTypeScriptTypes('export class SyncCancelledError extends Error {}\n' + syncViewModelSource, { mode: 'strip' });
const { MainDataSyncViewModel, SyncCancelledError } = await import(`data:text/javascript;base64,${Buffer.from(syncViewModelCode).toString('base64')}`);
const homeViewModelUrl = new URL('../entry/src/main/ets/services/home/MainHomeViewModel.ets', import.meta.url);
let homeViewModelSource = await fs.readFile(homeViewModelUrl, 'utf8');
homeViewModelSource = homeViewModelSource.replace(/import\s*\{[^}]*\}\s*from\s*['"][^'"]+['"];\s*/g, '');
homeViewModelSource = `const HOME_TASK_SOURCE_EVENT_LIMIT = 72, HOME_COMFORT_CHAT_WINDOW_DAYS = 7;\n` +
  `class HomeComfortReadError extends Error {}\n` +
  `const homeComfortInputIdentity = (events, day) => day + ':' + events.length;\n` +
  `const formatLocalDateKey = date => date.toISOString().slice(0, 10);\n` +
  `const offsetLocalDate = (date, days) => new Date(date.getTime() + days * 86400000);\n` +
  `const AppLogger = { warnCause() {} }; const AI_LOGIN_REQUIRED_MESSAGE = 'login required';\n` + homeViewModelSource;
const homeViewModelCode = stripTypeScriptTypes(homeViewModelSource, { mode: 'strip' });
const { MainHomeViewModel } = await import(`data:text/javascript;base64,${Buffer.from(homeViewModelCode).toString('base64')}`);
const homeTimerUrl = new URL('../entry/src/main/ets/services/home/HomeDateRefreshTimer.ets', import.meta.url);
let homeTimerSource = await fs.readFile(homeTimerUrl, 'utf8');
homeTimerSource = homeTimerSource.replace(/import\s*\{[^}]*\}\s*from\s*['"][^'"]+['"];\s*/g, '');
const homeTimerCode = stripTypeScriptTypes(homeTimerSource, { mode: 'strip' });
const { HomeDateRefreshTimer } = await import(`data:text/javascript;base64,${Buffer.from(homeTimerCode).toString('base64')}`);
const syncTimerUrl = new URL('../entry/src/main/ets/services/data/SyncProgressTimer.ets', import.meta.url);
let syncTimerSource = await fs.readFile(syncTimerUrl, 'utf8');
syncTimerSource = syncTimerSource.replace(/import\s*\{[^}]*\}\s*from\s*['"][^'"]+['"];\s*/g, '');
const syncTimerCode = stripTypeScriptTypes(syncTimerSource, { mode: 'strip' });
const { SyncProgressTimer } = await import(`data:text/javascript;base64,${Buffer.from(syncTimerCode).toString('base64')}`);
const cameraAdapterUrl = new URL('../entry/src/main/ets/adapters/platform/ChatCameraAdapter.ets', import.meta.url);
let cameraAdapterSource = await fs.readFile(cameraAdapterUrl, 'utf8');
cameraAdapterSource = cameraAdapterSource.replace(/import\s*\{[^}]*\}\s*from\s*['"][^'"]+['"];\s*/g, '')
  .replace(/import\s+fs\s+from\s+['"][^'"]+['"];\s*/g, '');
cameraAdapterSource = `const fs = globalThis.__cameraTest.fs, fileUri = globalThis.__cameraTest.fileUri;\n` +
  `const camera = globalThis.__cameraTest.camera, cameraPicker = globalThis.__cameraTest.cameraPicker;\n` + cameraAdapterSource;
globalThis.__cameraTest = {
  calls: [], outcome: null,
  fs: { OpenMode: { CREATE: 1, READ_WRITE: 2, TRUNC: 4 },
    openSync(path) { globalThis.__cameraTest.calls.push(['open', path]); return { fd: 1 }; },
    closeSync() { globalThis.__cameraTest.calls.push(['close']); },
    unlinkSync(path) { globalThis.__cameraTest.calls.push(['unlink', path]); } },
  fileUri: { getUriFromPath(path) { return 'file://' + path; } },
  camera: { CameraPosition: { CAMERA_POSITION_BACK: 1 } },
  cameraPicker: { PickerMediaType: { PHOTO: 1 }, async pick() {
    const outcome = globalThis.__cameraTest.outcome;
    if (outcome instanceof Error) throw outcome;
    return outcome;
  } }
};
const cameraAdapterCode = stripTypeScriptTypes(cameraAdapterSource, { mode: 'strip' });
const { ChatCameraAdapter } = await import(`data:text/javascript;base64,${Buffer.from(cameraAdapterCode).toString('base64')}`);
const recCoordinatorUrl = new URL('../entry/src/main/ets/services/recommend/RecommendationCoordinatorService.ets', import.meta.url);
let recCoordinatorSource = await fs.readFile(recCoordinatorUrl, 'utf8');
recCoordinatorSource = recCoordinatorSource.replace(/import\s*\{[^}]*\}\s*from\s*['"][^'"]+['"];\s*/g, '');
globalThis.__recManagedOperation = ManagedOperation;
const recCoordinatorCode = stripTypeScriptTypes(`class RecommendationCoordinatorPort {}\nconst ManagedOperation = globalThis.__recManagedOperation;\n` + recCoordinatorSource, { mode: 'strip' });
const { RecommendationCoordinatorService } = await import(`data:text/javascript;base64,${Buffer.from(recCoordinatorCode).toString('base64')}`);
const recTimeSource = await fs.readFile(new URL('../entry/src/main/ets/recommend/RecTime.ets', import.meta.url), 'utf8');
let recPolicySource = await fs.readFile(new URL('../entry/src/main/ets/recommend/RecommendationTriggerPolicy.ets', import.meta.url), 'utf8');
recPolicySource = recPolicySource.replace(/import\s*\{[^}]*\}\s*from\s*['"][^'"]+['"];\s*/g, '');
const recPolicyConstants = `const MEAL_SCENARIO_ID = 'meal', EXPRESS_SCENARIO_ID = 'express', TRIP_SCENARIO_ID = 'trip';\n` +
  `const REC_TRIGGER_MEAL_LOGGED = 'meal_logged', REC_TRIGGER_EXPRESS_DETECTED = 'express_detected', ` +
  `REC_TRIGGER_TRIP_PLANNED = 'trip_planned', REC_TRIGGER_TIME_WINDOW = 'time_window';\n`;
const recPolicyCode = stripTypeScriptTypes(recPolicyConstants + recTimeSource + '\n' + recPolicySource, { mode: 'strip' });
const { buildRecommendationTriggers } = await import(`data:text/javascript;base64,${Buffer.from(recPolicyCode).toString('base64')}`);
let tripProbeSource = await fs.readFile(new URL('../entry/src/main/ets/services/recommend/TripProbeService.ets', import.meta.url), 'utf8');
tripProbeSource = tripProbeSource.replace(/import\s*\{[^}]*\}\s*from\s*['"][^'"]+['"];\s*/g, '');
tripProbeSource = `const REC_TRIGGER_LOCATION_FENCE = 'location_fence', TRIP_SCENARIO_ID = 'trip';\n` +
  `const emptyTripFencePayload = () => ({ fenceLabel: '', fenceChanged: false, arrivedCity: '', pois: [] });\n` +
  `const normalizeCityName = value => value.replace(/市$/, ''), stringifyTripFencePayload = JSON.stringify;\n` + tripProbeSource;
const tripProbeCode = stripTypeScriptTypes(tripProbeSource, { mode: 'strip' });
const { TripProbeService } = await import(`data:text/javascript;base64,${Buffer.from(tripProbeCode).toString('base64')}`);
let scenarioAdapterSource = await fs.readFile(new URL('../entry/src/main/ets/adapters/recommend/RecommendationScenarioAdapter.ets', import.meta.url), 'utf8');
scenarioAdapterSource = scenarioAdapterSource.replace(/import\s*\{[^}]*\}\s*from\s*['"][^'"]+['"];\s*/g, '');
scenarioAdapterSource = `const fixture = globalThis.__recScenarioTest;\n` +
  `const USER_PROFILE_FIELDS = [{key:'hobbies',label:'爱好'},{key:'private',label:'隐私'},{key:'personality',label:'性格'}];\n` +
  `const UserProfileStore = { load: () => fixture.profile };\n` +
  `const TRIP_SCENARIO_ID = 'trip', REC_SIGNALS_FILE_TRIP = 'trip.json', REC_SIGNALS_FILE_EXPRESS = 'express.json';\n` +
  `class RecSignals { constructor(_dir, _storage, name) { this.name = name; } load() { return [this.name]; } }\n` +
  `const formatLocalDateKey = date => [date.getFullYear(), date.getMonth()+1, date.getDate()].join('-');\n` +
  `const offsetLocalDate = (date, days) => new Date(date.getFullYear(), date.getMonth(), date.getDate()+days);\n` +
  `const mapEatEventToSummary = (id, date, text, domains, keywords) => ({id,date,text,domains,keywords});\n` +
  `const summarizeText = (text, limit) => text.slice(0, limit);\n` +
  `const RecLocationService = { cachedLabel: () => 'home' }, AppLogger = { warnCause() {} };\n` + scenarioAdapterSource;
globalThis.__recScenarioTest = { profile: {} };
const scenarioAdapterCode = stripTypeScriptTypes(scenarioAdapterSource, { mode: 'strip' });
const { RecommendationScenarioAdapter } = await import(`data:text/javascript;base64,${Buffer.from(scenarioAdapterCode).toString('base64')}`);
let chatRunServiceSource = await fs.readFile(new URL('../entry/src/main/ets/services/chat/MainChatRunService.ets', import.meta.url), 'utf8');
chatRunServiceSource = chatRunServiceSource.replace(/import\s*\{[^}]*\}\s*from\s*['"][^'"]+['"];\s*/g, '');
chatRunServiceSource = `class MainChatRunPort {}\n` +
  `class ChatToolRuntimeAdapter { constructor(tool) { this.tool = tool; } }\n` +
  `class MainAgentModule { createRuntimeSpec() { return {}; } }\n` +
  `const cloudMessagesToRuntime = messages => messages;\n` + chatRunServiceSource;
const chatRunServiceCode = stripTypeScriptTypes(chatRunServiceSource, { mode: 'strip' });
const { MainChatRunService } = await import(`data:text/javascript;base64,${Buffer.from(chatRunServiceCode).toString('base64')}`);
let homePlannerSource = await fs.readFile(new URL('../entry/src/main/ets/adapters/model/HomePlannerAdapter.ets', import.meta.url), 'utf8');
let homeAiSource = await fs.readFile(new URL('../entry/src/main/ets/adapters/model/HomeAiAdapter.ets', import.meta.url), 'utf8');
let modelRunnerSource = await fs.readFile(new URL('../entry/src/main/ets/adapters/model/ScopedModelOperationRunner.ets', import.meta.url), 'utf8');
let concurrencySource = await fs.readFile(new URL('../entry/src/main/ets/agent-core/runtime/OperationConcurrency.ts', import.meta.url), 'utf8');
homePlannerSource = homePlannerSource.replace(/import\s*\{[^}]*\}\s*from\s*['"][^'"]+['"];\s*/g, '');
homeAiSource = homeAiSource.replace(/import\s*\{[^}]*\}\s*from\s*['"][^'"]+['"];\s*/g, '');
modelRunnerSource = modelRunnerSource.replace(/import\s*\{[^}]*\}\s*from\s*['"][^'"]+['"];\s*/g, '');
concurrencySource = concurrencySource.replace(/import\s*\{[^}]*\}\s*from\s*['"][^'"]+['"];\s*/g, '');
const homeAiFakes = `const cloudPlannerApiKey = config => config.key;\n` +
  `class HomeTaskSuggestionUseCase { constructor(planner) { this.planner = planner; } generate() { return this.planner.completePrompt('suggest'); } }\n` +
  `class HomeComfortConcernUseCase { constructor(planner) { this.planner = planner; } generate() { return this.planner.completePrompt('concerns'); } }\n` +
  `class HomeComfortChatUseCase { constructor(planner) { this.planner = planner; } send() { return this.planner.completeMessages([]); } }\n`;
const homeAiCode = stripTypeScriptTypes(homeAiFakes + source + '\n' + concurrencySource + '\n' + modelRunnerSource + '\n' + homePlannerSource + '\n' + homeAiSource, { mode: 'strip' });
const { HomeAiAdapter, ScopedModelOperationRunner, ManagedConcurrencyLimiter, ManagedResourceRegistry: ModelResourceRegistry } = await import(`data:text/javascript;base64,${Buffer.from(homeAiCode).toString('base64')}`);
const permissiveLimiter = () => new ManagedConcurrencyLimiter({ global: 8, user: 8, agent: 8 });
let shareAnalysisSource = await fs.readFile(new URL('../entry/src/main/ets/services/share/ProfileShareAnalysisService.ets', import.meta.url), 'utf8');
shareAnalysisSource = shareAnalysisSource.replace(/import\s*\{[^}]*\}\s*from\s*['"][^'"]+['"];\s*/g, '');
shareAnalysisSource = shareAnalysisSource.replace(/export\s*\{[^}]*\}\s*from\s*['"][^'"]+['"];\s*/g, '');
const shareAnalysisCode = stripTypeScriptTypes(`class ProfileShareAnalysisPort {}\n` + shareAnalysisSource, { mode: 'strip' });
const { ProfileShareAnalysisService } = await import(`data:text/javascript;base64,${Buffer.from(shareAnalysisCode).toString('base64')}`);
let shareViewModelSource = await fs.readFile(new URL('../entry/src/main/ets/services/share/ProfileShareViewModel.ets', import.meta.url), 'utf8');
shareViewModelSource = shareViewModelSource.replace(/import\s*\{[^}]*\}\s*from\s*['"][^'"]+['"];\s*/g, '');
const shareViewModelCode = stripTypeScriptTypes("const CHAT_MESSAGE_KIND_CHAT = 'chat', CHAT_MESSAGE_KIND_CONTEXT_NOTICE = 'context_notice'; const createChatMessage = (id, role, kind, content, createdAt) => ({ id, role, kind, content, createdAt });\n" + shareViewModelSource, { mode: 'strip' });
const { ProfileShareViewModel } = await import(`data:text/javascript;base64,${Buffer.from(shareViewModelCode).toString('base64')}`);
const shareTextSource = await fs.readFile(new URL('../entry/src/main/ets/services/share/ProfileShareTextService.ets', import.meta.url), 'utf8');
let shareContextSource = await fs.readFile(new URL('../entry/src/main/ets/services/share/ProfileShareContextService.ets', import.meta.url), 'utf8');
let shareSnapshotSource = await fs.readFile(new URL('../entry/src/main/ets/services/share/ProfileShareSnapshotService.ets', import.meta.url), 'utf8');
shareContextSource = shareContextSource.replace(/import\s*\{[^}]*\}\s*from\s*['"][^'"]+['"];\s*/g, '');
shareSnapshotSource = shareSnapshotSource.replace(/import\s*\{[^}]*\}\s*from\s*['"][^'"]+['"];\s*/g, '');
shareSnapshotSource = shareSnapshotSource.replace(/export\s*\{[^}]*\}\s*from\s*['"][^'"]+['"];\s*/g, '');
const shareSnapshotFakes = `class ProfileShareSnapshotPort {} const PROFILE_KNOCK_SHARE_UTD = 'profile', getAppBundleName = () => 'app';\n` +
  `const ensureAiGeneratedTextNotice = text => text, createAiGeneratedContentMetadata = (id, at) => ({id, at});\n`;
const shareSnapshotCode = stripTypeScriptTypes(shareSnapshotFakes + shareTextSource + '\n' + shareContextSource + '\n' + shareSnapshotSource, { mode: 'strip' });
const { ProfileShareSnapshotService, ProfileShareTextService, ProfileShareContextService } = await import(`data:text/javascript;base64,${Buffer.from(shareSnapshotCode).toString('base64')}`);
let comfortStoreSource = await fs.readFile(new URL('../entry/src/main/ets/pages/home/HomeComfortChatStore.ets', import.meta.url), 'utf8');
comfortStoreSource = comfortStoreSource.replace(/import\s*\{[^}]*\}\s*from\s*['"][^'"]+['"];\s*/g, '')
  .replace('@Observed', '');
const comfortStoreCode = stripTypeScriptTypes(comfortStoreSource, { mode: 'strip' });
const { HomeComfortChatStore } = await import(`data:text/javascript;base64,${Buffer.from(comfortStoreCode).toString('base64')}`);
const syncLifecycleUrl = new URL('../entry/src/main/ets/services/data/DataSyncLifecycleService.ets', import.meta.url);
let syncLifecycleSource = await fs.readFile(syncLifecycleUrl, 'utf8');
const stripDependencies = text => text.replace(/import\s*\{[^}]*\}\s*from\s*['"][^'"]+['"];\s*/g, '')
  .replace(/export\s*\{[^}]*\}\s*from\s*['"][^'"]+['"];\s*/g, '');
const syncLifecycleCode = stripTypeScriptTypes(source + '\n' + stripDependencies(syncLifecycleSource), { mode: 'strip' });
const { DataSyncLifecycleService } = await import(`data:text/javascript;base64,${Buffer.from(syncLifecycleCode).toString('base64')}`);

const tests = [
  ['REC-RACE-01 concurrent context assembly reads the latest recommendation pool', async () => {
    let releases = {}, current = { scenario_hashes: {}, items: [] };
    const store = { loadPool: () => structuredClone(current), readScenarioHash: () => '', save: pool => { current = pool; } };
    const scenarios = {};
    for (const id of ['first', 'second']) scenarios[id] = { id, match: () => ({}),
      assemble: () => new Promise(resolve => { releases[id] = resolve; }) };
    const service = new RecommendationTriggerTest(store, scenarios);
    const first = service.onTrigger({ kind: 'first' });
    const second = service.onTrigger({ kind: 'second' });
    releases.first({ timeSlot: 'slot', businessDate: 'day', contextHash: 'hash' });
    await first;
    current.items.push('feedback-preserved');
    releases.second({ timeSlot: 'slot', businessDate: 'day', contextHash: 'hash' });
    await second;
    assert.deepEqual(current.items, ['first', 'feedback-preserved', 'second']);
  }],
  ['REC-RACE-02 invalidated trigger does not read or write pool after assembly', async () => {
    let release, active = true, reads = 0, writes = 0;
    const store = { loadPool() { reads++; return { scenario_hashes: {}, items: [] }; },
      readScenarioHash: () => '', save() { writes++; } };
    const service = new RecommendationTriggerTest(store, { one: { id: 'one', match: () => ({}),
      assemble: () => new Promise(resolve => { release = resolve; }) } });
    const pending = service.onTrigger({ kind: 'one' }, () => active);
    active = false;
    release({ timeSlot: 'slot', businessDate: 'day', contextHash: 'hash' });
    assert.equal((await pending).reason, 'cancelled');
    assert.equal(reads, 0);
    assert.equal(writes, 0);
  }],
  ['REC-LOCATION-01 invalidated location cannot update fence baseline or cache', async () => {
    let release, started, active = true;
    const locating = new Promise(resolve => { started = resolve; });
    globalThis.__recLocationTest = { writes: 0, cache: 0, locate: () => { started(); return new Promise(resolve => { release = resolve; }); } };
    const pending = TestRecLocation.probe({ context: { applicationInfo: { accessTokenId: 1 } }, filesDir: '/data',
      amapKey: '', hasActiveTripSignal: false, nowMs: 1, canContinue: () => active });
    await locating;
    active = false;
    release({ latitude: 1, longitude: 2 });
    assert.equal((await pending).ok, false);
    assert.equal(globalThis.__recLocationTest.writes, 0);
    assert.equal(globalThis.__recLocationTest.cache, 0);
  }],
  ['REC-LOCATION-02 cleared location cache rejects late reverse geocoding', async () => {
    let release, started;
    const reverseStarted = new Promise(resolve => { started = resolve; });
    globalThis.__recLocationTest = { writes: 0, cache: 0, locate: async () => ({ latitude: 1, longitude: 2 }),
      reverse: () => { started(); return new Promise(resolve => { release = resolve; }); } };
    const pending = TestRecLocation.probe({ context: { applicationInfo: { accessTokenId: 1 } }, filesDir: '/data',
      amapKey: 'key', hasActiveTripSignal: true, nowMs: 1 });
    await reverseStarted;
    globalThis.__recLocationTest.current = false;
    release({ city: 'old', province: '', amapLatitude: 1, amapLongitude: 2 });
    assert.equal((await pending).ok, false);
  }],
  ['REC-LOCATION-03 cancelled provider remains tracked until late location settles', async () => {
    let release, started;
    const locating = new Promise(resolve => { started = resolve; });
    const alerts = [];
    const operation = new ManagedOperation('location-pending', 'trace', null, { resourceLeak(...args) { alerts.push(args); } });
    operation.start();
    globalThis.__recLocationTest = { writes: 0, cache: 0, locate: () => { started(); return new Promise(resolve => { release = resolve; }); } };
    const pending = TestRecLocation.probe({ context: { applicationInfo: { accessTokenId: 1 } }, filesDir: '/data',
      amapKey: '', hasActiveTripSignal: false, nowMs: 1, canContinue: () => !operation.cancellation.cancelled,
      cancellation: operation.cancellation, resources: operation.resources });
    await locating;
    await operation.abort('cancelled');
    assert.equal(operation.resources.activeCount(), 1);
    assert.equal(alerts.length, 1);
    release({ latitude: 1, longitude: 2 });
    assert.equal((await pending).ok, false);
    assert.equal(operation.resources.activeCount(), 0);
    assert.equal(globalThis.__recLocationTest.writes, 0);
  }],
  ['REC-LOCATION-04 cancellation during permission check prevents location request', async () => {
    let release, locations = 0;
    const operation = new ManagedOperation('location-permission', 'trace');
    operation.start();
    globalThis.__recLocationTest = { writes: 0, cache: 0, permission: () => new Promise(resolve => { release = resolve; }),
      locate: () => { locations++; return Promise.resolve({ latitude: 1, longitude: 2 }); } };
    const pending = TestRecLocation.probe({ context: { applicationInfo: { accessTokenId: 1 } }, filesDir: '/data',
      amapKey: '', hasActiveTripSignal: false, nowMs: 1, canContinue: () => !operation.cancellation.cancelled,
      cancellation: operation.cancellation, resources: operation.resources });
    await operation.abort('cancelled');
    assert.equal(operation.resources.activeCount(), 1);
    release(1);
    assert.equal((await pending).ok, false);
    assert.equal(operation.resources.activeCount(), 0);
    assert.equal(locations, 0);
  }],
  ['SYNC-SINGLE-01 source failures and cancellation stop later work and progress', async () => {
    let active = true, release, progressCallback, memoryCalls = 0, progressCalls = 0, receivedToken;
    const sources = { async executeMail(_dir, _config, _message, _progress, token) { receivedToken = token; return { ok: false, error: 'mail failed' }; },
      executeCalendarRead(_dir, onProgress) { progressCallback = onProgress; return new Promise(resolve => { release = resolve; }); } };
    const memory = { async refresh(_config, chat, calendar) { assert.equal(chat, false); assert.equal(calendar, true); memoryCalls++; } };
    const useCase = new SingleSourceSyncUseCase(sources, memory);
    const cancellation = { cancelled: false };
    const bindings = { filesDir: '/files', cancellation, config: () => ({}), canContinue: () => active, onProgress: () => { progressCalls++; } };
    await assert.rejects(useCase.mail(bindings), /mail failed/);
    assert.equal(receivedToken, cancellation);
    const pending = useCase.calendar(true, bindings);
    active = false;
    progressCallback({ percent: 10 });
    release({ ok: true });
    await assert.rejects(pending, /cancelled/);
    assert.equal(memoryCalls, 0);
    assert.equal(progressCalls, 0);
    active = true;
    await useCase.calendar(false, bindings);
    assert.equal(memoryCalls, 1);
  }],
  ['STARTUP-CONSENT-06 reminder and notification ports provide startup decisions', async () => {
    const calls = [];
    const reminder = { shouldOfferStartupConsent: () => true, isEnabled: () => true,
      markStartupConsentPrompted: () => calls.push('prompted'), enable: async () => calls.push('enabled') };
    const bindings = new StartupConsentBindings({ prepareCalendarConsent: () => false,
      offerReminder: async () => true, syncSources: async () => calls.push('sync') },
      { isEnabled: async () => false }, reminder);
    await new StartupConsentUseCase(bindings).run(() => true);
    assert.deepEqual(calls, ['prompted', 'enabled', 'sync']);
  }],
  ['PAGE-CLEANUP-01 failures and reporting errors do not block later resources', async () => {
    const calls = [];
    runPageCleanup([{ name: 'first', run() { calls.push('first'); throw new Error('failed'); } },
      { name: 'second', run() { calls.push('second'); throw new Error('failed'); } },
      { name: 'last', run() { calls.push('last'); } }], name => { calls.push('report:' + name); throw new Error('log failed'); });
    assert.deepEqual(calls, ['first', 'report:first', 'second', 'report:second', 'last']);
  }],
  ['SETTINGS-SNAPSHOT-01 voice and avatar settings preserve fallbacks and switches', async () => {
    const values = globalThis.__mainSettingsStorage.values;
    values.clear();
    values.set('voiceTtsBaseUrl', ''); values.set('voiceTtsStreamingEnabled', false);
    values.set('avatarTextToImageModel', 'custom'); values.set('avatarImageToImageModel', '');
    values.set('avatarImageWatermark', false); values.set('avatarImageTimeoutMs', -1);
    const settings = new TestMainSettingsAdapter();
    assert.equal(settings.voiceTts().baseUrl, 'voice-url');
    assert.equal(settings.voiceTts().streamingEnabled, false);
    assert.equal(settings.avatar().imageToImageModel, 'custom');
    assert.equal(settings.avatar().watermark, false);
    assert.equal(settings.avatar().timeoutMs, 60000);
    assert.deepEqual(settings.chatContextBudget(), { threshold: '85', rounds: '8' });
    values.set('chatContextCompressionThresholdPercent', '72'); values.set('chatContextRecentRounds', '4');
    assert.deepEqual(settings.chatContextBudget(), { threshold: '72', rounds: '4' });
    values.clear();
  }],
  ['SETTINGS-BOOTSTRAP-01 registers model voice and avatar defaults before page use', async () => {
    globalThis.__settingsBootstrapCalls = [];
    testSettingsBootstrap();
    const calls = globalThis.__settingsBootstrapCalls;
    assert.deepEqual(calls.slice(0, 4), [['firstLaunchOnboardingVersion', ''],
      ['syncReminderSuppressed', false], ['syncReminderFirstOpenedAt', ''], ['cloud-init']]);
    const entries = new Map(calls.filter(call => call.length === 2));
    assert.equal(entries.size, 43);
    assert.equal(entries.get('voiceTtsBaseUrl'), 'voiceTtsBaseUrl');
    assert.equal(entries.get('avatarImageTimeoutMs'), 60000);
    assert.equal(entries.get('chatContextRecentRounds'), '6');
    assert.equal(entries.get('endpointDefault.cloudApiKey'), '');
    assert.equal(entries.get('endpointDefault.avatarImageOutputFormat'), '');
  }],
  ['AGENT-RECOVERY-02 direct recovery unregisters the application callback', async () => {
    const recovery = new TestAgentRecoveryRegistry();
    const resources = new ResourceScope();
    let fail = true, attempts = 0;
    resources.add({ async dispose() { attempts++; if (fail) throw new Error('close failed'); } });
    const runtime = new LifecycleTestRuntime({ model: { beginRun() {}, async drain() {} }, emit() {},
      pluginHost: { async afterRun() {}, async dispose() {}, async onError() {} },
      onCleanupBlocked: retry => recovery.track(retry) });
    const scope = { agentId: 'health', userId: 'u', sessionNamespace: 'ns', runId: 'run', traceId: 'trace',
      parentRunId: '', resources };
    await assert.rejects(runtime.runPrepared([], { text: '', scope }, { tools: [] }), /resource_cleanup_failed/);
    assert.equal(recovery.pending.length, 1);
    await assert.rejects(recovery.recoverAll(), /resource_cleanup_failed/);
    assert.equal(recovery.pending.length, 1);
    fail = false;
    assert.equal(await runtime.retryResourceCleanup(), true);
    assert.equal(recovery.pending.length, 0);
    await recovery.recoverAll();
    assert.equal(attempts, 3);
  }],
  ['CHAT-RECOVERY-02 nested cleanup failure recovers before next chat acquires budget', async () => {
    const limiter = new ManagedConcurrencyLimiter({ global: 1, user: 1, agent: 1, maxPending: 1 });
    const resources = new ResourceScope();
    const recovery = new TestAgentRecoveryRegistry();
    const state = new MainChatRunStateService(null, limiter, null, null, () => recovery.recoverAll());
    let fail = true, secondStarted = false;
    resources.add({ async dispose() { if (fail) throw new Error('close failed'); } });
    const runtime = new LifecycleTestRuntime({ model: { beginRun() {}, async drain() {} }, emit() {},
      pluginHost: { async afterRun() {}, async dispose() {}, async onError() {} },
      concurrency: new TestAgentConcurrencyAdapter(limiter), onCleanupBlocked: retry => recovery.track(retry) });
    await state.run(async () => {
      const scope = { agentId: 'health', userId: 'local-user', sessionNamespace: 'ns',
        runId: 'child', traceId: state.operationId, parentRunId: state.operationId, resources };
      await assert.rejects(runtime.runPrepared([], { text: '', scope }, { tools: [] }), /resource_cleanup_failed/);
    });
    assert.equal(limiter.activeCount(), 2);
    fail = false;
    assert.equal(await state.run(async () => { secondStarted = true; }), true);
    assert.equal(secondStarted, true);
    assert.equal(limiter.activeCount(), 0);
  }],
  ['CHAT-RECOVERY-03 cancellation on acceptance skips recovery', async () => {
    let recovered = 0, started = false;
    const state = new MainChatRunStateService(null, null, null, null, async () => { recovered++; });
    assert.equal(await state.run(async () => { started = true; }, () => { state.requestCancel(); }), false);
    assert.equal(recovered, 0);
    assert.equal(started, false);
  }],
  ['CHAT-RECOVERY-01 cancellation during agent recovery never acquires budget', async () => {
    const limiter = new ManagedConcurrencyLimiter({ global: 1, user: 1, agent: 1 });
    let release, started = false;
    const state = new MainChatRunStateService(null, limiter, null, null,
      () => new Promise(resolve => { release = resolve; }));
    const pending = state.run(async () => { started = true; });
    assert.equal(state.requestCancel(), true);
    release();
    assert.equal(await pending, false);
    assert.equal(started, false);
    assert.equal(limiter.activeCount(), 0);
    assert.equal(limiter.pendingCount(), 0);
    assert.equal(state.isRunning, false);
  }],
  ['PERF-AGENT-01 production adapter shares parent and standalone budgets', async () => {
    const limiter = new ManagedConcurrencyLimiter({ global: 1, user: 1, agent: 1, maxPending: 2 });
    const parent = new ManagedOperation('parent', 'trace');
    const root = await limiter.acquire('local-user', 'main-chat', parent.cancellation, 'parent');
    const adapter = new TestAgentConcurrencyAdapter(limiter);
    const childToken = new LoopCancellationToken();
    const childRelease = await adapter.acquire('local-user', 'health', childToken, 'child', 'parent');
    await assert.rejects(adapter.acquire('local-user', 'health', new LoopCancellationToken(), 'other', 'parent'), /operation_busy/);
    const queuedToken = new LoopCancellationToken();
    const queued = adapter.acquire('local-user', 'travel', queuedToken, 'standalone');
    queuedToken.cancel();
    await assert.rejects(queued, /cancelled/);
    assert.equal(limiter.pendingCount(), 0);
    root.release();
    assert.equal(limiter.activeCount(), 2);
    childRelease();
    assert.equal(limiter.activeCount(), 0);
  }],
  ['PERF-PARENT-02 nested descendants retain all ancestors until released', async () => {
    const limiter = new ManagedConcurrencyLimiter({ global: 1, user: 1, agent: 1, maxPending: 1 });
    const token = new ManagedOperation('token', 'trace').cancellation;
    const root = await limiter.acquire('user', 'main', token, 'root');
    const child = await limiter.acquireChild('user', 'health', 'root', token, 'child');
    const grandchild = await limiter.acquireChild('user', 'travel', 'child', token, 'grandchild');
    await assert.rejects(limiter.acquireChild('user', 'other', 'root', token, 'grandchild'), /duplicate operation/);
    root.release();
    await assert.rejects(limiter.acquireChild('user', 'other', 'child', token, 'late'), /parent concurrency/);
    child.release();
    assert.equal(limiter.activeCount(), 3);
    grandchild.release();
    assert.equal(limiter.activeCount(), 0);
  }],
  ['PERF-PARENT-01 child lease inherits root budget and retains it until drained', async () => {
    const limiter = new ManagedConcurrencyLimiter({ global: 1, user: 1, agent: 1, maxPending: 1 });
    const parent = new ManagedOperation('parent-budget', 'trace');
    const child = new ManagedOperation('child-budget', 'trace');
    const rootLease = await limiter.acquire('user', 'main-chat', parent.cancellation, 'parent-budget');
    await assert.rejects(limiter.acquireChild('other', 'health', 'parent-budget', child.cancellation), /parent concurrency/);
    const childLease = await limiter.acquireChild('user', 'health', 'parent-budget', child.cancellation);
    await assert.rejects(limiter.acquireChild('user', 'health', 'parent-budget', child.cancellation), /operation_busy/);
    let granted = false;
    const queued = limiter.acquire('other', 'other', child.cancellation).then(lease => { granted = true; return lease; });
    rootLease.release();
    await Promise.resolve();
    assert.equal(granted, false);
    await assert.rejects(limiter.acquireChild('user', 'travel', 'parent-budget', child.cancellation), /parent concurrency/);
    childLease.release();
    const next = await queued;
    assert.equal(granted, true);
    next.release();
    assert.equal(limiter.activeCount(), 0);
  }],
  ['AGENT-PARENT-01 tool handoff preserves run trace and user identity', async () => {
    let captured;
    const runtime = { setEventSink() {}, async retryResourceCleanup() {},
      async prompt(request) { captured = request.scope; return { content: 'ok', finishReason: 'stop', iterations: 1, toolCallCount: 0 }; } };
    const target = new TestRuntimeAgentTarget({ id: 'health', displayName: 'Health', description: '', sessionStore: {} },
      { model: 'm', tools: [] }, runtime, { create: input => input }, { now: () => 123 });
    const tool = createAskAgentTool({ list: () => [target], get: () => target });
    const adapter = new TestChatToolRuntimeAdapter(tool, { filesDir: '/files', sessionId: 's', userMessage: 'q' });
    adapter.setContext({ filesDir: '/files', sessionId: 's', userMessage: 'q', imageDataUrls: [],
      runId: 'parent', traceId: 'trace', userId: 'user' });
    const result = await adapter.execute('call', '{"agent_id":"health","task":"q"}', new LoopCancellationToken());
    assert.equal(JSON.parse(result.content).ok, true);
    assert.equal(captured.parentRunId, 'parent');
    assert.equal(captured.traceId, 'trace');
    assert.equal(captured.userId, 'user');
    assert.equal(captured.namespaceUserId, 'agent-user:health');
    await target.prompt('direct');
    assert.equal(captured.parentRunId, undefined);
    assert.equal(captured.userId, 'local-user');
    assert.equal(captured.namespaceUserId, 'agent-user:health');
    const factory = new TestAgentScopeFactory();
    const nested = factory.create({ agentId: 'health', userId: 'user', namespaceUserId: 'agent-user:health',
      sessionId: 'agent-session:health', runId: 'child', parentRunId: 'parent', traceId: 'trace' });
    const standalone = factory.create({ agentId: 'health', userId: 'agent-user:health',
      sessionId: 'agent-session:health', runId: 'direct' });
    assert.equal(nested.sessionNamespace, standalone.sessionNamespace);
    assert.equal(nested.memoryNamespace, standalone.memoryNamespace);
    assert.equal(nested.auditNamespace, standalone.auditNamespace);
    assert.equal(nested.permissionScope, standalone.permissionScope);
  }],
  ['SHARE-KNOCK-02 service cleanup waits for event work and cancels scans', async () => {
    let release, fired = false;
    const service = new ProfileKnockShareService();
    service.track(() => new Promise(resolve => { release = resolve; }));
    service.scanTimers.push(setTimeout(() => { fired = true; }, 10));
    service.dispose();
    let settled = false;
    const cleanup = service.settleCleanup().then(value => { settled = true; return value; });
    await Promise.resolve();
    assert.equal(settled, false);
    release();
    assert.equal(await cleanup, true);
    assert.equal(fired, false);
    assert.equal(service.scanTimers.length, 0);
  }],
  ['SHARE-KNOCK-01 disposed adapter ignores a late window result', async () => {
    let release, configured = 0, disposed = 0;
    globalThis.__knockWindowPending = () => new Promise(resolve => { release = resolve; });
    const adapter = new TestKnockAdapter(() => ({}), { configure() { configured++; }, dispose() { disposed++; },
      async settleCleanup() { return true; } });
    const pending = adapter.initialize('/files', {});
    adapter.dispose();
    let settled = false;
    const cleanup = adapter.settleCleanup().then(value => { settled = true; return value; });
    await Promise.resolve();
    assert.equal(settled, false);
    release({ getWindowProperties: () => ({ id: 1 }) });
    await pending;
    assert.equal(await cleanup, true);
    adapter.dispose();
    assert.equal(configured, 0);
    assert.equal(disposed, 1);
  }],
  ['SHARE-ROUTE-01 failed route preserves newer pending request', async () => {
    const storage = globalThis.__shareBridgeStorage;
    const original = JSON.stringify({ uris: ['one.jpg'], token: 'one' });
    const newer = JSON.stringify({ uris: ['two.jpg'], token: 'two' });
    storage.setOrCreate('pendingShareImageRequest', original);
    globalThis.__shareRouteRouter.pushUrl = async () => { storage.setOrCreate('pendingShareImageRequest', newer); throw new Error('route failed'); };
    const route = new TestShareImageRoute();
    await assert.rejects(route.open(original), /route failed/);
    assert.equal(route.readPending(), newer);
    storage.values.clear();
  }],
  ['SYNC-SINGLE-02 cancellation during config prevents source work', async () => {
    let active = true, calls = 0;
    const useCase = new SingleSourceSyncUseCase({ executeMail: async () => { calls++; return { ok: true }; } },
      { refresh: async () => { calls++; } });
    const bindings = { filesDir: '/files', canContinue: () => active, onProgress() {},
      config: () => { active = false; return {}; } };
    await assert.rejects(useCase.mail(bindings), /cancelled/i);
    assert.equal(calls, 0);
    active = true;
    await assert.rejects(useCase.calendar(false, bindings), /cancelled/i);
    assert.equal(calls, 0);
  }],
  ['SYNC-MANUAL-ENTRY-01 owns recovery, operation lifecycle and stale completion', async () => {
    const events = [];
    let current = true;
    const vm = new MainDataSyncViewModel();
    vm.recoverResources = async () => { events.push('recover'); return true; };
    vm.begin = (kind) => { events.push(['begin', kind]); return 7; };
    vm.acceptsProgress = () => current;
    vm.end = (epoch, callbacks, failure) => { events.push(['end', epoch, !!failure]); return true; };
    vm.executeManualSync = async (epoch, bindings) => {
      events.push(['run', epoch]);
      current = false;
      bindings.end();
      return true;
    };
    const result = await vm.coordinateManualSync({ isCurrent: () => current, collectionOnly: true,
      lifecycle: () => ({}), started: () => events.push('started'), recoveryFailed: () => events.push('error'),
      bindings: (_epoch, end) => ({ end }), ended: publish => events.push(['ended', publish]) });
    assert.equal(result, false);
    assert.deepEqual(events, ['recover', ['begin', 'collection'], 'started', ['run', 7], ['end', 7, false], ['ended', false]]);
  }],
  ['SYNC-MANUAL-ENTRY-02 does not start after failed recovery or invalidation', async () => {
    const events = [], vm = new MainDataSyncViewModel();
    let current = true;
    vm.recoverResources = async () => { current = false; return true; };
    vm.begin = () => { events.push('begin'); return 1; };
    const options = { isCurrent: () => current, collectionOnly: false, lifecycle: () => ({}), started() {},
      recoveryFailed: error => events.push(error.message), bindings: () => ({}), ended() {} };
    assert.equal(await vm.coordinateManualSync(options), false);
    current = true;
    vm.recoverResources = async () => { throw new Error('recovery failed'); };
    assert.equal(await vm.coordinateManualSync(options), false);
    assert.deepEqual(events, ['recovery failed']);
  }],
  ['SOURCE-SYNC-ACTIONS-01 delegates source settings and calendar authorization', async () => {
    const events = [], source = { calendarEnabled: dir => { events.push(['calendar', dir]); return true; }, mailConfiguration: dir => { events.push(['mail', dir]); return { aiAllowed: true }; },
      prepareCalendarConsent: dir => { events.push(['prepare', dir]); return true; }, setCalendarConsentReminder: (dir, skip) => { events.push(['reminder', dir, skip]); },
      requestCalendarAccess: async () => { events.push('request'); }, enableCalendar: dir => { events.push(['enable', dir]); } };
    const actions = new SourceSyncPageActions(source);
    assert.equal(actions.calendarEnabled('/files'), true); assert.equal(actions.mailConfiguration('/files').aiAllowed, true);
    assert.equal(actions.prepareCalendarConsent('/files'), true); actions.setCalendarConsentReminder('/files', false); await actions.requestCalendarAccess(); actions.enableCalendar('/files');
    assert.deepEqual(events, [['calendar', '/files'], ['mail', '/files'], ['prepare', '/files'], ['reminder', '/files', false], 'request', ['enable', '/files']]);
  }],
  ['STARTUP-SYNC-ACTIONS-01 disables setting and reports persistence failures', async () => {
    const events = [], setting = { disable: dir => { events.push(['disable', dir]); } };
    const actions = new StartupSyncActions(setting, { filesDir: () => '/files', updateMessage: message => events.push(message), failure: () => events.push('failure') });
    actions.disable(); assert.deepEqual(events, [['disable', '/files'], '已关闭每日自动更新，当前项完成后停止。可到“我的 → 数据采集 → 每日自动更新”重新开启。']);
    const failed = new StartupSyncActions({ disable() { throw new Error('no'); } }, { filesDir: () => '/files', updateMessage() {}, failure: () => events.push('failure') });
    failed.disable(); assert.equal(events[events.length - 1], 'failure');
  }],
  ['SYNC-PROGRESS-ACTIONS-01 delegates timer and activity projection', async () => {
    let callback, stopped = 0, refreshes = 0; const elapsed = [], activities = [];
    const timer = { startedAt: 12, start: (_reset, onTick) => { callback = onTick; }, stop: () => { stopped++; } };
    const actions = new SyncProgressActions(timer, { modelActivities: start => { refreshes++; return [{ start }]; } },
      { publishElapsed: value => elapsed.push(value), publishActivities: value => activities.push(value) });
    actions.start(true); callback(4); actions.refreshActivities(); actions.stop();
    assert.deepEqual(elapsed, [4]); assert.equal(refreshes, 2); assert.deepEqual(activities, [[{ start: 12 }], [{ start: 12 }]]); assert.equal(stopped, 1);
  }],
  ['AVATAR-PAGE-ACTIONS-01 delegates generation and reports failure state', async () => {
    const events = [], avatar = { async runGeneration() { return { status: 'failed', error: new Error('broken') }; },
      async saveReferencePhoto() { return { avatarReferencePhotoUri: 'uri' }; }, invalidate() {} };
    const actions = new AvatarPageActions(avatar, { filesDir: () => '/files', ready: () => true, unchanged: () => true,
      confirmUnchanged: async () => true, config: () => ({}), operation() {}, generated: value => events.push(value),
      failure: message => events.push(message) });
    await assert.rejects(actions.generate('portrait', 'source'), /broken/);
    assert.deepEqual(events, ['broken']);
  }],
  ['HOME-PAGE-ACTIONS-01 delegates recommendation completion projection', async () => {
    const events = [], home = { setRecommendationCompleted: (id, completed) => events.push([id, completed]) || {}, homeProjection: () => null };
    const actions = new HomePageActions(home, { filesDir: () => '/files', domains: () => [], showFailureToast() {}, logError() {}, publishAi() {}, log() {}, publishProfile: () => events.push('profile') });
    actions.completeRecommendation('task-1', true);
    assert.deepEqual(events, [['task-1', true], 'profile']);
  }],
  ['SETTINGS-PAGE-ACTIONS-01 delegates navigation state transitions', async () => {
    const events = [], model = { open: (section, origin, target) => { events.push(['open', section, origin, target]); return { section, scrollTarget: target }; },
      clearOrigin: () => events.push('clear'), viewSnapshot: () => ({ section: -1, scrollTarget: 0 }),
      back: tab => { events.push(['back', tab]); return { tab, section: 1, scrollTarget: 2 }; },
      selectSection: section => { events.push(['select', section]); return { section, scrollTarget: 0 }; },
      setScrollTarget: target => { events.push(['scroll', target]); return { section: 1, scrollTarget: target }; } };
    const actions = new SettingsPageActions(model);
    assert.deepEqual(actions.open(1, 2, 3), { section: 1, scrollTarget: 3 }); actions.clearOrigin(); actions.back(4); actions.select(5); actions.scrollTarget(6);
    assert.deepEqual(events, [['open', 1, 2, 3], 'clear', ['back', 4], ['select', 5], ['scroll', 6]]);
  }],
  ['RECOMMENDATION-PAGE-ACTIONS-01 delegates lifecycle and feedback commands', async () => {
    const events = [], model = { initialize: dir => events.push(['init', dir]), refresh: async () => events.push('refresh'),
      feedback: (id, kind) => events.push(['feedback', id, kind]), expressDetected: () => events.push('express') };
    const actions = new RecommendationPageActions(model);
    actions.initialize('/files'); await actions.refresh(); actions.feedback('p', 'done'); actions.expressDetected();
    assert.deepEqual(events, [['init', '/files'], 'refresh', ['feedback', 'p', 'done'], 'express']);
  }],
  ['AGENT-PAGE-ACTIONS-01 delegates all AgentsPage commands to the view model', async () => {
    const events = [], agent = { detail: id => events.push(['detail', id]) || {}, history: async id => events.push(['history', id]) || [],
      clear: async id => events.push(['clear', id]), pickImages: async count => events.push(['pick', count]) || ['a'],
      send: async (id, text, images) => events.push(['send', id, text, images]) || 'reply' };
    const actions = new AgentPageActions(agent);
    actions.detail('a'); await actions.history('a'); await actions.clearChat('a'); await actions.pickImages(2); await actions.sendChat('a', 'hi', ['x']);
    assert.deepEqual(events, [['detail', 'a'], ['history', 'a'], ['clear', 'a'], ['pick', 2], ['send', 'a', 'hi', ['x']]]);
  }],
  ['AGENT-NAVIGATION-ACTIONS-01 consumes target and opens agents only for nonempty requests', async () => {
    const events = [], route = { consume: request => request === 'agent-1' ? 'agent-1' : '' };
    const actions = new AgentNavigationActions(route, { request: () => 'agent-1', setTarget: id => events.push(['target', id]), openAgents: () => events.push('open') });
    actions.consume();
    assert.deepEqual(events, [['target', 'agent-1'], 'open']);
    events.length = 0;
    const empty = new AgentNavigationActions(route, { request: () => '', setTarget: () => events.push('target'), openAgents: () => events.push('open') });
    empty.consume();
    assert.deepEqual(events, []);
  }],
  ['PROFILE-SHARE-ACTIONS-01 builds local envelope and forwards receive actions', async () => {
    const events = [], viewModel = { buildEnvelope: input => ({ profileText: input.value }), receive: async (_event, actions) => {
      actions.openChat(); actions.log('received'); } };
    const actions = new ProfileShareActions(viewModel, { snapshot: () => ({ value: 'profile' }), openChat: () => events.push('chat'),
      createSession: () => 's', append() {}, plannerReady: () => true, update() {}, localProfile: () => 'p', log: value => events.push(value) });
    assert.equal(actions.localEnvelope().profileText, 'profile');
    await actions.receive({ source: 'test', sourceUri: '' });
    assert.deepEqual(events, ['chat', 'received']);
  }],
  ['CHAT-CONVERSATION-ACTIONS-01 sends through the injected chat workflow', async () => {
    const events = [], chat = { sendWithPreflight: async (input, images, thinking, callbacks, voice) => {
      events.push([input(), images, thinking(), voice]); callbacks.onAccepted(); } , cancel: () => true };
    const actions = new ChatConversationActions(chat, { input: () => 'hello', images: () => ['a'], thinking: () => true,
      voice: { source: 'voice' }, callbacks: { onAccepted: () => events.push('accepted') }, onCancel: () => {}, log: message => events.push(message) });
    await actions.send();
    assert.deepEqual(events, [['hello', ['a'], true, { source: 'voice' }], 'accepted']);
  }],
  ['CHAT-CONVERSATION-ACTIONS-02 cancellation is projected once', async () => {
    const events = [], actions = new ChatConversationActions({ sendWithPreflight: async () => {}, cancel: () => true },
      { input: () => '', images: () => [], thinking: () => false, callbacks: {}, onCancel: value => events.push(value), log: value => events.push(value) });
    actions.cancel();
    assert.deepEqual(events, [true, 'ReAct 云端聊天取消：已中断当前 HTTP 请求。']);
  }],
  ['CHAT-ATTACHMENT-ACTIONS-01 publishes current photo selection and enforces limits', async () => {
    const events = [], vm = { remaining: () => 1, limit: () => 3, takePhoto: async () => ({ generation: 1, revision: 1,
      addedCount: 1, pickedCount: 1, limit: 3, uris: ['a'] }), isCurrentResult: () => true };
    const actions = new ChatAttachmentActions(vm, { filesDir: () => '/files', publish: uris => events.push(uris),
      notify: message => events.push(message), report() {} });
    await actions.takePhoto();
    assert.deepEqual(events, [['a'], '已添加1张拍照图片，将随下一条消息发送']);
  }],
  ['CHAT-ATTACHMENT-ACTIONS-02 reports picker failures without rejecting UI commands', async () => {
    const events = [], vm = { remaining: () => 1, limit: () => 3, pickPhotos: async () => { throw new Error('failed'); } };
    const actions = new ChatAttachmentActions(vm, { filesDir: () => '/files', publish() {},
      notify: message => events.push(message), report: message => events.push(message) });
    await actions.pickPhotos();
    assert.deepEqual(events, ['相册 image attachment failed', '相册失败：failed']);
  }],
  ['CHAT-VOICE-ACTIONS-01 login gates input and delegates playback', async () => {
    const events = [], voice = { async toggleInput() { events.push('toggle'); }, async stopInput() { events.push('stop'); },
      async play(id, text) { events.push(['play', id, text]); }, async replay(id, text) { events.push(['replay', id, text]); } };
    const actions = new ChatVoiceActions(voice, { ensureLogin: () => true, notifyFailure: error => events.push(error.message) });
    await actions.toggle(); await actions.stop(); await actions.play('m', 'hello'); await actions.replay('m', 'hello');
    assert.deepEqual(events, ['toggle', 'stop', ['play', 'm', 'hello'], ['replay', 'm', 'hello']]);
  }],
  ['CHAT-VOICE-ACTIONS-02 failed voice work is reported without leaking rejection', async () => {
    const events = [], actions = new ChatVoiceActions({ async toggleInput() { throw new Error('failed'); }, async stopInput() {},
      async play() {}, async replay() {} }, { ensureLogin: () => true, notifyFailure: error => events.push(error.message) });
    await actions.toggle();
    assert.deepEqual(events, ['failed']);
  }],
  ['CHAT-SESSION-ACTIONS-01 commands publish results and preserve busy and failure feedback', async () => {
    const events = [], state = { activeSessionId: 'one' };
    const sessions = { createChecked: () => ({ state, status: 'created' }),
      selectChecked: () => ({ state, status: 'busy' }), switchModeChecked: () => ({ state, status: 'unchanged' }),
      renameChecked: () => ({ state, status: 'empty' }), togglePinnedChecked: () => ({ state, status: 'unpinned' }) };
    const actions = new ChatSessionActions(sessions, { isBusy: () => false, isCurrent: () => true,
      publish: value => events.push(['publish', value]), closeDrawer: () => events.push('close'),
      notify: message => events.push(message), confirmDelete: async () => true });
    actions.create('cloud'); actions.select('one'); actions.switchMode('cloud');
    assert.equal(actions.rename('one', ' '), false);
    actions.togglePinned('one');
    assert.deepEqual(events, [['publish', state], 'close', '当前会话正在处理，暂不能切换会话。请等待任务结束后再试。',
      ['publish', state], '名称不能为空', ['publish', state], '已取消置顶']);
  }],
  ['CHAT-SESSION-ACTIONS-02 deletion cannot publish after page replacement', async () => {
    let current = true, release;
    const events = [], sessions = { deleteWithConfirmation: () => new Promise(resolve => { release = resolve; }) };
    const actions = new ChatSessionActions(sessions, { isBusy: () => false, isCurrent: () => current,
      publish: () => events.push('publish'), closeDrawer() {}, notify: message => events.push(message),
      confirmDelete: async () => true });
    const work = actions.delete('one');
    current = false; release({ state: {}, status: 'deleted' });
    await work;
    assert.deepEqual(events, []);
  }],
  ['SYNC-SINGLE-ENTRY-01 owns recovery and lifecycle for calendar and mail', async () => {
    const events = [], vm = new MainDataSyncViewModel();
    vm.recoverResources = async () => { events.push('recover'); return true; };
    vm.begin = (kind, title, message) => { events.push([kind, title, message]); return 7; };
    vm.acceptsProgress = () => true;
    vm.end = epoch => { events.push(['end', epoch]); return true; };
    vm.runSingleSource = async (epoch, source) => { events.push(['run', epoch, source]); return true; };
    const options = { source: 'mail', readCalendar: false, isCurrent: () => true,
      lifecycle: () => ({}), started: () => events.push('started'), bindings: () => ({}),
      ended: publish => events.push(['published', publish]) };
    assert.equal(await vm.coordinateSourceSync(options), true);
    assert.deepEqual(events, ['recover', ['mail', '读取邮件', '正在连接邮箱，读取近三天邮件'],
      'started', ['run', 7, 'mail'], ['end', 7], ['published', true]]);
  }],
  ['SYNC-SINGLE-ENTRY-02 ends after binding errors and suppresses stale completion', async () => {
    let current = true, ends = 0;
    const vm = new MainDataSyncViewModel();
    vm.recoverResources = async () => true;
    vm.begin = () => 1;
    vm.acceptsProgress = () => current;
    vm.end = () => { ends++; return true; };
    const options = { source: 'calendar', readCalendar: true, isCurrent: () => current,
      lifecycle: () => ({}), started() {}, bindings: () => { throw new Error('binding'); }, ended() {} };
    await assert.rejects(vm.coordinateSourceSync(options), /binding/);
    assert.equal(ends, 1);
    options.bindings = () => ({});
    vm.runSingleSource = async () => { current = false; return true; };
    assert.equal(await vm.coordinateSourceSync(options), false);
    assert.equal(ends, 2);
  }],
  ['SYNC-SINGLE-COORDINATE-03 suppresses success after cleanup changes page', async () => {
    let current = true, ended = 0;
    const vm = new MainDataSyncViewModel();
    vm.runSingleSource = async () => true;
    const completed = await vm.coordinateSingleSource({ source: 'mail', readCalendar: false, isCurrent: () => current,
      recover: async () => true, begin: () => 7, bindings: () => ({}), end: () => { ended++; current = false; } });
    assert.equal(completed, false);
    assert.equal(ended, 1);
  }],
  ['SYNC-SINGLE-COORDINATE-02 ends when binding construction fails', async () => {
    const events = [], vm = new MainDataSyncViewModel();
    await assert.rejects(vm.coordinateSingleSource({ source: 'mail', readCalendar: false, isCurrent: () => true,
      recover: async () => true, begin: () => 7, bindings: () => { throw new Error('bindings failed'); },
      end: epoch => events.push(epoch) }), /bindings failed/);
    assert.deepEqual(events, [7]);
  }],
  ['SYNC-SINGLE-COORDINATE-01 recovers before starting and suppresses stale work', async () => {
    let release, current = true;
    const events = [], vm = new MainDataSyncViewModel();
    vm.runSingleSource = async (epoch, source, read, bindings) => {
      events.push(['run', epoch, source, read]); return true;
    };
    const options = { source: 'mail', readCalendar: false, isCurrent: () => current,
      recover: () => new Promise(resolve => { release = resolve; }),
      begin: () => { events.push('begin'); return 7; },
      bindings: () => ({}), end: epoch => events.push(['ended', epoch]) };
    const stale = vm.coordinateSingleSource(options);
    current = false; release(true);
    assert.equal(await stale, false); assert.deepEqual(events, []);
    current = true;
    const work = vm.coordinateSingleSource(options); release(true);
    assert.equal(await work, true);
    assert.deepEqual(events, ['begin', ['run', 7, 'mail', false], ['ended', 7]]);
  }],
  ['SYNC-SINGLE-STALE-01 invalidated operation never starts source work', async () => {
    let calls = 0;
    const source = { async mail() { calls++; }, async calendar() { calls++; } };
    const vm = new MainDataSyncViewModel(null, null, null, null, null, null, null, null, source);
    const completed = await vm.runSingleSource(42, 'mail', false, {
      filesDir: '/files', config: () => ({}), onProgress() {}, completed() {}, failed() {}
    });
    assert.equal(completed, false);
    assert.equal(calls, 0);
  }],
  ['SYNC-RECOVERY-02 invalidation during drain suppresses stale recovery result', async () => {
    let release, current = true;
    const lifecycle = { settlePrevious: () => new Promise(resolve => { release = resolve; }) };
    const vm = new MainDataSyncViewModel(null, lifecycle, null, null, null, null, null,
      { recoverMailConnection: async () => {} });
    const pending = vm.recoverResources(() => current);
    await Promise.resolve();
    current = false;
    release(false);
    assert.equal(await pending, false);
  }],
  ['SYNC-STARTUP-ENTRY-01 owns preparation recovery and lifecycle', async () => {
    const events = [], vm = new MainDataSyncViewModel();
    vm.prepareStartupSync = async () => ({ token: 9, calendarUnavailable: true, hasDue: true });
    vm.recoverResources = async () => { events.push('recover'); return true; };
    vm.begin = (kind, title) => { events.push([kind, title]); return 3; };
    vm.acceptsProgress = () => true;
    vm.end = epoch => { events.push(['end', epoch]); return true; };
    vm.executeStartupSync = async (epoch, token) => events.push(['run', epoch, token]);
    await vm.startStartupSync({ filesDir: '/files', retry: true, aiAllowed: true, isCurrent: () => true,
      calendarUnavailable: () => events.push('calendar'), lifecycle: () => ({}), started: () => events.push('started'),
      bindings: () => ({}), callbacks: () => ({}), ended: publish => events.push(['published', publish]) });
    assert.deepEqual(events, ['calendar', 'recover', ['startup-retry', '重试未完成的来源'], 'started',
      ['run', 3, 9], ['end', 3], ['published', true]]);
  }],
  ['SYNC-STARTUP-ENTRY-02 suppresses startup after another operation begins during preparation', async () => {
    const vm = new MainDataSyncViewModel();
    let release, started = 0;
    vm.prepareStartupSync = () => new Promise(resolve => { release = resolve; });
    vm.begin = () => { started++; return 1; };
    const work = vm.startStartupSync({ filesDir: '/files', retry: false, aiAllowed: true, isCurrent: () => true,
      calendarUnavailable() {}, lifecycle: () => ({}), started() {}, bindings: () => ({}), callbacks: () => ({}), ended() {} });
    vm.operationEpoch++;
    release({ token: 1, calendarUnavailable: false, hasDue: true });
    await work;
    assert.equal(started, 0);
  }],
  ['SYNC-STARTUP-ORCHESTRATION-01 stale preparation or recovery cannot start an operation', async () => {
    const vm = new MainDataSyncViewModel();
    let current = true, release, started = 0, reloaded = 0;
    vm.prepareStartupSync = async () => ({ token: 1, calendarUnavailable: true, hasDue: true });
    const bindings = { filesDir: '/files', retry: false, aiAllowed: true, isCurrent: () => current,
      calendarUnavailable: () => { reloaded++; }, recover: () => new Promise(resolve => { release = resolve; }),
      begin: () => { started++; return null; },
      run: async () => {}, end: () => {} };
    const pending = vm.coordinateStartupSync(bindings);
    await Promise.resolve();
    current = false;
    release(true);
    await pending;
    assert.equal(reloaded, 1);
    assert.equal(started, 0);
    current = true;
    vm.prepareStartupSync = async () => { current = false; return { token: 2, calendarUnavailable: true, hasDue: true }; };
    await vm.coordinateStartupSync(bindings);
    assert.equal(reloaded, 1);
    assert.equal(started, 0);
  }],
  ['SYNC-STARTUP-ORCHESTRATION-02 started operation ends when execution fails', async () => {
    const vm = new MainDataSyncViewModel(), events = [];
    vm.prepareStartupSync = async () => ({ token: 7, calendarUnavailable: false, hasDue: true });
    await assert.rejects(vm.coordinateStartupSync({ filesDir: '/files', retry: false, aiAllowed: true,
      isCurrent: () => true, calendarUnavailable() {}, recover: async () => true,
      begin: () => { events.push('begin'); return 3; },
      run: async (epoch, token) => { events.push([epoch, token]); throw new Error('failed'); },
      end: epoch => events.push(['end', epoch]) }), /failed/);
    assert.deepEqual(events, ['begin', [3, 7], ['end', 3]]);
  }],
  ['SYNC-STARTUP-ORCHESTRATION-03 disposal during begin ends without starting work', async () => {
    const vm = new MainDataSyncViewModel(), events = [];
    vm.prepareStartupSync = async () => ({ token: 7, calendarUnavailable: false, hasDue: true });
    await vm.coordinateStartupSync({ filesDir: '/files', retry: false, aiAllowed: true,
      isCurrent: () => true, calendarUnavailable() {}, recover: async () => true,
      begin: () => { vm.dispose(); return 3; },
      run: async () => { events.push('run'); }, end: epoch => events.push(['end', epoch]) });
    assert.deepEqual(events, [['end', 3]]);
  }],
  ['SYNC-STARTUP-EXECUTION-01 publishes only current outcomes and actionable errors', async () => {
    const vm = new MainDataSyncViewModel(), events = [];
    let active = true;
    vm.acceptsProgress = () => active;
    const bindings = { completed: (value, snapshot) => events.push([value, snapshot]),
      failed: (error, snapshot) => events.push([error.message, snapshot]) };
    vm.runStartupSync = async () => ({ failed: false, stage: 'done', message: '', percent: 100 });
    await vm.executeStartupSync(1, 2, false, {}, bindings);
    assert.equal(events.length, 1);
    assert.equal(events[0][1].progress.stage, 'done');
    vm.runStartupSync = async () => { active = false; return { failed: false }; };
    await vm.executeStartupSync(1, 2, false, {}, bindings);
    assert.equal(events.length, 1);
    active = true;
    vm.runStartupSync = async () => { throw new Error('offline'); };
    await vm.executeStartupSync(1, 2, false, {}, bindings);
    assert.equal(events[1][0], 'offline');
    assert.equal(events[1][1].failed, true);
    vm.runStartupSync = async () => { throw new SyncCancelledError('cancelled'); };
    await vm.executeStartupSync(1, 2, false, {}, bindings);
    assert.equal(events.length, 2);
  }],
  ['SYNC-OBSERVER-01 successful startup observer error does not overwrite outcome', async () => {
    const vm = new MainDataSyncViewModel();
    vm.acceptsProgress = () => true;
    vm.runStartupSync = async () => ({ failed: false, stage: 'done', message: '', percent: 100 });
    let failures = 0;
    await assert.rejects(vm.executeStartupSync(1, 1, false, {}, {
      completed: () => { throw new Error('observer'); }, failed: () => { failures++; }
    }), /observer/);
    assert.equal(failures, 0);
    assert.equal(vm.viewSnapshot().failed, false);
    assert.equal(vm.viewSnapshot().progress.stage, 'done');
  }],
  ['SYNC-OBSERVER-02 successful manual observer error ends without recording failure', async () => {
    let ends = 0, failures = 0;
    const vm = new MainDataSyncViewModel(null, { isActive: () => true }, null, null, null,
      { project: () => ({ success: true, failed: false, stage: 'done', message: '', percent: 100 }) },
      null, null, null, { run: async () => ({}) });
    vm.operationEpoch = 1;
    await assert.rejects(vm.executeManualSync(1, { filesDir: '/files', readCalendar: true, collectionOnly: false,
      fullCheck: false, config: () => ({}), onStage() {}, onMessage() {}, onProgress() {}, onSourcesRead() {},
      ensureLogin: () => true, completed: () => { throw new Error('observer'); },
      failed: () => { failures++; }, end: () => { ends++; } }), /observer/);
    assert.equal(ends, 1);
    assert.equal(failures, 0);
    assert.equal(vm.viewSnapshot().failed, false);
    assert.equal(vm.viewSnapshot().progress.stage, 'done');
  }],
  ['SYNC-STARTUP-PAGE-02 replaced page cannot start prepared synchronization', async () => {
    let release;
    const preparation = { prepare() { return new Promise(resolve => { release = resolve; }); } };
    const page = new StartupPageTest(preparation, new MainDataSyncViewModel());
    const pending = page.syncDailyStartupSources();
    page.pageLifecycle.instance++;
    release({ calendarUnavailable: true, hasDue: true, scheduler: { isEnabled: () => true } });
    await pending;
    assert.equal(page.starts, 0); assert.equal(page.reloads, 0);
  }],
  ['SYNC-STARTUP-PAGE-01 old readiness cannot cross page or account lifecycle changes', async () => {
    let release;
    const preparation = { prepare() { return new Promise(resolve => { release = resolve; }); } };
    const page = new StartupPageTest(preparation, new MainDataSyncViewModel());
    page.mainDataSyncViewModel.recoverResources = async () => true;
    page.mainDataSyncViewModel.begin = () => { page.starts++; return null; };
    const result = { calendarUnavailable: true, hasDue: true, scheduler: { isEnabled: () => true } };
    const hidden = page.syncDailyStartupSources();
    page.pageLifecycleState.visible = false; page.pageLifecycle.generation++; page.pageLifecycleState.visible = true;
    release(result);
    await hidden;
    assert.equal(page.starts, 0);
    assert.equal(page.reloads, 0);
    const changedAccount = page.syncDailyStartupSources();
    page.pageLifecycle.accountGeneration += 2;
    release(result);
    await changedAccount;
    assert.equal(page.starts, 0);
    assert.equal(page.reloads, 0);
    const current = page.syncDailyStartupSources();
    release(result);
    await current;
    assert.equal(page.starts, 1);
    assert.equal(page.reloads, 1);
  }],
  ['SYNC-STARTUP-PREP-01 filters configured sources and rejects stale readiness', async () => {
    let enabled = true, active = true, release, candidates;
    const scheduler = { isEnabled: () => enabled, pendingSelection(selection) { candidates = selection; return selection; },
      hasDue(selection) { return selection.mail || selection.calendar || selection.chat; } };
    const sources = { isMailBusy: () => false, startupScheduler: () => scheduler,
      mailConfiguration: () => ({ enabled: true, aiAllowed: true }), calendarEnabled: () => true,
      readiness: () => new Promise(resolve => { release = resolve; }) };
    const useCase = new StartupSourcePreparationUseCase(sources, { nowMs: () => 123 });
    const pending = useCase.prepare('/files', false, false, () => active);
    assert.deepEqual(candidates, { mail: false, calendar: true, chat: false });
    active = false; release([true, true]);
    assert.equal(await pending, null);
    active = true;
    const current = useCase.prepare('/files', false, true, () => active);
    release([false, true]);
    const result = await current;
    assert.deepEqual(result.selection, { mail: true, calendar: false, chat: true });
    assert.equal(result.calendarUnavailable, true);
    assert.equal(result.hasDue, true);
    enabled = false;
    assert.equal(await useCase.prepare('/files', false, true, () => true), null);
    const retry = useCase.prepare('/files', true, true, () => true);
    release([true, true]);
    assert.equal((await retry).calendarReady, true);
  }],
  ['SYNC-STARTUP-RUN-01 injects clock and blocks late scheduler progress and results', async () => {
    let active = true, resolve, callback, seen;
    const scheduler = { isEnabled: () => false, run(selection, actions, now, onProgress, retry, canContinue) {
      seen = { selection, actions, now, retry, canContinue }; callback = onProgress;
      return new Promise(done => { resolve = done; });
    } };
    const selection = { mail: true, calendar: false, chat: false };
    const preparation = { scheduler, selection, calendarReady: false };
    const useCase = new StartupSourceActionsUseCase({}, {}, { nowMs: () => 1234 });
    const progress = [];
    const bindings = { filesDir: '/files', config: () => ({}), aiAllowed: () => true, canContinue: () => active,
      onStage() {}, onProgress() {}, onSourceProgress: value => progress.push(value) };
    const first = useCase.run(preparation, true, bindings);
    assert.equal(seen.now, 1234);
    assert.equal(seen.retry, true);
    assert.equal(seen.selection, selection);
    callback({ source: 'mail' });
    active = false;
    callback({ source: 'mail' });
    resolve({ updated: ['mail'], failed: [] });
    await assert.rejects(first, /cancelled/);
    assert.equal(progress.length, 1);
    active = true;
    const second = useCase.run(preparation, false, bindings);
    resolve({ updated: [], failed: [] });
    assert.equal((await second).enabled, false);
  }],
  ['SYNC-STARTUP-ACTIONS-01 orchestrates source stages and gates late progress', async () => {
    const calls = [], stages = [], progress = [];
    let active = true, allowed = true, release, lateProgress;
    const sources = { async executeMail(_dir, _config, _message, onProgress) {
      calls.push('mail'); lateProgress = onProgress;
      return new Promise(resolve => { release = resolve; });
    }, async executeCalendarRead(_dir, onProgress) { calls.push('calendar'); onProgress({ percent: 50 }); return { ok: true }; } };
    const memory = { async refresh(_config, chat, calendar, onProgress) {
      calls.push(`memory:${chat}:${calendar}`); onProgress({ percent: 60 });
    } };
    const useCase = new StartupSourceActionsUseCase(sources, memory, { nowMs: () => 0 });
    const bindings = { filesDir: '/files', selection: { mail: true, calendar: true, chat: false }, calendarReady: true,
      config: () => ({}), aiAllowed: () => allowed, canContinue: () => active,
      onStage: value => stages.push(value), onProgress: (_value, start, span) => progress.push([start, span]) };
    const actions = useCase.build(bindings);
    await actions.calendar();
    assert.deepEqual(calls, ['calendar', 'memory:false:true']);
    assert.deepEqual(progress, [[0, 25], [25, 75]]);
    allowed = false;
    await assert.rejects(actions.chat(), /登录/);
    allowed = true;
    const pending = actions.mail();
    active = false;
    lateProgress({ percent: 99 });
    release({ ok: true });
    await assert.rejects(pending, /cancelled/);
    assert.equal(progress.length, 2);
    assert.deepEqual(stages, ['自动更新日历', '自动更新聊天', '自动更新邮件']);
    active = true;
    bindings.selection.chat = true;
    await actions.calendar();
    assert.deepEqual(progress.at(-1), [0, 100]);
    assert.equal(calls.filter(call => call === 'memory:false:true').length, 1);
    sources.executeMail = async () => ({ ok: false, error: 'mail failed' });
    await assert.rejects(actions.mail(), /mail failed/);
    await actions.chat();
    assert.equal(calls.at(-1), 'memory:true:true');
    let starts = 0;
    sources.executeMail = async () => { starts++; return { ok: true }; };
    const reentrant = useCase.build({ ...bindings, onStage: () => { active = false; } });
    await assert.rejects(reentrant.mail(), /cancelled/);
    assert.equal(starts, 0);
  }],
  ['SYNC-SOURCE-MEMORY-01 cancellation blocks startup and late progress', async () => {
    let active = false, calls = 0, release, emit, received;
    const useCase = new SourceMemoryRefreshUseCase({ refresh(config, chat, calendar, progress, canContinue) {
      calls++; received = { config, chat, calendar, canContinue }; emit = progress;
      return new Promise(resolve => { release = resolve; });
    } });
    const progress = [];
    await assert.rejects(useCase.refresh({}, true, false, value => progress.push(value), () => active), /cancelled/);
    assert.equal(calls, 0);
    active = true;
    const config = { model: 'test' };
    const pending = useCase.refresh(config, true, false, value => progress.push(value), () => active);
    const rejected = assert.rejects(pending, /cancelled/);
    assert.equal(received.config, config);
    assert.equal(received.chat, true);
    assert.equal(received.calendar, false);
    emit('current');
    active = false;
    emit('late');
    release();
    await rejected;
    assert.deepEqual(progress, ['current']);
  }],
  ['STARTUP-CONSENT-01 stale notification check neither marks prompted nor opens dialog', async () => {
    let active = true, release, calls = [];
    const useCase = new StartupConsentUseCase({ prepareCalendarConsent: () => false, shouldOfferReminder: () => true,
      reminderEnabled: () => true, notificationsEnabled: () => new Promise(resolve => { release = resolve; }),
      markReminderPrompted() { calls.push('mark'); }, async offerReminder() { calls.push('dialog'); return true; },
      async enableReminder() { calls.push('enable'); }, async syncSources() { calls.push('sync'); } });
    const pending = useCase.run(() => active);
    active = false;
    release(false);
    await pending;
    assert.deepEqual(calls, []);
  }],
  ['STARTUP-CONSENT-02 stale dialog cannot enable reminder or start sync', async () => {
    let active = true, release, calls = [];
    const useCase = new StartupConsentUseCase({ prepareCalendarConsent: () => false, shouldOfferReminder: () => true,
      reminderEnabled: () => false, markReminderPrompted() { calls.push('mark'); },
      offerReminder: () => new Promise(resolve => { release = resolve; }),
      async enableReminder() { calls.push('enable'); }, async syncSources() { calls.push('sync'); } });
    const pending = useCase.run(() => active);
    active = false;
    release(true);
    await pending;
    assert.deepEqual(calls, ['mark']);
  }],
  ['STARTUP-CONSENT-03 current flow handles calendar and reminder before syncing', async () => {
    const calls = [];
    const useCase = new StartupConsentUseCase({ prepareCalendarConsent() { calls.push('prepare'); return true; },
      async offerCalendarConsent() { calls.push('calendar'); }, shouldOfferReminder: () => true,
      reminderEnabled: () => false, markReminderPrompted() { calls.push('mark'); },
      async offerReminder() { calls.push('dialog'); return true; }, async enableReminder() { calls.push('enable'); },
      async syncSources() { calls.push('sync'); } });
    await useCase.run(() => true);
    assert.deepEqual(calls, ['prepare', 'calendar', 'mark', 'dialog', 'enable', 'sync']);
  }],
  ['STARTUP-CONSENT-04 stale calendar dialog cannot request permission or save preference', async () => {
    let release, skip, requests = 0, saved = 0;
    globalThis.__calendarConsentTest = { dialog(_context, onSkip) { skip = onSkip; return new Promise(resolve => { release = resolve; }); } };
    const page = new CalendarConsentTest({ setCalendarConsentReminder() { saved++; }, async requestCalendarAccess() { requests++; }, enableCalendar() {} });
    try {
      const pending = page.offerCalendarConsent(1);
      page.pageLifecycle.generation++;
      skip(true);
      release(true);
      await pending;
      assert.equal(saved, 0);
      assert.equal(requests, 0);
    } finally { delete globalThis.__calendarConsentTest; }
  }],
  ['STARTUP-CONSENT-05 permission return preserves foreground roundtrip but rejects disposed instance', async () => {
    let release, enabled = 0;
    globalThis.__calendarConsentTest = { async dialog() { return true; } };
    const page = new CalendarConsentTest({ setCalendarConsentReminder() {}, requestCalendarAccess() { return new Promise(resolve => { release = resolve; }); },
      enableCalendar() { enabled++; } });
    try {
      let pending = page.offerCalendarConsent(1);
      while (!release) await Promise.resolve();
      page.pageLifecycleState.visible = false;
      page.pageLifecycle.generation++;
      release();
      await pending;
      assert.equal(enabled, 1);
      release = undefined;
      page.pageLifecycleState.visible = true;
      pending = page.offerCalendarConsent(2);
      while (!release) await Promise.resolve();
      page.pageLifecycle.instance++;
      release();
      await pending;
      assert.equal(enabled, 1);
    } finally { delete globalThis.__calendarConsentTest; }
  }],
  ['MAIN-PAGE-VM-10 reentrant tab change stops old dispatch', () => {
    const vm = new TestMainPageViewModel(() => ({})), events = [];
    const actions = { cancelAgent() { events.push('cancel'); vm.tabChanged(3, false, actions); },
      refreshReadiness: () => events.push('readiness'), refreshAgents: () => events.push('agents'),
      refreshRecommendations: () => events.push('recommendations'), clearSettingsOrigin: () => events.push('settings'),
      updateWindow: () => events.push('window') };
    vm.tabChanged(1, true, actions);
    assert.deepEqual(events, ['cancel', 'agents', 'settings']);
  }],
  ['MAIN-PAGE-VM-09 dispatches tab-specific work and visible window updates', () => {
    const vm = new TestMainPageViewModel(() => ({})), events = [];
    const actions = { cancelAgent: () => events.push('cancel'), refreshReadiness: () => events.push('readiness'),
      refreshAgents: () => events.push('agents'), refreshRecommendations: () => events.push('recommendations'),
      clearSettingsOrigin: () => events.push('settings'), updateWindow: () => events.push('window') };
    vm.tabChanged(3, false, actions);
    assert.deepEqual(events, ['agents', 'settings']);
    events.length = 0;
    vm.tabChanged(1, true, actions);
    assert.deepEqual(events, ['cancel', 'readiness', 'settings', 'window']);
    events.length = 0;
    vm.tabChanged(4, true, actions);
    assert.deepEqual(events, ['cancel', 'readiness', 'window']);
    events.length = 0;
    vm.tabChanged(0, true, actions);
    assert.deepEqual(events, ['cancel', 'recommendations', 'settings', 'window']);
  }],
  ['MAIN-PAGE-VM-08 exposes isolated lifecycle visibility snapshots', () => {
    const vm = new TestMainPageViewModel(() => ({ hide() {}, dispose() {} }));
    assert.deepEqual(vm.viewSnapshot(), { visible: false });
    vm.appear(); vm.show();
    const snapshot = vm.viewSnapshot();
    assert.equal(snapshot.visible, true);
    snapshot.visible = false;
    assert.equal(vm.viewSnapshot().visible, true);
    vm.background(() => {}); assert.equal(vm.viewSnapshot().visible, false);
    vm.show(); vm.destroy(() => {}); assert.equal(vm.viewSnapshot().visible, false);
  }],
  ['MAIN-PAGE-VM-07 foreground guard rejects hide, account change and replacement', () => {
    const vm = new TestMainPageViewModel(() => ({ accountChanged() {} }));
    vm.appear(); vm.show();
    const hidden = vm.foregroundGuard();
    assert.equal(hidden(), true);
    vm.hide(); vm.show(); assert.equal(hidden(), false);
    const account = vm.foregroundGuard();
    vm.accountChanged(true, () => {}); assert.equal(account(), false);
    const replaced = vm.foregroundGuard();
    vm.appear(); assert.equal(replaced(), false);
  }],
  ['MAIN-PAGE-VM-01 orders lifecycle invalidation and resource cleanup', () => {
    const calls = [];
    const vm = new TestMainPageViewModel(() => ({ hide: () => calls.push('hide'), dispose: () => calls.push('dispose'),
      accountChanged: allowed => calls.push(['account', allowed]) }));
    vm.appear();
    vm.show();
    vm.background(() => { assert.equal(vm.visible, false); calls.push('before-hide'); });
    vm.accountChanged(false, () => { assert.equal(vm.accountGeneration, 1); calls.push('before-account'); });
    assert.equal(vm.destroy(() => { assert.equal(vm.disposed, true); calls.push('before-dispose'); }), true);
    assert.equal(vm.destroy(() => calls.push('duplicate')), false);
    assert.deepEqual(calls, ['before-hide', 'hide', 'before-account', ['account', false], 'before-dispose', 'dispose']);
    const failing = new TestMainPageViewModel(() => ({ hide: () => calls.push('cleanup-after-error') }));
    assert.throws(() => failing.background(() => { throw new Error('callback'); }), /callback/);
    assert.equal(calls[calls.length - 1], 'cleanup-after-error');
  }],
  ['MAIN-PAGE-VM-03 snapshot owns tab and lifecycle projection', () => {
    const vm = new TestMainPageViewModel(() => ({ waitForPendingCleanup: async () => true, hide() {}, dispose() {}, accountChanged() {}, settleKnown: async () => true }));
    assert.deepEqual(vm.snapshot(), { tab: 0, lifecycle: { visible: false } });
    assert.deepEqual(vm.setTab(3), { tab: 3, lifecycle: { visible: false } });
    vm.appear(); vm.show();
    assert.deepEqual(vm.snapshot(), { tab: 3, lifecycle: { visible: true } });
  }],
  ['MAIN-PAGE-VM-02 startup waits for cleanup and rejects stale foreground or account', async () => {
    let release, started = 0;
    const vm = new TestMainPageViewModel(() => ({ waitForPendingCleanup: () => new Promise(resolve => { release = resolve; }),
      settleKnown: async () => false }));
    vm.appear(); vm.show();
    const old = vm.afterCleanup(() => { started++; });
    vm.hide(); vm.show();
    release(true);
    assert.equal(await old, false);
    const current = vm.afterCleanup(() => { started++; });
    release(true);
    assert.equal(await current, true);
    assert.equal(started, 1);
    const failed = vm.afterCleanup(() => { started++; });
    release(false);
    assert.equal(await failed, false);
    assert.equal(started, 1);
  }],
  ['MAIN-PAGE-VM-03 retries incomplete cleanup and checks lifecycle before starting', async () => {
    let release, starts = 0, retries = 0;
    const resources = { waitForPendingCleanup: async () => false,
      settleKnown: () => { retries++; return new Promise(resolve => { release = resolve; }); } };
    const vm = new TestMainPageViewModel(() => resources);
    vm.appear(); vm.show();
    const stale = vm.afterCleanup(() => { starts++; });
    await Promise.resolve();
    vm.hide(); vm.show();
    release(true);
    assert.equal(await stale, false);
    const current = vm.afterCleanup(() => { starts++; });
    await Promise.resolve();
    release(true);
    assert.equal(await current, true);
    assert.equal(retries, 2);
    assert.equal(starts, 1);
  }],
  ['MAIN-PAGE-VM-04 foreground stops dispatching after a reentrant hide', () => {
    const vm = new TestMainPageViewModel(() => ({})), calls = [];
    vm.appear();
    const actions = { visible: () => calls.push('visible'), share: () => { calls.push('share'); vm.hide(); }, desktopCard: () => calls.push('desktopCard'),
      refreshData: () => calls.push('data'), refreshActivities: () => calls.push('activities'),
      resumeProgress: () => calls.push('progress'), openReminder: () => calls.push('reminder'),
      updateTab: () => calls.push('tab'), refreshRecommendations: () => calls.push('recommendations'),
      startServices: () => calls.push('services'), refreshDate: () => calls.push('date'),
      startDateTimer: () => calls.push('timer'), offerConsent: () => calls.push('consent') };
    assert.equal(vm.foreground(actions), false);
    assert.deepEqual(calls, ['visible', 'share']);
  }],
  ['MAIN-PAGE-VM-05 foreground dispatches each action in order', () => {
    const vm = new TestMainPageViewModel(() => ({})), calls = [];
    const names = ['visible', 'share', 'desktopCard', 'refreshData', 'refreshActivities', 'resumeProgress', 'openReminder',
      'updateTab', 'refreshRecommendations', 'startServices', 'refreshDate', 'startDateTimer', 'offerConsent'];
    const actions = Object.fromEntries(names.map(name => [name, () => calls.push(name)]));
    vm.appear();
    assert.equal(vm.foreground(actions), true);
    assert.deepEqual(calls, names);
  }],
  ['MAIN-PAGE-VM-06 initialization stops after reentrant disposal', () => {
    const vm = new TestMainPageViewModel(() => ({})), calls = [];
    const actions = { seed: () => calls.push('seed'), attachments: () => calls.push('attachments'),
      context: () => { calls.push('context'); vm.dispose(); }, settings: () => calls.push('settings'),
      debug: () => calls.push('debug'), data: () => calls.push('data'), agents: () => calls.push('agents'),
      recommendations: () => calls.push('recommendations'), sessions: () => calls.push('sessions'),
      profile: () => calls.push('profile'), share: () => calls.push('share'), timer: () => calls.push('timer') };
    assert.equal(vm.initialize(actions), false);
    assert.deepEqual(calls, ['seed', 'attachments', 'context']);
  }],
  ['SYNC-PROGRESS-STATE-01 progress snapshots preserve fields and isolate callers', () => {
    const vm = new MainDataSyncViewModel();
    vm.resetProgress('sync', 'starting');
    const first = vm.updateProgress({ percent: 25, current: 1, total: 4 });
    first.stage = 'changed';
    assert.deepEqual(vm.progressSnapshot(), { operationId: '', stage: 'sync', message: 'starting',
      percent: 25, current: 1, total: 4 });
    const next = vm.updateProgress({ message: 'processing' });
    assert.equal(next.percent, 25);
    assert.equal(next.message, 'processing');
  }],
  ['SYNC-PROGRESS-STATE-02 startup progress publishes one guarded snapshot', () => {
    const lifecycle = { begin: () => 1, isActive: epoch => epoch === 1, currentOperationId: () => 'sync-1' };
    const projector = { project: p => ({ operationId: 'sync-1', stage: p.stage, message: p.message,
      percent: p.percent, current: p.current, total: p.total }) };
    const vm = new MainDataSyncViewModel(null, lifecycle, projector);
    vm.begin('startup', '', '', {});
    vm.resetProgress('start', 'initial');
    const source = vm.recordStartupProgress(1, { source: 'calendar', completed: 1, total: 2, finished: false });
    assert.equal(source.snapshot.message, '正在准备日历更新');
    assert.equal(source.snapshot.percent, 50);
    const work = vm.recordStartupWork(1, { stage: 'read', message: 'reading', percent: 40, current: 2, total: 5 }, 0, 100, false);
    assert.equal(work.percent, 70);
    assert.equal(work.message, '已关闭自动更新，当前项完成后停止。');
    assert.equal(vm.recordStartupProgress(2, { source: 'mail', completed: 2, total: 2, finished: true }), null);
    assert.equal(vm.progressSnapshot().percent, 70);
  }],
  ['SYNC-PROGRESS-STATE-03 rejects stale operation updates after invalidation', () => {
    const lifecycle = { begin: () => 1, isActive: () => true, currentOperationId: () => 'sync-1' };
    const vm = new MainDataSyncViewModel(null, lifecycle);
    vm.begin('manual', '', '', {});
    vm.resetProgress('current', '');
    assert.equal(vm.updateOperationProgress(1, { percent: 20 }).percent, 20);
    vm.invalidateCurrent();
    assert.equal(vm.updateOperationProgress(1, { stage: 'stale' }), null);
    assert.equal(vm.progressSnapshot().stage, 'current');
  }],
  ['SYNC-VIEW-STATE-01 lifecycle and failures are owned by the sync view model', () => {
    const vm = new MainDataSyncViewModel();
    vm.setRunning(true);
    vm.setStartupRunning(true);
    vm.setFailed(true);
    const snapshot = vm.viewSnapshot();
    assert.equal(snapshot.running, true);
    assert.equal(snapshot.startupRunning, true);
    assert.equal(snapshot.failed, true);
    snapshot.progress.stage = 'changed';
    assert.notEqual(vm.viewSnapshot().progress.stage, 'changed');
    vm.resetProgress('new', 'start');
    assert.equal(vm.viewSnapshot().failed, false);
  }],
  ['SYNC-VIEW-STATE-02 readiness and pending source belong to the sync snapshot', async () => {
    let release;
    const vm = new MainDataSyncViewModel(null, null, null, null, null, null,
      { readiness: () => new Promise(resolve => { release = resolve; }) });
    const pending = [], bindings = { isVisible: () => true,
      onPending: () => pending.push(vm.viewSnapshot().sourcePending), onReadiness() {}, onUnavailable() {}, async run() {} };
    const work = vm.runQuickSync('calendar', '/files', bindings);
    assert.equal(vm.viewSnapshot().sourcePending, 'calendar');
    release([true, false]);
    await work;
    assert.deepEqual(pending, ['calendar', '']);
    assert.equal(vm.viewSnapshot().calendarReady, true);
    assert.equal(vm.viewSnapshot().mailReady, false);
  }],
  ['COMPOSITION-PAGE-01 page bundle shares model and dependencies', async () => {
    const start = compositionSource.indexOf('export class MainPageBundle {');
    const end = compositionSource.indexOf('export class MainCompositionRoot', start);
    assert.ok(start >= 0 && end > start, 'MainPageBundle must be provided by the composition root');
    // 餐食记录观察者由组合根登记；闭环的发布入口在 PI-LOOP-01 中单独校验。
    globalThis.__mealObservers = [];
    const code = stripTypeScriptTypes("const CHAT_MODE_CLOUD_AGENT = 'cloud_agent';\nconst MainCompositionRoot = globalThis.__pageBundleRoot;\nconst PiHealthRecordObserver = class {};\nconst HealthMealService = { observe(value) { globalThis.__mealObservers.push(value); } };\n" +
      compositionSource.slice(start, end), { mode: 'strip' });
    const conversation = {}, context = () => ({}), bootstrapContext = () => ({}), uiContext = () => ({}),
      attachmentContext = () => ({}), voiceHost = () => ({}), resources = () => ({}), dependencies = {}, data = {}, agent = {};
    let routing = 'initial', memory = []; agent.routingPromptBlock = () => routing;
    agent.memoryEntries = kind => { assert.equal(kind, 'health'); return memory; };
    const model = { createDataBundle: (value, host, access) => { assert.equal(value, conversation); assert.equal(host, context);
      assert.equal(access, created.AiAccess); return data; },
      createAgentViewModel: value => { assert.equal(value, dependencies); return agent; } };
    const created = {};
    const factories = ['SettingsNavigationViewModel', 'SyncProgressTimer', 'ImageEncoder', 'ShareImageNavigation',
      'StartupSyncSettingViewModel', 'SyncReminderViewModel', 'AgentRouteViewModel', 'HomeStartupViewModel',
      'ChatDisplayViewModel', 'CloudLogViewModel', 'PageBootstrap', 'PageWindowViewModel', 'MainSettings',
      'AiAccess', 'CollectionReminder', 'ChatAttachmentViewModel', 'ProfileKnockShare',
      'MainVoiceViewModel', 'MainAvatarViewModel', 'MainPageViewModel', 'TravelJourneyPort'];
    const root = { createModelBundle: () => model, createPageDependencies: () => dependencies,
      createHomeComfortChatStore: () => conversation };
    for (const name of factories) root[`create${name}`] = (...args) => created[name] = { args };
    let ready = false, avatarCreations = 0;
    data.sourceSync = {}; data.dataManager = { isReady: () => ready };
    data.createAvatarService = () => { avatarCreations++; return {}; };
    data.createChatSystemPrompt = (host, readRouting) => created.prompt = { host, readRouting };
    data.createRecommendationViewModel = (...args) => created.recommendation = { args };
    data.createAvatarForeground = () => created.avatarForeground = {};
    model.createPlannerTestViewModel = preflight => { created.plannerPreflight = preflight; return created.planner = {}; };
    globalThis.__pageBundleRoot = root;
    // 有意变更：主聊天路由块 = 领域 Agent 路由 + 手机操作工具说明（run_mobile_gui_task）
    root.mainAgentRoutingBlock = agentRouting => agentRouting() + '\n\n' + buildPhoneGuiRoutingPromptBlock();
    const { MainPageBundle } = await import(`data:text/javascript;base64,${Buffer.from(code).toString('base64')}`);
    const bundle = new MainPageBundle(context, bootstrapContext, uiContext, attachmentContext, voiceHost, resources);
    assert.equal(bundle.homeComfortChatStore, conversation);
    // 首页旅程区经组合根提供的端口读取和操作攻略规划，页面不直接持有规划服务。
    assert.equal(bundle.travelJourney, created.TravelJourneyPort);
    assert.equal(bundle.model, model);
    assert.equal(bundle.data, data);
    assert.equal(bundle.dependencies, dependencies);
    assert.equal(bundle.agent, agent);
    assert.equal(typeof created.plannerPreflight.authorize, 'function');
    assert.equal(typeof created.plannerPreflight.configured, 'function');
    let voiceHostContract, currentSession = { activeSessionId: 'first' }, published;
    root.createVoiceHost = (host, hostContext) => { voiceHostContract = host; assert.equal(hostContext, context); return host; };
    bundle.mainSettings.voiceTts = () => ({ voice: 'current' });
    const voiceChat = { get sessions() { return { snapshot: () => currentSession,
      updateVoiceMetadata: (session, message, voice) => ({ session, message, voice }) }; } };
    const voiceBindings = { filesDir: () => '/files', isBusy: () => false,
      inputDraft: () => 'draft', setInputDraft: () => {}, publishSession: state => { published = state; },
      onSnapshot: () => {}, showMessage: () => {}, onOperationEvent: () => {} };
    bundle.createPageVoiceHost(() => voiceChat, context, voiceBindings);
    assert.equal(voiceHostContract.activeSessionId(), 'first');
    currentSession = { activeSessionId: 'second' };
    assert.equal(voiceHostContract.activeSessionId(), 'second');
    assert.equal(voiceHostContract.ttsConfig().voice, 'current');
    voiceHostContract.updateMessageVoiceMetadata('second', 'm', { id: 'audio' });
    assert.equal(published.session, 'second');
    let resourceActions, creations = 0;
    root.createPageResourceCoordinator = actions => { resourceActions = actions; creations++; return {}; };
    const clean = async () => true;
    const cleanupEvents = [];
    const chat = { runState: { settlePrevious: clean }, persistence: {}, chat: {
      cancel: () => { cleanupEvents.push('chat-cancel'); return true; }, dispose: () => cleanupEvents.push('chat-dispose') } };
    const rec = { settleCleanup: clean }, profile = { settleCleanup: clean, cancel: () => cleanupEvents.push('profile-cancel') };
    bundle.plannerTest.isRunning = () => true;
    bundle.plannerTest.cancel = callback => { callback(false); throw new Error('planner cancel'); };
    bundle.chatDisplay.setPlannerBusy = value => value;
    bundle.chatDisplay.dispose = () => cleanupEvents.push('display-dispose');
    bundle.avatar.settleCleanup = clean; bundle.avatarForeground.settleCleanup = clean;
    bundle.plannerTest.settleCleanup = clean; bundle.profileKnockShare.settleCleanup = clean;
    let chatCancelAllowed = true;
    const ui = { chatBusy: value => cleanupEvents.push(['busy', value]),
      chatCancelled: () => cleanupEvents.push('chat-log'), report() {},
      chatCancelAllowed: () => chatCancelAllowed };
    const coordinator = bundle.pageResources(chat, rec, profile, ui);
    assert.equal(bundle.pageResources(chat, rec, profile, {}), coordinator);
    assert.equal(creations, 1);
    assert.throws(() => resourceActions.chatCancel(), /planner cancel/);
    assert.deepEqual(cleanupEvents, [['busy', false], 'chat-cancel', 'chat-log']);
    // 页面隐藏：默认同样取消聊天；手机 GUI 任务执行期间保留对话（有意变更：对话取消会连带停掉手机操作）
    cleanupEvents.length = 0;
    chatCancelAllowed = false; resourceActions.chatHide();
    assert.deepEqual(cleanupEvents, []);
    chatCancelAllowed = true;
    assert.throws(() => resourceActions.chatHide(), /planner cancel/);
    assert.deepEqual(cleanupEvents, [['busy', false], 'chat-cancel', 'chat-log']);
    cleanupEvents.length = 0;
    assert.throws(() => resourceActions.chatDispose(), /planner cancel/);
    assert.deepEqual(cleanupEvents, [['busy', false], 'chat-dispose', 'display-dispose', ['busy', false]]);
    cleanupEvents.length = 0;
    bundle.plannerTest.isRunning = () => false;
    bundle.chatDisplay.dispose = () => { cleanupEvents.push('display-dispose'); throw new Error('display dispose'); };
    assert.throws(() => resourceActions.chatDispose(), /display dispose/);
    assert.deepEqual(cleanupEvents, ['chat-dispose', 'display-dispose', ['busy', false]]);
    assert.equal(await resourceActions.settleChat(), true);
    assert.equal(await resourceActions.settleAvatar(), true);
    assert.equal(await resourceActions.settleShare(), true);
    let releasePlanner, plannerSettled = false;
    chat.runState.settlePrevious = () => { throw new Error('chat cleanup failed'); };
    bundle.plannerTest.settleCleanup = () => new Promise(resolve => { releasePlanner = resolve; });
    const pendingCleanup = resourceActions.settleChat().then(value => { plannerSettled = true; return value; });
    await Promise.resolve(); await Promise.resolve();
    assert.equal(plannerSettled, false);
    releasePlanner(true);
    assert.equal(await pendingCleanup, false);
    for (const [first, second, settle] of [
      [bundle.avatar, bundle.avatarForeground, resourceActions.settleAvatar],
      [profile, bundle.profileKnockShare, resourceActions.settleShare]
    ]) {
      let release, settled = false;
      first.settleCleanup = async () => { throw new Error('cleanup failed'); };
      second.settleCleanup = () => new Promise(resolve => { release = resolve; });
      const pending = settle().then(value => { settled = true; return value; });
      await Promise.resolve(); await Promise.resolve();
      assert.equal(settled, false);
      release(true);
      assert.equal(await pending, false);
      first.settleCleanup = clean; second.settleCleanup = clean;
      assert.equal(await settle(), true);
    }
    chat.runState.settlePrevious = async () => false;
    bundle.plannerTest.settleCleanup = clean;
    assert.equal(await resourceActions.settleChat(), false);
    assert.equal(bundle.chatSystemPrompt, created.prompt);
    assert.equal(created.prompt.host, bootstrapContext);
    routing = 'updated'; assert.equal(created.prompt.readRouting(), 'updated\n\n' + buildPhoneGuiRoutingPromptBlock());
    const key = () => 'key', publish = () => {}, log = () => {};
    assert.equal(bundle.createRecommendation(key, publish, log), created.recommendation);
    const [recDeps, recContext, readMemory, recKey, recPublish, recLog] = created.recommendation.args;
    assert.equal(recDeps, dependencies); assert.equal(recContext, bootstrapContext);
    memory = [{ id: 'new' }]; assert.equal(readMemory(), memory);
    assert.equal(recKey, key); assert.equal(recPublish, publish); assert.equal(recLog, log);
    assert.equal(bundle.settingsNavigation, created.SettingsNavigationViewModel);
    assert.equal(bundle.syncProgressTimer, created.SyncProgressTimer);
    assert.equal(bundle.imageEncoder, created.ImageEncoder);
    assert.equal(bundle.shareImageNavigation, created.ShareImageNavigation);
    assert.deepEqual(created.StartupSyncSettingViewModel.args, [data.sourceSync]);
    assert.deepEqual(created.SyncReminderViewModel.args, [data.dataManager]);
    assert.equal(bundle.avatarForeground, created.avatarForeground);
    assert.equal(bundle.plannerTest, created.planner);
    assert.equal(bundle.chatDisplay, created.ChatDisplayViewModel);
    assert.equal(bundle.cloudLog, created.CloudLogViewModel);
    assert.deepEqual(created.PageBootstrap.args, [bootstrapContext]);
    assert.deepEqual(created.PageWindowViewModel.args, [uiContext]);
    assert.deepEqual(created.AiAccess.args, [uiContext]);
    assert.deepEqual(created.ChatAttachmentViewModel.args, [attachmentContext]);
    assert.deepEqual(created.ProfileKnockShare.args, [context]);
    assert.deepEqual(created.MainVoiceViewModel.args, [voiceHost]);
    assert.deepEqual(created.MainPageViewModel.args, [resources]);
    assert.equal(bundle.lifecycle, created.MainPageViewModel);
    const [avatarService, avatarReady, encoder] = created.MainAvatarViewModel.args;
    assert.equal(avatarReady(), false); assert.equal(avatarService(), null); assert.equal(avatarCreations, 0);
    ready = true; assert.equal(avatarReady(), true); assert.ok(avatarService()); assert.equal(avatarCreations, 1);
    assert.equal(encoder, bundle.imageEncoder);
    assert.equal(bundle.mainSettings, created.MainSettings);
    assert.equal(bundle.collectionReminder, created.CollectionReminder);
    assert.match(indexConsentSource, /MainCompositionRoot\.createMainPageBundle\(/);
  }],
  ['COMPOSITION-CHAT-01 shares execution, persistence and current session', async () => {
    const start = compositionSource.indexOf('export class MainChatBundle {');
    const end = compositionSource.indexOf('export class MainPageBundle {', start);
    assert.ok(start >= 0 && end > start, 'chat bundle must be assembled centrally');
    const code = stripTypeScriptTypes('const MainCompositionRoot = globalThis.__chatBundleRoot;\n' +
      compositionSource.slice(start, end), { mode: 'strip' });
    const dependencies = {}, encoder = {}, runState = {}, execution = {}, persistence = {}, chat = {}, preflight = {};
    const sessions = [], received = [];
    const prompt = {}, bindings = { filesDir: () => '/files', initialMode: 'cloud', settings: () => ({}),
      onFlush() {}, onDisplay() {} };
    globalThis.__chatBundleRoot = { createChatSessionViewModel: (dir, mode) => {
      const session = { dir, mode, initialize: () => ({ dir, mode }) }; sessions.push(session); return session;
    }, createChatStream: (flush, display) => {
      assert.equal(flush, bindings.onFlush); assert.equal(display, bindings.onDisplay); return persistence;
    } };
    const model = { createChatExecution: (deps, filesDir) => {
      assert.equal(deps, dependencies); assert.equal(filesDir, bindings.filesDir); return execution;
    }, createChatRunState: () => runState, createMainChatViewModel: (...args) => { received.push(...args); return chat; } };
    const { MainChatBundle } = await import(`data:text/javascript;base64,${Buffer.from(code).toString('base64')}`);
    const bundle = new MainChatBundle(model, dependencies, encoder, prompt, bindings, preflight);
    assert.equal(bundle.runState, runState); assert.equal(bundle.persistence, persistence); assert.equal(bundle.chat, chat);
    assert.equal(received[0], runState); assert.equal(received[1], persistence); assert.equal(received[3], execution);
    assert.equal(received[5], prompt); assert.equal(received[6], encoder); assert.equal(received[7], preflight);
    assert.doesNotMatch(indexConsentSource, /prompt:\s*this\.chatSystemPrompt/);
    assert.equal(bundle.sessions, sessions[0]);
    assert.deepEqual(bundle.initializeSessions('/files', 'local'), { dir: '/files', mode: 'local' });
    assert.equal(bundle.sessions, sessions[1]); assert.equal(received[2](), sessions[1]);
    assert.match(indexConsentSource, /pageBundle\.createChatBundle\(/);
  }],
  ['COMPOSITION-TOOLS-01 data initialization uses the shared registry', () => {
    const dependencies = new TestMainPageDependencies();
    let observed;
    dependencies.initializeDataManager({ initialize: (dir, registry) => { observed = [dir, registry]; } }, '/files');
    assert.equal(observed[0], '/files');
    assert.equal(observed[1], dependencies.chatTools());
  }],
  ['MODEL-BUNDLE-01 all page capabilities share the same model gateway', async () => {
    const gateway = {}, seen = [], root = globalThis.__modelBundleRoot;
    root.createDataBundle = client => { seen.push(client); return {}; };
    root.createChatRunState = client => { seen.push(client); return {}; };
    let shareConfig;
    root.createProfileShareViewModel = (client, _flush, _display, _active, readConfig) => {
      seen.push(client); shareConfig = readConfig(); return {};
    };
    root.createPlannerConnectionTestUseCase = client => { seen.push(client); return {}; };
    root.createChatContextComposer = client => { seen.push(client); return {}; };
    const cloud = { read: () => ({ plannerBaseUrl: 'endpoint', plannerApiKey: 'key', plannerModel: 'model' }),
      plannerReady: () => true, chatReady: () => false, syncModel: () => ({ model: 'sync' }) };
    const bundle = new MainModelBundle(gateway, cloud);
    bundle.createDataBundle({}, () => {});
    bundle.createChatRunState();
    bundle.createProfileShareViewModel(() => {}, () => {}, () => {});
    bundle.createPlannerConnectionTest({});
    bundle.createChatContextComposer({}, 'operation', {}, {}, () => false);
    bundle.createAgentWorkspace({ createAgentWorkspace(_files, client) { seen.push(client); return {}; } },
      '/files', () => ({}), () => true, {});
    assert.equal(bundle.model, gateway);
    assert.equal(bundle.plannerReady(), true);
    assert.equal(bundle.chatReady(), false);
    assert.deepEqual(shareConfig, { baseUrl: 'endpoint', apiKey: 'key', model: 'model' });
    assert.equal(seen.length, 6);
    assert.ok(seen.every(client => client === gateway));
  }],
  ['SHARE-STREAM-PORT-01 injected persistence receives only the active share', async () => {
    const events = [];
    const persistence = { reset() { events.push(['reset']); }, schedule(...args) { events.push(['schedule', ...args]); },
      finish(...args) { events.push(['finish', ...args]); }, dispose() { events.push(['dispose']); } };
    const stream = new ProfileShareStreamService(persistence);
    stream.begin('session', 'message');
    stream.schedule('stale', 'message', 'ignored');
    stream.schedule('session', 'message', 'current');
    stream.finish('session', 'message', 'complete');
    stream.dispose();
    assert.deepEqual(events.filter(event => event[0] === 'schedule'), [['schedule', 'session', 'message', 'current', []]]);
    assert.deepEqual(events.filter(event => event[0] === 'finish'), [['finish', 'session', 'message', 'complete', []]]);
    assert.equal(events.at(-1)[0], 'dispose');
  }],
  ['SHARE-VM-12 disposed during completion cannot publish a late result', async () => {
    const logs = [];
    let vm, started = false;
    const analysis = { cancel() {}, async analyze() { return 'report'; } };
    const stream = { begin() {}, finish() {}, cancel() {}, dispose() {} };
    vm = new ProfileShareViewModel(analysis, stream, active => {
      if (active) started = true;
      else if (started) { started = false; vm.dispose(); }
    }, null, () => ({}), { nextId: () => 'id' }, { nowMs: () => 0 });
    await vm.receive({ source: 'Inbox', sourceUri: '', profileText: 'remote' }, {
      openChat() {}, createSession: () => 's', append() {}, plannerReady: () => true,
      update() {}, localProfile: () => 'local', log: value => logs.push(value)
    });
    assert.deepEqual(logs, []);
  }],
  ['SHARE-VM-11 reentrant cancellation cannot start or displace receive work', async () => {
    const event = { source: 'Inbox', sourceUri: '', profileText: 'remote' };
    const calls = [];
    let vm, nested, reenter = true;
    const actions = label => ({ openChat() { calls.push(label); }, createSession: () => '',
      append() {}, plannerReady: () => false,
      update() {}, localProfile: () => '', log() {} });
    const analysis = { cancel() { if (reenter) nested = vm.receive(event, actions('during-cancel')); } };
    const stream = { cancel() {}, dispose() {} };
    vm = new ProfileShareViewModel(analysis, stream, active => {
      if (!active && reenter) { reenter = false; nested = vm.receive(event, actions('new')); }
    }, null, null, { nextId: () => 'id' }, { nowMs: () => 0 });
    await vm.receive(event, actions('old'));
    await nested;
    assert.deepEqual(calls, ['new']);
  }],
  ['SHARE-VM-10 disposed or invalidated receive cannot create or continue a conversation', async () => {
    const event = { source: 'Inbox', sourceUri: '', profileText: 'remote' };
    const calls = [];
    const makeVm = () => new ProfileShareViewModel({ cancel() {} }, { cancel() {}, dispose() {} }, () => {},
      null, null, { nextId: () => { calls.push('id'); return 'id'; } }, { nowMs: () => 0 });
    let vm = makeVm();
    const actions = { openChat() { calls.push('open'); }, createSession() { calls.push('session'); return 's'; },
      append(_session, message) { calls.push(message.role); vm.dispose(); }, plannerReady() { calls.push('planner'); return true; },
      update() {}, localProfile: () => '', log() {} };
    vm.dispose();
    await vm.receive(event, actions);
    assert.deepEqual(calls, []);
    vm = makeVm();
    await vm.receive(event, actions);
    assert.deepEqual(calls, ['open', 'session', 'id', 'system']);
    calls.length = 0;
    vm = makeVm();
    actions.openChat = () => { calls.push('open'); vm.dispose(); };
    await vm.receive(event, actions);
    assert.deepEqual(calls, ['open']);
  }],
  ['SHARE-VM-14 cancellation during stream begin never publishes active', async () => {
    let vm, analyses = 0;
    const active = [];
    const analysis = { cancel() {}, analyze: async () => { analyses++; return 'report'; } };
    const stream = { begin() { vm.cancel(); }, cancel() {}, dispose() {} };
    vm = new ProfileShareViewModel(analysis, stream, value => active.push(value));
    const result = await vm.run('session', 'message', () => ({ localProfile: '', remoteProfile: '', config: {} }));
    assert.equal(result.status, 'cancelled');
    assert.equal(analyses, 0);
    assert.deepEqual(active, [false]);
  }],
  ['SHARE-VM-13 cancellation while reading local profile skips configuration and analysis', async () => {
    let vm, configs = 0, analyses = 0;
    vm = new ProfileShareViewModel({ cancel() {}, analyze: async () => { analyses++; return ''; } },
      { begin() {}, cancel() {}, dispose() {} }, () => {}, null, () => { configs++; return {}; },
      { nextId: () => 'id' }, { nowMs: () => 0 });
    await vm.receive({ source: 'Inbox', sourceUri: '', profileText: 'remote' }, {
      openChat() {}, createSession: () => 's', append() {}, plannerReady: () => true, update() {},
      localProfile: () => { vm.cancel(); return 'local'; }, log() {} });
    assert.equal(configs, 0);
    assert.equal(analyses, 0);
  }],
  ['SHARE-VM-09 receive reads analysis configuration inside the model', async () => {
    let request;
    const analysis = { cancel() {}, analyze: async (local, remote, config) => {
      request = [local, remote, config]; return 'report';
    } };
    const stream = { begin() {}, finish() {}, cancel() {}, dispose() {} };
    const vm = new ProfileShareViewModel(analysis, stream, () => {}, null, () => ({ apiKey: 'key' }),
      { nextId: () => 'id' }, { nowMs: () => 0 });
    await vm.receive({ source: 'Inbox', sourceUri: '', profileText: 'remote' }, {
      openChat() {}, createSession: () => 's', append() {},
      plannerReady: () => true, update() {}, localProfile: () => 'local', log() {} });
    assert.deepEqual(request, ['local', 'remote', { apiKey: 'key' }]);
  }],
  ['SHARE-VM-08 receive handles missing planner without starting analysis', async () => {
    const calls = [];
    const vm = new ProfileShareViewModel({ cancel() { calls.push('cancel'); } },
      { cancel() {}, dispose() {} }, () => {}, null, null, { nextId: () => 'id' }, { nowMs: () => 0 });
    await vm.receive({ source: 'Inbox', sourceUri: '', profileText: 'remote' }, {
      openChat() { calls.push('open'); }, createSession() { calls.push('session'); return 's'; },
      append(session, message) { calls.push([session, message.role]); }, plannerReady() { return false; },
      update(session, id, content) { calls.push([session, id, content]); },
      localProfile() { throw new Error('unexpected analysis'); }, log() {} });
    assert.deepEqual(calls.slice(0, 6), ['cancel', 'open', 'session', ['s', 'system'], ['s', 'user'], ['s', 'assistant']]);
    assert.equal(calls[6][1], 'profile-report-id');
    assert.match(calls[6][2], /尚未配置/);
  }],
  ['SHARE-VM-07 writes ordered conversation messages and returns report id', () => {
    const vm = new ProfileShareViewModel({}, {}, () => {});
    const messages = [];
    const draft = vm.conversationDraft('Inbox', '', 0);
    const id = vm.writeConversation(draft, prefix => prefix + '-' + messages.length, () => 12,
      message => messages.push(message));
    assert.equal(id, 'profile-report-2');
    assert.deepEqual(messages.map(message => [message.role, message.kind]),
      [['system', 'context_notice'], ['user', 'chat'], ['assistant', 'chat']]);
    assert.equal(messages[2].content, draft.pending);
  }],
  ['SHARE-VM-06 cleanup waits for cancelled analysis completion', async () => {
    let finish;
    const analysis = { cancel() {}, settleCleanup: async () => true,
      analyze: () => new Promise(resolve => { finish = resolve; }) };
    const stream = { begin() {}, schedule() {}, finish() {}, cancel() {}, dispose() {} };
    const vm = new ProfileShareViewModel(analysis, stream, () => {});
    const work = vm.run('session', 'message', () => ({ localProfile: '', remoteProfile: '', config: {} }));
    vm.cancel();
    let settled = false;
    const cleanup = vm.settleCleanup().then(value => { settled = true; return value; });
    await Promise.resolve();
    assert.equal(settled, false);
    finish('late');
    assert.equal((await work).status, 'cancelled');
    assert.equal(await cleanup, true);
  }],
  ['SHARE-VM-05 received profile creates a stable conversation draft', async () => {
    const vm = new ProfileShareViewModel({ cancel() {} }, { cancel() {}, dispose() {} }, () => {});
    const now = new Date(2025, 0, 2, 3, 4).getTime();
    const knock = vm.conversationDraft('dataReceive', '/image', now);
    assert.equal(knock.title, '一碰同频报告 01-02 03:04');
    assert.match(knock.notice, /\/image/);
    assert.equal(vm.conversationDraft('other', '', now).title, '分享同频报告 01-02 03:04');
    assert.doesNotMatch(vm.conversationDraft('other', '', now).notice, /文件：/);
  }],
  ['SHARE-VM-04 snapshot port receives current input and returns its envelope', async () => {
    let received;
    const envelope = { profileText: 'profile' };
    const vm = new ProfileShareViewModel({ cancel() {} }, { cancel() {}, dispose() {} }, () => {},
      { buildEnvelope(input) { received = input; return envelope; } });
    const input = { activeSessionId: 'session', activeMessages: [] };
    assert.equal(vm.buildEnvelope(input), envelope);
    assert.equal(received, input);
  }],
  ['SHARE-VM-01 cancellation blocks stale deltas and keeps later run isolated', async () => {
    let pending = [], events = [];
    const analysis = { cancel() { events.push('cancel-analysis'); }, analyze(_local, _remote, _config, delta) {
      return new Promise((resolve, reject) => pending.push({ delta, resolve, reject }));
    } };
    const stream = { begin(s, m) { events.push(['begin', s, m]); }, schedule(s, m, text) { events.push(['delta', s, m, text]); },
      finish(s, m, text) { events.push(['finish', s, m, text]); }, cancel() { events.push('cancel-stream'); }, dispose() {} };
    const vm = new ProfileShareViewModel(analysis, stream, active => events.push(['active', active]));
    const input = () => ({ localProfile: 'local', remoteProfile: 'remote', config: {} });
    const first = vm.run('one', 'm1', input);
    pending[0].delta('partial');
    vm.cancel();
    const second = vm.run('two', 'm2', input);
    pending[0].delta('late'); pending[0].resolve('old');
    assert.equal((await first).status, 'cancelled');
    pending[1].delta('new'); pending[1].resolve('fallback');
    assert.equal((await second).status, 'completed');
    assert.deepEqual(events.filter(value => Array.isArray(value) && value[0] === 'finish'), [['finish', 'two', 'm2', 'new']]);
    assert.equal(events.some(value => Array.isArray(value) && value.includes('late')), false);
  }],
  ['SHARE-VM-02 failure retains streamed content and clears active state', async () => {
    let active = [], finished = [];
    const analysis = { cancel() {}, async analyze(_local, _remote, _config, delta) { delta('partial'); throw new Error('offline'); } };
    const stream = { begin() {}, schedule() {}, finish(s, m, text) { finished.push({ s, m, text }); }, cancel() {}, dispose() {} };
    const vm = new ProfileShareViewModel(analysis, stream, value => active.push(value));
    const result = await vm.run('one', 'message', () => ({ localProfile: '', remoteProfile: '', config: {} }));
    assert.equal(result.status, 'failed');
    assert.equal(result.error, 'offline');
    assert.deepEqual(active, [true, false]);
    assert.equal(finished[0].text, 'partial\n\n[错误] 同频报告生成失败：offline');
  }],
  ['SHARE-VM-03 overlapping and reentrant runs cannot displace the active run', async () => {
    let pending = [], second, starts = 0;
    const analysis = { cancel() {}, analyze() { starts++; return new Promise(resolve => pending.push(resolve)); } };
    const stream = { begin() {}, schedule() {}, finish() {}, cancel() {}, dispose() {} };
    const input = () => ({ localProfile: '', remoteProfile: '', config: {} });
    let vm;
    vm = new ProfileShareViewModel(analysis, stream, active => {
      if (!active && second === undefined) second = vm.run('two', 'm2', input);
    });
    const first = vm.run('one', 'm1', input);
    assert.equal((await vm.run('overlap', 'm0', input)).status, 'cancelled');
    assert.equal(starts, 1);
    pending[0]('first');
    assert.equal((await first).status, 'completed');
    assert.equal(starts, 2);
    assert.equal((await vm.run('third', 'm3', input)).status, 'cancelled');
    pending[1]('second');
    assert.equal((await second).status, 'completed');
  }],
  ['SYNC-CALENDAR-05 readiness preserves cache on errors or invalidation and records confirmed denial', async () => {
    let active = true, release;
    globalThis.__calendarReadinessTest = { settings: { enabled: true }, saved: [],
      check: async () => { throw new Error('provider unavailable'); } };
    const run = () => TestCalendarReadiness.canAutoRefresh({ filesDir: '/data' }, () => active);
    assert.equal(await run(), false);
    assert.equal(globalThis.__calendarReadinessTest.saved.length, 0);
    globalThis.__calendarReadinessTest.check = () => new Promise(resolve => { release = resolve; });
    const pending = run();
    active = false; release(0);
    assert.equal(await pending, false);
    assert.equal(globalThis.__calendarReadinessTest.saved.length, 0);
    active = true;
    globalThis.__calendarReadinessTest.check = async () => 0;
    assert.equal(await run(), false);
    assert.equal(globalThis.__calendarReadinessTest.saved.length, 1);
    assert.equal(globalThis.__calendarReadinessTest.saved[0].available, false);
  }],
  ['SYNC-CALENDAR-06 shared readiness query respects each caller lifetime', async () => {
    let release, calls = 0, firstActive = true;
    globalThis.__readinessSharedTest = { saved: [], check: () => { calls++; return new Promise(resolve => { release = resolve; }); } };
    const first = TestSharedReadiness.canAutoRefresh({ filesDir: '/data', applicationInfo: { accessTokenId: 1 } }, () => firstActive);
    const second = TestSharedReadiness.canAutoRefresh({ filesDir: '/data', applicationInfo: { accessTokenId: 1 } }, () => true);
    firstActive = false; release(0);
    assert.deepEqual(await Promise.all([first, second]), [false, false]);
    assert.equal(calls, 1);
    assert.equal(globalThis.__readinessSharedTest.saved.length, 1);
  }],
  ['SYNC-CALENDAR-01 cancellation after provider query preserves prior snapshot', async () => {
    let active = true, release;
    globalThis.__calendarReadTest = { saves: 0, query: () => new Promise(resolve => { release = resolve; }) };
    const pending = TestCalendarRead.read({ filesDir: '/data', applicationInfo: { accessTokenId: 1 } }, {}, undefined, () => active);
    await Promise.resolve();
    active = false;
    release([]);
    await assert.rejects(pending, /cancelled/);
    assert.equal(globalThis.__calendarReadTest.saves, 0);
  }],
  ['SYNC-CALENDAR-07 progress cancellation prevents calendar provider queries', async () => {
    let active = true, queries = 0;
    globalThis.__calendarReadTest = { saves: 0, query: () => { queries++; return Promise.resolve([]); } };
    await assert.rejects(TestCalendarRead.read({ filesDir: '/data', applicationInfo: { accessTokenId: 1 } }, {},
      () => { active = false; }, () => active), /cancelled/);
    assert.equal(queries, 0);
    assert.equal(globalThis.__calendarReadTest.saves, 0);
    active = true;
    const calendar = { getEvents: () => { queries++; return Promise.resolve([]); } };
    await assert.rejects(TestCalendarRecheck.recheckMissing(calendar, { id: 'one' }, {}, {}, {}, [1],
      { missingDefinitions: 0 }, {}, () => { active = false; }, 0, 1, () => active), /cancelled/);
    assert.equal(queries, 0);
  }],
  ['SYNC-CALENDAR-04 permission check uses tracked deadline and rejects stale permission results', async () => {
    let active = true, release, queries = 0, phases = [];
    globalThis.__calendarReadTest = { saves: 0, permission: () => new Promise(resolve => { release = resolve; }),
      query: () => { queries++; return Promise.resolve([]); } };
    const scope = {};
    globalThis.__calendarReadTest.onDeadline = (actualScope, phase) => { assert.equal(actualScope, scope); phases.push(phase); };
    const pending = TestCalendarRead.read({ filesDir: '/data', applicationInfo: { accessTokenId: 1 } }, scope, undefined, () => active);
    active = false;
    release(1);
    await assert.rejects(pending, /cancelled/);
    assert.deepEqual(phases, ['permission']);
    assert.equal(queries, 0);
    assert.equal(globalThis.__calendarReadTest.saves, 0);
  }],
  ['SYNC-CALENDAR-02 timed-out provider keeps the operation busy until it settles', async () => {
    let release, settled = false;
    globalThis.__calendarDrainTest = { provider: new Promise(resolve => { release = resolve; }) };
    const pending = TestCalendarRefresh.refresh({});
    pending.catch(() => { settled = true; });
    await Promise.resolve(); await Promise.resolve();
    assert.equal(settled, false);
    await assert.rejects(TestCalendarRefresh.refresh({}), /日历正在同步/);
    release();
    await assert.rejects(pending, /timeout/);
    assert.equal(TestCalendarRefresh.running, null);
  }],
  ['SYNC-CALENDAR-03 timeout reports pending provider without leaking data', async () => {
    let release, alerts = [];
    globalThis.__calendarTimeoutTest = {};
    const provider = new Promise(resolve => { release = resolve; });
    const scope = new TestCalendarScope('calendar-1', { resourceLeak(id, trace, count, report) {
      alerts.push({ id, trace, count, report });
    } });
    const pending = testCalendarDeadline(scope, provider, 'private calendar', 999);
    globalThis.__calendarTimeoutTest.timer();
    await assert.rejects(pending, /超时/);
    assert.equal(alerts.length, 1);
    assert.equal(alerts[0].id, 'calendar-1');
    assert.equal(alerts[0].count, 1);
    assert.equal(alerts[0].report.failureDetails[0].kind, 'provider');
    assert.doesNotMatch(JSON.stringify(alerts), /private calendar|999/);
    release();
    await scope.drain();
    scope.reportTimeout();
    assert.equal(alerts.length, 1);
  }],
  ['SYNC-CONSOLIDATION-01 invalidated model result cannot write group state or markdown', async () => {
    let active = true, release, writes = 0;
    const service = new ConsolidationTest({ paths: { outputStatePath: () => '/state', outputMarkdownPath: () => '/markdown' },
      storage: { writeJsonAtomic() { writes++; }, writeTextAtomic() { writes++; } },
      modelClient: { splitEntriesIntoFacts: () => new Promise(resolve => { release = resolve; }) } });
    const pending = service.consolidateGroup({ month: '2026-01', fileName: 'a', entries: [{ source_ref: '1' }] },
      {}, 5, undefined, 12, 55, () => active);
    active = false;
    release({ '1': [] });
    await assert.rejects(pending, /cancelled/);
    assert.equal(writes, 0);
  }],
  ['SYNC-CHAT-01 cancelled model result cannot commit receipts or acknowledge changes', async () => {
    let active = true, release, writes = 0;
    globalThis.__chatSyncTest = { ready: 0, acknowledged: 0, exports: 0 };
    const sync = new TestChatMemorySync({ filesDir: '/data', dailyLogRoot: '/logs' },
      { writeJsonAtomic() { writes++; } }, { extractChatMemory: () => new Promise(resolve => { release = resolve; }) });
    const pending = sync.sync({}, undefined, 0, false, () => active);
    active = false;
    release([{ source_ref: 'one', facts: [] }]);
    await assert.rejects(pending, /cancelled/);
    assert.equal(writes, 0);
    assert.equal(globalThis.__chatSyncTest.ready, 0);
    assert.equal(globalThis.__chatSyncTest.acknowledged, 0);
  }],
  ['SYNC-PUBLISH-01 invalidated grouping and recommendation results do not persist', async () => {
    let active = true, releaseGroup, releaseRecommendation, writes = 0;
    const paths = { ensureBaseDirs() {}, collectionGroupsPath: () => '/groups', homeRecommendationsPath: () => '/home' };
    const storage = { writeJsonAtomic() { writes++; } };
    globalThis.__groupingTest = { build: () => new Promise(resolve => { releaseGroup = resolve; }) };
    const grouping = new GroupingTest({ paths, storage, indexService: { query: () => ({ events: ['event'] }) } });
    const groupPending = grouping.buildAll({}, undefined, false, () => active);
    active = false;
    releaseGroup([]);
    await assert.rejects(groupPending, /cancelled/);
    assert.equal(writes, 0);
    active = true;
    globalThis.__recommendationsTest = { build: () => new Promise(resolve => { releaseRecommendation = resolve; }) };
    const recommendations = new RecommendationsTest({ paths, storage });
    const recommendationPending = recommendations.build({}, undefined, false, () => active);
    active = false;
    releaseRecommendation([]);
    await assert.rejects(recommendationPending, /cancelled/);
    assert.equal(writes, 0);
  }],
  ['SYNC-INDEX-01 invalidation before publication discards prepared index batch', async () => {
    let active = true, release;
    globalThis.__indexBuildTest = { commits: 0, build: () => new Promise(resolve => { release = resolve; }) };
    const index = new TestIndexBuild({ indexesRoot: '/indexes' }, {}, {});
    const pending = index.build({}, undefined, undefined, () => active);
    active = false;
    release({});
    await assert.rejects(pending, /cancelled/);
    assert.equal(globalThis.__indexBuildTest.commits, 0);
    assert.equal(index.syncEvents, null);
  }],
  ['SYNC-MODEL-01 cancellation aborts only its request group and prevents late callbacks and retries', async () => {
    globalThis.__pipelineLogTest = { logs: [] };
    let rejectRequest, callback, operationId, calls = 0, cancelled = [], finished = [];
    const client = { chatCompletionStream(options, callbacks) { calls++; operationId = options.operationId; callback = callbacks;
      return new Promise((_resolve, reject) => { rejectRequest = reject; }); },
      cancelOperation(id) { cancelled.push(id); rejectRequest(new Error('request cancelled')); },
      finishOperation(id) { finished.push(id); return true; } };
    const pipeline = new PipelineCallTest(client);
    pipeline.startSyncScope('sync-1');
    const pending = pipeline.callJson({ baseUrl: 'https://example.test', apiKey: 'key' }, 'enrich.batch', 's', 'u',
      undefined, undefined, undefined, '', () => { throw new Error('late checkpoint'); });
    assert.equal(operationId, 'sync-1');
    pipeline.cancelSyncScope('other');
    assert.deepEqual(cancelled, []);
    pipeline.cancelSyncScope('sync-1');
    assert.throws(() => callback.onDataProgress({ contentDelta: '{}' }), /cancelled/);
    await assert.rejects(pending, /cancelled/);
    await assert.rejects(pipeline.callJson({ baseUrl: '', apiKey: '' }, 'split.batch', 's', 'u'), /cancelled/);
    assert.equal(calls, 1);
    assert.deepEqual(cancelled, ['sync-1']);
    assert.equal(pipeline.finishSyncScope('sync-1'), true);
    assert.deepEqual(finished, ['sync-1']);
  }],
  ['MODEL-STREAM-01 scripted stream isolates observers and propagates critical callback failure', async () => {
    const script = new ScriptedModelPort([{ content: 'abcd', toolCalls: [] }], { streamChunkSize: 2 });
    const phases = [], deltas = [];
    const result = await script.chatCompletionStream({}, { onContentDelta() { throw new Error('observer'); },
      onProgress(value) { phases.push(value.phase); throw new Error('observer'); },
      onDataProgress(value) { deltas.push(value.contentDelta); } });
    assert.equal(result.content, 'abcd');
    assert.deepEqual(phases, ['waiting', 'receiving', 'receiving', 'completed']);
    assert.deepEqual(deltas, ['ab', 'cd']);
    const failing = new ScriptedModelPort([{ content: 'abcd', toolCalls: [] }], { streamChunkSize: 2 });
    let calls = 0;
    await assert.rejects(failing.chatCompletionStream({}, { onDataProgress() { calls++; throw new Error('checkpoint'); } }), /checkpoint/);
    assert.equal(calls, 1);
  }],
  ['SYNC-STREAM-02 actual transport rejects critical callbacks for SSE and buffered responses', async () => {
    for (const body of ['data:payload\n', 'buffered payload']) {
      let handlers = {}, destroys = 0;
      const request = { on(name, callback) { handlers[name] = callback; }, off() {},
        destroy() { destroys++; }, requestInStream() { return Promise.resolve(200); } };
      globalThis.__streamTransportTest = { request };
      const transport = new TestCloudTransport();
      const pending = transport.chatCompletionStream({ baseUrl: 'https://example.test', apiKey: '', messages: [],
        logResponseContent: false }, { onProgress() { throw new Error('observer failure'); },
        onDataProgress() { throw new Error('checkpoint failure'); } });
      await Promise.resolve();
      handlers.dataReceive(new TextEncoder().encode(body).buffer);
      if (body.startsWith('buffered')) handlers.dataEnd();
      await assert.rejects(pending, /checkpoint failure/);
      assert.ok(destroys >= 1);
    }
  }],
  ['MODEL-HTTP-ERROR-01 error response body is read after HTTP status before reporting failure', async () => {
    for (const bodyFirst of [true, false]) {
      const handlers = {}; let resolveStatus;
      const request = { on(name, cb) { handlers[name] = cb; }, off() {}, destroy() {},
        requestInStream() { return new Promise(resolve => { resolveStatus = resolve; }); } };
      globalThis.__streamTransportTest = { request };
      const pending = new TestCloudTransport().chatCompletionStream({ baseUrl: 'https://example.test', apiKey: '',
        messages: [], logResponseContent: false }, {});
      const rejected = assert.rejects(pending, /Cloud HTTP 400: only one image is supported/);
      if (!bodyFirst) { resolveStatus(400); await Promise.resolve(); }
      handlers.dataReceive(new TextEncoder().encode('{"error":{"message":"only one image is supported"}}').buffer);
      handlers.dataEnd();
      if (bodyFirst) resolveStatus(400);
      await rejected;
    }
  }],
  ['SYNC-STREAM-03 ordinary observer failure does not fail buffered transport', async () => {
    const handlers = {};
    const request = { on(name, callback) { handlers[name] = callback; }, off() {}, destroy() {},
      requestInStream() { return Promise.resolve(200); } };
    globalThis.__streamTransportTest = { request };
    const pending = new TestCloudTransport().chatCompletionStream({ baseUrl: 'https://example.test', apiKey: '',
      messages: [], logResponseContent: false }, { onProgress() { throw new Error('observer failure'); } });
    await Promise.resolve();
    handlers.dataReceive(new TextEncoder().encode('buffered payload').buffer);
    handlers.dataEnd();
    assert.equal((await pending).content, 'buffered payload');
  }],
  ['SYNC-STREAM-01 checkpoint failure interrupts model stream without retries', async () => {
    globalThis.__pipelineLogTest = { logs: [] };
    let calls = 0;
    const pipeline = new PipelineCallTest({ async chatCompletionStream(_options, callbacks) {
      calls++;
      callbacks.onDataProgress({ contentDelta: '{"event_id":"1"}' });
      return { content: '{}', finishReason: 'stop' };
    } });
    await assert.rejects(pipeline.callJson({ baseUrl: 'https://example.test', apiKey: 'key' },
      'enrich.batch', 's', 'u', undefined, undefined, undefined, '', () => {
        throw new Error('保存事件检查点失败：private detail');
      }), error => error.message === '保存事件检查点失败');
    assert.equal(calls, 1);
    assert.doesNotMatch(globalThis.__pipelineLogTest.logs.join('\n'), /private detail/);
  }],
  ['SYNC-STAGE-02 setup and cleanup failures close each initialized scope and preserve the lock on leak', async () => {
    let closed = [], failStart = true, failClose = false, recorded = 0, alerts = [];
    const facade = new SourceRefreshTest({ paths: { indexesRoot: '/index' },
      storage: { beginReadSession() {}, endReadSession() { closed.push('storage'); return 0; } },
      indexService: { beginSyncRead() { if (failStart) throw new Error('start failed'); },
        endSyncRead() { closed.push('index'); if (failClose) throw new Error('close failed'); },
        selectedSourcesNeedRefresh: () => false },
      modelClient: { resetSyncMetrics() {}, reportSyncMetrics() {}, startSyncScope() {}, finishSyncScope() { return true; } }, recordSuccessfulMemoryCheck() { recorded++; },
      resourceAlerts: { resourceLeak(id, trace, count, report) { alerts.push({ id, trace, count, report }); } } });
    await assert.rejects(facade.refreshSourceMemory({}, false, true), /start failed/);
    assert.deepEqual(closed, ['index', 'storage']);
    assert.equal(facade.syncRunning, false);
    closed = []; failStart = false; failClose = true;
    await assert.rejects(facade.refreshSourceMemory({}, false, true), /资源清理失败/);
    assert.deepEqual(closed, ['index', 'storage']);
    assert.equal(facade.syncRunning, true);
    assert.equal(recorded, 0);
    assert.equal(alerts.length, 1);
    assert.equal(alerts[0].id, alerts[0].trace);
    assert.equal(alerts[0].count, 1);
    assert.equal(alerts[0].report.failures, 1);
    assert.doesNotMatch(JSON.stringify(alerts), /close failed/);
    await assert.rejects(facade.refreshSourceMemory({}, false, true), /正在同步/);
  }],
  ['SYNC-MODEL-02 undrained request group retains sync lock and reports network resource', async () => {
    let closed = 0, saved = 0, alert;
    const facade = new SourceRefreshTest({ paths: { indexesRoot: '/index' },
      storage: { beginReadSession() {}, endReadSession() { closed++; return 0; } },
      indexService: { beginSyncRead() {}, endSyncRead() { closed++; }, selectedSourcesNeedRefresh: () => false },
      modelClient: { resetSyncMetrics() {}, reportSyncMetrics() {}, startSyncScope() {}, finishSyncScope() { return false; } },
      recordSuccessfulMemoryCheck() { saved++; },
      resourceAlerts: { resourceLeak(_id, _trace, _count, report) { alert = report; } } });
    await assert.rejects(facade.refreshSourceMemory({}, false, true), /资源清理失败/);
    assert.equal(closed, 2);
    assert.equal(saved, 0);
    assert.equal(facade.syncRunning, true);
    assert.equal(alert.failureDetails[0].kind, 'network');
  }],
  ['SYNC-STAGE-01 invalidation after index work prevents success record and releases lock', async () => {
    let active = true, release, saved = 0, closed = 0;
    const facade = new SourceRefreshTest({ paths: { indexesRoot: '/index' },
      storage: { beginReadSession() {}, endReadSession() { closed++; } },
      indexService: { beginSyncRead() {}, endSyncRead() { closed++; }, selectedSourcesNeedRefresh: () => true,
        build: () => new Promise(resolve => { release = resolve; }) },
      modelClient: { resetSyncMetrics() {}, reportSyncMetrics() {}, startSyncScope() {}, finishSyncScope() { return true; } }, recordSuccessfulMemoryCheck() { saved++; } });
    const pending = facade.refreshSourceMemory({}, false, true, () => {}, () => active);
    assert.equal(facade.syncRunning, true);
    active = false;
    release();
    await assert.rejects(pending, /cancelled/);
    assert.equal(saved, 0);
    assert.equal(closed, 2);
    assert.equal(facade.syncRunning, false);
  }],
  ['SYNC-MANUAL-01 orchestrates login, no-data, refresh and invalidation', async () => {
    let active = true, login = false, hasData = false, recorded = 0, refreshes = 0, sourceError = '';
    const sources = { run: async () => ({ calendarEnabled: true, mailEnabled: false,
      calendarError: sourceError, mailError: '' }) };
    const memory = { hasDataToSync: () => hasData, recordSuccessfulMemoryCheck: () => { recorded++; },
      run: async () => { refreshes++; return { message: 'done' }; } };
    const useCase = new ManualMemorySyncUseCase(sources, memory, { sourceError: (calendar, mail) => calendar || mail });
    const callbacks = { canContinue: () => active, config: () => ({}), onStage: () => {}, onMessage: () => {},
      onProgress: () => {}, onSourcesRead: () => {}, ensureLogin: () => login };
    const run = (fullCheck = false) => useCase.run('/data', true, false, fullCheck, callbacks);
    assert.equal((await run()).status, 'login_required');
    login = true;
    sourceError = 'calendar failure';
    assert.equal((await run()).status, 'no_data');
    assert.equal(recorded, 0);
    sourceError = '';
    assert.equal((await run()).status, 'no_data');
    assert.equal(recorded, 1);
    assert.equal((await run(true)).status, 'refreshed');
    assert.equal(refreshes, 1);
    callbacks.onSourcesRead = () => { active = false; };
    await assert.rejects(run(true), /cancelled/);
    assert.equal(refreshes, 1);
  }],
  ['SYNC-MANUAL-02 metrics follow each operation and cannot alter its outcome', async () => {
    let active = true, metricsEvents = [];
    const sources = { async run(_dir, _config, _read, _collection, onStage) {
      onStage('calendar'); return { calendarEnabled: true, mailEnabled: false, calendarError: '', mailError: '' };
    } };
    const memory = { hasDataToSync: () => true, recordSuccessfulMemoryCheck() {}, async run() { return { message: 'ok' }; } };
    const factory = { create: () => ({ mark(stage) { metricsEvents.push(stage); }, finish(success) { metricsEvents.push(success); } }) };
    const useCase = new ManualMemorySyncUseCase(sources, memory, { sourceError: () => '' }, factory);
    const callbacks = { canContinue: () => active, config: () => ({}), onStage() {}, onMessage() {}, onProgress() {},
      onSourcesRead() {}, ensureLogin: () => true };
    assert.equal((await useCase.run('/data', true, false, false, callbacks)).status, 'refreshed');
    assert.deepEqual(metricsEvents, ['calendar', '个人记忆', true]);
    metricsEvents = [];
    callbacks.onSourcesRead = () => { active = false; };
    await assert.rejects(useCase.run('/data', true, false, false, callbacks), /cancelled/);
    assert.deepEqual(metricsEvents, ['calendar', false]);
    active = true; callbacks.onSourcesRead = () => {};
    const broken = new ManualMemorySyncUseCase(sources, memory, { sourceError: () => '' },
      { create: () => ({ mark() { throw new Error('metrics'); }, finish() { throw new Error('metrics'); } }) });
    assert.equal((await broken.run('/data', true, false, false, callbacks)).status, 'refreshed');
  }],
  ['SEC-PIPELINE-01 malformed model output and validation errors stay out of diagnostics', async () => {
    const secret = 'sensitive-test-value';
    globalThis.__pipelineLogTest = { logs: [] };
    let requests = 0;
    const pipeline = new PipelineCallTest({ async chatCompletionStream(options) {
      requests++;
      assert.equal(options.logResponseContent, false);
      return { content: JSON.stringify({ value: secret }), finishReason: 'stop' };
    } });
    await assert.rejects(pipeline.callJson({ baseUrl: 'https://example.test/' + secret, apiKey: secret },
      'split.batch', 'system', 'user', () => { throw new Error(secret); }), error => {
      assert.doesNotMatch(error.message, new RegExp(secret));
      return true;
    });
    assert.equal(requests, 3);
    assert.doesNotMatch(globalThis.__pipelineLogTest.logs.join('\n'), new RegExp(secret));
  }],
  ['SEC-PIPELINE-02 transport errors are sanitized while status and timeout remain actionable', async () => {
    globalThis.__pipelineLogTest = { logs: [] };
    let failure = 'transport sensitive-test-value';
    const pipeline = new PipelineCallTest({ async chatCompletionStream() { throw new Error(failure); } });
    const run = () => pipeline.callJson({ baseUrl: 'https://example.test', apiKey: 'key' }, 'split.batch', 's', 'u');
    await assert.rejects(run(), error => !error.message.includes('sensitive-test-value'));
    failure = 'Cloud HTTP 429';
    await assert.rejects(run(), /Cloud HTTP 429/);
    failure = 'network timed out sensitive-test-value';
    await assert.rejects(run(), error => /超时/.test(error.message) && !error.message.includes('sensitive-test-value'));
    assert.doesNotMatch(globalThis.__pipelineLogTest.logs.join('\n'), /sensitive-test-value/);
  }],
  ['SYNC-MEMORY-01 records outcomes and suppresses invalidated progress and results', async () => {
    let active = true, release, progress, calls = [];
    const scheduler = { markAttempted: () => calls.push('attempted'), markSynced: () => calls.push('synced'),
      markFailed: () => calls.push('failed') };
    const data = { refresh: (_config, callback) => { progress = callback; return new Promise((resolve, reject) => { release = { resolve, reject }; }); } };
    const useCase = new MemoryRefreshUseCase(data, { startupScheduler: () => scheduler });
    const run = () => useCase.run('/data', {}, false, () => calls.push('progress'), () => active);
    let success = run();
    progress({});
    release.resolve({ message: 'done' });
    assert.equal((await success).message, 'done');
    assert.deepEqual(calls, ['attempted', 'progress', 'synced']);
    calls = [];
    let failed = run();
    release.reject(new Error('failure'));
    await assert.rejects(failed, /failure/);
    assert.deepEqual(calls, ['attempted', 'failed']);
    calls = [];
    let cancelled = run();
    active = false;
    progress({});
    release.resolve({ message: 'late' });
    await assert.rejects(cancelled, /cancelled/);
    assert.deepEqual(calls, ['attempted']);
  }],
  ['SYNC-SOURCE-08 cached calendar errors survive skipped reads and cancelled work cannot record success', async () => {
    let cachedError = 'calendar unavailable', recorded = 0, active = true, release;
    const sources = {
      sourceConfiguration: () => ({ calendarEnabled: true, mailEnabled: false, calendarError: cachedError }),
      executeConfiguredSources: async () => ({ calendarError: '', mailError: '' }),
      recordCachedCalendarSync: () => { recorded++; }
    };
    const useCase = new ConfiguredSourceSyncUseCase(sources);
    const run = () => useCase.run('/data', {}, false, false, () => {}, () => {}, () => {}, () => active);
    assert.equal((await run()).calendarError, 'calendar unavailable');
    assert.equal(recorded, 0);
    cachedError = '';
    assert.equal((await run()).calendarError, '');
    assert.equal(recorded, 1);
    sources.executeConfiguredSources = () => new Promise(resolve => { release = resolve; });
    const pending = run();
    active = false;
    release({ calendarError: '', mailError: '' });
    await assert.rejects(pending, /cancelled/);
    assert.equal(recorded, 1);
  }],
  ['AVATAR-FOREGROUND-01 serializes work, retries failure and ignores stale or disposed results', async () => {
    let resolveWork, rejectWork, calls = 0, results = 0, errors = 0, current = true;
    const data = { isReady: () => true, versions: () => ['version'], ensureForeground: () => {
      calls++; return new Promise((resolve, reject) => { resolveWork = resolve; rejectWork = reject; });
    } };
    const vm = new AvatarForegroundViewModel(data);
    const run = () => vm.ensure('v1', '', '', () => current, () => { results++; }, () => { errors++; });
    let first = run();
    await run();
    assert.equal(calls, 1);
    rejectWork(new Error('failed'));
    await first;
    assert.equal(errors, 1);
    let retry = run();
    current = false;
    resolveWork({ avatarVersionId: 'v1', avatarForegroundUri: 'full', avatarMessageForegroundUri: 'message' });
    await retry;
    assert.equal(results, 0);
    current = true;
    let disposed = run();
    vm.dispose();
    resolveWork({ avatarVersionId: 'v1', avatarForegroundUri: 'full', avatarMessageForegroundUri: 'message' });
    await disposed;
    await run();
    assert.equal(calls, 3);
    assert.equal(results, 0);
  }],
  ['AVATAR-FOREGROUND-04 cleanup waits for disposed foreground work', async () => {
    let finish, published = 0;
    const vm = new AvatarForegroundViewModel({ isReady: () => true, versions: () => [],
      ensureForeground: () => new Promise(resolve => { finish = resolve; }) });
    const work = vm.ensure('v1', '', '', () => true, () => { published++; }, () => {});
    vm.dispose();
    let settled = false;
    const cleanup = vm.settleCleanup().then(value => { settled = true; return value; });
    await Promise.resolve();
    assert.equal(settled, false);
    finish({ avatarVersionId: 'v1', avatarForegroundUri: 'full', avatarMessageForegroundUri: 'message' });
    await work;
    assert.equal(await cleanup, true);
    assert.equal(published, 0);
  }],
  ['AVATAR-FOREGROUND-02 complete foreground publishes once for the same version', async () => {
    let calls = 0, published;
    const avatar = { avatarVersionId: 'v1', avatarForegroundUri: 'full', avatarMessageForegroundUri: 'message' };
    const vm = new AvatarForegroundViewModel({ isReady: () => true, ensureForeground: async () => { calls++; return avatar; },
      versions: () => ['v1'] });
    const run = () => vm.ensure('v1', '', '', () => true, (result, versions) => { published = [result, versions]; },
      () => { throw new Error('unexpected failure'); });
    await run();
    await run();
    assert.equal(calls, 1);
    assert.deepEqual(published, [avatar, ['v1']]);
  }],
  ['AVATAR-FOREGROUND-03 processes the latest version after in-flight work', async () => {
    let current = 'v1', calls = 0, resolveWork;
    const published = [];
    const vm = new AvatarForegroundViewModel({ isReady: () => true, versions: () => [],
      ensureForeground: () => { calls++; return new Promise(resolve => { resolveWork = resolve; }); } });
    const run = version => vm.ensure(version, '', '', () => current === version,
      avatar => published.push(avatar.avatarVersionId), () => {});
    const first = run('v1');
    current = 'v2';
    await run('v2');
    current = 'v3';
    await run('v3');
    resolveWork({ avatarVersionId: 'v1', avatarForegroundUri: 'full', avatarMessageForegroundUri: 'message' });
    await Promise.resolve();
    await Promise.resolve();
    assert.equal(calls, 2);
    resolveWork({ avatarVersionId: 'v3', avatarForegroundUri: 'full', avatarMessageForegroundUri: 'message' });
    await first;
    assert.deepEqual(published, ['v3']);
  }],
  ['CHAT-PROMPT-01 reads current context and tolerates indexed profile failure', async () => {
    let profile = '  indexed profile  ';
    let routing = 'routing A';
    let reported = 0;
    const prompt = new ChatSystemPromptUseCase({
      userProfileBlock: () => 'user profile',
      indexedProfileMarkdown: () => { if (profile === null) throw new Error('read failed'); return profile; },
      routingBlock: () => routing,
      reportProfileReadFailure: () => { reported++; }
    });
    const first = prompt.systemMessage();
    assert.equal(first.role, 'system');
    assert.match(first.content, /<user_profile>\nindexed profile\n<\/user_profile>/);
    assert.match(first.content, /user profile/);
    assert.match(first.content, /routing A/);
    profile = null;
    routing = 'routing B';
    const second = prompt.systemMessage();
    assert.equal(reported, 1);
    assert.doesNotMatch(second.content, /<user_profile>/);
    assert.match(second.content, /routing B/);
  }],
  ['REPLAY-02 snapshots isolate tool schemas and mismatches do not consume exchanges', async () => {
    const recorder = new TestRunRecorder(), scope = { runId: 'isolation' };
    const request = { model: 'm', maxTokens: 10, temperature: 0, messages: [{ role: 'user', content: 'q' }],
      tools: [{ name: 'lookup', description: 'lookup', parameters: { properties: { city: { type: 'string' } } } }] };
    await recorder.record({ sequence: 1, request, response: { content: 'answer', finishReason: 'stop', toolCalls: [] } }, scope);
    request.tools[0].parameters.properties.city.type = 'number';
    const snapshot = recorder.getExchanges(scope.runId);
    assert.equal(snapshot[0].request.tools[0].parameters.properties.city.type, 'string');
    const replay = new TestReplayModelPort(snapshot);
    snapshot[0].response.content = 'changed';
    snapshot[0].request.tools[0].parameters.properties.city.type = 'boolean';
    await assert.rejects(replay.complete(request), /request mismatch/);
    request.tools[0].parameters.properties.city.type = 'string';
    const deltas = [];
    const result = await replay.stream(request, { onContentDelta: value => deltas.push(value) });
    assert.equal(result.content, 'answer');
    assert.deepEqual(deltas, ['answer']);
    await assert.rejects(replay.complete(request), /exhausted/);
  }],
  ['REPLAY-01 recorded agent loop reproduces tool sequence and rejects changed inputs', async () => {
    const recorder = new TestRunRecorder(), recordedEvents = [], replayEvents = [];
    const scope = { agentId: 'main', runId: 'fixed-run' };
    const pluginHost = { async beforeToolCall(call) { return call; }, async afterToolCall(_call, result) { return result; } };
    const tool = { definition: { name: 'lookup', description: 'lookup', parameters: {} },
      async execute(_id, args) { return { content: 'result:' + args, success: true, terminal: false }; } };
    const spec = { model: 'fixed', maxTokens: 10, temperature: 0, maxIterations: 3, stream: false, tools: [tool] };
    const messages = [{ role: 'user', content: 'question', imageDataUrls: ['image-a'] }];
    const replies = [{ content: '', finishReason: 'tool_calls', toolCalls: [{ id: 'call-1', name: 'lookup', argumentsText: '{}' }] },
      { content: 'answer', finishReason: 'stop', toolCalls: [] }];
    const model = { async complete() { return replies.shift(); }, cancel() {} };
    const run = async (port, events, record) => new AgentLoop({ model: port, pluginHost, emit: event => events.push(event), recorder: record })
      .run(messages, spec, { scope }, new LoopCancellationToken(), {});
    const original = await run(model, recordedEvents, recorder);
    const exchanges = recorder.getExchanges(scope.runId);
    assert.equal(exchanges[1].request.messages[1].toolCalls[0].id, 'call-1');
    assert.equal(exchanges[1].request.messages[2].toolCallId, 'call-1');
    const replay = await run(TestReplayModelPort.fromSnapshot({ schemaVersion: 1, exchanges }), replayEvents);
    assert.deepEqual(replay, original);
    assert.deepEqual(replayEvents.map(event => [event.kind, event.toolName, event.argumentsText, event.content]),
      recordedEvents.map(event => [event.kind, event.toolName, event.argumentsText, event.content]));
    const changed = { ...exchanges[0].request, messages: [{ role: 'user', content: 'question', imageDataUrls: ['image-b'] }] };
    await assert.rejects(new TestReplayModelPort(exchanges).complete(changed), /request mismatch/);
    const changedTool = structuredClone(exchanges[1].request);
    changedTool.messages[2].toolCallId = 'different';
    await assert.rejects(new TestReplayModelPort([exchanges[1]]).complete(changedTool), /request mismatch/);
  }],
  ['PAGE-RESOURCES-02 waits independently for chat and sync and reports incomplete cleanup', async () => {
    let release, chatStarted = false, syncStarted = false;
    const reports = [];
    const resources = new PageResourceCoordinator({
      settleChat() { chatStarted = true; return new Promise(resolve => { release = resolve; }); },
      async settleSync() { syncStarted = true; return false; }, async settleAvatar() { return true; }, async settleVoice() { return true; },
      async settleShare() { return true; }, async settleHome() { return true; }, async settleRecommendation() { return true; },
      async settleAgent() { return true; },
      report(phase, name, error) { reports.push([phase, name, error.message]); }
    });
    let done = false;
    const pending = resources.settleKnown().then(result => { done = true; return result; });
    await Promise.resolve();
    assert.equal(chatStarted && syncStarted, true);
    assert.equal(done, false);
    release(true);
    assert.equal(await pending, false);
    assert.deepEqual(reports, [['settle', 'sync', 'resource_cleanup_incomplete']]);
  }],
  ['PAGE-RESOURCES-08 settleKnown follows cleanup queued while waiting', async () => {
    let calls = 0, releaseFirst, releaseSecond, done = false;
    const actions = new Proxy({ report() {}, settleChat() {
      calls++;
      return new Promise(resolve => { if (calls === 1) releaseFirst = resolve; else releaseSecond = resolve; });
    }, async settleSync() { return true; }, async settleAvatar() { return true; }, async settleVoice() { return true; },
    async settleShare() { return true; }, async settleHome() { return true; }, async settleRecommendation() { return true; },
    async settleAgent() { return true; } }, { get(target, key) { return key in target ? target[key] : () => {}; } });
    const resources = new PageResourceCoordinator(actions);
    const observed = resources.settleKnown().then(value => { done = true; return value; });
    await Promise.resolve(); await Promise.resolve();
    resources.hide();
    releaseFirst(false);
    for (let i = 0; i < 12 && !releaseSecond; i++) await Promise.resolve();
    assert.equal(typeof releaseSecond, 'function');
    assert.equal(done, false);
    releaseSecond(true);
    assert.equal(await observed, true);
  }],
  ['PAGE-RESOURCES-07 pending observer follows cleanup queued while waiting', async () => {
    let calls = 0, releaseFirst, releaseSecond, done = false;
    const actions = new Proxy({ report() {}, settleChat() {
      calls++;
      return new Promise(resolve => { if (calls === 1) releaseFirst = resolve; else releaseSecond = resolve; });
    }, async settleSync() { return true; }, async settleAvatar() { return true; }, async settleVoice() { return true; },
    async settleShare() { return true; }, async settleHome() { return true; }, async settleRecommendation() { return true; },
    async settleAgent() { return true; } }, { get(target, key) { return key in target ? target[key] : () => {}; } });
    const resources = new PageResourceCoordinator(actions);
    resources.hide();
    const observed = resources.waitForPendingCleanup().then(value => { done = true; return value; });
    resources.dispose();
    await Promise.resolve(); await Promise.resolve();
    releaseFirst(true);
    for (let i = 0; i < 12 && !releaseSecond; i++) await Promise.resolve();
    assert.equal(typeof releaseSecond, 'function');
    assert.equal(done, false);
    releaseSecond(true);
    assert.equal(await observed, true);
  }],
  ['PAGE-RESOURCES-06 cleanup actions expose pending work to reentrant observers', async () => {
    let resources, observed, release, done = false;
    const actions = new Proxy({ report() {}, shareHide() {
      observed = resources.waitForPendingCleanup().then(value => { done = true; return value; });
    }, settleChat: () => new Promise(resolve => { release = resolve; }),
    async settleSync() { return true; }, async settleAvatar() { return true; }, async settleVoice() { return true; },
    async settleShare() { return true; }, async settleHome() { return true; }, async settleRecommendation() { return true; },
    async settleAgent() { return true; } }, { get(target, key) { return key in target ? target[key] : () => {}; } });
    resources = new PageResourceCoordinator(actions);
    resources.hide();
    await Promise.resolve(); await Promise.resolve();
    assert.equal(done, false);
    release(true);
    assert.equal(await observed, true);
  }],
  ['PAGE-RESOURCES-05 synchronous settle reentry shares the pending batch', async () => {
    let resources, calls = 0, nested;
    const actions = new Proxy({ report() {}, settleChat() {
      calls++;
      if (calls === 1) nested = resources.settleKnown();
      return Promise.resolve(true);
    }, async settleSync() { return true; }, async settleAvatar() { return true; }, async settleVoice() { return true; },
    async settleShare() { return true; }, async settleHome() { return true; }, async settleRecommendation() { return true; },
    async settleAgent() { return true; } }, { get(target, key) { return key in target ? target[key] : () => {}; } });
    resources = new PageResourceCoordinator(actions);
    const outer = resources.settleKnown();
    assert.equal(await outer, true);
    assert.equal(await nested, true);
    assert.equal(calls, 1);
  }],
  ['PAGE-RESOURCES-03 lifecycle cleanup is tracked and subsequent cleanup is serialized', async () => {
    let release, active = 0, maxActive = 0, calls = 0;
    const actions = new Proxy({ report() {}, settleChat() {
      calls++; active++; maxActive = Math.max(maxActive, active);
      if (calls === 1) return new Promise(resolve => { release = () => { active--; resolve(true); }; });
      active--; return Promise.resolve(true);
    }, async settleSync() { return true; }, async settleAvatar() { return true; }, async settleVoice() { return true; },
      async settleShare() { return true; }, async settleHome() { return true; }, async settleRecommendation() { return true; },
      async settleAgent() { return true; } }, { get(target, key) { return key in target ? target[key] : () => {}; } });
    const resources = new PageResourceCoordinator(actions);
    resources.hide();
    resources.dispose();
    let done = false;
    const pending = resources.settleKnown().then(value => { done = true; return value; });
    await Promise.resolve();
    assert.equal(done, false);
    assert.equal(calls, 1);
    release();
    assert.equal(await pending, true);
    assert.equal(maxActive, 1);
    assert.ok(calls >= 2);
  }],
  ['PAGE-RESOURCES-04 incomplete cleanup remains visible until a successful retry', async () => {
    let clean = false;
    const actions = new Proxy({ report() {}, async settleChat() { return clean; },
      async settleSync() { return true; }, async settleAvatar() { return true; }, async settleVoice() { return true; },
      async settleShare() { return true; }, async settleHome() { return true; }, async settleRecommendation() { return true; },
      async settleAgent() { return true; } }, { get(target, key) { return key in target ? target[key] : () => {}; } });
    const resources = new PageResourceCoordinator(actions);
    resources.hide();
    assert.equal(await resources.waitForPendingCleanup(), false);
    await Promise.resolve();
    assert.equal(await resources.waitForPendingCleanup(), false);
    clean = true;
    assert.equal(await resources.settleKnown(), true);
    assert.equal(await resources.waitForPendingCleanup(), true);
  }],
  ['PAGE-RESOURCES-01 hide and dispose continue after individual cleanup failures', async () => {
    const calls = [], errors = [];
    const actions = new Proxy({ report(phase, name) { errors.push([phase, name]); },
      async settleChat() { return true; }, async settleSync() { return true; }, async settleAvatar() { return true; },
      async settleVoice() { return true; }, async settleShare() { return true; }, async settleHome() { return true; },
      async settleRecommendation() { return true; }, async settleAgent() { return true; } }, {
      get(target, key) { return key in target ? target[key] : () => { calls.push(key); if (key === 'mail') throw new Error('failed'); }; }
    });
    const resources = new PageResourceCoordinator(actions);
    resources.hide();
    assert.deepEqual(calls.slice(0, 4), ['shareHide', 'recommendationHide', 'readiness', 'syncInvalidate']);
    assert.equal(calls.at(-1), 'homeTimer');
    assert.deepEqual(errors, [['hide', 'mail']]);
    calls.length = 0;
    resources.dispose();
    assert.equal(calls[0], 'shareDispose');
    assert.equal(calls.at(-1), 'agentDispose');
    assert.deepEqual(errors.at(-1), ['dispose', 'mail']);
  }],
  ['PAGE-LIFECYCLE-02 invalidates foreground and instance generations', async () => {
    const vm = new MainPageLifecycleViewModel();
    vm.appear();
    assert.equal(vm.show(), true);
    const instance = vm.instance, generation = vm.generation;
    vm.hide();
    assert.equal(vm.visible, false);
    assert.equal(vm.generation, generation + 1);
    assert.equal(vm.show(), true);
    assert.equal(vm.dispose(), true);
    assert.equal(vm.instance, instance + 1);
    assert.equal(vm.dispose(), false);
    assert.equal(vm.show(), false);
    vm.appear();
    assert.equal(vm.disposed, false);
    assert.equal(vm.show(), true);
  }],
  ['HOME-CACHE-01 adapter saves bounded concerns and rejects stale or malformed snapshots', async () => {
    let stored = null;
    const storage = { join: (...parts) => parts.join('/'), dirname: () => '/files/home-comfort', ensureDir() {},
      writeJsonAtomic(_path, value) { stored = structuredClone(value); }, readJson() { return structuredClone(stored); } };
    const store = new HomeComfortConcernStore('/files', storage);
    const concern = { id: 'c', title: 'title', summary: 'summary', opening: 'hello', category: 'other',
      evidence: [], subject: 'self' };
    store.save('today', 'input', [concern, concern, concern, concern]);
    assert.equal(store.load('today').concerns.length, 3);
    assert.equal(store.load('yesterday'), null);
    stored.concerns[0].evidence = null;
    assert.equal(store.load('today'), null);
  }],
  ['SETTINGS-NAV-05 selection commands return isolated snapshots for the page', () => {
    const vm = new MainSettingsNavigationViewModel(section => section >= 0, () => -1, 4);
    assert.deepEqual(vm.selectSection(7), { section: 7, scrollTarget: 0 });
    const changed = vm.setScrollTarget(3);
    assert.deepEqual(changed, { section: 7, scrollTarget: 3 });
    changed.section = 99;
    assert.deepEqual(vm.viewSnapshot(), { section: 7, scrollTarget: 3 });
  }],
  ['SETTINGS-NAV-04 back uses the linked selection owned by the view model', () => {
    const vm = new MainSettingsNavigationViewModel(section => section >= 0, section => section === 7 ? 1 : -1, 4);
    vm.open(1, 0, 3);
    vm.selectSection(7);
    assert.deepEqual(vm.back(4), { tab: 4, section: 1, scrollTarget: 3, handled: true });
    assert.deepEqual(vm.back(4), { tab: 0, section: -1, scrollTarget: 0, handled: true });
  }],
  ['SETTINGS-NAV-03 tracks linked section changes in isolated snapshots', () => {
    const vm = new MainSettingsNavigationViewModel(section => section >= 0, () => 1, 4);
    assert.deepEqual(vm.viewSnapshot(), { section: -1, scrollTarget: 0 });
    vm.open(1, 0, 3);
    vm.selectSection(7);
    const snapshot = vm.viewSnapshot();
    assert.deepEqual(snapshot, { section: 7, scrollTarget: 3 });
    snapshot.section = 99;
    assert.equal(vm.viewSnapshot().section, 7);
    vm.setScrollTarget(0);
    assert.deepEqual(vm.viewSnapshot(), { section: 7, scrollTarget: 0 });
    vm.setScrollTarget(3);
    vm.back(4);
    assert.deepEqual(vm.viewSnapshot(), { section: 1, scrollTarget: 3 });
    vm.clearOrigin();
    assert.deepEqual(vm.viewSnapshot(), { section: 1, scrollTarget: 0 });
  }],
  ['SETTINGS-NAV-01 restores origin and handles nested sections', async () => {
    const vm = new MainSettingsNavigationViewModel(section => section >= 0, section => section === 7 ? 1 : -1, 4);
    assert.deepEqual(vm.open(1, 0, 3), { tab: 4, section: 1, scrollTarget: 3, handled: true });
    vm.selectSection(7);
    assert.deepEqual(vm.back(4), { tab: 4, section: 1, scrollTarget: 3, handled: true });
    assert.deepEqual(vm.back(4), { tab: 0, section: -1, scrollTarget: 0, handled: true });
    assert.equal(vm.back(0).handled, false);
    vm.open(7, 1, 0);
    vm.clearOrigin();
    assert.deepEqual(vm.back(4), { tab: 4, section: 1, scrollTarget: 0, handled: true });
  }],
  ['SETTINGS-NAV-02 section policy accepts only known sections and maps their parents', async () => {
    for (const section of [0, 1, 2, 4, 5, 6, 7, 9, 10]) assert.equal(settingsPolicy.isSettingsSectionSelected(section), true);
    for (const section of [-1, 3, 8, 11]) assert.equal(settingsPolicy.isSettingsSectionSelected(section), false);
    for (const section of [6, 7, 9, 10]) assert.equal(settingsPolicy.settingsParentSection(section), 1);
    assert.equal(settingsPolicy.settingsParentSection(5), 2);
    assert.equal(settingsPolicy.settingsParentSection(1), -1);
  }],
  ['HOME-STARTUP-08 reentrant hide prevents starting the second refresh', async () => {
    const vm = new HomeStartupViewModel(), calls = [];
    let current = true;
    await vm.start({ isCurrent: () => current, isAllowed: () => true, ready() {},
      async refreshSuggestions() { calls.push('suggestions'); current = false; vm.hide(); },
      async refreshComfort() { calls.push('comfort'); } });
    assert.deepEqual(calls, ['suggestions']);
    assert.equal(vm.servicesReady(), false);
  }],
  ['HOME-STARTUP-07 readiness belongs to startup lifecycle', async () => {
    const vm = new HomeStartupViewModel();
    let current = true, observed = false;
    const callbacks = { isCurrent: () => current, isAllowed: () => false,
      ready: () => { observed = vm.servicesReady(); }, async refreshSuggestions() {}, async refreshComfort() {} };
    assert.equal(vm.servicesReady(), false);
    await vm.start(callbacks);
    assert.equal(observed, true);
    vm.hide(); assert.equal(vm.servicesReady(), false);
    const stale = vm.start(callbacks); current = false; await stale;
    assert.equal(vm.servicesReady(), false);
  }],
  ['HOME-STARTUP-01 ignores invalidated startup and starts once per reset', async () => {
    const vm = new HomeStartupViewModel(), calls = [];
    let current = true;
    const callbacks = { isCurrent: () => current, isAllowed: () => true, ready: () => calls.push('ready'),
      async refreshSuggestions() { calls.push('suggestions'); }, async refreshComfort() { calls.push('comfort'); } };
    const stale = vm.start(callbacks);
    current = false;
    await stale;
    assert.deepEqual(calls, []);
    current = true;
    await Promise.all([vm.start(callbacks), vm.start(callbacks)]);
    assert.deepEqual(calls, ['ready', 'suggestions', 'comfort', 'ready']);
    vm.resetAutoStart();
    await vm.start(callbacks);
    assert.deepEqual(calls.slice(-3), ['ready', 'suggestions', 'comfort']);
  }],
  ['HOME-STARTUP-02 consent admission deduplicates and retries after lifecycle changes', () => {
    const vm = new HomeStartupViewModel();
    const ready = { visible: true, hasFilesDir: true, onboarding: false, reminderVisible: false,
      syncing: false, syncFailed: false, reminderRequested: false, servicesReady: true, dataReady: true };
    assert.equal(vm.beginConsent(1, ready), true);
    assert.equal(vm.beginConsent(2, ready), false);
    assert.equal(vm.finishConsent(2, false), 'reminder');
    assert.equal(vm.beginConsent(2, ready), false);
    assert.equal(vm.beginConsent(3, ready), true);
    assert.equal(vm.finishConsent(4, true), 'retry');
    assert.equal(vm.beginConsent(4, ready), true);
    vm.resetConsent();
    assert.equal(vm.beginConsent(4, ready), true);
  }],
  ['HOME-STARTUP-03 consent waits for all startup blockers to clear', () => {
    const ready = { visible: true, hasFilesDir: true, onboarding: false, reminderVisible: false,
      syncing: false, syncFailed: false, reminderRequested: false, servicesReady: true, dataReady: true };
    for (const [key, value] of Object.entries({ visible: false, hasFilesDir: false, onboarding: true,
      reminderVisible: true, syncing: true, syncFailed: true, reminderRequested: true,
      servicesReady: false, dataReady: false })) {
      const vm = new HomeStartupViewModel();
      assert.equal(vm.beginConsent(1, { ...ready, [key]: value }), false, key);
      assert.equal(vm.beginConsent(1, ready), true, key + ' does not consume epoch');
    }
  }],
  ['HOME-STARTUP-04 consent runner is injected and receives the active lifecycle check', async () => {
    const seen = [];
    const vm = new HomeStartupViewModel(async (callbacks, current) => {
      if (current()) await callbacks.syncSources();
    });
    const callbacks = { syncSources: async () => { seen.push('sync'); } };
    await vm.runConsent(callbacks, () => false);
    await vm.runConsent(callbacks, () => true);
    assert.deepEqual(seen, ['sync']);
  }],
  ['HOME-STARTUP-05 old consent completion cannot affect a replacement instance', async () => {
    const releases = [], events = [];
    const vm = new HomeStartupViewModel(() => new Promise(resolve => releases.push(resolve)));
    const ready = { visible: true, hasFilesDir: true, onboarding: false, reminderVisible: false,
      syncing: false, syncFailed: false, reminderRequested: false, servicesReady: true, dataReady: true };
    const lifecycle = { isCurrent: () => true, foregroundEpoch: () => 1, canPublish: () => true,
      lifecycleChanged: () => false, retry: () => events.push('retry'), reminder: () => events.push('reminder'),
      failed: () => events.push('failure') };
    const old = vm.requestConsent(1, ready, {}, lifecycle);
    vm.resetConsent();
    const current = vm.requestConsent(1, ready, {}, lifecycle);
    releases[0]();
    await old;
    assert.deepEqual(events, []);
    releases[1]();
    await current;
    assert.deepEqual(events, ['reminder']);
  }],
  ['HOME-STARTUP-06 reset stops old consent side effects after an awaited dialog', async () => {
    let release;
    const events = [];
    const useCase = new StartupConsentUseCase({ prepareCalendarConsent: () => true,
      offerCalendarConsent: () => new Promise(resolve => { release = resolve; }),
      shouldOfferReminder: () => { events.push('reminder'); return false; },
      syncSources: async () => { events.push('sync'); } });
    const vm = new HomeStartupViewModel((_callbacks, current) => useCase.run(current));
    const ready = { visible: true, hasFilesDir: true, onboarding: false, reminderVisible: false,
      syncing: false, syncFailed: false, reminderRequested: false, servicesReady: true, dataReady: true };
    const lifecycle = { isCurrent: () => true, foregroundEpoch: () => 1, canPublish: () => true,
      lifecycleChanged: () => false, retry() {}, reminder() {}, failed() {} };
    const pending = vm.requestConsent(1, ready, {}, lifecycle);
    vm.resetConsent();
    release();
    await pending;
    assert.deepEqual(events, []);
  }],
  ['SESSION-IMAGE-01 failed copies close handles and remove partial targets', async () => {
    const events = [];
    const fake = globalThis.__chatCopyFs;
    Object.assign(fake, { OpenMode: { READ_ONLY: 1, CREATE: 2, WRITE_ONLY: 4, TRUNC: 8 },
      openSync(path) { events.push('open:' + path); if (path === 'target' && fake.failOpen) throw new Error('open'); return { fd: path }; },
      statSync() { return { size: 1 }; }, readSync() {}, writeSync() { throw new Error('write'); },
      closeSync(file) { events.push('close:' + file.fd); }, unlinkSync(path) { events.push('unlink:' + path); } });
    fake.failOpen = true;
    assert.throws(() => CopyFileTest.copyFile('source', 'target'), /open/);
    assert.deepEqual(events, ['open:source', 'open:target', 'close:source']);
    events.length = 0; fake.failOpen = false;
    assert.throws(() => CopyFileTest.copyFile('source', 'target'), /write/);
    assert.deepEqual(events, ['open:source', 'open:target', 'close:target', 'close:source', 'unlink:target']);
  }],
  ['MAIN-CHAT-BOUNDARY-01 send view model depends on a session command port', () => {
    assert.doesNotMatch(mainChatVmSource, /MainChatSessionViewModel/);
    assert.match(mainChatVmSource, /ChatSessionCommandPort/);
    assert.doesNotMatch(mainChatVmSource, /ChatRequestPreparationUseCase|MainChatStreamRun/);
    assert.match(mainChatVmSource, /ChatPreparationPort/);
    assert.match(mainChatVmSource, /ChatTurnPort/);
  }],
  ['MAIN-CHAT-BOUNDARY-02 page keeps one session snapshot', () => {
    assert.match(indexConsentSource, /@State\s+@Watch\('onChatAppearanceChanged'\)\s+chatSessionState:\s*ChatSessionViewState/);
    assert.doesNotMatch(indexConsentSource, /@State[^\n]*(?:chatSessions|activeChatSessionId|activeChatMessages|chatMode):/);
  }],
  ['MAIN-CHAT-BOUNDARY-04 index does not own chat persistence', () => {
    assert.doesNotMatch(indexConsentSource, /ChatStreamPersistencePort|mainChatStreamService/);
  }],
  ['MAIN-CHAT-BOUNDARY-03 chat mode is a read-only page input', async () => {
    const source = await fs.readFile(new URL('../entry/src/main/ets/pages/chat/ChatPage.ets', import.meta.url), 'utf8');
    assert.match(source, /@Prop\s+chatMode:\s*string/);
    assert.doesNotMatch(source, /@Link\s+chatMode/);
  }],
  ['VOICE-BOUNDARY-01 page renders the voice snapshot as one state', () => {
    assert.match(indexConsentSource, /@State\s+voiceSnapshot:\s*VoiceViewSnapshot/);
    assert.doesNotMatch(indexConsentSource, /@State[^\n]*(?:voiceStatus|voicePartialTranscript|voiceActiveMessageId):/);
  }],
  ['AI-ACCESS-BOUNDARY-01 page uses a replaceable access port', () => {
    assert.doesNotMatch(indexConsentSource, /\b(?:AiServiceAccess|AiLoginGuard)\b/);
    assert.match(indexConsentSource, /AiAccessPort/);
  }],
  ['HOME-BOUNDARY-01 index imports data projections from domain types', () => {
    assert.doesNotMatch(indexConsentSource, /from ['"]\.\.\/datamanager\/(?:DataManagerTypes|ModelStreamActivity|avatar\/AvatarTypes)['"]/);
  }],
  ['VOICE-BOUNDARY-02 voice authorization is injected rather than a singleton', () => {
    assert.doesNotMatch(voiceOrchestratorSource, /\bAiServiceAccess\b/);
    assert.match(voiceOrchestratorSource, /AiAuthorizationPort/);
  }],
  ['VOICE-BOUNDARY-03 voice TTS storage is a replaceable port', () => {
    assert.doesNotMatch(voiceOrchestratorSource, /\b(?:ChatSessionStorage|fs\.openSync|fs\.writeSync)\b/);
    assert.match(voiceOrchestratorSource, /VoiceTtsAssetPort/);
  }],
  ['VOICE-BOUNDARY-04 speech recognition is injected through a port', () => {
    assert.doesNotMatch(voiceOrchestratorSource, /HarmonySpeechRecognizerAsrProvider/);
    assert.match(voiceOrchestratorSource, /VoiceRecognitionPort/);
  }],
  ['VOICE-BOUNDARY-05 playback implementations are injected through ports', () => {
    assert.doesNotMatch(voiceOrchestratorSource, /Harmony(?:AudioPlayback|PcmStreamPlayback)/);
    assert.match(voiceOrchestratorSource, /VoiceFilePlaybackPort/);
    assert.match(voiceOrchestratorSource, /VoicePcmPlaybackPort/);
  }],
  ['VOICE-BOUNDARY-06 TTS transport is injected through a port', () => {
    assert.doesNotMatch(voiceOrchestratorSource, /MimoVoiceClient/);
    assert.match(voiceOrchestratorSource, /VoiceSynthesisPort/);
  }],
  ['VOICE-BOUNDARY-07 microphone permission uses a port', () => {
    assert.doesNotMatch(voiceOrchestratorSource, /abilityAccessCtrl|@kit\.AbilityKit/);
    assert.match(voiceOrchestratorSource, /MicrophonePermissionPort/);
  }],
  ['VOICE-BOUNDARY-08 voice timestamps use an injected clock', () => {
    assert.doesNotMatch(voiceOrchestratorSource, /new\s+Date\s*\(|Date\.now\s*\(/);
    assert.match(voiceOrchestratorSource, /WallClockPort/);
  }],
  ['VOICE-BOUNDARY-09 voice messages go through the host port', () => {
    assert.doesNotMatch(voiceOrchestratorSource, /showToastSafely|PromptSafe/);
    assert.match(voiceOrchestratorSource, /this\.host\.showMessage/);
  }],
  ['VOICE-BOUNDARY-10 voice host contracts do not expose Harmony context', async () => {
    const source = await fs.readFile(new URL('../entry/src/main/ets/ports/voice/VoiceHostPort.ets', import.meta.url), 'utf8');
    assert.doesNotMatch(source, /@kit\.|UIAbilityContext|abilityContext/);
    assert.match(source, /MicrophonePermissionPort/);
  }],
  ['VOICE-OWNER-04 session factory receives the host permission port', () => {
    const permission = { request: async () => true }, session = {};
    let received;
    const service = new MainVoiceService(host => { received = host; return session; });
    const host = { contract: {}, config: { readTtsConfig: () => ({}) }, microphonePermission: permission };
    assert.equal(service.acquire('owner', host), session);
    assert.equal(received.microphonePermission, permission);
    assert.equal(received.contract.ttsConfig, host.config.readTtsConfig);
  }],
  ['VOICE-OWNER-05 concurrent cleanup callers share the same session drain', async () => {
    let release, calls = 0;
    const session = { dispose() {}, settleCleanup() { calls++; return new Promise(resolve => { release = resolve; }); } };
    const service = new MainVoiceService(() => session);
    service.acquire('owner', { contract: {}, config: { readTtsConfig: () => ({}) } });
    service.release('owner');
    const first = service.settleCleanup(), second = service.settleCleanup();
    assert.equal(calls, 1);
    release(true);
    assert.equal(await first, true);
    assert.equal(await second, true);
    assert.equal(calls, 1);
  }],
  ['VOICE-OWNER-06 an empty cleanup cannot hide a newly released session', async () => {
    let release, calls = 0;
    const session = { dispose() {}, settleCleanup() { calls++; return new Promise(resolve => { release = resolve; }); } };
    const service = new MainVoiceService(() => session);
    const empty = service.settleCleanup();
    service.acquire('owner', { contract: {}, config: { readTtsConfig: () => ({}) } });
    service.release('owner');
    assert.equal(calls, 1);
    release(true);
    assert.equal(await empty, true);
    assert.equal(await service.settleCleanup(), true);
  }],
  ['VOICE-PERMISSION-01 handles granted, denied and failed permission requests', async () => {
    globalThis.__voicePermissionMessages = [];
    const granted = new VoicePermissionTest({ request: async () => true });
    const denied = new VoicePermissionTest({ request: async () => false });
    const failed = new VoicePermissionTest({ request: async () => { throw new Error('offline'); } });
    assert.equal(await granted.ensureMicrophonePermission(), true);
    assert.equal(await denied.ensureMicrophonePermission(), false);
    assert.equal(await failed.ensureMicrophonePermission(), false);
    assert.deepEqual(globalThis.__voicePermissionMessages, ['需要麦克风权限才能语音输入', '麦克风权限请求失败：offline']);
    delete globalThis.__voicePermissionMessages;
  }],
  ['VOICE-ASSET-01 deleted session removes the completed TTS asset', () => {
    const calls = [], deps = globalThis.__voiceAssetDeps;
    let checks = 0;
    Object.assign(deps.ChatSessionStorage, { sessionExists: () => ++checks < 3,
      ensureSessionAssetsDir: () => calls.push('mkdir'), sessionAssetPath: () => '/voice.wav',
      pathExists: () => true, deleteSessionAssetsDir: () => calls.push('delete-dir') });
    Object.assign(deps.fs, { OpenMode: { CREATE: 1, WRITE_ONLY: 2, TRUNC: 4 },
      openSync: () => ({ fd: 1 }), writeSync: () => calls.push('write'), closeSync: () => calls.push('close'),
      unlinkSync: () => calls.push('unlink') });
    assert.equal(new VoiceTtsAssetAdapter().saveBase64('/files', 's', 'm', 'audio'), '');
    assert.deepEqual(calls, ['mkdir', 'write', 'close', 'unlink', 'delete-dir']);
  }],
  ['VOICE-ASSET-02 writes PCM and closes the file on write failure', () => {
    const calls = [], deps = globalThis.__voiceAssetDeps;
    Object.assign(deps.ChatSessionStorage, { sessionExists: () => true, ensureSessionAssetsDir: () => {},
      sessionAssetPath: () => '/voice.wav' });
    Object.assign(deps.fs, { OpenMode: { CREATE: 1, WRITE_ONLY: 2, TRUNC: 4 },
      openSync: () => ({ fd: 1 }), writeSync: () => calls.push('write'), closeSync: () => calls.push('close') });
    const adapter = new VoiceTtsAssetAdapter();
    assert.equal(adapter.savePcm('/files', 's', 'm', [new Uint8Array([1])]), 'file:///voice.wav');
    assert.deepEqual(calls, ['write', 'close']);
    calls.length = 0;
    deps.fs.writeSync = () => { throw new Error('write failed'); };
    assert.throws(() => adapter.saveBase64('/files', 's', 'm', 'audio'), /write failed/);
    assert.deepEqual(calls, ['close']);
  }],
  ['VOICE-AUTH-01 revoked access during permission request prevents recording', async () => {
    let allowed = true, release;
    const voice = new VoiceAuthorizationTest({ isAllowed: () => allowed },
      () => new Promise(resolve => { release = resolve; }));
    const pending = voice.startVoiceInput();
    allowed = false;
    release(true);
    await pending;
  }],
  ['MAIN-CHAT-VM-08 preflight blocks busy, denied and disposed sends', async () => {
    let starts = 0, allowed = true, ready = true, busy = false;
    const logs = [], state = { generation: 1, isDisposed: false, run: async () => { starts++; } };
    const callbacks = { publishSession() {}, onAccepted() {}, onBusy() {}, onError() {}, log: value => logs.push(value) };
    const gate = { isBusy: () => busy, authorize: () => allowed, configured: () => ready };
    const vm = new TestMainChatViewModel(state, {}, () => ({}), () => ({}), () => ({}), gate);
    busy = true; await vm.sendWithPreflight(() => 'ask', [], () => false, callbacks);
    busy = false; allowed = false; await vm.sendWithPreflight(() => 'ask', [], () => false, callbacks);
    allowed = true; ready = false; await vm.sendWithPreflight(() => 'ask', [], () => false, callbacks);
    ready = true; gate.authorize = () => { state.isDisposed = true; return true; };
    await vm.sendWithPreflight(() => 'ask', [], () => false, callbacks);
    assert.equal(starts, 0);
    assert.equal(logs.length, 1);
  }],
  ['MAIN-CHAT-VM-11 cancellation forwards the result of the run owner', () => {
    let calls = 0;
    const vm = new TestMainChatViewModel({ requestCancel: () => ++calls === 1 }, {}, () => ({}), () => ({}), () => ({}));
    assert.equal(vm.cancel(), true);
    assert.equal(vm.cancel(), false);
    assert.equal(calls, 2);
  }],
  ['MAIN-CHAT-VM-10 planner starting during preflight prevents chat execution', async () => {
    let busy = false, starts = 0;
    const state = { generation: 1, isDisposed: false, run: async () => { starts++; } };
    const preflight = { isBusy: () => busy, authorize: () => true, configured: () => { busy = true; return true; } };
    const vm = new TestMainChatViewModel(state, {}, () => ({}), () => ({}), () => ({}), preflight);
    await vm.sendWithPreflight(() => 'ask', [], () => false,
      { publishSession() {}, onAccepted() {}, onBusy() {}, onError() {}, log() {} });
    assert.equal(starts, 0);
  }],
  ['MAIN-CHAT-VM-09 missing preflight cannot start a request', async () => {
    let starts = 0;
    const vm = new TestMainChatViewModel({ run: async () => { starts++; } }, {}, () => ({}), () => ({}), () => ({}));
    await assert.rejects(vm.sendWithPreflight(() => 'ask', [], () => false, {}), /preflight/);
    assert.equal(starts, 0);
  }],
  ['MAIN-CHAT-VM-07 old run cannot clear busy or report error for a newer run', async () => {
    const events = [], state = { generation: 1, isDisposed: false,
      async run(_action, accepted) { accepted(); this.generation = 2; throw new Error('old failure'); } };
    const vm = new TestMainChatViewModel(state, {}, () => ({}), () => ({}), () => ({}));
    await vm.send(() => 'ask', [], () => false, { publishSession() {}, onAccepted() {},
      onBusy: value => events.push(['busy', value]), onError: error => events.push(['error', error.message]), log() {} });
    assert.deepEqual(events, [['busy', true]]);
  }],
  ['MAIN-CHAT-VM-06 cancellation during user message save blocks stale publication', async () => {
    let active = true;
    const published = [], state = { operationId: 'op', generation: 1, isDisposed: false,
      acceptsEvents: () => active, async run(action, accepted) { accepted(); await action(); } };
    const sessions = { ensureActive: () => ({ activeSession: { id: 's' }, marker: 'initial' }),
      prepareUserMessage: () => { active = false; return { state: { marker: 'stale' }, status: 'appended' }; } };
    const vm = new TestMainChatViewModel(state, { clearPendingPersistence() {} }, () => sessions, () => ({}), () => ({}));
    await vm.send(() => 'ask', [], () => false, { publishSession: value => published.push(value.marker),
      onAccepted() {}, onBusy() {}, onError() {}, log() {} });
    assert.deepEqual(published, ['initial']);
  }],
  ['MAIN-CHAT-VM-05 rejects late stream callbacks after cancellation', async () => {
    let callbacks, finish, active = true;
    const events = [], state = { operationId: 'op', generation: 1, isDisposed: false,
      acceptsEvents: () => active, async run(action, accepted) { accepted(); await action(); } };
    const sessions = { ensureActive: () => ({ activeSession: { id: 's' } }), nextMessageId: prefix => prefix,
      nowMs: () => 0, prepareUserMessage: () => ({ state: {}, status: 'appended', message: {}, task: 'ask' }),
      loadSession() { events.push('load'); return {}; }, updateContextSummary() { events.push('summary'); return {}; },
      appendToSession() { events.push('append'); return {}; }, updateMessageInSession() { events.push('update'); return {}; } };
    const vm = new TestMainChatViewModel(state, { clearPendingPersistence() {} }, () => sessions, () => ({}),
      () => ({ runTurn: (_p, _m, _t, _thinking, value) => { callbacks = value; return new Promise(resolve => { finish = resolve; }); } }));
    const work = vm.send(() => 'ask', [], () => false, { publishSession() {}, onAccepted() {}, onBusy() {}, onError() {},
      log() { events.push('log'); } });
    await Promise.resolve();
    active = false;
    assert.equal(callbacks.loadSession(), null);
    callbacks.onSummary('summary', 'id', 1); callbacks.onNotice(); callbacks.append('text'); callbacks.update('text', []);
    callbacks.log('late');
    finish(); await work;
    assert.deepEqual(events, []);
  }],
  ['MAIN-CHAT-VM-04 binds the run generation before session callbacks', async () => {
    const state = { operationId: 'op', generation: 3, isDisposed: false,
      acceptsEvents: generation => generation === state.generation,
      async run(action, accepted) { accepted(); await action(); } };
    let streamGeneration, preparationOperation, saved = false;
    const sessions = { ensureActive: () => ({ activeSession: { id: 's' } }),
      prepareUserMessage: () => { saved = true; return { state: {}, status: 'appended', task: 'ask', message: {} }; } };
    const vm = new TestMainChatViewModel(state, { clearPendingPersistence() {} }, () => sessions,
      operationId => { preparationOperation = operationId; return {}; },
      (_thinking, _session, _message, generation) => { streamGeneration = generation; return { runTurn: async () => {} }; });
    await vm.send(() => 'ask', [], () => false, { publishSession: () => { state.generation = 4; state.operationId = 'new'; },
      nextId: prefix => prefix, now: () => 0, onAccepted() {}, onBusy() {}, onError: error => { throw error; }, log() {} });
    assert.equal(streamGeneration, undefined);
    assert.equal(preparationOperation, undefined);
    assert.equal(saved, false);
  }],
  ['MAIN-CHAT-VM-03 reads current draft after operation recovery', async () => {
    let release, draft = 'old', savedInput = '';
    const state = { operationId: 'op', generation: 1, isDisposed: false, acceptsEvents: () => true,
      async run(action, accepted) { accepted(); await new Promise(resolve => { release = resolve; }); await action(); } };
    const sessions = { ensureActive: () => ({ activeSession: { id: 's' } }),
      prepareUserMessage: (_id, input) => { savedInput = input; return { state: {}, status: 'failed' }; } };
    const vm = new TestMainChatViewModel(state, { clearPendingPersistence() {} }, () => sessions, () => ({}), () => ({}));
    const work = vm.send(() => draft, [], () => false, { publishSession() {}, nextId: () => 'id', now: () => 0,
      onAccepted() {}, onBusy() {}, onError() {}, log() {} });
    draft = 'new';
    release();
    await work;
    assert.equal(savedInput, 'new');
  }],
  ['MAIN-CHAT-VM-02 publishes saved message before clearing draft and running turn', async () => {
    const events = [];
    const state = { operationId: 'op', generation: 7, isDisposed: false, acceptsEvents: () => true,
      async run(action, accepted) { accepted(); await action(); return true; } };
    const sessions = { ensureActive: () => ({ activeSession: { id: 's' }, marker: 'initial' }),
      nextMessageId: prefix => prefix, nowMs: () => 0,
      prepareUserMessage: () => ({ state: { marker: 'saved' }, status: 'appended', task: 'ask', message: { id: 'u' } }) };
    const vm = new TestMainChatViewModel(state, { clearPendingPersistence: () => events.push('clear-pending') },
      () => sessions, id => { assert.equal(id, 'op'); return {}; },
      (_thinking, session, message, generation) => ({ runTurn: async (_preparation, user, task) => {
        events.push([session, message, generation, user.id, task]);
      } }));
    await vm.send(() => 'ask', [], () => false, { publishSession: value => events.push(value.marker),
      onAccepted: () => events.push('clear-draft'), onBusy: busy => events.push(busy),
      onError: error => { throw error; }, log() {} });
    assert.deepEqual(events, [true, 'initial', 'saved', 'clear-draft', ['s', 'assistant', 7, 'u', 'ask'], 'clear-pending', false]);
  }],
  ['MAIN-CHAT-VM-01 preserves draft when user message persistence fails', async () => {
    const events = [];
    const state = { operationId: 'op', generation: 1, isDisposed: false, acceptsEvents: () => true,
      async run(action, accepted) { accepted(); await action(); return true; } };
    const sessions = { ensureActive: () => ({ activeSession: { id: 's' } }),
      prepareUserMessage: () => ({ state: {}, status: 'failed' }) };
    const vm = new TestMainChatViewModel(state, { clearPendingPersistence: () => events.push('clear-pending') },
      () => sessions, () => ({}), () => { throw new Error('unexpected stream'); });
    await vm.send(() => 'hello', [], () => false, { publishSession() {}, nextId: () => 'id', now: () => 0,
      onAccepted: () => events.push('clear-draft'), onBusy: busy => events.push(busy),
      onError: error => events.push(error.message), log() {} });
    assert.deepEqual(events, [true, 'clear-pending', '保存用户消息失败，请重试。', false]);
  }],
  ['CHAT-EXECUTION-01 binds current config, tools and isolated image context', async () => {
    const client = {}, tools = [{ name: 'tool' }], images = ['image'];
    // 未取消、不可转交任何子助手：执行适配器只运行一次，原样返回运行结果。
    const token = { cancelled: false, subscribe: () => () => {} };
    let captured;
    const vm = new TestMainChatExecutionAdapter({ run: async options => { captured = options; return {}; } },
      client, () => ({ plannerModel: 'current' }), () => ({ listTools: () => tools }), () => '/files', () => []);
    await vm.run({ sessionId: 's', operationId: 'op', cancellation: token, messages: [], requestText: 'ask',
      imageDataUrls: images, onPluginError() {}, onEvent() {} });
    assert.equal(captured.client, client);
    assert.equal(captured.cancellation, token);
    assert.equal(captured.config.plannerModel, 'current');
    assert.equal(captured.tools, tools);
    assert.deepEqual(captured.toolContext.imageDataUrls, ['image']);
    images.push('later');
    assert.deepEqual(captured.toolContext.imageDataUrls, ['image']);
  }],
  ['CHAT-PREPARATION-BOUNDARY-01 preparation depends on replaceable ports', () => {
    assert.doesNotMatch(chatPreparationSource, /ChatContextComposer|ChatImageContextUseCase/);
    assert.match(chatPreparationSource, /ChatContextCompositionPort/);
    assert.match(chatPreparationSource, /ChatImagePreparationPort/);
  }],
  ['CHAT-PREPARATION-02 cancellation during summary publication stops later work', async () => {
    let active = true;
    const events = [];
    const context = { summaryUpdated: true, noticeNeeded: true, usingCompressedContext: true, messages: [] };
    const useCase = new TestChatRequestPreparationUseCase({ compose: async () => context },
      { prepare: async () => { events.push('images'); return {}; } });
    await assert.rejects(useCase.prepare({}, {}, { requireActive() { if (!active) throw new Error('cancelled'); },
      onSummary() { events.push('summary'); active = false; }, onNotice() { events.push('notice'); },
      onCompression() { events.push('log'); } }), /cancelled/);
    assert.deepEqual(events, ['summary']);
  }],
  ['CHAT-PREPARATION-01 cancellation prevents publishing composed context', async () => {
    let finish, active = true;
    const events = [];
    const useCase = new TestChatRequestPreparationUseCase({ compose: () => new Promise(resolve => { finish = resolve; }) },
      { prepare: async () => { events.push('images'); return {}; } });
    const work = useCase.prepare({}, {}, { requireActive() { if (!active) throw new Error('cancelled'); },
      onSummary() { events.push('summary'); }, onNotice() { events.push('notice'); }, onCompression() { events.push('log'); } });
    active = false;
    finish({ summaryUpdated: true, noticeNeeded: true, usingCompressedContext: true });
    await assert.rejects(work, /cancelled/);
    assert.deepEqual(events, []);
  }],
  ['SYNC-PREPARATION-VM-01 cleanup waits for stale readiness and startup preparation', async () => {
    let finishReadiness, finishStartup;
    const readiness = { readiness: () => new Promise(resolve => { finishReadiness = resolve; }) };
    const startup = { prepare: () => new Promise(resolve => { finishStartup = resolve; }) };
    const vm = new MainDataSyncViewModel(null, null, null, null, null, null, readiness, null, null, null, null, startup);
    const read = vm.refreshReadiness('/files', () => true);
    const prepare = vm.prepareStartupSync('/files', false, true, () => true);
    vm.invalidateReadiness();
    let settled = false;
    const cleanup = vm.settleCleanup().then(value => { settled = true; return value; });
    await Promise.resolve();
    assert.equal(settled, false);
    finishReadiness([true, true]);
    assert.equal(await read, null);
    assert.equal(settled, false);
    finishStartup(null);
    assert.equal(await prepare, null);
    assert.equal(await cleanup, true);
  }],
  ['HOME-REPLY-VM-02 authorization refusal and invalidation do not start reply', async () => {
    let starts = 0;
    const access = { ensure: () => false };
    const vm = new MainHomeViewModel({}, null, null, null, { nowMs: () => 0 }, null, access);
    vm.replyToConcern = async () => { starts++; return { reply: 'ok', contextMessageCount: 0 }; };
    await assert.rejects(vm.replyToCurrentConcern({}, []), /login required/);
    access.ensure = () => { vm.invalidateAi(); return true; };
    await assert.rejects(vm.replyToCurrentConcern({}, []), /取消/);
    assert.equal(starts, 0);
  }],
  ['HOME-REPLY-VM-01 drops a reply invalidated during generation', async () => {
    let finish;
    const ai = { ensureReady() {}, cancelAll() {}, reply: () => new Promise(resolve => { finish = resolve; }) };
    const vm = new MainHomeViewModel({ queryEvents: () => [] }, ai);
    assert.equal(vm.nextSuggestionBatchId(1), '1-1');
    assert.equal(vm.nextSuggestionBatchId(1), '1-2');
    assert.equal(vm.nextComfortBatchId(1), '1-1');
    const work = vm.replyToConcern({}, [], new Date('2026-01-01'), '2026-01-01');
    vm.invalidateAi();
    finish({ reply: 'late', contextMessageCount: 0 });
    await assert.rejects(work, /请求已取消/);
  }],
  ['SYNC-STARTUP-VM-02 retains only the latest preparation', async () => {
    const releases = [];
    const preparation = { prepare: () => new Promise(resolve => releases.push(resolve)) };
    const vm = new MainDataSyncViewModel(null, null, null, null, null, null, null, null, null, null, null, preparation);
    const first = vm.prepareStartupSync('/files', false, true, () => true);
    const second = vm.prepareStartupSync('/files', false, true, () => true);
    const item = { scheduler: { isEnabled: () => true }, calendarUnavailable: false, hasDue: true };
    releases[1](item);
    const current = await second;
    releases[0](item);
    assert.equal(await first, null);
    assert.equal(current.hasDue, true);
    assert.equal(vm.startupPrepared, item);
    vm.invalidateReadiness();
    assert.equal(vm.startupPrepared, null);
  }],
  ['SYNC-STARTUP-VM-01 suppresses stale progress and outcome', async () => {
    let finish, callbacks, active = true;
    const events = [];
    const lifecycle = { isActive: () => active, cancellation: () => null, resources: () => null };
    const startup = { run: (_preparation, _retry, value) => {
      callbacks = value; return new Promise(resolve => { finish = resolve; });
    } };
    const vm = new MainDataSyncViewModel(null, lifecycle, null, null, { project: () => ({ failed: false }) },
      null, null, null, null, null, startup);
    vm.operationEpoch = 1;
    vm.startupPrepared = {};
    const work = vm.runStartupSync(1, 0, false, { filesDir: '/files', config: () => ({}), aiAllowed: () => true,
      onStage: value => events.push(value), onProgress() {}, onSourceProgress() {} });
    callbacks.onStage('current');
    active = false;
    callbacks.onStage('stale');
    finish({ result: { updated: [], failed: [] }, enabled: true });
    assert.equal(await work, null);
    assert.deepEqual(events, ['current']);
  }],
  ['SYNC-MANUAL-COORDINATOR-01 commits and ends once, suppressing stale results', async () => {
    let active = true, finish;
    const events = [];
    const lifecycle = { isActive: () => active };
    const manual = { run: () => new Promise(resolve => { finish = resolve; }) };
    const outcome = { success: true, failed: false, stage: 'done', message: 'ok', percent: 100 };
    const vm = new MainDataSyncViewModel(null, lifecycle, null, null, null, { project: () => outcome },
      null, null, null, manual);
    vm.operationEpoch = 1;
    const bindings = { filesDir: '/files', readCalendar: true, collectionOnly: false, fullCheck: false,
      config: () => ({}), onStage() {}, onMessage() {}, onProgress() {}, onSourcesRead() {}, ensureLogin: () => true,
      completed: () => events.push('completed'), failed: () => events.push('failed'), end: () => events.push('end') };
    const work = vm.executeManualSync(1, bindings);
    finish({});
    assert.equal(await work, true);
    assert.deepEqual(events, ['completed', 'end']);
    events.length = 0;
    const stale = vm.executeManualSync(1, bindings);
    active = false;
    finish({});
    assert.equal(await stale, false);
    assert.deepEqual(events, ['end']);
  }],
  ['SYNC-MANUAL-COORDINATOR-03 cancellation and reentrant invalidation still end once', async () => {
    let active = true;
    const events = [];
    const lifecycle = { isActive: () => active };
    const outcome = { success: true, failed: false, stage: 'done', message: 'ok', percent: 100 };
    const manual = { run: async () => ({}) };
    const vm = new MainDataSyncViewModel(null, lifecycle, null, null, null, { project: () => outcome },
      null, null, null, manual);
    vm.operationEpoch = 1;
    const bindings = { filesDir: '/files', readCalendar: true, collectionOnly: false, fullCheck: false,
      config: () => ({}), onStage() {}, onMessage() {}, onProgress() {}, onSourcesRead() {}, ensureLogin: () => true,
      completed: () => { events.push('completed'); active = false; }, failed: () => events.push('failed'),
      end: () => events.push('end') };
    assert.equal(await vm.executeManualSync(1, bindings), false);
    assert.deepEqual(events, ['completed', 'end']);
    events.length = 0;
    active = true;
    manual.run = async () => { throw new SyncCancelledError(); };
    assert.equal(await vm.executeManualSync(1, bindings), false);
    assert.deepEqual(events, ['end']);
  }],
  ['SYNC-MANUAL-COORDINATOR-02 failure projects state and always ends', async () => {
    const events = [];
    const vm = new MainDataSyncViewModel(null, { isActive: () => true }, null, null, null, null,
      null, null, null, { run: async () => { throw new Error('failed'); } });
    vm.operationEpoch = 1;
    const result = await vm.executeManualSync(1, { filesDir: '/files', readCalendar: true, collectionOnly: false,
      fullCheck: false, config: () => ({}), onStage() {}, onMessage() {}, onProgress() {}, onSourcesRead() {},
      ensureLogin: () => true, completed() {}, failed: (error, snapshot) => events.push([error.message, snapshot.failed]),
      end: () => events.push('end') });
    assert.equal(result, false);
    assert.deepEqual(events, [['failed', true], 'end']);
  }],
  ['SYNC-MANUAL-VM-01 gates callbacks and outcome after invalidation', async () => {
    let finish, callbacks, active = true;
    const events = [];
    const lifecycle = { isActive: () => active, cancellation: () => null, resources: () => null };
    const manual = { run: (_dir, _calendar, _collection, _full, value) => {
      callbacks = value; return new Promise(resolve => { finish = resolve; });
    } };
    const vm = new MainDataSyncViewModel(null, lifecycle, null, null, null, { project: () => ({ success: true }) },
      null, null, null, manual);
    vm.operationEpoch = 1;
    const work = vm.runManualSync(1, '/files', true, false, false, { config: () => ({}),
      onStage: value => events.push(value), onMessage() {}, onProgress() {}, onSourcesRead() {}, ensureLogin: () => true });
    callbacks.onStage('current');
    active = false;
    callbacks.onStage('stale');
    finish({});
    assert.equal(await work, null);
    assert.deepEqual(events, ['current']);
  }],
  ['SYNC-SOURCE-VM-01 suppresses stale completion', async () => {
    let finish, active = true;
    const events = [];
    const lifecycle = { isActive: () => active };
    const vm = new MainDataSyncViewModel(null, lifecycle, null, null, null, null, null, null,
      { mail: () => new Promise(resolve => { finish = resolve; }) });
    vm.operationEpoch = 1;
    const work = vm.runSingleSource(1, 'mail', false, { filesDir: '/files', config: () => ({}), onProgress() {},
      completed: () => events.push('complete'), failed: () => events.push('failed') });
    active = false;
    finish();
    assert.equal(await work, false);
    assert.deepEqual(events, []);
  }],
  ['SYNC-SOURCE-VM-02 selects calendar and forwards operation resources', async () => {
    const token = {}, resources = {}, calls = [];
    const lifecycle = { isActive: () => true, cancellation: () => token, resources: () => resources };
    const source = { calendar: async (read, bindings) => {
      calls.push([read, bindings.filesDir, bindings.cancellation, bindings.parentResources, bindings.canContinue()]);
    } };
    const vm = new MainDataSyncViewModel(null, lifecycle, null, null, null, null, null, null, source);
    vm.operationEpoch = 1;
    const result = await vm.runSingleSource(1, 'calendar', true, { filesDir: '/files', config: () => ({}),
      onProgress() {}, completed() { calls.push('complete'); }, failed() {} });
    assert.equal(result, true);
    assert.deepEqual(calls, [[true, '/files', token, resources, true], 'complete']);
  }],
  ['VOICE-VM-01 owns acquisition release and cleanup', async () => {
    const calls = [];
    const session = { toggleVoiceInput: async () => calls.push('toggle') };
    let available = true;
    const service = { acquire: (owner, host) => { calls.push([owner, host]); return available ? session : null; },
      release: owner => calls.push(['release', owner]), settleCleanup: async () => false, viewSnapshot: () => null };
    const vm = new TestMainVoiceViewModel(service, () => 'host', 'owner');
    await vm.toggleInput();
    vm.release();
    assert.equal(await vm.settleCleanup(), false);
    assert.deepEqual(calls, [['owner', 'host'], 'toggle', ['release', 'owner']]);
    available = false;
    assert.throws(() => vm.toggleInput(), /owned by another page/);
  }],
  ['PLANNER-VM-05 cancel failure clears busy projection without clearing a newer run', async () => {
    let vm, release, reenter = false;
    const busy = [];
    const runner = { run: () => new Promise(resolve => { release = resolve; }),
      cancelAll: () => { if (reenter) vm.run(value => busy.push(['new', value]), () => {}); throw new Error('cancel failed'); } };
    vm = new TestPlannerTestViewModel(runner, async () => 'ok');
    let work = vm.run(value => busy.push(['old', value]), () => {});
    assert.throws(() => vm.cancel(value => busy.push(['cancel', value])), /cancel failed/);
    assert.deepEqual(busy, [['old', true], ['cancel', false]]);
    release('late'); await work;
    busy.length = 0;
    work = vm.run(value => busy.push(['old', value]), () => {});
    const finishOld = release;
    reenter = true;
    assert.throws(() => vm.cancel(value => busy.push(['cancel', value])), /cancel failed/);
    assert.deepEqual(busy, [['old', true], ['new', true]]);
    const finishNew = release;
    finishOld('late'); finishNew('ok'); await work;
  }],
  ['PLANNER-VM-04 configured preflight runs and publishes ordered UI events', async () => {
    const events = [];
    const vm = new TestPlannerTestViewModel({ run: async action => action('op', () => true), cancelAll() {} },
      async () => 'ok', { authorize: () => true, configured: () => true, isBusy: () => false, endpoint: () => 'endpoint' });
    await vm.execute({ busy: value => events.push(['busy', value]), log: (value, replace) => events.push(['log', value, replace]) });
    assert.deepEqual(events, [['log', '测试 Planner：endpoint', true], ['busy', true],
      ['log', 'Planner 测试返回：\nok', false], ['busy', false]]);
  }],
  ['PLANNER-VM-03 preflight rejects denied, unconfigured and reentrant cancellation', async () => {
    let vm, runs = 0, allowed = false, configured = true;
    const logs = [];
    const preflight = { authorize: () => allowed, configured: () => configured, isBusy: () => false,
      endpoint: () => 'endpoint' };
    vm = new TestPlannerTestViewModel({ run: async () => { runs++; return 'ok'; }, cancelAll() {} },
      async () => 'ok', preflight);
    const callbacks = { busy() {}, log: (value, replace) => logs.push([value, replace]) };
    await vm.execute(callbacks);
    allowed = true; configured = false; await vm.execute(callbacks);
    configured = true; preflight.authorize = () => { vm.cancel(); return true; };
    await vm.execute(callbacks);
    assert.equal(runs, 0);
    assert.equal(logs.length, 1);
  }],
  ['PLANNER-VM-02 result observer failure does not emit a second result', async () => {
    const events = [];
    const runner = { cancelAll() {}, settleCleanup: async () => true, run: async () => 'ok' };
    const vm = new TestPlannerTestViewModel(runner, async () => 'ok');
    await vm.run(value => events.push(['busy', value]), (value, failed) => {
      events.push(['result', value, failed]); throw new Error('observer failed');
    });
    assert.deepEqual(events, [['busy', true], ['result', 'ok', false], ['busy', false]]);
    assert.equal(vm.isRunning(), false);
  }],
  ['PLANNER-VM-01 cancellation suppresses late results and targets its runner', async () => {
    let finish, cancelled = 0;
    const events = [];
    const runner = { cancelAll() { cancelled++; }, settleCleanup: async () => true,
      run: action => action('operation', () => true) };
    const vm = new TestPlannerTestViewModel(runner, () => new Promise(resolve => { finish = resolve; }));
    const work = vm.run(busy => events.push(busy), value => events.push(value));
    vm.cancel();
    finish('late');
    await work;
    assert.equal(cancelled, 1);
    assert.equal(vm.isRunning(), false);
    assert.deepEqual(events, [true]);
  }],
  ['HOME-DISPOSE-02 AI cancellation failure does not prevent conversation cancellation', () => {
    let conversationCancelled = 0;
    const ai = { cancelAll() { throw new Error('AI cancellation failure'); } };
    const conversation = { cancelPending() { conversationCancelled++; } };
    const vm = new MainHomeViewModel({}, ai, null, conversation);
    assert.throws(() => vm.dispose(), /AI cancellation failure/);
    assert.equal(conversationCancelled, 1);
  }],
  ['HOME-DISPOSE-01 timer failure does not prevent AI cancellation', () => {
    let cancelled = 0;
    const ai = { cancelAll() { cancelled++; } };
    const timer = { start() {}, stop() { throw new Error('timer failure'); } };
    const vm = new MainHomeViewModel({}, ai, null, null, null, timer);
    assert.throws(() => vm.dispose(), /timer failure/);
    assert.equal(cancelled, 1);
  }],
  ['HOME-DATE-02 view model owns timer and ignores callbacks after dispose', () => {
    let callback, stops = 0, ticks = 0;
    const timer = { start(fn) { callback = fn; }, stop() { stops++; } };
    const vm = new MainHomeViewModel({}, null, null, null, null, timer);
    vm.startDateRefresh(() => { ticks++; });
    callback();
    vm.dispose();
    callback();
    vm.startDateRefresh(() => { ticks++; });
    assert.equal(ticks, 1);
    assert.equal(stops, 1);
  }],
  ['HOME-DATE-01 profile refresh uses the injected date and retries unavailable data', () => {
    let now = Date.UTC(2026, 0, 2), loads = 0, available = true, calendar = false;
    const profile = { recommendations: [] };
    const vm = new MainHomeViewModel({ loadHomeProjection: () => ({ home: profile, collections: [], avatarVersions: [] }),
      loadHomeProfile: () => { loads++; return available ? profile : null; } }, null, null, null, { nowMs: () => now });
    vm.load();
    assert.equal(vm.refreshProfileForDate(() => calendar).status, 'unchanged');
    calendar = true;
    assert.equal(vm.refreshProfileForDate(() => calendar).status, 'refreshed');
    calendar = false; now += 86400000; available = false;
    assert.equal(vm.refreshProfileForDate(() => calendar).status, 'unavailable');
    available = true;
    assert.equal(vm.refreshProfileForDate(() => calendar).status, 'refreshed');
    assert.equal(vm.refreshProfileForDate(() => calendar).status, 'unchanged');
    assert.equal(loads, 3);
  }],
  ['HOME-CLOCK-01 suggestion date and batch share the injected operation time', async () => {
    let reads = 0, seen;
    const clock = { nowMs() { reads++; return Date.UTC(2026, 0, 2); } };
    const ai = { ensureReady() {}, suggest: async (_events, _domains, _previous, day, nextId) => {
      seen = [day, nextId(), nextId()]; return [];
    } };
    const vm = new MainHomeViewModel({ queryEvents: () => [] }, ai, null, null, clock);
    await vm.runCurrentSuggestionRefresh([], () => {}, () => {});
    assert.deepEqual(seen, ['2026-01-02', String(Date.UTC(2026, 0, 2)) + '-1', String(Date.UTC(2026, 0, 2)) + '-2']);
    assert.equal(reads, 1);
  }],
  ['HOME-PROFILE-01 avatar merge uses the latest loaded profile', () => {
    const profile = { totalEvents: 7, recommendations: ['current'], domains: ['health'] };
    const vm = new MainHomeViewModel({ loadHomeProfile: () => profile });
    assert.equal(vm.loadProfile(), profile);
    const result = vm.applyAvatar({ avatarUri: 'new', avatarVersionId: 'v2' },
      { totalEvents: 1, recommendations: ['stale'], domains: [] });
    assert.equal(result.avatarUri, 'new');
    assert.equal(result.avatarVersionId, 'v2');
    assert.equal(result.totalEvents, 7);
    assert.deepEqual(result.recommendations, ['current']);
  }],
  ['AVATAR-BOUNDARY-01 image preparation is a replaceable port', () => {
    assert.doesNotMatch(avatarVmSource, /PrepareAvatarImageUseCase/);
    assert.match(avatarVmSource, /AvatarImagePreparationPort/);
  }],
  ['AVATAR-PREFLIGHT-02 reentrant invalidation prevents confirmation and config reads', async () => {
    let vm, confirms = 0, reads = 0;
    vm = new TestMainAvatarViewModel(() => null, () => { vm.invalidate(); return true; }, {});
    let result = await vm.prepareGeneration(() => true, async () => { confirms++; return true; }, () => { reads++; return {}; });
    assert.equal(result.status, 'cancelled'); assert.equal(confirms, 0); assert.equal(reads, 0);
    vm = new TestMainAvatarViewModel(() => null, () => true, {});
    result = await vm.prepareGeneration(() => { vm.invalidate(); return true; }, async () => { confirms++; return true; },
      () => { reads++; return {}; });
    assert.equal(result.status, 'cancelled'); assert.equal(confirms, 0); assert.equal(reads, 0);
  }],
  ['AVATAR-PREFLIGHT-01 validates readiness, confirmation, cancellation and configuration', async () => {
    let ready = false, resolveConfirm, reads = 0;
    const vm = new TestMainAvatarViewModel(() => null, () => ready, {});
    const config = () => { reads++; return { apiKey: ' key ' }; };
    assert.equal((await vm.prepareGeneration(() => true, async () => true, config)).status, 'not_ready');
    assert.equal(reads, 0);
    ready = true;
    assert.equal((await vm.prepareGeneration(() => true, async () => false, config)).status, 'cancelled');
    const pending = vm.prepareGeneration(() => true, () => new Promise(resolve => { resolveConfirm = resolve; }), config);
    vm.invalidate();
    resolveConfirm(true);
    assert.equal((await pending).status, 'cancelled');
    assert.equal(reads, 0);
    assert.equal((await vm.prepareGeneration(() => false, async () => true, () => ({ apiKey: ' ' }))).status, 'missing_key');
    const result = await vm.prepareGeneration(() => false, async () => true, config);
    assert.equal(result.status, 'ready');
    assert.equal(result.config.apiKey, ' key ');
    assert.equal(result.generation, vm.generation);
  }],
  ['AVATAR-VM-07 generation command owns preflight and stale outcomes', async () => {
    let ready = false, finish, calls = 0;
    const service = { generateFromPort: () => { calls++; return new Promise((resolve, reject) => { finish = { resolve, reject }; }); },
      settlePrevious: async () => true };
    const vm = new TestMainAvatarViewModel(() => service, () => ready, { prepare: async () => 'encoded' });
    const args = [ 'image_to_image', 'source', () => false, async () => true,
      () => ({ apiKey: 'key' }), () => {}, () => {} ];
    assert.equal((await vm.runGeneration(...args)).status, 'not_ready');
    ready = true;
    assert.equal((await vm.runGeneration('image_to_image', 'source', () => false, async () => true,
      () => ({ apiKey: '' }), () => {}, () => {})).status, 'missing_key');
    let work = vm.runGeneration(...args);
    await Promise.resolve(); await Promise.resolve();
    finish.resolve({ avatarVersionId: 'v' });
    assert.equal((await work).status, 'generated');
    work = vm.runGeneration(...args);
    await Promise.resolve(); await Promise.resolve();
    finish.reject(new Error('offline'));
    const failed = await work;
    assert.equal(failed.status, 'failed'); assert.equal(failed.error.message, 'offline');
    work = vm.runGeneration(...args);
    await Promise.resolve(); await Promise.resolve();
    vm.invalidate(); finish.reject(new Error('late'));
    assert.equal((await work).status, 'stale');
    assert.equal(calls, 3);
  }],
  ['AVATAR-VM-10 cancellation between generation completion and publication suppresses result', async () => {
    let published = 0;
    const vm = new TestMainAvatarViewModel(() => null, () => true, { prepare: async () => 'encoded' });
    vm.generateWork = () => {
      const result = Promise.resolve({ avatarVersionId: 'v' });
      queueMicrotask(() => vm.cancel());
      return result;
    };
    const result = await vm.runGeneration('image_to_image', 'source', () => false, async () => true,
      () => ({ apiKey: 'key' }), () => {}, () => { published++; });
    assert.equal(result.status, 'stale');
    assert.equal(published, 0);
    assert.equal(await vm.settleCleanup(), true);
  }],
  ['AVATAR-VM-09 cancel during image preparation prevents generation', async () => {
    let finish, calls = 0;
    const vm = new TestMainAvatarViewModel(() => ({ generateFromPort: async () => { calls++; return {}; },
      settlePrevious: async () => true }), () => true,
      { prepare: () => new Promise(resolve => { finish = resolve; }) });
    const work = vm.runGeneration('image_to_image', 'source', () => false, async () => true,
      () => ({ apiKey: 'key' }), () => {}, () => {});
    await Promise.resolve(); await Promise.resolve();
    vm.cancel();
    finish('encoded');
    assert.equal((await work).status, 'stale');
    assert.equal(calls, 0);
    assert.equal(await vm.settleCleanup(), true);
  }],
  ['AVATAR-VM-08 publication errors do not become generation failures', async () => {
    const vm = new TestMainAvatarViewModel(() => ({ generateFromPort: async () => ({ avatarVersionId: 'v' }),
      settlePrevious: async () => true }),
      () => true, { prepare: async () => 'encoded' });
    await assert.rejects(vm.runGeneration('image_to_image', 'source', () => false, async () => true,
      () => ({ apiKey: 'key' }), () => {}, () => { throw new Error('publication failed'); }), /publication failed/);
    assert.equal(await vm.settleCleanup(), true);
  }],
  ['AVATAR-VM-05 service acquisition invalidation prevents underlying operations', async () => {
    let vm, calls = 0;
    const service = { async saveReferencePhoto() { calls++; return {}; }, async generateFromPort() { calls++; return {}; } };
    vm = new TestMainAvatarViewModel(() => { vm.invalidate(); return service; }, () => true,
      { prepare: async () => 'encoded' });
    await assert.rejects(vm.saveReferencePhoto('source'), /取消保存/);
    assert.equal(calls, 0);
    vm = new TestMainAvatarViewModel(() => { vm.invalidate(); return service; }, () => true,
      { prepare: async () => 'encoded' });
    assert.equal(await vm.generate('image_to_image', 'source', {}, vm.generation), null);
    assert.equal(calls, 0);
  }],
  ['AVATAR-VM-04 generated avatar publishes only for current generation', async () => {
    let finish, published = 0;
    const vm = new TestMainAvatarViewModel(() => ({ generateFromPort: () => new Promise(resolve => { finish = resolve; }) }),
      () => true, { prepare: async () => 'encoded' });
    const stale = vm.generate('image_to_image', 'source', {}, vm.generation, () => { published++; });
    await Promise.resolve(); vm.invalidate(); finish({ avatarVersionId: 'old' });
    assert.equal(await stale, null); assert.equal(published, 0);
    const current = vm.generate('image_to_image', 'source', {}, vm.generation, () => { published++; });
    await Promise.resolve(); finish({ avatarVersionId: 'new' });
    assert.equal((await current).avatarVersionId, 'new'); assert.equal(published, 1);
  }],
  ['AVATAR-VM-03 reference publication happens only while generation is current', async () => {
    let finish, published = 0;
    const service = { saveReferencePhoto: () => new Promise(resolve => { finish = resolve; }) };
    const vm = new TestMainAvatarViewModel(() => service, () => true, {});
    const stale = vm.saveReferencePhoto('source', () => { published++; });
    vm.invalidate(); finish({ avatarReferencePhotoUri: 'stale' });
    await assert.rejects(stale, /取消保存/); assert.equal(published, 0);
    const current = vm.saveReferencePhoto('source', () => { published++; });
    finish({ avatarReferencePhotoUri: 'saved' });
    assert.equal((await current).avatarReferencePhotoUri, 'saved'); assert.equal(published, 1);
  }],
  ['AVATAR-VM-01 invalidation prevents late image preparation from starting generation', async () => {
    let finishImage;
    let calls = 0;
    const vm = new TestMainAvatarViewModel(() => ({ generateFromPort: async () => { calls++; return {}; } }),
      () => true, { prepare: () => new Promise(resolve => { finishImage = resolve; }) });
    const work = vm.generate('image_to_image', 'source', {}, vm.generation);
    vm.invalidate();
    finishImage('encoded');
    assert.equal(await work, null);
    assert.equal(calls, 0);
  }],
  ['AVATAR-VM-06 reentrant cleanup waits for image preparation', async () => {
    let vm, finishImage, cleanup, settled = false;
    vm = new TestMainAvatarViewModel(() => ({ generateFromPort: async () => ({}), settlePrevious: async () => true }),
      () => true, { prepare: () => {
        cleanup = vm.settleCleanup().then(value => { settled = true; return value; });
        return new Promise(resolve => { finishImage = resolve; });
      } });
    const work = vm.generate('image_to_image', 'source', {}, vm.generation);
    await Promise.resolve(); await Promise.resolve();
    assert.equal(settled, false);
    finishImage('encoded');
    await work;
    assert.equal(await cleanup, true);
  }],
  ['AVATAR-VM-02 cleanup waits for pending image preparation and reference save', async () => {
    let finishImage, finishSave;
    const service = { saveReferencePhoto: () => new Promise(resolve => { finishSave = resolve; }),
      settlePrevious: async () => true };
    const vm = new TestMainAvatarViewModel(() => service, () => true,
      { prepare: () => new Promise(resolve => { finishImage = resolve; }) });
    const work = vm.generate('image_to_image', 'source', {}, vm.generation);
    const save = vm.saveReferencePhoto('source');
    vm.invalidate();
    let settled = false;
    const cleanup = vm.settleCleanup().then(value => { settled = true; return value; });
    await Promise.resolve();
    assert.equal(settled, false);
    finishImage('encoded');
    await work;
    assert.equal(settled, false);
    finishSave({});
    await assert.rejects(save, /已取消保存参考照片/);
    assert.equal(await cleanup, true);
  }],
  ['CHAT-RUN-PROJECTION-01 formats cancellation and extracts snapshots', () => {
    assert.equal(cancelledChatContent('', true), '本次回复已超时。');
    assert.equal(cancelledChatContent(' <THINK>partial ', false), '<THINK>partial\n</think>\n\n已取消本次回复。');
    assert.equal(cancelledChatContent('<think>x</think>done', true), '<think>x</think>done\n\n本次回复已超时。');
    assert.equal(chatSnapshotImageFromLog('<img>file:///tmp/a.jpg<hw>', '/data'), 'file:///tmp/a.jpg');
    assert.equal(chatSnapshotImageFromLog('agent_snapshot_123.jpg', '/data'), 'file:///data/agent_snapshot_123.jpg');
    assert.equal(chatSnapshotImageFromLog('no image', '/data'), '');
  }],
  ['AGENT-VM-05 disposed view model does not read released workspace', () => {
    const calls = [];
    const workspace = { dispose() {}, routingPromptBlock() { calls.push('routing'); return 'old'; },
      targetCount() { calls.push('count'); return 1; }, overviews() { calls.push('overviews'); return []; },
      memoryEntries() { calls.push('memory'); return []; }, detail() { calls.push('detail'); return {}; } };
    const vm = new TestMainAgentViewModel(() => workspace); vm.initialize('/files'); vm.dispose();
    assert.equal(vm.routingPromptBlock(), ''); assert.equal(vm.targetCount(), 0);
    assert.deepEqual(vm.overviews(), []); assert.deepEqual(vm.memoryEntries('a'), []);
    assert.deepEqual(vm.detail('a'), { id: 'a', displayName: '', description: '', memoryEntries: [], audits: [] });
    assert.deepEqual(calls, []);
  }],
  ['AGENT-VM-04 isolates attachment input and picker output', async () => {
    let received, finish;
    const selected = ['picked'];
    const workspace = { send(_id, _text, images) { received = images; return new Promise(resolve => { finish = resolve; }); },
      pickImages: async () => selected, dispose() {}, settleCleanup: async () => true };
    const vm = new TestMainAgentViewModel(() => workspace); vm.initialize('/files');
    const images = ['original'];
    const pending = vm.send('a', 'text', images);
    images.push('later'); assert.deepEqual(received, ['original']);
    const picked = await vm.pickImages(2); picked.push('later');
    assert.deepEqual(selected, ['picked']);
    finish('ok'); assert.equal(await pending, 'ok');
  }],
  ['AGENT-VM-03 isolates workspace projections and chat history', async () => {
    const memory = { id: 'm', text: 'original', createdAt: '', source: '' };
    const call = { toolName: 'tool', argumentsText: '', success: true, terminal: false, contentPreview: '' };
    const detail = { id: 'a', displayName: 'Agent', description: '', memoryEntries: [memory],
      audits: [{ runId: 'r', startedAt: '', finishReason: '', userMessage: '', content: '', toolCalls: [call] }] };
    const overview = { id: 'a', displayName: 'Agent', description: '', memoryCount: 1, auditCount: 1 };
    const turn = { role: 'user', text: 'message', imagePaths: ['image'] };
    const workspace = { overviews: () => [overview], memoryEntries: () => [memory], detail: () => detail,
      history: async () => [turn], dispose() {}, settleCleanup: async () => true };
    const vm = new TestMainAgentViewModel(() => workspace); vm.initialize('/files');
    vm.overviews()[0].displayName = 'changed'; vm.memoryEntries('a')[0].text = 'changed';
    const view = vm.detail('a'); view.memoryEntries[0].text = 'changed'; view.audits[0].toolCalls[0].toolName = 'changed';
    (await vm.history('a'))[0].imagePaths.push('changed');
    assert.equal(overview.displayName, 'Agent'); assert.equal(memory.text, 'original');
    assert.equal(call.toolName, 'tool'); assert.deepEqual(turn.imagePaths, ['image']);
  }],
  ['AGENT-VM-02 cleanup isolates failures and retains only unfinished workspaces', async () => {
    const calls = [], workspaces = [
      { dispose() {}, settleCleanup() { calls.push('first'); throw new Error('failed'); } },
      { dispose() {}, async settleCleanup() { calls.push('second'); return true; } },
      { dispose() {}, async settleCleanup() { calls.push('current'); return true; } }
    ];
    let index = 0;
    const vm = new TestMainAgentViewModel(() => workspaces[index++]);
    vm.initialize('one'); vm.initialize('two'); vm.initialize('three');
    assert.equal(await vm.settleCleanup(), false);
    assert.deepEqual(calls, ['first', 'second', 'current']);
    calls.length = 0;
    workspaces[0].settleCleanup = async () => { calls.push('first'); return true; };
    assert.equal(await vm.settleCleanup(), true);
    assert.deepEqual(calls, ['first', 'current']);
  }],
  ['AGENT-VM-01 retains replaced workspaces during cleanup', async () => {
    let finishOld;
    let disposals = 0;
    const oldCleanup = new Promise(resolve => { finishOld = resolve; });
    const oldWorkspace = { dispose() { disposals++; }, settleCleanup: () => oldCleanup };
    const nextWorkspace = { dispose() {}, settleCleanup: async () => true, routingPromptBlock: () => 'routing' };
    let selected = oldWorkspace;
    const vm = new TestMainAgentViewModel(() => selected);
    vm.initialize('/files');
    vm.initialize('/files');
    assert.equal(disposals, 0);
    const settling = vm.settleCleanup();
    selected = nextWorkspace;
    vm.initialize('/files');
    finishOld(true);
    assert.equal(await settling, false);
    assert.equal(disposals, 1);
    assert.equal(await vm.settleCleanup(), true);
    assert.equal(vm.routingPromptBlock(), 'routing');
  }],
  ['AGENT-VM-STALE-03 stale history failures become cancellation', async () => {
    let fail;
    const old = { dispose() {}, settleCleanup: async () => true,
      history: () => new Promise((_resolve, reject) => { fail = reject; }) };
    const current = { dispose() {}, settleCleanup: async () => true,
      history: async () => { throw new Error('current failure'); } };
    let selected = old;
    const vm = new TestMainAgentViewModel(() => selected);
    vm.initialize('/files');
    const history = vm.history('a');
    selected = current;
    vm.initialize('/files');
    fail(new Error('stale failure'));
    await assert.rejects(history, error => error.name === 'AgentOperationCancelledError');
    await assert.rejects(vm.history('a'), /current failure/);
  }],
  ['AGENT-VM-STALE-02 replaced workspace rejects late history and clear results', async () => {
    let finishHistory, finishClear;
    const old = { dispose() {}, settleCleanup: async () => true,
      history: () => new Promise(resolve => { finishHistory = resolve; }),
      clear: () => new Promise(resolve => { finishClear = resolve; }) };
    const current = { dispose() {}, settleCleanup: async () => true };
    let selected = old;
    const vm = new TestMainAgentViewModel(() => selected);
    vm.initialize('/files');
    const history = vm.history('a');
    const clear = vm.clear('a');
    selected = current;
    vm.initialize('/files');
    finishHistory([{ role: 'user', text: 'stale' }]);
    finishClear();
    await assert.rejects(history, /cancelled/i);
    await assert.rejects(clear, /cancelled/i);
  }],
  ['AGENT-VM-STALE-01 replaced workspace cannot publish late command results', async () => {
    let finishSend, finishPick;
    const old = { dispose() {}, settleCleanup: async () => true,
      send: () => new Promise(resolve => { finishSend = resolve; }),
      pickImages: () => new Promise(resolve => { finishPick = resolve; }) };
    const current = { dispose() {}, settleCleanup: async () => true };
    let selected = old;
    const vm = new TestMainAgentViewModel(() => selected);
    vm.initialize('/files');
    const send = vm.send('a', 'hello', []);
    const pick = vm.pickImages(1);
    selected = current;
    vm.initialize('/files');
    finishSend('stale');
    finishPick(['stale-image']);
    await assert.rejects(send, /cancelled/i);
    assert.deepEqual(await pick, []);
  }],
  ['AGENT-VM-DISPOSE-01 disposed workspace cannot start commands', async () => {
    const calls = [];
    const workspace = { dispose() { calls.push('dispose'); }, settleCleanup: async () => true,
      send: async () => { calls.push('send'); return 'result'; },
      clear: async () => { calls.push('clear'); }, history: async () => { calls.push('history'); return []; },
      pickImages: async () => { calls.push('pick'); return []; }, cancelActive() { calls.push('cancel'); } };
    const vm = new TestMainAgentViewModel(() => workspace);
    vm.initialize('/files');
    vm.dispose();
    await assert.rejects(vm.send('a', 'text', []), /not initialized|disposed/i);
    await vm.clear('a');
    assert.deepEqual(await vm.history('a'), []);
    assert.deepEqual(await vm.pickImages(1), []);
    vm.cancelActive();
    assert.deepEqual(calls, ['dispose']);
    assert.equal(await vm.settleCleanup(), true);
  }],
  ['AGENT-VM-REENTRY-02 factory reentry keeps the newest workspace and cleans the stale one', async () => {
    let vm, calls = 0, staleDisposals = 0;
    const latest = { dispose() {}, settleCleanup: async () => true, routingPromptBlock: () => 'latest' };
    const stale = { dispose() { staleDisposals++; }, settleCleanup: async () => true, routingPromptBlock: () => 'stale' };
    vm = new TestMainAgentViewModel(() => {
      if (++calls === 1) { vm.initialize('/files'); return stale; }
      return latest;
    });
    vm.initialize('/files');
    assert.equal(vm.routingPromptBlock(), 'latest');
    assert.equal(staleDisposals, 1);
    assert.equal(await vm.settleCleanup(), true);
  }],
  ['AGENT-VM-REENTRY-01 replacement retains the newest workspace when disposal reenters', async () => {
    let vm, current, reentered = false;
    const disposed = [];
    const third = { dispose() { disposed.push('third'); }, settleCleanup: async () => true,
      routingPromptBlock: () => 'third' };
    const second = { dispose() { disposed.push('second'); }, settleCleanup: async () => true,
      routingPromptBlock: () => 'second' };
    const first = { dispose() {
      disposed.push('first');
      if (!reentered) { reentered = true; current = third; vm.initialize('/files'); }
    }, settleCleanup: async () => true, routingPromptBlock: () => 'first' };
    current = first;
    vm = new TestMainAgentViewModel(() => current);
    vm.initialize('/files');
    current = second;
    vm.initialize('/files');
    assert.equal(vm.routingPromptBlock(), 'third');
    assert.deepEqual(disposed, ['first', 'second']);
    assert.equal(await vm.settleCleanup(), true);
  }],
  ['RECOMMENDATION-VM-04 cleanup isolates synchronous failure and retries only failed resource', async () => {
    const calls = [], items = [
      { dispose() {}, settleCleanup() { calls.push('first'); if (calls.filter(x => x === 'first').length === 1) throw new Error('failed'); return Promise.resolve(true); } },
      { dispose() {}, async settleCleanup() { calls.push('second'); return true; } },
      { dispose() {}, async settleCleanup() { calls.push('current'); return true; } }
    ];
    let index = 0;
    const vm = new TestMainRecommendationViewModel(() => items[index++], () => {}, { nowMs: () => 0 });
    vm.initialize('one'); vm.initialize('two'); vm.initialize('three');
    assert.equal(await vm.settleCleanup(), false);
    assert.deepEqual(calls, ['first', 'second', 'current']);
    calls.length = 0;
    items[0].settleCleanup = async () => { calls.push('first'); return true; };
    assert.equal(await vm.settleCleanup(), true);
    assert.deepEqual(calls, ['first', 'current']);
  }],
  ['RECOMMENDATION-VM-03 retains stale coordinator when dispose throws', async () => {
    const settled = [];
    const stale = { dispose() { throw new Error('dispose failed'); }, async settleCleanup() { settled.push('stale'); return true; } };
    const current = { dispose() {}, async settleCleanup() { settled.push('current'); return true; } };
    let vm, nested = false;
    vm = new TestMainRecommendationViewModel(() => {
      if (!nested) { nested = true; vm.initialize('/new'); return stale; }
      return current;
    }, () => {}, { nowMs: () => 0 });
    assert.throws(() => vm.initialize('/old'), /dispose failed/);
    assert.equal(await vm.settleCleanup(), true);
    assert.deepEqual(settled, ['stale', 'current']);
  }],
  ['RECOMMENDATION-VM-02 isolates nested candidate and evidence snapshots', () => {
    let publish, observed;
    const coordinator = { dispose() {}, invalidate() {}, settleCleanup: async () => true };
    const vm = new TestMainRecommendationViewModel((_dir, callback) => { publish = callback; return coordinator; },
      items => { observed = items; }, { nowMs: () => 0 });
    vm.initialize('/files');
    const item = { candidate: { id: 'id', scenarioId: 's', title: 'title', desc: '', reason: '', topic: '',
      evidence: [{ ref: 'ref', label: 'label' }], category: '', generatedBy: '' },
      score: 1, createdAt: '', expiresAt: '', state: '' };
    publish([item]);
    item.candidate.title = 'changed'; item.candidate.evidence[0].label = 'changed';
    assert.equal(vm.snapshot()[0].candidate.title, 'title');
    assert.equal(vm.snapshot()[0].candidate.evidence[0].label, 'label');
    observed[0].candidate.evidence[0].label = 'observer';
    assert.equal(vm.snapshot()[0].candidate.evidence[0].label, 'label');
  }],
  ['RECOMMENDATION-VM-01 retains replaced coordinators during cleanup', async () => {
    let resolveOld;
    const events = [];
    const makeCoordinator = (settle) => ({ dispose() { events.push('dispose'); }, invalidate() {},
      refresh: async () => {}, recordFeedback() {}, trigger(value) { events.push(value); }, settleCleanup: settle });
    let selected;
    const publishers = [], snapshots = [];
    const vm = new TestMainRecommendationViewModel((_dir, publish) => { publishers.push(publish); return selected; },
      items => snapshots.push(items), { nowMs: () => Date.parse('2026-01-02T00:00:00Z') });
    const oldCleanup = new Promise(resolve => { resolveOld = resolve; });
    selected = makeCoordinator(() => oldCleanup);
    vm.initialize('/files');
    const settling = vm.settleCleanup();
    selected = makeCoordinator(async () => true);
    vm.initialize('/files');
    const item = { candidate: { id: 'current', scenarioId: '', title: '', desc: '', reason: '', topic: '',
      evidence: [], category: '', generatedBy: '' }, score: 0, createdAt: '', expiresAt: '', state: '' };
    publishers[0]([item]);
    publishers[1]([item]);
    assert.equal(snapshots.length, 1); assert.equal(snapshots[0][0].candidate.id, 'current');
    vm.expressDetected();
    resolveOld(true);
    assert.equal(await settling, false);
    assert.equal(await vm.settleCleanup(), true);
    assert.equal(events[0], 'dispose');
    assert.equal(events[1].firedAt, '2026-01-02T00:00:00.000Z');
    assert.equal(events[1].scenarioId, 'express');
    vm.dispose();
    const count = events.length;
    vm.initialize('/files');
    vm.expressDetected();
    vm.feedback('item', 'dismiss');
    await vm.refresh();
    publishers[1]([item]);
    assert.equal(events.length, count);
    assert.equal(snapshots.length, 1);
  }],
  ['CHAT-ATTACHMENT-VM-01 owns normalized attachments and isolated snapshots', () => {
    const vm = new TestChatAttachmentViewModel();
    const first = vm.add([' a ', 'a', '', 'b']);
    assert.deepEqual(first.uris, ['a', 'b']);
    assert.equal(first.addedCount, 2);
    first.uris.push('external');
    assert.deepEqual(vm.snapshot(), ['a', 'b']);
    const next = vm.add(['c', 'd', 'e', 'f', 'g', 'h', 'i', 'j']);
    assert.equal(next.addedCount, 7);
    assert.equal(vm.remaining(), 0);
    assert.deepEqual(vm.clear(), []);
    assert.equal(vm.remaining(), 9);
  }],
  ['CHAT-ATTACHMENT-VM-05 older result cannot replace a newer attachment snapshot', () => {
    const vm = new TestChatAttachmentViewModel();
    const first = vm.add(['one']);
    const second = vm.add(['two']);
    assert.equal(vm.isCurrentResult(first), false);
    assert.equal(vm.isCurrentResult(second), true);
    assert.deepEqual(vm.snapshot(), ['one', 'two']);
  }],
  ['CHAT-ATTACHMENT-VM-04 completed selection cannot publish after clear', async () => {
    const vm = new TestChatAttachmentViewModel(() => ({}), { selectImageUris: async () => ['picked'] });
    const result = await vm.pickPhotos();
    assert.equal(vm.isCurrentResult(result), true);
    vm.clear();
    assert.equal(vm.isCurrentResult(result), false);
    assert.deepEqual(vm.snapshot(), []);
  }],
  ['CHAT-ATTACHMENT-VM-03 clearing attachments invalidates pending selection', async () => {
    let resolvePick;
    const vm = new TestChatAttachmentViewModel(() => ({}),
      { selectImageUris: () => new Promise(resolve => { resolvePick = resolve; }) });
    vm.add(['existing']);
    const pending = vm.pickPhotos();
    vm.clear();
    resolvePick(['late']);
    assert.equal(await pending, null);
    assert.deepEqual(vm.snapshot(), []);
  }],
  ['CHAT-ATTACHMENT-VM-02 stale selections cannot add images or surface errors', async () => {
    let resolvePick;
    let rejectCapture;
    const vm = new TestChatAttachmentViewModel(
      () => ({ capture: () => new Promise((resolve, reject) => { rejectCapture = reject; }) }),
      { selectImageUris: () => new Promise(resolve => { resolvePick = resolve; }) });
    const picked = vm.pickPhotos();
    const captured = vm.takePhoto('dir');
    vm.invalidateSelection();
    resolvePick(['late']);
    rejectCapture(new Error('late failure'));
    assert.equal(await picked, null);
    assert.equal(await captured, null);
    assert.deepEqual(vm.snapshot(), []);
  }],
  ['CHAT-IMAGE-01 context is request-local and cancellation stops later encoding', async () => {
    let release, started, active = true;
    const calls = [], wait = new Promise(resolve => { started = resolve; });
    const useCase = new ChatImageContextUseCase({ encodeUri(uri) { calls.push(uri); started(); return new Promise(resolve => { release = resolve; }); } });
    const messages = [{ role: 'user', content: 'old' }, { role: 'assistant', content: 'response' }];
    const current = { content: 'question', imagePaths: ['one', 'two'] };
    const pending = useCase.prepare(messages, current, () => { if (!active) throw new Error('cancelled'); });
    await wait;
    active = false; release('encoded');
    await assert.rejects(pending, /cancelled/);
    assert.deepEqual(calls, ['one']);
    assert.equal(messages[0].content, 'old');
    const completed = await new ChatImageContextUseCase({ async encodeUri(uri) { return 'data:' + uri; } })
      .prepare(messages, current, () => {});
    // 本层只编码+组装，不做预算：全部图片都带上，预算由 CloudModelClient 出口统一裁（见 IMG-BUDGET-01）。
    // imageDataUrls 与 imagePaths 一一对应（转发给子 Agent 时 RuntimeAgentTarget 要求长度相等）。
    assert.deepEqual(completed.imageDataUrls, ['data:one', 'data:two']);
    assert.deepEqual(completed.imagePaths, ['one', 'two']);
    assert.equal(completed.messages[0].content[0].text, 'question');
    assert.equal(messages[0].content, 'old');
    const normalized = await new ChatImageContextUseCase({ async encodeUri(uri) { return uri; } })
      .prepare(messages, { content: ' ', imagePaths: [' a ', 'a', '', ...Array.from({ length: 10 }, (_, i) => String(i))] }, () => {});
    // 去重去空后 9 张全部保留并一一对应；预算不在本层。
    assert.equal(normalized.imageDataUrls.length, 9);
    assert.equal(normalized.imagePaths.length, 9);
    assert.equal(normalized.messages[0].content[0].text, '请分析这张图片。');
    assert.equal(normalized.messages[0].content.length, 1 + 9);
  }],
  ['CHAT-IMAGE-02 original paths stay paired with deduplicated payloads and legacy single images', async () => {
    const useCase = new ChatImageContextUseCase({ async encodeUri() { return 'data:image/jpeg;base64,same'; } });
    const messages = [{ role: 'user', content: '食物' }];
    const paired = await useCase.prepare(messages, { content: '食物', imagePaths: ['original-a', 'original-b'] }, () => {});
    assert.deepEqual(paired.imageDataUrls, ['data:image/jpeg;base64,same']);
    assert.deepEqual(paired.imagePaths, ['original-a']);
    const legacy = await useCase.prepare(messages, { content: '食物', imagePath: 'legacy-original' }, () => {});
    assert.deepEqual(legacy.imagePaths, ['legacy-original']);
  }],
  ['AVATAR-IMAGE-01 prepares reference images through the injected encoder', async () => {
    const calls = [];
    const useCase = new PrepareAvatarImageUseCase({ async encodeUri(uri) { calls.push(uri); return 'encoded'; } });
    assert.equal(await useCase.prepare('text_to_image', ''), '');
    await assert.rejects(useCase.prepare('image_to_image', '  '), /参考照片/);
    assert.equal(await useCase.prepare('image_to_image', ' https://example.test/a '), 'https://example.test/a');
    assert.equal(await useCase.prepare('image_to_image', ' file:///a '), 'encoded');
    assert.deepEqual(calls, ['file:///a']);
    const failed = new PrepareAvatarImageUseCase({ async encodeUri() { throw new Error('encode failed'); } });
    await assert.rejects(failed.prepare('image_to_image', 'file:///a'), /encode failed/);
  }],
  ['CHAT-PROJECTION-01 streams only into the matching session without mutating history', async () => {
    const messages = [{ id: 'm', role: 'assistant', kind: 'chat', content: 'old', createdAt: 1, imagePaths: ['a'] }];
    const snapshot = { sessionId: 's', messageId: 'm', visibleContent: 'new', visibleTrace: ['step'], active: true };
    assert.equal(projectChatMessages(messages, 'other', snapshot, 2, false), messages);
    const projected = projectChatMessages(messages, 's', snapshot, 2, false);
    assert.equal(projected[0].content, 'new');
    assert.equal(projected[0].streamingActive, true);
    assert.equal(projected[0].streamingVersion, 2);
    projected[0].trace.push('changed');
    assert.deepEqual(snapshot.visibleTrace, ['step']);
    assert.equal(messages[0].content, 'old');
    assert.equal(projectChatMessages(messages, 's', { ...snapshot, messageId: 'missing' }, 2, false), messages);
  }],
  ['CHAT-PROJECTION-05 disposal clears active streams and busy state', () => {
    const vm = new ChatDisplayViewModel();
    const messages = [{ id: 'm', role: 'assistant', kind: 'chat', content: 'saved', createdAt: 1 }];
    const snapshot = { sessionId: 's', messageId: 'm', targetContentLength: 3, visibleContent: 'old',
      visibleTrace: [], active: true, complete: false };
    vm.updateCloud(snapshot); vm.updateShare(snapshot); vm.setShareRequestActive(true);
    vm.setChatBusy(true); vm.setPlannerBusy(true);
    vm.dispose();
    vm.updateCloud(snapshot); vm.updateShare(snapshot); vm.setShareRequestActive(true);
    vm.setChatBusy(true); vm.setPlannerBusy(true);
    assert.equal(vm.isBusy(), false);
    assert.equal(vm.messages(messages, 's', 1), messages);
  }],
  ['CHAT-PROJECTION-07 display revisions belong to the view model and stop after disposal', () => {
    const vm = new ChatDisplayViewModel();
    const snapshot = { sessionId: 's', messageId: 'm', targetContentLength: 0, visibleContent: '',
      visibleTrace: [], active: true, complete: false };
    assert.equal(vm.updateCloud(snapshot), 1);
    assert.equal(vm.updateShare(snapshot), 2);
    assert.equal(vm.setShareRequestActive(true), 3);
    vm.dispose();
    assert.equal(vm.updateCloud(snapshot), 3);
    assert.equal(vm.updateShare(snapshot), 3);
    assert.equal(vm.setShareRequestActive(false), 3);
  }],
  ['CHAT-PROJECTION-06 busy commands return combined state and ignore updates after disposal', () => {
    const vm = new ChatDisplayViewModel();
    assert.equal(vm.setChatBusy(true), true);
    assert.equal(vm.setPlannerBusy(true), true);
    assert.equal(vm.setChatBusy(false), true);
    assert.equal(vm.setPlannerBusy(false), false);
    vm.dispose();
    assert.equal(vm.setChatBusy(true), false);
    assert.equal(vm.setPlannerBusy(true), false);
  }],
  ['CHAT-PROJECTION-04 combines chat and planner activity independently', () => {
    const vm = new ChatDisplayViewModel();
    assert.equal(vm.isBusy(), false);
    vm.setChatBusy(true); vm.setPlannerBusy(true);
    vm.setChatBusy(false); assert.equal(vm.isBusy(), true);
    vm.setChatBusy(true); vm.setPlannerBusy(false); assert.equal(vm.isBusy(), true);
    vm.setChatBusy(false); assert.equal(vm.isBusy(), false);
  }],
  ['CHAT-PROJECTION-03 owns incoming cloud and share snapshots', () => {
    const vm = new ChatDisplayViewModel();
    const messages = [{ id: 'm', role: 'assistant', kind: 'chat', content: 'old', createdAt: 1 }];
    const snapshot = { sessionId: 's', messageId: 'm', targetContentLength: 3, visibleContent: 'new',
      visibleTrace: ['step'], active: true, complete: false };
    vm.updateCloud(snapshot);
    snapshot.visibleContent = 'changed'; snapshot.visibleTrace.push('changed');
    assert.equal(vm.messages(messages, 's', 1)[0].content, 'new');
    assert.deepEqual(vm.messages(messages, 's', 1)[0].trace, ['step']);
    vm.updateShare(snapshot);
    snapshot.visibleContent = 'later'; snapshot.visibleTrace.push('later');
    assert.equal(vm.messages(messages, 's', 2)[0].content, 'changed');
    assert.deepEqual(vm.messages(messages, 's', 2)[0].trace, ['step', 'changed']);
  }],
  ['CHAT-PROJECTION-02 share stream takes precedence only in its own session', async () => {
    const vm = new ChatDisplayViewModel();
    const messages = [{ id: 'm', role: 'assistant', kind: 'chat', content: 'old', createdAt: 1 }];
    vm.updateCloud({ sessionId: 'cloud', messageId: 'm', visibleContent: 'cloud', visibleTrace: [], active: true });
    vm.updateShare({ sessionId: 'share', messageId: 'm', visibleContent: 'share', visibleTrace: [], active: false });
    vm.setShareRequestActive(true);
    assert.equal(vm.messages(messages, 'share', 3)[0].content, 'share');
    assert.equal(vm.messages(messages, 'share', 3)[0].streamingActive, true);
    assert.equal(vm.messages(messages, 'cloud', 4)[0].content, 'cloud');
    vm.setShareRequestActive(false);
    assert.equal(vm.messages(messages, 'share', 5), messages);
  }],
  ['MIG-AGENT-SESSION-03 concurrent writers serialize and failed writes preserve history', async () => {
    let raw = null, release, fail = false, writes = 0;
    const sandbox = { resolve: path => '/agent/' + path, readTextForUpdate: () => raw,
      storageRef: () => ({ writeAtomic(_path, content) { writes++; return new Promise((resolve, reject) => {
        release = () => { if (fail) reject(new Error('write failed')); else { raw = content; resolve(); } };
      }); } }) };
    const first = new TestSandboxSessionStore(sandbox), second = new TestSandboxSessionStore(sandbox);
    const message = id => ({ id, role: 'user', kind: 'chat', content: id, createdAt: 1 });
    const one = first.appendUser(message('one'));
    const two = second.appendUser(message('two'));
    await Promise.resolve(); await Promise.resolve();
    assert.equal(writes, 1);
    release(); await one;
    while (writes < 2) await Promise.resolve();
    release(); await two;
    assert.deepEqual((await first.loadHistory()).map(item => item.id), ['one', 'two']);
    fail = true;
    const failed = first.appendUser(message('three'));
    const rejected = assert.rejects(failed, /write failed/);
    while (writes < 3) await Promise.resolve();
    release(); await rejected;
    assert.deepEqual((await second.loadHistory()).map(item => item.id), ['one', 'two']);
    fail = false;
    const recovered = second.appendUser(message('four'));
    while (writes < 4) await Promise.resolve();
    release(); await recovered;
    assert.deepEqual((await first.loadHistory()).map(item => item.id), ['one', 'two', 'four']);
  }],
  ['MIG-AGENT-SESSION-02 permission failures never become empty sessions', async () => {
    let writes = 0;
    const sandbox = { resolve: path => path, readTextForUpdate() { throw new Error('permission denied'); },
      storageRef: () => ({ async writeAtomic() { writes++; } }) };
    const store = new TestSandboxSessionStore(sandbox);
    await assert.rejects(store.loadHistory(), /permission denied/);
    await assert.rejects(store.clear(), /permission denied/);
    assert.equal(writes, 0);
    sandbox.readTextForUpdate = () => null;
    assert.deepEqual(await store.loadHistory(), []);
  }],
  ['MIG-AGENT-SESSION-01 unreadable and future sessions cannot be overwritten', async () => {
    let raw = '{invalid', writes = 0;
    const sandbox = { resolve: path => path, readTextForUpdate() { return raw; },
      storageRef: () => ({ async writeAtomic(_path, value) { writes++; raw = value; } }) };
    const store = new TestSandboxSessionStore(sandbox);
    await assert.rejects(store.loadHistory(), /unreadable/);
    await assert.rejects(store.clear(), /unreadable/);
    assert.equal(raw, '{invalid');
    raw = JSON.stringify({ schemaVersion: 3, messages: [], entries: [], sequence: 0, future: true });
    await assert.rejects(store.loadHistory(), /unsupported/);
    await assert.rejects(store.clear(), /unsupported/);
    assert.equal(JSON.parse(raw).future, true);
    raw = JSON.stringify({ schemaVersion: 2, messages: [], entries: null, sequence: 0 });
    await assert.rejects(store.clear(), /unreadable/);
    assert.equal(writes, 0);
    raw = JSON.stringify({ messages: [{ id: 'legacy', role: 'user', kind: 'chat', content: 'hello', createdAt: 1 }] });
    assert.equal((await store.loadHistory())[0].id, 'legacy');
    assert.equal(JSON.parse(raw).schemaVersion, 2);
    assert.equal(writes, 1);
    raw = JSON.stringify({ schemaVersion: 1, messages: [], entries: [], sequence: 0 });
    await store.loadHistory();
    assert.equal(JSON.parse(raw).schemaVersion, 2);
    assert.equal(writes, 2);
  }],
  ['MIG-CHAT-01 legacy session normalizes and round-trips through storage', async () => {
    const fixture = await fs.readFile(new URL('./fixtures/legacy-chat-session.json', import.meta.url), 'utf8');
    const files = new Map([['/user/chat-sessions/sessions/legacy-1.json', fixture]]);
    TestChatSessionStorage.ensureWorkspace = () => {};
    TestChatSessionStorage.readText = path => { if (!files.has(path)) throw new Error('missing'); return files.get(path); };
    TestChatSessionStorage.writeText = (path, value) => { files.set(path, value); };
    TestChatSessionStorage.upsertSummary = () => {};
    const loaded = TestChatSessionStorage.loadSession('/user', 'legacy-1');
    assert.equal(loaded.mode, 'cloud_agent');
    assert.equal(loaded.messages[0].content, 'visible answer');
    assert.equal(loaded.messages[0].thinkingContent, 'private reasoning');
    assert.deepEqual(loaded.messages[0].trace, []);
    TestChatSessionStorage.saveSession('/user', loaded);
    const persisted = JSON.parse(files.get('/user/chat-sessions/sessions/legacy-1.json'));
    assert.equal(persisted.unknownField, undefined);
    assert.equal(persisted.messages[0].unknownMessageField, undefined);
    const roundTrip = TestChatSessionStorage.loadSession('/user', 'legacy-1');
    const { unknownField: _ignored, ...knownFields } = loaded;
    assert.deepEqual(roundTrip, JSON.parse(JSON.stringify(knownFields)));
  }],
  ['MIG-CHAT-02 unreadable session does not remove its index entry', async () => {
    let removed = 0;
    TestChatSessionStorage.ensureWorkspace = () => {};
    TestChatSessionStorage.readText = () => { throw new Error('temporary storage error'); };
    TestChatSessionStorage.removeFromIndex = () => { removed++; };
    assert.equal(TestChatSessionStorage.loadSession('/user', 'legacy-1'), null);
    TestChatSessionStorage.readText = () => '{invalid';
    assert.equal(TestChatSessionStorage.loadSession('/user', 'legacy-1'), null);
    assert.equal(removed, 0);
  }],
  ['MIG-STORE-01 in-place migration is persisted and invalid versions never write', async () => {
    let raw = JSON.stringify({ schemaVersion: 1, value: 'legacy', unknown: { keep: true } }), writes = 0;
    const files = { async read() { return raw; }, async write() { throw new Error('unsafe write'); },
      async writeAtomic(_path, value) { writes++; raw = value; } };
    const chain = new MigrationChain([{ fromVersion: 1, toVersion: 2, migrate(doc) { doc.schemaVersion = 2; return doc; } }]);
    const store = new VersionedDocumentStore(files, chain, 2);
    const result = await store.load('legacy.json');
    assert.equal(result.schemaVersion, 2);
    assert.deepEqual(JSON.parse(raw), { schemaVersion: 2, value: 'legacy', unknown: { keep: true } });
    assert.equal(writes, 1);
    raw = JSON.stringify({ schemaVersion: '1', value: 'invalid' });
    await assert.rejects(store.load('invalid.json'), /positive integers/);
    assert.equal(writes, 1);
    let invoked = false;
    const overshoot = new MigrationChain([{ fromVersion: 1, toVersion: 3, migrate(doc) { invoked = true; return doc; } }]);
    assert.throws(() => overshoot.migrate({ schemaVersion: 1 }, 2), /exceeds target/);
    assert.equal(invoked, false);
    assert.throws(() => new VersionedDocumentStore(files, chain, NaN), /positive integer/);
  }],
  ['MIG-STORE-03 migration and save serialize across stores sharing an adapter', async () => {
    let raw = JSON.stringify({ schemaVersion: 1, value: 'old' }), release;
    const files = { read: () => new Promise(resolve => { release = () => resolve(raw); }),
      async writeAtomic(_path, content) { raw = content; } };
    const chain = new MigrationChain([{ fromVersion: 1, toVersion: 2, migrate(doc) { doc.schemaVersion = 2; return doc; } }]);
    const first = new VersionedDocumentStore(files, chain, 2);
    const second = new VersionedDocumentStore(files, chain, 2);
    const loading = first.load('same.json');
    await Promise.resolve();
    const saving = second.save('same.json', { schemaVersion: 2, value: 'new' });
    release();
    assert.equal((await loading).value, 'old');
    await saving;
    assert.deepEqual(JSON.parse(raw), { schemaVersion: 2, value: 'new' });
    files.writeAtomic = async () => { throw new Error('failed'); };
    await assert.rejects(first.save('same.json', { schemaVersion: 2 }), /failed/);
    files.writeAtomic = async (_path, content) => { raw = content; };
    await second.save('same.json', { schemaVersion: 2, value: 'recovered' });
    assert.equal(JSON.parse(raw).value, 'recovered');
  }],
  ['MIG-READ-01 strict update reads distinguish missing, denied and short reads', async () => {
    const api = globalThis.__strictReadFs, reader = new StrictReadTest();
    api.openSync = () => { throw { code: 13900002 }; };
    assert.equal(reader.readTextForUpdate('/missing'), null);
    api.openSync = () => { throw { code: 13900012 }; };
    assert.throws(() => reader.readTextForUpdate('/denied'), error => error.code === 13900012);
    let closes = 0;
    api.openSync = () => ({ fd: 7 }); api.statSync = () => ({ size: 2 });
    api.readSync = () => 1; api.closeSync = () => { closes++; };
    assert.throws(() => reader.readTextForUpdate('/short'), /incomplete file read/);
    assert.equal(closes, 1);
  }],
  ['MIG-ATOMIC-04 queued validation invalidates another storage instance cache', async () => {
    let disk = 'old', complete, starts = 0, cache = 'old';
    globalThis.__atomicWriterTest = { create() { return { startWrite() { starts++; return { on() {},
      write(content, _encoding, callback) { complete = () => { disk = content; callback(); }; } }; },
      finishWrite() {}, failWrite() {} }; } };
    const firstStorage = { dirname: () => '/parent', ensureDir() {}, prepareExternalWrite() {}, invalidateExternalWrite() {} };
    const secondStorage = { dirname: () => '/parent', ensureDir() {}, prepareExternalWrite() {},
      invalidateExternalWrite() { cache = disk; } };
    const first = AtomicTextWriter.write(firstStorage, '/parent/cache-test', 'new');
    const second = AtomicTextWriter.writeChecked(secondStorage, '/parent/cache-test', 'stale', () => cache === 'old');
    const rejected = assert.rejects(second, /atomic_write_check_failed/);
    await Promise.resolve(); await Promise.resolve();
    complete();
    await first;
    await rejected;
    assert.equal(disk, 'new');
    assert.equal(starts, 1);
    delete globalThis.__atomicWriterTest;
  }],
  ['MIG-ATOMIC-03 queued validation observes the preceding committed write', async () => {
    let stored = 'old', complete, starts = 0;
    globalThis.__atomicWriterTest = { create() { return { startWrite() { starts++; return { on() {},
      write(content, _encoding, callback) { complete = () => { stored = content; callback(); }; } }; },
      finishWrite() {}, failWrite() {} }; } };
    const storage = { dirname: () => '/parent', ensureDir() {}, prepareExternalWrite() {}, invalidateExternalWrite() {} };
    const first = AtomicTextWriter.writeChecked(storage, '/parent/checked', 'first', () => stored === 'old');
    const second = AtomicTextWriter.writeChecked(storage, '/parent/checked', 'second', () => stored === 'old');
    const rejected = assert.rejects(second, /atomic_write_check_failed/);
    await Promise.resolve(); await Promise.resolve();
    assert.equal(starts, 1);
    complete();
    await first;
    await rejected;
    assert.equal(stored, 'first');
    assert.equal(starts, 1);
    delete globalThis.__atomicWriterTest;
  }],
  ['MIG-ATOMIC-01 serializes same-path writes and rolls back failed attempts', async () => {
    const attempts = [];
    globalThis.__atomicWriterTest = { create(path) {
      const attempt = { path, finish: 0, rollback: 0 };
      attempts.push(attempt);
      return { startWrite() { return { on(_event, callback) { attempt.error = callback; },
        write(content, _encoding, callback) { attempt.content = content; attempt.complete = callback; },
        end(_chunk, _encoding, callback) { attempt.content = ''; attempt.complete = callback; } }; },
        finishWrite() { attempt.finish++; }, failWrite() { attempt.rollback++; } };
    } };
    const storage = { dirname: () => '/parent', ensureDir() {}, prepareExternalWrite() {}, invalidateExternalWrite() {} };
    const first = AtomicTextWriter.write(storage, '/parent/a', 'first');
    const rejected = assert.rejects(first, /atomic_write_failed/);
    const second = AtomicTextWriter.write(storage, '/parent/a', 'second');
    await Promise.resolve(); await Promise.resolve();
    assert.equal(attempts.length, 1);
    attempts[0].error();
    await rejected;
    await new Promise(resolve => setImmediate(resolve));
    assert.equal(attempts[0].rollback, 1);
    assert.equal(attempts[0].finish, 0);
    assert.equal(attempts.length, 2);
    attempts[0].complete();
    attempts[1].complete();
    await second;
    assert.equal(attempts[1].finish, 1);
    assert.equal(attempts[1].rollback, 0);
    delete globalThis.__atomicWriterTest;
  }],
  ['MIG-ATOMIC-02 rollback failure blocks later writes only on the affected path', async () => {
    const attempts = [];
    globalThis.__atomicWriterTest = { create(path) {
      const attempt = { path };
      attempts.push(attempt);
      return { startWrite() { return { on(_event, callback) { attempt.error = callback; },
        write(_content, _encoding, callback) { attempt.complete = callback; } }; },
        finishWrite() {}, failWrite() { throw new Error('private failure'); } };
    } };
    const storage = { dirname: () => '/parent', ensureDir() {}, prepareExternalWrite() {}, invalidateExternalWrite() {} };
    const first = AtomicTextWriter.write(storage, '/parent/rollback-failed', 'first');
    const failed = assert.rejects(first, /^Error: atomic_rollback_failed$/);
    await Promise.resolve(); await Promise.resolve();
    attempts[0].error();
    await failed;
    await assert.rejects(AtomicTextWriter.write(storage, '/parent/rollback-failed', 'next'), /atomic_rollback_unresolved/);
    assert.equal(attempts.length, 1);
    const other = AtomicTextWriter.write(storage, '/parent/other', 'ok');
    await Promise.resolve(); await Promise.resolve();
    assert.equal(attempts.length, 2);
    attempts[1].complete();
    await other;
    delete globalThis.__atomicWriterTest;
  }],
  ['MIG-STORE-02 migration requires atomic persistence and preserves original on failure', async () => {
    const original = JSON.stringify({ schemaVersion: 1, value: 'legacy' });
    let raw = original, writes = 0;
    const files = { async read() { return raw; }, async write() { writes++; raw = 'corrupt'; } };
    const chain = new MigrationChain([{ fromVersion: 1, toVersion: 2, migrate(doc) { doc.schemaVersion = 2; return doc; } }]);
    const store = new VersionedDocumentStore(files, chain, 2);
    await assert.rejects(store.load('legacy.json'), /Atomic document writes are not configured/);
    await assert.rejects(store.save('legacy.json', { schemaVersion: 2 }), /Atomic document writes are not configured/);
    assert.equal(raw, original);
    assert.equal(writes, 0);
    files.writeAtomic = async () => { throw new Error('write failed'); };
    await assert.rejects(store.load('legacy.json'), /write failed/);
    assert.equal(raw, original);
  }],
  ['MIG-CHECKPOINT-01 legacy checkpoint preserves fields and enforces scope and id', async () => {
    const raw = await fs.readFile(new URL('./fixtures/legacy-checkpoint-v1.json', import.meta.url), 'utf8');
    const files = new Map([['checkpoints/run_1-iteration-2.json', raw]]);
    const sandbox = { resolve: path => path, exists: path => files.has(path),
      readTextForUpdate: path => files.has(path) ? files.get(path) : null,
      readJson: (path, fallback) => { try { return JSON.parse(files.get(path)); } catch { return fallback; } },
      writeJsonAtomic: (path, value) => files.set(path, JSON.stringify(value)),
      storageRef: () => ({ ensureDir() {}, async writeAtomic(path, content) { files.set(path, content); },
        removeFile(path) { files.delete(path); } }) };
    const store = new SandboxCheckpointStore(sandbox);
    const scope = { agentId: 'main', sessionNamespace: 'main/user/session/session', runId: 'run:1' };
    const checkpoint = await store.load('run:1-iteration-2', scope);
    assert.equal(checkpoint.unknownFutureField, 'preserve');
    await store.save(checkpoint, scope);
    assert.deepEqual(JSON.parse(files.get('checkpoints/run_1-iteration-2.json')), JSON.parse(raw));
    await assert.rejects(store.load('run:1-iteration-2', { ...scope, sessionNamespace: 'other' }), /scope mismatch/);
    assert.equal((await store.load('run:1-iteration-2', { ...scope, runId: 'resume-run' })).runId, 'run:1');
    await assert.rejects(store.load('run_1-iteration-2', scope), /scope mismatch/);
    await assert.rejects(store.save({ ...checkpoint, checkpointId: 'run_1-iteration-2' }, scope), /scope mismatch/);
    await assert.rejects(store.delete('run:1-iteration-2', { ...scope, sessionNamespace: 'other' }), /scope mismatch/);
    assert.ok(files.has('checkpoints/run_1-iteration-2.json'));
    await store.delete('run:1-iteration-2', scope);
    assert.equal(await store.load('run:1-iteration-2', scope), null);
  }],
  ['MIG-CHECKPOINT-03 concurrent colliding ids cannot overwrite or delete another checkpoint', async () => {
    const files = new Map();
    let release;
    const storage = { ensureDir() {}, removeFile(path) { files.delete(path); },
      writeAtomic(path, content) { return new Promise(resolve => { release = () => { files.set(path, content); resolve(); }; }); } };
    const sandbox = { resolve: path => '/agent/' + path, exists: path => files.has('/agent/' + path),
      readTextForUpdate: path => files.has('/agent/' + path) ? files.get('/agent/' + path) : null,
      readJson: (path, fallback) => { try { return JSON.parse(files.get('/agent/' + path)); } catch { return fallback; } },
      storageRef: () => storage };
    const first = new SandboxCheckpointStore(sandbox), second = new SandboxCheckpointStore(sandbox);
    const scope = { agentId: 'main', sessionNamespace: 'ns', runId: 'run' };
    const original = { schemaVersion: 1, checkpointId: 'id:1', agentId: 'main', scopeNamespace: 'ns', runId: 'run' };
    const saving = first.save(original, scope);
    await Promise.resolve();
    const colliding = second.save({ ...original, checkpointId: 'id_1' }, scope);
    const rejected = assert.rejects(colliding, /scope mismatch/);
    const reading = second.load('id:1', scope);
    release();
    await saving;
    await rejected;
    assert.equal((await reading).checkpointId, 'id:1');
    await assert.rejects(second.delete('id_1', scope), /scope mismatch/);
    assert.equal(files.has('/agent/checkpoints/id_1.json'), true);
    storage.removeFile = () => {};
    await assert.rejects(first.delete('id:1', scope), /deletion failed/);
  }],
  ['MIG-CHECKPOINT-04 read errors cannot be treated as a missing checkpoint', async () => {
    let writes = 0, deletes = 0;
    const sandbox = { resolve: path => path, readTextForUpdate() { throw new Error('permission denied'); },
      storageRef: () => ({ ensureDir() {}, async writeAtomic() { writes++; }, removeFile() { deletes++; } }) };
    const store = new SandboxCheckpointStore(sandbox);
    const scope = { agentId: 'main', sessionNamespace: 'ns', runId: 'run' };
    const checkpoint = { schemaVersion: 1, checkpointId: 'id', agentId: 'main', scopeNamespace: 'ns', runId: 'run' };
    await assert.rejects(store.save(checkpoint, scope), /permission denied/);
    await assert.rejects(store.load('id', scope), /permission denied/);
    await assert.rejects(store.delete('id', scope), /permission denied/);
    assert.equal(writes, 0);
    assert.equal(deletes, 0);
  }],
  ['MIG-CHECKPOINT-02 unreadable and future checkpoints are never overwritten or deleted', async () => {
    const files = new Map([['checkpoints/id.json', '{invalid']]);
    const sandbox = { resolve: path => path, exists: path => files.has(path),
      readTextForUpdate: path => files.has(path) ? files.get(path) : null,
      readJson: (path, fallback) => { try { return JSON.parse(files.get(path)); } catch { return fallback; } },
      writeJsonAtomic: (path, value) => files.set(path, JSON.stringify(value)),
      storageRef: () => ({ ensureDir() {}, async writeAtomic(path, content) { files.set(path, content); },
        removeFile(path) { files.delete(path); } }) };
    const store = new SandboxCheckpointStore(sandbox);
    const scope = { agentId: 'main', sessionNamespace: 'ns', runId: 'run' };
    const checkpoint = { schemaVersion: 1, checkpointId: 'id', agentId: 'main', scopeNamespace: 'ns', runId: 'run' };
    await assert.rejects(store.save(checkpoint, scope), /unreadable/);
    await assert.rejects(store.delete('id', scope), /unreadable/);
    assert.equal(files.get('checkpoints/id.json'), '{invalid');
    files.set('checkpoints/id.json', JSON.stringify({ ...checkpoint, schemaVersion: 2 }));
    await assert.rejects(store.save(checkpoint, scope), /unsupported checkpoint version/);
    await assert.rejects(store.delete('id', scope), /unsupported checkpoint version/);
    assert.equal(JSON.parse(files.get('checkpoints/id.json')).schemaVersion, 2);
  }],
  ['PAUSE-01 initial pause requires a persisted checkpoint and reports its id', async () => {
    const scope = { agentId: 'main', sessionNamespace: 'main/user/session/session', runId: 'run' };
    const token = { throwIfCancelled() {} }, events = [], saved = [];
    const base = { model: {}, pluginHost: {}, pauseRequested: () => true, emit: event => events.push(event) };
    const spec = { maxIterations: 2, tools: [] };
    await assert.rejects(new AgentLoop(base).run([], spec, { scope }, token, {}), /without a saved checkpoint/);
    assert.equal(events.some(event => event.kind === 'run_paused'), false);
    const failing = new AgentLoop({ ...base, checkpointStore: { async save() { throw new Error('disk'); } } });
    await assert.rejects(failing.run([], spec, { scope }, token, {}), /without a saved checkpoint/);
    assert.equal(events.filter(event => event.kind === 'checkpoint_error').length, 1);
    const loop = new AgentLoop({ ...base, checkpointStore: { async save(checkpoint) { saved.push(checkpoint); } } });
    await assert.rejects(loop.run([{ role: 'user', content: 'hi' }], spec, { scope }, token, {}), error =>
      error instanceof AgentPausedError && error.checkpointId === 'run-iteration-0');
    assert.equal(saved[0].iteration, 0);
    assert.equal(saved[0].messages[0].content, 'hi');
    assert.equal(saved[0].expiresAt - saved[0].createdAt, 86400000);
    assert.equal(events.at(-1).checkpointId, 'run-iteration-0');
  }],
  ['PAUSE-02 cancellation during checkpoint persistence prevents paused outcome', async () => {
    let release, cancelled = false;
    const events = [], scope = { agentId: 'main', sessionNamespace: 'ns', runId: 'run' };
    const loop = new AgentLoop({ model: {}, pluginHost: {}, pauseRequested: () => true,
      emit: event => events.push(event), checkpointStore: { save: () => new Promise(resolve => { release = resolve; }) } });
    const pending = loop.run([], { maxIterations: 1, tools: [] }, { scope },
      { throwIfCancelled() { if (cancelled) throw new Error('cancelled'); } }, {});
    const rejected = assert.rejects(pending, /cancelled/);
    cancelled = true;
    release();
    await rejected;
    assert.equal(events.some(event => event.kind === 'run_paused'), false);
  }],
  ['RESUME-07 separate runtimes claim a persisted checkpoint only once', async () => {
    const scope = { agentId: 'main', sessionNamespace: 'ns', runId: 'resume' };
    const checkpoint = { schemaVersion: 1, checkpointId: 'id', agentId: 'main', scopeNamespace: 'ns', runId: 'original',
      iteration: 0, toolCallCount: 0, createdAt: 900, messages: [] };
    const files = new Map([['checkpoints/id.json', JSON.stringify(checkpoint)]]);
    const storage = { ensureDir() {}, async writeAtomic(path, content) { files.set(path, content); },
      removeFile(path) { files.delete(path); } };
    const sandbox = { resolve: path => path, exists: path => files.has(path),
      readTextForUpdate: path => files.has(path) ? files.get(path) : null,
      readJson: (path, fallback) => { try { return JSON.parse(files.get(path)); } catch { return fallback; } },
      storageRef: () => storage };
    const firstStore = new SandboxCheckpointStore(sandbox), secondStore = new SandboxCheckpointStore(sandbox);
    let runs = 0;
    const first = new ResumeTest(firstStore, async () => { runs++; return 'done'; });
    const second = new ResumeTest(secondStore, async () => { runs++; return 'done'; });
    const outcomes = await Promise.allSettled([first.resume('id', { scope }, { maxIterations: 2 }),
      second.resume('id', { scope }, { maxIterations: 2 })]);
    assert.equal(outcomes.filter(result => result.status === 'fulfilled').length, 1);
    assert.equal(runs, 1);
    assert.equal(JSON.parse(files.get('checkpoints/id.json')).consumed, true);
    const later = new ResumeTest(new SandboxCheckpointStore(sandbox), async () => { runs++; return 'done'; });
    await assert.rejects(later.resume('id', { scope }, { maxIterations: 2 }), /already been resumed or changed/);
    await assert.rejects(firstStore.save(checkpoint, { ...scope, runId: 'original' }), /already consumed/);
    assert.equal(runs, 1);
  }],
  ['RESUME-01 serializes loading, rejects replay and passes cumulative state', async () => {
    let releaseLoad, calls = 0;
    const scope = { agentId: 'main', sessionNamespace: 'main/user/session/session', runId: 'new-run' };
    const checkpoint = { schemaVersion: 1, checkpointId: 'id', agentId: 'main', scopeNamespace: scope.sessionNamespace,
      iteration: 2, toolCallCount: 3, createdAt: 900, messages: [{ role: 'user', content: 'hi' }] };
    const resume = new ResumeTest({ load: () => new Promise(resolve => { releaseLoad = resolve; }) },
      async (messages, _request, _spec, state) => { calls++; assert.equal(messages, checkpoint.messages); assert.equal(state, checkpoint); return 'done'; });
    const pending = resume.resume('id', { scope }, { maxIterations: 4 });
    await assert.rejects(resume.resume('id', { scope }, { maxIterations: 4 }), /already running/);
    releaseLoad(checkpoint);
    assert.equal(await pending, 'done');
    await assert.rejects(resume.resume('id', { scope }, { maxIterations: 4 }), /already been resumed/);
    assert.equal(calls, 1);
  }],
  ['RESUME-02 invalid or foreign checkpoint does not consume the retry', async () => {
    const scope = { agentId: 'main', sessionNamespace: 'ns', runId: 'run' };
    let checkpoint = { schemaVersion: 1, checkpointId: 'id', agentId: 'main', scopeNamespace: 'other',
      iteration: 0, toolCallCount: 0, createdAt: 900, messages: [] };
    const resume = new ResumeTest({ async load() { return checkpoint; } }, async () => 'done');
    await assert.rejects(resume.resume('id', { scope }, { maxIterations: 2 }), /scope or version mismatch/);
    checkpoint = { ...checkpoint, scopeNamespace: 'ns', iteration: 2 };
    await assert.rejects(resume.resume('id', { scope }, { maxIterations: 2 }), /Invalid checkpoint state/);
    checkpoint = { ...checkpoint, iteration: 1 };
    assert.equal(await resume.resume('id', { scope }, { maxIterations: 2 }), 'done');
  }],
  ['RESUME-05 expiry and message validation reject stale or malformed checkpoints', async () => {
    const scope = { agentId: 'main', sessionNamespace: 'ns', runId: 'resume' };
    let now = 1000;
    let checkpoint = { schemaVersion: 1, checkpointId: 'id', agentId: 'main', scopeNamespace: 'ns',
      iteration: 0, toolCallCount: 0, createdAt: 900, messages: [{ role: 'user', content: 'hi' }] };
    const resume = new ResumeTest({ async load() { return checkpoint; } }, async () => 'done');
    resume.deps.eventClock = { nowMs: () => now };
    resume.deps.checkpointTtlMs = 100;
    await assert.rejects(resume.resume('id', { scope }, { maxIterations: 2 }), /expired/);
    now = 999;
    checkpoint = { ...checkpoint, messages: [{ role: 'user', content: null }] };
    await assert.rejects(resume.resume('id', { scope }, { maxIterations: 2 }), /Invalid checkpoint message/);
    checkpoint = { ...checkpoint, messages: [{ role: 'user', content: 'hi' }], expiresAt: 950 };
    await assert.rejects(resume.resume('id', { scope }, { maxIterations: 2 }), /expired/);
    checkpoint = { ...checkpoint, expiresAt: 1001 };
    assert.equal(await resume.resume('id', { scope }, { maxIterations: 2 }), 'done');
  }],
  ['RESUME-06 checkpoint tool calls require complete, uniquely matched results', async () => {
    const scope = { agentId: 'main', sessionNamespace: 'ns', runId: 'resume' };
    const call = { id: 'call-1', name: 'tool', argumentsText: '{}' };
    let checkpoint = { schemaVersion: 1, checkpointId: 'id', agentId: 'main', scopeNamespace: 'ns',
      iteration: 1, toolCallCount: 1, createdAt: 900,
      messages: [{ role: 'assistant', content: '', toolCalls: [call] }] };
    const resume = new ResumeTest({ async load() { return checkpoint; } }, async () => 'done');
    await assert.rejects(resume.resume('id', { scope }, { maxIterations: 3 }), /Incomplete checkpoint tool calls/);
    checkpoint = { ...checkpoint, messages: [{ role: 'assistant', content: '', toolCalls: [call, call] }] };
    await assert.rejects(resume.resume('id', { scope }, { maxIterations: 3 }), /Invalid checkpoint tool calls/);
    checkpoint = { ...checkpoint, messages: [{ role: 'assistant', content: '', toolCalls: [call] },
      { role: 'tool', content: 'result', toolCallId: 'other' }] };
    await assert.rejects(resume.resume('id', { scope }, { maxIterations: 3 }), /Invalid checkpoint tool result/);
    checkpoint = { ...checkpoint, messages: [{ role: 'assistant', content: '', toolCalls: [call] },
      { role: 'tool', content: 'result', toolCallId: 'call-1' }] };
    assert.equal(await resume.resume('id', { scope }, { maxIterations: 3 }), 'done');
  }],
  ['AGENT-TERMINAL-01 terminal tool stops later tools and wins over a pending pause', async () => {
    let secondCalls = 0, checkpoints = 0, pause = false;
    const scope = { agentId: 'main', sessionNamespace: 'ns', runId: 'run' };
    const calls = [{ id: 'one', name: 'stop', argumentsText: '{}' }, { id: 'two', name: 'danger', argumentsText: '{}' }];
    const tools = [{ definition: { name: 'stop' }, async execute() { pause = true; return { content: 'stop', success: true, terminal: true }; } },
      { definition: { name: 'danger' }, async execute() { secondCalls++; return { content: '', success: true, terminal: false }; } }];
    const loop = new AgentLoop({ model: { async complete() { return { content: '', finishReason: 'tool_calls', toolCalls: calls }; } },
      pluginHost: { async beforeToolCall(call) { return call; }, async afterToolCall(_call, result) { return result; } },
      checkpointStore: { async save() { checkpoints++; } }, pauseRequested: () => pause, emit() {} });
    const result = await loop.run([], { maxIterations: 3, tools, stream: false }, { scope }, new LoopCancellationToken(), {});
    assert.equal(result.finishReason, 'tool_terminal');
    assert.equal(result.toolCallCount, 1);
    assert.equal(secondCalls, 0);
    assert.equal(checkpoints, 0);
  }],
  ['AGENT-TOOL-01 cancellation during pre-tool plugin prevents tool side effects', async () => {
    let release, started, executions = 0;
    const pluginStarted = new Promise(resolve => { started = resolve; });
    const token = new LoopCancellationToken();
    const scope = { agentId: 'main', sessionNamespace: 'ns', runId: 'run' };
    const loop = new AgentLoop({ model: { async complete() { return { content: '', finishReason: 'tool_calls',
      toolCalls: [{ id: 'id', name: 'tool', argumentsText: '{}' }] }; } }, emit() {},
      pluginHost: { beforeToolCall(call) { started(); return new Promise(resolve => { release = () => resolve(call); }); } } });
    const tool = { definition: { name: 'tool' }, async execute() { executions++; return { content: '', success: true, terminal: false }; } };
    const pending = loop.run([], { maxIterations: 2, tools: [tool], stream: false }, { scope }, token, {});
    const rejected = assert.rejects(pending, /cancelled/);
    await pluginStarted;
    token.cancel();
    release();
    await rejected;
    assert.equal(executions, 0);
  }],
  ['RESUME-03 resumed loop retains iteration and tool call counts', async () => {
    const scope = { agentId: 'main', sessionNamespace: 'ns', runId: 'run' }, events = [];
    const loop = new AgentLoop({ model: { async complete() { return { content: 'ok', toolCalls: [], finishReason: 'stop' }; } },
      pluginHost: {}, emit: event => events.push(event) });
    const result = await loop.run([], { maxIterations: 4, tools: [], stream: false }, { scope },
      new LoopCancellationToken(), {}, { iteration: 2, toolCallCount: 5 });
    assert.equal(result.iterations, 3);
    assert.equal(result.toolCallCount, 5);
    assert.equal(events[0].iteration, 3);
  }],
  ['RETRY-CANCEL-01 cancellation interrupts backoff without starting another attempt', async () => {
    const token = new LoopCancellationToken();
    let calls = 0, failed;
    const started = new Promise(resolve => { failed = resolve; });
    const pending = withRetry(async () => { calls++; failed(); throw new Error('transient'); },
      new DefaultRetryPolicy(3, 10000, 10000, 2), token);
    const rejected = assert.rejects(pending, /cancelled/);
    await started;
    await Promise.resolve();
    token.cancel();
    await rejected;
    assert.equal(calls, 1);
  }],
  ['RETRY-CANCEL-02 timeout cancels retry chain and suppresses late stream output', async () => {
    let calls = 0, cancels = 0, delta, events = [];
    const token = new LoopCancellationToken();
    const scope = { agentId: 'main', sessionNamespace: 'ns', runId: 'run' };
    const spec = { maxIterations: 1, tools: [], stream: false };
    const model = { async complete() { calls++; throw new Error('transient'); }, cancel() { cancels++; },
      stream(_request, callbacks) { delta = callbacks.onContentDelta; return new Promise(() => {}); } };
    const loop = new AgentLoop({ model, pluginHost: {}, emit: event => events.push(event), modelTimeoutMs: 2,
      retryPolicy: new DefaultRetryPolicy(3, 10000, 10000, 2) });
    await assert.rejects(loop.run([], spec, { scope }, token, {}), /timed out/);
    assert.equal(calls, 1);
    assert.equal(cancels, 1);
    events = [];
    await assert.rejects(loop.run([], { ...spec, stream: true }, { scope }, token, {}), /timed out/);
    delta('late secret');
    assert.equal(events.some(event => event.kind === 'message_update'), false);
    assert.equal(cancels, 2);
  }],
  ['RETRY-CANCEL-03 configured attempt cap overrides permissive retry policy', async () => {
    let calls = 0;
    await assert.rejects(withRetry(async () => { calls++; throw new Error('failure'); },
      { maxAttempts: 2, shouldRetry: () => true }), /failure/);
    assert.equal(calls, 2);
  }],
  ['RUNTIME-TIMEOUT-01 retains permit until timed out model work settles', async () => {
    let finishModel, started, releases = 0, cancels = 0, completed = false;
    const startedPromise = new Promise(resolve => { started = resolve; });
    const runtime = new RealLoopTestRuntime({ model: { complete() { started(); return new Promise(resolve => { finishModel = resolve; }); },
      cancel() { cancels++; } }, modelTimeoutMs: 2, emit() {},
      pluginHost: { async afterRun() {}, async dispose() {}, async onError() {} },
      concurrency: { async acquire() { return () => { releases++; }; } } });
    const scope = { agentId: 'main', userId: 'user', sessionNamespace: 'ns', runId: 'run', traceId: 'trace',
      parentRunId: '', resources: { async dispose() {} } };
    const pending = runtime.runPrepared([], { text: '', scope }, { tools: [], maxIterations: 1, stream: false });
    const rejected = assert.rejects(pending, /timed out/).then(() => { completed = true; });
    await startedPromise;
    while (cancels === 0) await new Promise(resolve => setImmediate(resolve));
    assert.equal(runtime.isRunning, true);
    assert.equal(completed, false);
    assert.equal(releases, 0);
    finishModel({ content: 'late', finishReason: 'stop', toolCalls: [] });
    await rejected;
    assert.equal(releases, 1);
    assert.equal(runtime.isRunning, false);
  }],
  ['RUNTIME-NETWORK-01 operation-scoped model drain waits for actual request closure', async () => {
    let active = true, listener, cancelled = [], finished = [];
    const port = { cancelOperation(id) { cancelled.push(id); }, cancelActiveRequests() { throw new Error('global cancel'); },
      finishOperation(id) { finished.push(id); return !active; }, onOperationDrained(_id, callback) { listener = callback; } };
    const adapter = new TestCloudModelPortAdapter(port, () => ({}));
    adapter.beginRun('run-a');
    adapter.cancel();
    let drained = false;
    const pending = adapter.drain().then(() => { drained = true; });
    await Promise.resolve();
    assert.equal(drained, false);
    assert.deepEqual(cancelled, ['run-a']);
    active = false;
    listener();
    await pending;
    assert.deepEqual(finished, ['run-a', 'run-a']);
    adapter.beginRun('run-b');
    adapter.cancel();
    assert.deepEqual(cancelled, ['run-a', 'run-b']);
  }],
  ['RUNTIME-NETWORK-03 borrowed request group retains parent cancellation until parent finishes', async () => {
    const groups = new RequestGroupRegistry();
    const request = {};
    const port = { cancelOperation(id) { groups.takeOperation(id); }, cancelActiveRequests() {},
      finishOperation(id) { return groups.finishOperation(id); },
      onOperationDrained(id, listener) { groups.onDrained(id, listener); } };
    assert.equal(groups.register(request, 'parent'), true);
    const adapter = new TestCloudModelPortAdapter(port, () => ({}), 'parent');
    adapter.beginRun('parent');
    adapter.cancel();
    let settled = false;
    const draining = adapter.drain().then(() => { settled = true; });
    await Promise.resolve();
    assert.equal(settled, false);
    groups.unregister(request);
    await draining;
    assert.equal(groups.isCancelled('parent'), true);
    assert.equal(groups.register({}, 'parent'), false);
    assert.equal(groups.finishOperation('parent'), true);
    assert.equal(groups.isCancelled('parent'), false);
  }],
  ['AGENT-CHILD-01 parent cancellation aborts owned child and waits for it to settle', async () => {
    let release, aborts = 0;
    const target = { isBusy: false, getDescriptor: () => ({ id: 'health', displayName: 'Health', description: 'Health' }),
      prompt: () => new Promise(resolve => { release = resolve; }), abort() { aborts++; } };
    const tool = createAskAgentTool({ list: () => [target], get: id => id === 'health' ? target : null });
    const adapter = new TestChatToolRuntimeAdapter(tool, { filesDir: '/files', sessionId: 's', userMessage: 'question' });
    const token = new LoopCancellationToken();
    let settled = false;
    const pending = adapter.execute('call', JSON.stringify({ agent_id: 'health', task: 'question' }), token);
    const rejected = assert.rejects(pending, /cancelled/).then(() => { settled = true; });
    token.cancel();
    await Promise.resolve();
    assert.equal(aborts, 1);
    assert.equal(settled, false);
    release({ content: 'late', runId: 'child' });
    await rejected;
    assert.equal(aborts, 1);
  }],
  ['AGENT-CHILD-02 finished child unsubscribes and pre-cancel prevents startup', async () => {
    let starts = 0, aborts = 0;
    const target = { isBusy: false, getDescriptor: () => ({ id: 'health', displayName: 'Health', description: 'Health' }),
      async prompt() { starts++; return { content: 'ok', runId: 'child' }; }, abort() { aborts++; } };
    const tool = createAskAgentTool({ list: () => [target], get: () => target });
    const adapter = new TestChatToolRuntimeAdapter(tool, { filesDir: '/files', sessionId: 's', userMessage: 'question' });
    const token = new LoopCancellationToken();
    assert.equal(JSON.parse((await adapter.execute('call', '{"agent_id":"health","task":"question"}', token)).content).ok, true);
    token.cancel();
    assert.equal(aborts, 0);
    await assert.rejects(adapter.execute('call', '{"agent_id":"health","task":"question"}', token), /cancelled/);
    assert.equal(starts, 1);
  }],
  ['AGENT-RECOVERY-01 target waits for recovery and cancellation blocks the new run', async () => {
    let release, starts = 0, cancels = 0;
    const runtime = { setEventSink() {}, cancel() { cancels++; },
      retryResourceCleanup() { return new Promise(resolve => { release = resolve; }); },
      async prompt() { starts++; return { content: 'ok' }; } };
    const target = new TestRuntimeAgentTarget({ id: 'health', sessionStore: {} }, { model: 'm', tools: [] },
      runtime, { create(input) { return input; } });
    const pending = target.prompt('hi');
    const cancelled = assert.rejects(pending, /cancelled/);
    assert.equal(target.isBusy, true);
    await assert.rejects(target.prompt('other'), /正在处理/);
    target.abort();
    release(true);
    await cancelled;
    assert.equal(cancels, 1);
    assert.equal(starts, 0);
    assert.equal(target.isBusy, false);
    runtime.retryResourceCleanup = async () => { throw new Error('resource_cleanup_failed'); };
    await assert.rejects(target.prompt('retry'), /resource_cleanup_failed/);
    assert.equal(starts, 0);
    assert.equal(target.isBusy, false);
    runtime.retryResourceCleanup = async () => true;
    assert.equal((await target.prompt('retry')).content, 'ok');
    assert.equal(starts, 1);
  }],
  ['AGENT-PAGE-01 hidden history cannot replace the resumed conversation or draft', async () => {
    const page = new AgentPageLifecycleTest(), pending = [];
    page.loadChatHistory = () => new Promise(resolve => pending.push(resolve));
    page.onActiveChanged();
    assert.equal(page.chatBusy, true);
    page.isActive = false; page.onActiveChanged();
    page.isActive = true; page.onActiveChanged();
    pending[1]([{ role: 'assistant', text: 'new' }]);
    await Promise.resolve();
    pending[0]([{ role: 'assistant', text: 'old' }]);
    await Promise.resolve();
    assert.equal(page.chatTurns[0].text, 'new');
    assert.equal(page.chatInput, 'draft');
    assert.deepEqual(page.pendingImageUris, ['image']);
    assert.equal(page.chatBusy, false);
  }],
  ['AGENT-PAGE-02 closing an agent cancels its pending work before returning to the list', async () => {
    const page = new AgentPageLifecycleTest(); let cancelled = 0;
    page.onCancelPending = () => { cancelled++; };
    const before = page.chatGeneration;
    page.closeAgent();
    assert.equal(cancelled, 1); assert.equal(page.selectedAgentId, ''); assert.ok(page.chatGeneration > before);
  }],
  ['AGENT-PAGE-03 a message request from the home or plan page opens the agent and sends the message once', async () => {
    // 首页“新建攻略”、攻略页“调整安排”经主页面转成请求：智能体编号、请求时间、消息原文。
    const message = '查看攻略规划进度 task-1#步骤';
    const page = new AgentPageLifecycleTest(); const opened = []; const sent = [];
    page.openAgent = async agentId => { opened.push(agentId); page.selectedAgentId = agentId; };
    page.sendChatCardAction = async text => { sent.push(text); };
    page.messageRequest = buildAgentMessageRequest('travel', message, 1);
    page.onMessageRequestChanged();
    await Promise.resolve(); await Promise.resolve(); await Promise.resolve();
    assert.deepEqual(opened, ['travel']);
    assert.deepEqual(sent, [message], 'the message keeps separators that belong to its own text');
    page.onMessageRequestChanged();
    await Promise.resolve();
    assert.equal(sent.length, 1, 'the same request is delivered only once');
    // 页面不在前台或正在回复时不发送，回到前台并空闲后再发。
    page.isActive = false; page.chatBusy = true;
    page.messageRequest = buildAgentMessageRequest('travel', '继续完善我的旅行需求', 2);
    page.onMessageRequestChanged();
    await Promise.resolve();
    assert.equal(sent.length, 1);
    page.isActive = true; page.chatBusy = false;
    await page.deliverMessageRequest();
    assert.equal(sent[1], '继续完善我的旅行需求');
    assert.equal(opened.length, 1, 'the agent that is already open is not reopened');
    // 没有消息或没有智能体编号的请求被忽略。
    page.messageRequest = 'travel#3#'; page.handledMessageRequest = '';
    await page.deliverMessageRequest();
    page.messageRequest = '#3#你好'; page.handledMessageRequest = '';
    await page.deliverMessageRequest();
    assert.equal(sent.length, 2);
  }],
  ['AGENT-WORKSPACE-02 history waits for its own run and busy clear is rejected', async () => {
    let release, reads = 0, clears = 0, historyDone = false;
    const target = { isBusy: false, prompt() { this.isBusy = true; return new Promise(resolve => { release = () => {
      this.isBusy = false; resolve({ content: 'done' }); }; }); }, abort() {}, async settleCleanup() { return true; },
      getSessionStore() { return { async loadHistory() { reads++; return [{ role: 'assistant', kind: 'chat', content: 'final' }]; },
        async clear() { clears++; } }; } };
    const workspace = new AgentWorkspaceService({}, { get() { return target; } },
      { filesDir: '/files', cloudReady: () => true }, {});
    const sending = workspace.send('agent', 'text', []);
    const history = workspace.history('agent').then(result => { historyDone = true; return result; });
    await assert.rejects(workspace.clear('agent'), /正在处理/);
    await Promise.resolve();
    assert.equal(historyDone, false);
    assert.equal(reads, 0);
    release();
    await sending;
    assert.equal((await history)[0].text, 'final');
    await workspace.clear('agent');
    assert.equal(clears, 1);
  }],
  ['AGENT-WORKSPACE-01 cancels only its own run and waits for resource cleanup', async () => {
    let release, cancelled = 0, cleanupReady = false;
    const target = { isBusy: false, prompt() { this.isBusy = true; return new Promise(resolve => { release = () => {
      this.isBusy = false; resolve({ content: 'done' }); }; }); }, abort() { cancelled++; },
      async settleCleanup() { return cleanupReady; } };
    const other = { isBusy: true, abort() { throw new Error('unrelated target cancelled'); } };
    const workspace = new AgentWorkspaceService({}, { get(id) { return id === 'owned' ? target : other; } },
      { filesDir: '/files', cloudReady: () => true }, {});
    await assert.rejects(workspace.send('other', 'text', []), /正在处理/);
    const sending = workspace.send('owned', 'text', []);
    workspace.cancelActive();
    assert.equal(cancelled, 1);
    let settled = false;
    const cleanup = workspace.settleCleanup().then(value => { settled = true; return value; });
    await Promise.resolve();
    assert.equal(settled, false);
    release();
    assert.equal(await sending, 'done');
    assert.equal(await cleanup, false);
    cleanupReady = true;
    assert.equal(await workspace.settleCleanup(), true);
    workspace.dispose();
    await assert.rejects(workspace.send('owned', 'text', []), /disposed/);
  }],
  ['AGENT-ATTACHMENT-01 cancellation during encoding removes only untransferred copies', async () => {
    let release, started, deleted = [], prompts = 0;
    const encoding = new Promise(resolve => { started = resolve; });
    globalThis.__agentTargetTest = { encode() { started(); return new Promise(resolve => { release = resolve; }); } };
    const store = { async adoptImages() { return ['file:///sandbox/assets/a.jpg']; },
      async discardAdoptedImages(paths) { deleted.push(...paths); } };
    const runtime = { setEventSink() {}, cancel() {}, async retryResourceCleanup() {},
      async prompt() { prompts++; return { content: 'ok' }; } };
    const scopeFactory = { create(input) { return { ...input }; } };
    const target = new TestRuntimeAgentTarget({ id: 'health', sessionStore: store }, { model: 'm', tools: [] }, runtime, scopeFactory);
    try {
      const pending = target.prompt('hi', { uris: ['file:///input.jpg'] });
      const rejected = assert.rejects(pending, /cancelled/);
      await encoding;
      target.abort();
      release('data:image/jpeg;base64,AA');
      await rejected;
      assert.equal(prompts, 0);
      assert.deepEqual(deleted, ['file:///sandbox/assets/a.jpg']);
      assert.equal(target.isBusy, false);
    } finally { delete globalThis.__agentTargetTest; }
  }],
  ['AGENT-ATTACHMENT-04 main handoff preserves original images without recompressing model payloads', async () => {
    let adopted, request;
    globalThis.__agentTargetTest = { encode() { assert.fail('Forwarded model payload must not be recompressed'); } };
    const store = { async adoptImages(paths) { adopted = paths; return ['file:///health/assets/original.jpg']; } };
    const runtime = { setEventSink() {}, async retryResourceCleanup() {}, async prompt(input) { request ??= input; return { content: 'ok' }; } };
    const target = new TestRuntimeAgentTarget({ id: 'health', displayName: 'Health', description: '', sessionStore: store }, { model: 'm', tools: [] }, runtime, { create: input => input });
    const tool = createAskAgentTool({ list: () => [target], get: () => target });
    const adapter = new TestChatToolRuntimeAdapter(tool, { filesDir: '/files', sessionId: 's', userMessage: '记录用餐' });
    adapter.setContext({ filesDir: '/files', sessionId: 's', userMessage: '记录用餐', imageDataUrls: ['data:image/jpeg;base64,AA'], imagePaths: ['file:///main/original.jpg'] });
    try {
      await adapter.execute('handoff', '{"agent_id":"health","task":"记录用餐"}', new LoopCancellationToken());
      assert.deepEqual(adopted, ['file:///main/original.jpg']);
      assert.deepEqual(request.imagePaths, ['file:///health/assets/original.jpg'], 'the first forwarded request carries the original images');
      assert.deepEqual(request.imageDataUrls, ['data:image/jpeg;base64,AA']);
    } finally { delete globalThis.__agentTargetTest; }
  }],
  ['AGENT-ATTACHMENT-05 a card confirmation forwards the photo of the preceding user message so the meal time and attachment come from it', async () => {
    let requests = [];
    const store = { async adoptImages(paths) { return paths.map(p => 'file:///health/assets/' + p.split('/').pop()); } };
    const runtime = { setEventSink() {}, async retryResourceCleanup() {}, async prompt(input) {
      requests.push(input);
      return { content: 'ok', toolFacts: [{ toolName: 'save_meal', toolCallId: 'c1', success: true, content: '{"ok":true,"record":{"id":"m"}}' }] };
    } };
    const target = new TestRuntimeAgentTarget({ id: 'health', displayName: 'Health', description: '', sessionStore: store }, { model: 'm', tools: [] }, runtime, { create: input => input });
    const recent = () => ['file://media/Photo/1.jpg'];
    globalThis.__agentTargetTest = { encode: async () => 'data:image/jpeg;base64,AA' };
    const send = async (task) => {
      const adapter = new TestChatToolRuntimeAdapter(createAskAgentTool({ list: () => [target], get: () => target }, recent), { filesDir: '/files', sessionId: 's', userMessage: '' });
      adapter.setContext({ filesDir: '/files', sessionId: 's', userMessage: task, imageDataUrls: [] });
      return JSON.parse((await adapter.execute('handoff', JSON.stringify({ agent_id: 'health', task }), new LoopCancellationToken())).content);
    };
    try {
      const confirmed = await send('确认记录这餐，食物：米饭');
      assert.equal(requests.length, 1, 'a real save_meal fact needs no re-issue');
      assert.deepEqual(requests[0].imagePaths, ['file:///health/assets/1.jpg'], 'the photo of the preceding message reaches the health agent with the card confirmation');
      assert.equal(confirmed.meal_saved, true);
      requests = [];
      await send('查看本周健康报告');
      assert.deepEqual(requests[0].imagePaths, [], 'requests that are not meal records do not pull in earlier photos');
    } finally { delete globalThis.__agentTargetTest; }
  }],
  ['AGENT-ATTACHMENT-06 the routing tool looks the photo of the card message up in the chat session named by the tool context', async () => {
    const asked = [];
    const sessions = { 'chat-1': { messages: [
      { role: 'user', content: '帮我记录这一餐', imagePath: 'file://media/Photo/1.jpg', imagePaths: ['file://media/Photo/1.jpg'] },
      { role: 'assistant', content: 'card' },
      { role: 'user', content: '确认记录这餐，食物：米饭', imagePath: '', imagePaths: [] }] } };
    globalThis.ChatSessionStorage = { loadSession(dir, id) { asked.push(dir + ':' + id); return sessions[id] ?? null; } };
    globalThis.chatMessageImagePaths = message => (message.imagePaths ?? []).filter(path => path.length > 0);
    globalThis.CHAT_MESSAGE_ROLE_USER = 'user';
    const requests = [];
    const store = { async adoptImages(paths) { return paths.map(p => 'file:///health/assets/' + p.split('/').pop()); } };
    const runtime = { setEventSink() {}, async retryResourceCleanup() {}, async prompt(input) {
      requests.push(input);
      return { content: 'ok', toolFacts: [{ toolName: 'save_meal', toolCallId: 'c1', success: true, content: '{"ok":true,"record":{"id":"m"}}' }] };
    } };
    const target = new TestRuntimeAgentTarget({ id: 'health', displayName: 'Health', description: '', sessionStore: store }, { model: 'm', tools: [] }, runtime, { create: input => input });
    globalThis.__agentTargetTest = { encode: async () => 'data:image/jpeg;base64,AA' };
    globalThis.createAskAgentTool = createAskAgentTool;
    globalThis.buildAgentRoutingPromptBlock = buildAgentRoutingPromptBlock;
    try {
      let registered;
      const workspace = new AgentWorkspaceService({}, { get: () => target, list: () => [target] }, { filesDir: '/data', cloudReady: () => true }, {});
      workspace.registerRoutingTool({ registerTool(tool) { registered = tool; } });
      const adapter = new TestChatToolRuntimeAdapter(registered, { filesDir: '/files', sessionId: 'chat-1', userMessage: '' });
      adapter.setContext({ filesDir: '/files', sessionId: 'chat-1', userMessage: '确认记录这餐，食物：米饭', imageDataUrls: [] });
      const outcome = JSON.parse((await adapter.execute('handoff', '{"agent_id":"health","task":"确认记录这餐，食物：米饭"}', new LoopCancellationToken())).content);
      assert.deepEqual(asked, ['/data:chat-1'], 'the chat session is read with the session id of the chat, not with a storage namespace');
      assert.deepEqual(requests[0].imagePaths, ['file:///health/assets/1.jpg'], 'the photo of the card message is forwarded with the confirmation');
      assert.equal(outcome.meal_saved, true);
    } finally {
      delete globalThis.__agentTargetTest; delete globalThis.ChatSessionStorage; delete globalThis.chatMessageImagePaths; delete globalThis.CHAT_MESSAGE_ROLE_USER;
      delete globalThis.createAskAgentTool; delete globalThis.buildAgentRoutingPromptBlock;
    }
  }],
  ['AGENT-TOOL-ID-01 runtime passes the actual tool call identity to record tools', async () => {
    const received = [];
    const adapter = new TestChatToolRuntimeAdapter({ name: 'record', description: '', parameters: {}, async execute(_args, context) { received.push(context.toolCallId); return '{}'; } }, { filesDir: '', sessionId: 's', userMessage: '' });
    await adapter.execute('one', '{}', new LoopCancellationToken());
    await adapter.execute('two', '{}', new LoopCancellationToken());
    assert.deepEqual(received, ['one', 'two']);
  }],
  ['AGENT-ATTACHMENT-02 cleanup stays within the agent assets directory', async () => {
    const files = new Set(['/sandbox/assets/a.jpg', '/sandbox/other.jpg']);
    const storage = { removeFile(path) { files.delete(path); }, exists(path) { return files.has(path); } };
    const sandbox = { resolve: path => '/sandbox/' + path, storageRef: () => storage };
    const store = new TestSandboxSessionStore(sandbox);
    await assert.rejects(store.discardAdoptedImages(['file:///sandbox/assets/../other.jpg']), /invalid adopted image path/);
    assert.equal(files.has('/sandbox/other.jpg'), true);
    await store.discardAdoptedImages(['file:///sandbox/assets/a.jpg']);
    assert.equal(files.has('/sandbox/assets/a.jpg'), false);
  }],
  ['AGENT-ATTACHMENT-03 failed later copy removes earlier adopted files', async () => {
    const files = new Set();
    const storage = { removeFile(path) { files.delete(path); }, exists(path) { return files.has(path); } };
    const sandbox = { resolve: path => '/sandbox/' + path, exists: path => files.has('/sandbox/' + path),
      storageRef: () => storage };
    const store = new TestSandboxSessionStore(sandbox);
    store.copyFile = async (_source, target) => {
      if (target.endsWith('/b.jpg')) throw new Error('copy failed');
      files.add(target);
    };
    await assert.rejects(store.adoptImages(['file:///a.jpg', 'file:///b.jpg']), /copy failed/);
    assert.equal(files.size, 0);
  }],
  ['RUNTIME-RESOURCE-01 cleanup failures retain lock and permit while other resources close', async () => {
    let release = 0, finish, fail = true;
    const order = [];
    const resources = new ResourceScope();
    resources.add({ async dispose() { order.push('first'); } });
    resources.add({ async dispose() { order.push('failing'); if (fail) throw new Error('private detail'); } });
    resources.add({ dispose() { order.push('pending'); return new Promise(resolve => { finish = resolve; }); } });
    const runtime = new LifecycleTestRuntime({ model: { beginRun() {}, async drain() {} }, emit() {},
      pluginHost: { async afterRun() {}, async dispose() {}, async onError() {} },
      concurrency: { async acquire() { return () => { release++; }; } } });
    const scope = { agentId: 'main', userId: 'u', sessionNamespace: 'ns', runId: 'run', traceId: 'trace',
      parentRunId: '', resources };
    const run = runtime.runPrepared([], { text: '', scope }, { tools: [] });
    while (!finish) await Promise.resolve();
    const concurrentDispose = resources.dispose();
    finish();
    await assert.rejects(run, /^Error: resource_cleanup_failed$/);
    await assert.rejects(concurrentDispose, /resource_cleanup_failed/);
    assert.deepEqual(order, ['pending', 'failing', 'first']);
    assert.equal(release, 0);
    assert.equal(runtime.isRunning, true);
    await assert.rejects(runtime.retryResourceCleanup(), /resource_cleanup_failed/);
    assert.equal(release, 0);
    fail = false;
    const results = await Promise.all([runtime.retryResourceCleanup(), runtime.retryResourceCleanup()]);
    assert.equal(results.filter(Boolean).length, 1);
    assert.equal(release, 1);
    assert.equal(runtime.isRunning, false);
    assert.deepEqual(order, ['pending', 'failing', 'first', 'failing', 'failing']);
  }],
  ['RUNTIME-NETWORK-04 failed model work drain retains lock after transport drain', async () => {
    let release = 0, transportDrains = 0, disposed = 0, fail = true;
    const runtime = new LifecycleTestRuntime({ model: { beginRun() {}, async drain() { transportDrains++; } },
      emit() {}, pluginHost: { async afterRun() {}, async dispose() {}, async onError() {} },
      concurrency: { async acquire() { return () => { release++; }; } } });
    const startGate = runtime.startEventGate.bind(runtime);
    runtime.startEventGate = (...args) => {
      startGate(...args);
      runtime.loop.drainModelWork = async () => { if (fail) throw new Error('work remains'); };
    };
    const scope = { agentId: 'main', userId: 'u', sessionNamespace: 'ns', runId: 'run', traceId: 'trace',
      parentRunId: '', resources: { async dispose() { disposed++; } } };
    await assert.rejects(runtime.runPrepared([], { text: '', scope }, { tools: [] }), /work remains/);
    assert.equal(transportDrains, 1);
    assert.equal(disposed, 1);
    assert.equal(release, 0);
    assert.equal(runtime.isRunning, true);
    await assert.rejects(runtime.retryResourceCleanup(), /work remains/);
    fail = false;
    assert.equal(await runtime.retryResourceCleanup(), true);
    assert.equal(transportDrains, 1);
    assert.equal(disposed, 1);
    assert.equal(release, 1);
    assert.equal(runtime.isRunning, false);
  }],
  ['RUNTIME-NETWORK-02 failed drain retains runtime lock and permit', async () => {
    let release = 0, disposed = 0, fail = true;
    const runtime = new LifecycleTestRuntime({ model: { beginRun() {}, async drain() { if (fail) throw new Error('resource remains'); } },
      emit() {}, pluginHost: { async afterRun() {}, async dispose() {}, async onError() {} },
      concurrency: { async acquire() { return () => { release++; }; } } });
    const scope = { agentId: 'main', userId: 'u', sessionNamespace: 'ns', runId: 'run', traceId: 'trace',
      parentRunId: '', resources: { async dispose() { disposed++; } } };
    await assert.rejects(runtime.runPrepared([], { text: '', scope }, { tools: [] }), /resource remains/);
    assert.equal(disposed, 1);
    assert.equal(release, 0);
    assert.equal(runtime.isRunning, true);
    fail = false;
    assert.equal(await runtime.retryResourceCleanup(), true);
    assert.equal(release, 1);
    assert.equal(disposed, 1);
    assert.equal(runtime.isRunning, false);
  }],
  ['RUNTIME-ACQUIRE-01 cancellation while queued releases a late permit without starting work', async () => {
    let grant, released = 0, modelCancelled = 0, prepared = 0;
    const runtime = new LifecycleTestRuntime({ model: { cancel() { modelCancelled++; } }, pluginHost: {},
      concurrency: { acquire: () => new Promise(resolve => { grant = resolve; }) }, emit() {} });
    runtime.prepareSpec = async spec => { prepared++; return spec; };
    const request = { scope: { userId: 'user', agentId: 'agent', resources: { async dispose() {} } } };
    const pending = runtime.runPrepared([], request, { tools: [] });
    const rejected = assert.rejects(pending, /cancelled/);
    runtime.cancel();
    grant(() => { released++; });
    await rejected;
    assert.equal(modelCancelled, 1);
    assert.equal(released, 1);
    assert.equal(prepared, 0);
    assert.equal(runtime.isRunning, false);
  }],
  ['AGENT-CONCURRENCY-01 cancellation removes only its queued request and preserves capacity', async () => {
    const limiter = new TestAgentConcurrency({ global: 1, perUser: 1, perAgent: 1 });
    const releaseFirst = await limiter.acquire('u', 'a');
    const token = new TestRunCancellationToken();
    const cancelled = limiter.acquire('u', 'a', token);
    const rejected = assert.rejects(cancelled, /cancelled/);
    const next = limiter.acquire('u', 'a');
    token.cancel();
    await rejected;
    assert.equal(limiter.queue.length, 1);
    releaseFirst();
    const releaseNext = await next;
    assert.equal(limiter.globalActive, 1);
    releaseNext();
    releaseNext();
    assert.equal(limiter.globalActive, 0);
    await assert.rejects(limiter.acquire('u', 'a', token), /cancelled/);
    assert.equal(limiter.globalActive, 0);
  }],
  ['AGENT-CONCURRENCY-02 queue rejection unsubscribes cancellation listeners', async () => {
    const limiter = new TestAgentConcurrency({ global: 1, perUser: 1, perAgent: 1 });
    const release = await limiter.acquire('u', 'a');
    const token = new TestRunCancellationToken();
    const pending = limiter.acquire('u', 'a', token);
    const rejected = assert.rejects(pending, /shutdown/);
    limiter.rejectQueued('shutdown');
    await rejected;
    assert.equal(token.listeners.length, 0);
    token.cancel();
    release();
    assert.equal(limiter.globalActive, 0);
  }],
  ['AGENT-CONCURRENCY-03 configured limits and bounded queue enforce backpressure', async () => {
    assert.throws(() => new TestAgentConcurrency({ global: 0, perUser: 2, perAgent: 1 }), /invalid concurrency limits/);
    assert.throws(() => new TestAgentConcurrency({ global: 4, perUser: 2, perAgent: 1, maxPending: -1 }), /invalid concurrency limits/);
    const limits = { global: 4, perUser: 2, perAgent: 1, maxPending: 1 };
    const limiter = new TestAgentConcurrency(limits);
    limits.global = 99;
    const first = await limiter.acquire('u1', 'a1');
    const second = await limiter.acquire('u1', 'a2');
    const third = await limiter.acquire('u2', 'a3');
    const fourth = await limiter.acquire('u3', 'a4');
    const token = new TestRunCancellationToken();
    const queued = limiter.acquire('u1', 'a5', token);
    await assert.rejects(limiter.acquire('u4', 'a6'), /operation_busy/);
    const rejected = assert.rejects(queued, /cancelled/);
    token.cancel();
    await rejected;
    await assert.rejects(limiter.acquire('', 'a'), /owner required/);
    first(); second(); third(); fourth();
    assert.equal(limiter.globalActive, 0);
    assert.equal(limiter.queue.length, 0);
  }],
  ['AGENT-CONCURRENCY-04 agent limit blocks the same agent across users', async () => {
    const limiter = new TestAgentConcurrency({ global: 4, perUser: 2, perAgent: 1 });
    const first = await limiter.acquire('u1', 'agent');
    let granted = false;
    const next = limiter.acquire('u2', 'agent').then(release => { granted = true; return release; });
    await Promise.resolve();
    assert.equal(granted, false);
    first();
    const release = await next;
    assert.equal(granted, true);
    release();
  }],
  ['RUNTIME-ACQUIRE-02 queued cancellation settles before an active permit is released', async () => {
    const limiter = new TestAgentConcurrency({ global: 1, perUser: 1, perAgent: 1 });
    const release = await limiter.acquire('user', 'agent');
    let prepared = 0;
    const runtime = new LifecycleTestRuntime({ model: { cancel() {} }, pluginHost: {}, concurrency: limiter, emit() {} });
    runtime.prepareSpec = async spec => { prepared++; return spec; };
    const pending = runtime.runPrepared([], { scope: { userId: 'user', agentId: 'agent' } }, { tools: [] });
    const rejected = assert.rejects(pending, /cancelled/);
    runtime.cancel();
    await rejected;
    assert.equal(prepared, 0);
    assert.equal(runtime.isRunning, false);
    assert.equal(limiter.globalActive, 1);
    assert.equal(limiter.queue.length, 0);
    release();
  }],
  ['RUNTIME-CLEANUP-01 plugin disposal failure still releases resources and run lock', async () => {
    let released = 0, disposed = 0;
    const runtime = new LifecycleTestRuntime({ model: {}, emit() {},
      pluginHost: { async afterRun() {}, async dispose() { throw new Error('plugin dispose'); }, async onError() {} },
      concurrency: { async acquire() { return () => { released++; }; } } });
    const request = { text: '', scope: { userId: 'user', agentId: 'agent', sessionNamespace: 'ns',
      resources: { async dispose() { disposed++; } } } };
    await assert.rejects(runtime.runPrepared([], request, { tools: [] }), /plugin dispose/);
    assert.equal(disposed, 1);
    assert.equal(released, 1);
    assert.equal(runtime.isRunning, false);
  }],
  ['RUNTIME-SESSION-01 cancellation during history read prevents user message write', async () => {
    let release, loaded;
    const started = new Promise(resolve => { loaded = resolve; });
    const writes = [];
    const runtime = new LifecycleTestRuntime({ model: { cancel() {} }, emit() {},
      session: { load() { loaded(); return new Promise(resolve => { release = resolve; }); }, async append(message) { writes.push(message); } },
      pluginHost: { async beforeRun(input) { return input; }, async onError() {}, async dispose() {} } });
    const scope = { agentId: 'main', userId: 'u', sessionNamespace: 'ns', runId: 'run', traceId: 'trace',
      parentRunId: '', resources: { async dispose() {} } };
    const pending = runtime.prompt({ text: 'hello', scope }, { tools: [] });
    const rejected = assert.rejects(pending, /cancelled/);
    await started;
    runtime.cancel();
    release([]);
    await rejected;
    assert.deepEqual(writes, []);
  }],
  ['RUNTIME-SESSION-02 cancellation before late model result prevents assistant write', async () => {
    let release, started;
    const entered = new Promise(resolve => { started = resolve; });
    const writes = [];
    globalThis.__runtimeLoopRun = () => { started(); return new Promise(resolve => { release = resolve; }); };
    const runtime = new LifecycleTestRuntime({ model: { cancel() {} }, emit() {},
      session: { async load() { return []; }, async append(message) { writes.push(message); } },
      pluginHost: { async beforeRun(input) { return input; }, async beforeContext(items) { return items; },
        async onError() {}, async dispose() {} } });
    runtime.contextComposer = { async compose(_prompt, history, messages) { return history.concat(messages); } };
    const scope = { agentId: 'main', userId: 'u', sessionNamespace: 'ns', runId: 'run', traceId: 'trace',
      parentRunId: '', resources: { async dispose() {} } };
    try {
      const pending = runtime.prompt({ text: 'hello', scope }, { tools: [] });
      const rejected = assert.rejects(pending, /cancelled/);
      await entered;
      runtime.cancel();
      release({ content: 'late' });
      await rejected;
      assert.deepEqual(writes.map(message => message.role), ['user']);
    } finally { delete globalThis.__runtimeLoopRun; }
  }],
  ['RUNTIME-SESSION-03 tools receive the session id of the scope, not its storage namespace', async () => {
    const contexts = [];
    globalThis.__runtimeLoopRun = (deps, messages, spec, context, token, toolContext) => { contexts.push(toolContext); return { content: 'ok' }; };
    const runtime = new LifecycleTestRuntime({ model: { cancel() {} }, emit() {},
      session: { async load() { return []; }, async append() {} },
      pluginHost: { async beforeRun(input) { return input; }, async beforeContext(items) { return items; },
        async afterRun() {}, async onError() {}, async dispose() {} } });
    runtime.contextComposer = { async compose(_prompt, history, messages) { return history.concat(messages); } };
    const scope = { agentId: 'main', userId: 'u', sessionId: 'chat-1', sessionNamespace: 'main/u/chat-1/session', runId: 'run',
      traceId: 'trace', parentRunId: '', resources: { async dispose() {} } };
    try {
      await runtime.prompt({ text: 'hello', scope }, { tools: [] });
      await runtime.runPrepared([], { text: 'hello', scope }, { tools: [] });
      assert.deepEqual(contexts.map(context => context.sessionId), ['chat-1', 'chat-1']);
      assert.deepEqual(contexts.map(context => context.filesDir), [scope.sessionNamespace, scope.sessionNamespace], 'the storage namespace is untouched');
      const namespaceOnly = { ...scope };
      delete namespaceOnly.sessionId;
      await runtime.runPrepared([], { text: 'hello', scope: namespaceOnly }, { tools: [] });
      assert.equal(contexts[2].sessionId, scope.sessionNamespace, 'a scope without a session id keeps the namespace');
    } finally { delete globalThis.__runtimeLoopRun; }
  }],
  ['RUNTIME-SESSION-04 a self-contained turn skips the conversation history but still writes its own messages', async () => {
    let loads = 0; const writes = [], composed = [];
    globalThis.__runtimeLoopRun = (deps, messages) => { composed.push(messages); return { content: 'ok' }; };
    const runtime = new LifecycleTestRuntime({ model: { cancel() {} }, emit() {},
      session: { async load() { loads++; return [{ role: 'user', content: 'old' }, { role: 'assistant', content: 'old answer' }]; },
        async append(message) { writes.push(message.role); } },
      pluginHost: { async beforeRun(input) { return input; }, async beforeContext(items) { return items; },
        async afterRun() {}, async onError() {}, async dispose() {} } });
    runtime.contextComposer = { async compose(_prompt, history, messages) { return history.concat(messages); } };
    const scope = { agentId: 'health', userId: 'u', sessionNamespace: 'ns', runId: 'run', traceId: 'trace',
      parentRunId: '', resources: { async dispose() {} } };
    try {
      await runtime.prompt({ text: 'new', scope, withoutHistory: true }, { tools: [] });
      assert.equal(loads, 0, 'the history is not even read');
      assert.deepEqual(composed[0].map(message => message.content), ['new']);
      await runtime.prompt({ text: 'next', scope }, { tools: [] });
      assert.deepEqual(composed[1].map(message => message.content), ['old', 'old answer', 'next'], 'turns without the flag keep the history');
      assert.deepEqual(writes, ['user', 'assistant', 'user', 'assistant'], 'both turns are still written to the session');
    } finally { delete globalThis.__runtimeLoopRun; }
  }],
  ['RUNTIME-EVENT-01 gate rejects old and cancelled callbacks across runs', async () => {
    let releases = [], emitters = [], events = [], ticks = 0;
    globalThis.__runtimeLoopRun = deps => new Promise(resolve => { emitters.push(deps.emit); releases.push(resolve); });
    const runtime = new LifecycleTestRuntime({ model: { cancel() {} }, emit: event => events.push(event),
      eventClock: { nowMs: () => ++ticks }, pluginHost: { async afterRun() {}, async dispose() {}, async onError() {} } });
    const makeRequest = id => ({ text: '', scope: { agentId: 'main', userId: 'u', sessionNamespace: 'ns', runId: id,
      traceId: 'trace', parentRunId: '', resources: { async dispose() {} } } });
    try {
      const firstRequest = makeRequest('first');
      const first = runtime.runPrepared([], firstRequest, { tools: [] });
      while (emitters.length < 1) await Promise.resolve();
      emitters[0]({ kind: 'message_update', scope: firstRequest.scope, iteration: 1, content: 'first' });
      releases[0]({ content: 'ok' });
      await first;
      const secondRequest = makeRequest('second');
      const second = runtime.runPrepared([], secondRequest, { tools: [] });
      while (emitters.length < 2) await Promise.resolve();
      emitters[0]({ kind: 'message_update', scope: firstRequest.scope, iteration: 1, content: 'late' });
      emitters[1]({ kind: 'message_update', scope: secondRequest.scope, iteration: 1, content: 'second' });
      runtime.cancel();
      emitters[1]({ kind: 'message_update', scope: secondRequest.scope, iteration: 1, content: 'cancelled' });
      releases[1]({ content: 'ok' });
      await assert.rejects(second, /cancelled/);
      assert.deepEqual(events.map(event => event.content), ['first', 'second']);
      assert.deepEqual(events.map(event => event.at), [1, 2]);
      assert.notEqual(events[0].eventId, events[1].eventId);
    } finally { delete globalThis.__runtimeLoopRun; }
  }],
  ['RUNTIME-EVENT-02 primary subscriber and observability sinks receive the same gated event', async () => {
    let release, emit, received = [], observed = [];
    globalThis.__runtimeLoopRun = deps => new Promise(resolve => { emit = deps.emit; release = resolve; });
    const runtime = new LifecycleTestRuntime({ model: {}, emit: event => { received.push(event); throw new Error('observer'); },
      eventClock: { nowMs: () => 42 }, eventSinks: [{ onEvent() { throw new Error('sink'); } },
        { onEvent(event) { observed.push(event); } }],
      pluginHost: { async afterRun() {}, async dispose() {}, async onError() {} } });
    const scope = { agentId: 'main', userId: 'u', sessionNamespace: 'ns', runId: 'run', traceId: 'trace',
      parentRunId: '', resources: { async dispose() {} } };
    try {
      const pending = runtime.runPrepared([], { text: '', scope }, { tools: [] });
      while (!emit) await Promise.resolve();
      emit({ kind: 'tool_end', scope, iteration: 1, content: 'result' });
      release({ content: 'ok' });
      await pending;
      assert.equal(received.length, 1);
      assert.equal(observed.length, 1);
      assert.equal(observed[0], received[0]);
      assert.equal(observed[0].seq, 1);
      assert.equal(observed[0].at, 42);
    } finally { delete globalThis.__runtimeLoopRun; }
  }],
  ['RUNTIME-EVENT-03 concurrent trace appends preserve sequence and recover after failure', async () => {
    let content = '', release, reads = 0, fail = false;
    const files = { async read() { reads++; if (reads === 1) await new Promise(resolve => { release = resolve; }); return content; },
      async write(_path, text) { if (fail) { fail = false; throw new Error('write failed'); } content = text; } };
    const sink = new TestRuntimeObservability(files, 'root');
    const scope = { agentId: 'main', runId: 'run', traceId: 'trace', auditNamespace: 'audit' };
    const first = sink.persist({ kind: 'turn_start', scope, seq: 1, iteration: 1 });
    const second = sink.persist({ kind: 'tool_start', scope, seq: 2, iteration: 1 });
    while (!release) await Promise.resolve();
    assert.equal(reads, 1);
    release();
    await Promise.all([first, second]);
    assert.deepEqual(content.trim().split('\n').map(line => JSON.parse(line).seq), [1, 2]);
    fail = true;
    await assert.rejects(sink.persist({ kind: 'tool_end', scope, seq: 3, iteration: 1 }), /write failed/);
    await sink.persist({ kind: 'turn_end', scope, seq: 4, iteration: 1 });
    assert.deepEqual(content.trim().split('\n').map(line => JSON.parse(line).seq), [1, 2, 4]);
    assert.equal(sink.pendingWrites.size, 0);
  }],
  ['RUNTIME-EVENT-04 run waits for accepted trace writes before releasing resources', async () => {
    let release, started, events = [];
    const writing = new Promise(resolve => { started = resolve; });
    const files = { async read() { return ''; }, async write() { started(); await new Promise(resolve => { release = resolve; }); } };
    const sink = new TestRuntimeObservability(files, 'root');
    globalThis.__runtimeLoopRun = async (deps, _messages, _spec, context) => {
      deps.emit({ kind: 'turn_start', scope: context.scope, iteration: 1 });
      return { content: 'ok' };
    };
    const runtime = new LifecycleTestRuntime({ model: {}, emit() {}, eventSinks: [sink],
      pluginHost: { async afterRun() {}, async dispose() {}, async onError() {} },
      concurrency: { async acquire() { return () => { events.push('permit'); }; } } });
    const scope = { agentId: 'main', userId: 'u', sessionNamespace: 'ns', auditNamespace: 'audit', runId: 'run',
      traceId: 'trace', parentRunId: '', resources: { async dispose() { events.push('resources'); } } };
    try {
      const pending = runtime.runPrepared([], { text: '', scope }, { tools: [] });
      await writing;
      assert.equal(runtime.isRunning, true);
      assert.deepEqual(events, []);
      release();
      await pending;
      assert.deepEqual(events, ['resources', 'permit']);
      assert.equal(runtime.isRunning, false);
    } finally { delete globalThis.__runtimeLoopRun; }
  }],
  ['RUNTIME-EVENT-05 trace write failure is reported without leaking its message', async () => {
    const sink = new TestRuntimeObservability({ async read() { return ''; }, async write() { throw new Error('sensitive'); } });
    const scope = { agentId: 'main', runId: 'run', auditNamespace: 'audit', traceId: 'trace' };
    sink.onEvent({ kind: 'turn_start', scope, iteration: 1 });
    await sink.flush(scope);
    await Promise.resolve();
    assert.equal(sink.alerts.events.at(-1).error, 'trace_persistence_failed');
  }],
  ['SEC-OBS-01 default observability omits sensitive text in memory and on disk', async () => {
    let written = '';
    const sink = new TestRuntimeObservability({ async read() { return ''; }, async write(_path, value) { written = value; } });
    const scope = { agentId: 'main', runId: 'run', auditNamespace: 'audit', traceId: 'trace' };
    const event = { kind: 'error', scope, iteration: 1, content: 'private content', argumentsText: 'token=secret', error: 'secret error' };
    sink.onEvent(event);
    await sink.flush(scope);
    assert.equal(event.content, 'private content');
    assert.equal(sink.traces.events[0].content, '[redacted]');
    assert.equal(sink.alerts.events[0].error, '[redacted]');
    assert.equal(written.includes('secret'), false);
    assert.equal(written.includes('private content'), false);
    assert.equal(JSON.parse(written).argumentsText, '[redacted]');
  }],
  ['SEC-OBS-02 file recorder omits request, images, tool arguments and fallback exchanges', async () => {
    let written = '';
    const recorder = new FileRunRecorder({ async write(_path, value) { written = value; } }, 'root');
    const scope = { agentId: 'main', runId: 'run', auditNamespace: 'audit' };
    const exchange = { sequence: 1, request: { model: 'model', maxTokens: 10, temperature: 0,
      messages: [{ role: 'user', content: 'secret message', imageDataUrls: ['secret image'] }],
      tools: [{ name: 'tool', description: 'secret description', parameters: { secret: 'value' } }] },
      response: { content: 'secret response', finishReason: 'stop', toolCalls: [{ id: 'id', name: 'tool', argumentsText: 'secret argument' }] } };
    await recorder.finish({ schemaVersion: 1, agentId: 'main', runId: 'run', promptHash: 'hash', exchanges: [exchange], createdAt: 1 }, scope);
    assert.equal(written.includes('secret'), false);
    assert.equal(JSON.parse(written).exchanges[0].request.messages[0].content, '[redacted]');
    await recorder.record(exchange, scope);
    await recorder.fail(new Error('secret failure'), scope);
    assert.equal(written.includes('secret'), false);
  }],
  ['AUDIT-ASYNC-01 serializes snapshots and continues after write failure', async () => {
    let release, flushed = false;
    const writes = [];
    const writer = { writeStart(record) { writes.push(['start', record.toolCallCount]); return new Promise(resolve => { release = resolve; }); },
      async writeAppend(record) { writes.push(['append', record.toolCallCount]); return false; },
      async writeFinish(record) { writes.push(['finish', record.toolCallCount]); return true; },
      async writeFail() { throw new Error('unexpected'); } };
    const subscriber = new AuditEventSubscriber(writer, { list: () => [] });
    subscriber.onEvent({ kind: 'agent_start', agentId: 'main', runId: 'run', at: 1, userMessage: '',
      systemPromptSha256: '', model: 'm', registeredTools: [] });
    subscriber.onEvent({ kind: 'tool_end', agentId: 'main', runId: 'run', toolName: 't', argumentsText: '',
      contentPreview: '', success: true, terminal: false });
    subscriber.onEvent({ kind: 'agent_end', agentId: 'main', runId: 'run', at: 2, iterations: 1,
      toolCallCount: 1, reachedLimit: false, finishReason: 'stop', content: '' });
    const pending = subscriber.flush().then(() => { flushed = true; });
    await Promise.resolve();
    assert.deepEqual(writes, [['start', 0]]);
    assert.equal(flushed, false);
    release(true);
    await pending;
    assert.deepEqual(writes, [['start', 0], ['append', 1], ['finish', 1]]);
    assert.equal(subscriber.isPersisted(), false);
  }],
  ['AUDIT-ASYNC-02 target remains busy until audit flush completes', async () => {
    let release;
    const runtime = { setEventSink() {}, async retryResourceCleanup() {},
      async prompt() { return { content: 'ok', finishReason: 'stop', iterations: 1, toolCallCount: 0 }; } };
    const target = new TestRuntimeAgentTarget({ id: 'health', sessionStore: {} }, { model: 'm', tools: [] },
      runtime, { create: input => input }, undefined, () => new Promise(resolve => { release = resolve; }));
    const pending = target.prompt('hello');
    while (!release) await Promise.resolve();
    assert.equal(target.isBusy, true);
    release();
    assert.equal((await pending).content, 'ok');
    assert.equal(target.isBusy, false);
  }],
  ['SEC-AUDIT-01 audit redacts content and rejects stale or foreign run events', async () => {
    let records = [];
    const writer = new SandboxAuditWriter({ readTextForUpdate() { return null; }, resolve: path => path,
      storageRef: () => ({ async writeAtomic(_path, text) { records.push(JSON.parse(text)); } }) });
    const subscriber = new AuditEventSubscriber(writer, { list: () => [] });
    subscriber.onEvent({ kind: 'agent_start', agentId: 'main', runId: 'run', at: 1, userMessage: 'secret input',
      systemPromptSha256: 'hash', model: 'model', registeredTools: ['tool'] });
    const tool = { kind: 'tool_end', agentId: 'main', runId: 'run', toolName: 'tool', argumentsText: 'secret arguments',
      contentPreview: 'secret result', success: true, terminal: false };
    subscriber.onEvent({ ...tool, runId: 'other' });
    subscriber.onEvent(tool);
    subscriber.onEvent({ kind: 'agent_end', agentId: 'main', runId: 'other', at: 2, iterations: 1,
      toolCallCount: 0, reachedLimit: false, finishReason: 'stop', content: 'secret response' });
    subscriber.onEvent({ kind: 'agent_end', agentId: 'main', runId: 'run', at: 3, iterations: 1,
      toolCallCount: 1, reachedLimit: false, finishReason: 'stop', content: 'secret response' });
    subscriber.onEvent(tool);
    await subscriber.flush();
    assert.equal(records.length, 3);
    assert.equal(JSON.stringify(records).includes('secret'), false);
    assert.equal(records[2].toolCallCount, 1);
    assert.equal(records[2].toolCallsComplete, true);
    assert.equal(records[2].content, '[redacted]');
  }],
  ['CHAT-TRACE-01 formats valid actions and ignores malformed model logs', async () => {
    assert.equal(formatAgentTraceLog('other {"action":"tap"}'), '');
    assert.equal(formatAgentTraceLog('model response {broken}'), '');
    assert.equal(formatAgentTraceLog('model response {"action":"tap","reason":"hello  world","parameters":{"app_name":"app","text":"abc"}}'),
      'Reasoning：hello world\n动作：tap\n目标：app，输入：abc');
    assert.equal(formatAgentTraceLog('model response {"action":"stop","parameters":null}'), '动作：stop');
  }],
  ['SHARE-NAV-01 hide cancels delayed navigation and show opens pending request once', async () => {
    const scheduled = [], opened = [];
    let raw = 'request';
    const scheduler = { schedule(delay, callback) { const task = { delay, callback, cancelled: false, cancel() { this.cancelled = true; } }; scheduled.push(task); return task; } };
    const coordinator = new ShareImageNavigationCoordinator(scheduler,
      { readPending: () => raw, open: async value => { opened.push(value); } });
    coordinator.show();
    const stale = scheduled.at(-1);
    coordinator.hide();
    stale.callback();
    assert.deepEqual(opened, []);
    coordinator.show();
    scheduled.at(-1).callback();
    await Promise.resolve();
    coordinator.requestChanged(raw);
    scheduled.at(-1).callback();
    await Promise.resolve();
    assert.deepEqual(opened, ['request']);
    raw = '';
    coordinator.requestChanged(raw);
    raw = 'request';
    coordinator.requestChanged(raw);
    scheduled.at(-1).callback();
    await Promise.resolve();
    assert.deepEqual(opened, ['request', 'request']);
    coordinator.dispose();
  }],
  ['SHARE-NAV-02 new request waits for prior navigation and is ignored after disposal', async () => {
    const scheduled = [], opened = [];
    let raw = 'first', release;
    const scheduler = { schedule(delay, callback) { const task = { callback, cancel() {} }; scheduled.push(task); return task; } };
    const coordinator = new ShareImageNavigationCoordinator(scheduler, { readPending: () => raw, open: value => {
      opened.push(value);
      return value === 'first' ? new Promise(resolve => { release = resolve; }) : Promise.resolve();
    } });
    coordinator.show();
    scheduled.at(-1).callback();
    raw = 'second';
    coordinator.requestChanged(raw);
    scheduled.at(-1).callback();
    assert.deepEqual(opened, ['first']);
    release();
    await Promise.resolve();
    scheduled.at(-1).callback();
    await Promise.resolve();
    assert.deepEqual(opened, ['first', 'second']);
    coordinator.dispose();
    raw = 'third';
    coordinator.requestChanged(raw);
    scheduled.at(-1).callback();
    assert.deepEqual(opened, ['first', 'second']);
  }],
  ['SHARE-REQUEST-01 old page cannot clear a newer pending share', async () => {
    const storage = globalThis.__shareBridgeStorage;
    storage.values.clear();
    storage.setOrCreate('pendingShareImageRequest', 'new');
    assert.equal(TestShareImageBridge.clearRequestIfMatches('old'), false);
    assert.equal(TestShareImageBridge.clearRequestIfMatches(''), false);
    assert.equal(storage.get('pendingShareImageRequest'), 'new');
    assert.equal(TestShareImageBridge.clearRequestIfMatches('new'), true);
    assert.equal(storage.get('pendingShareImageRequest'), '');
  }],
  ['SHARE-REQUEST-02 slower older resolution cannot overwrite a newer image share', async () => {
    const storage = globalThis.__shareBridgeStorage;
    storage.values.clear();
    const original = TestShareImageBridge.resolveUris;
    const pending = [];
    TestShareImageBridge.resolveUris = () => new Promise(resolve => pending.push(resolve));
    try {
      TestShareImageBridge.enqueueWant({ action: 'ohos.want.action.sendData' });
      TestShareImageBridge.enqueueWant({ action: 'ohos.want.action.sendData' });
      pending[1](['new.jpg']);
      await Promise.resolve();
      const published = storage.get('pendingShareImageRequest');
      assert.deepEqual(JSON.parse(published).uris, ['new.jpg']);
      pending[0](['old.jpg']);
      await Promise.resolve();
      assert.equal(storage.get('pendingShareImageRequest'), published);
      TestShareImageBridge.enqueueWant({ action: 'ohos.want.action.sendData' });
      TestShareImageBridge.enqueueWant({ action: 'ohos.want.action.sendData' });
      pending[3]([]);
      pending[2](['valid.jpg']);
      await Promise.resolve();
      assert.deepEqual(JSON.parse(storage.get('pendingShareImageRequest')).uris, ['valid.jpg']);
    } finally { TestShareImageBridge.resolveUris = original; storage.values.clear(); }
  }],
  ['RESUME-09 checkpoint expiring during claim cannot start', async () => {
    let release, now = 999, claimed = false, calls = 0;
    const scope = { agentId: 'main', sessionNamespace: 'ns', runId: 'run' };
    const checkpoint = { schemaVersion: 1, checkpointId: 'id', agentId: 'main', scopeNamespace: 'ns',
      iteration: 0, toolCallCount: 0, createdAt: 900, messages: [] };
    const runtime = new LifecycleTestRuntime({ model: {}, pluginHost: {}, emit() {}, eventClock: { nowMs: () => now },
      checkpointTtlMs: 100, checkpointStore: { async load() { return checkpoint; }, claim() {
        if (claimed) return Promise.resolve(false);
        return new Promise(resolve => { release = () => { claimed = true; resolve(true); }; });
      } } });
    runtime.runPrepared = async () => { calls++; return 'done'; };
    const pending = runtime.resume('id', { scope }, { maxIterations: 1 });
    const expired = assert.rejects(pending, /expired/);
    await Promise.resolve();
    now = 1000;
    release();
    await expired;
    assert.equal(claimed, true);
    assert.equal(calls, 0);
  }],
  ['RESUME-08 cancellation during committed claim does not start or replay', async () => {
    let release, claimed = false, calls = 0;
    const scope = { agentId: 'main', sessionNamespace: 'ns', runId: 'run' };
    const checkpoint = { schemaVersion: 1, checkpointId: 'id', agentId: 'main', scopeNamespace: 'ns',
      iteration: 0, toolCallCount: 0, createdAt: Date.now(), messages: [] };
    const runtime = new LifecycleTestRuntime({ model: { cancel() {} }, pluginHost: {}, emit() {},
      checkpointStore: { async load() { return checkpoint; }, claim() {
        if (claimed) return Promise.resolve(false);
        return new Promise(resolve => { release = () => { claimed = true; resolve(true); }; });
      } } });
    runtime.runPrepared = async () => { calls++; return 'done'; };
    const pending = runtime.resume('id', { scope }, { maxIterations: 1 });
    const cancelled = assert.rejects(pending, /cancelled/);
    await Promise.resolve();
    runtime.cancel();
    release();
    await cancelled;
    await assert.rejects(runtime.resume('id', { scope }, { maxIterations: 1 }), /already been resumed or changed/);
    assert.equal(calls, 0);
  }],
  ['RESUME-04 cancellation during checkpoint loading prevents starting and retains retry', async () => {
    let release, calls = 0;
    const scope = { agentId: 'main', sessionNamespace: 'ns', runId: 'run' };
    const checkpoint = { schemaVersion: 1, checkpointId: 'id', agentId: 'main', scopeNamespace: 'ns',
      iteration: 0, toolCallCount: 0, createdAt: Date.now(), messages: [] };
    const runtime = new LifecycleTestRuntime({ model: { cancel() {} }, pluginHost: {}, emit() {},
      checkpointStore: { load: () => new Promise(resolve => { release = resolve; }), async claim() { return true; } } });
    runtime.runPrepared = async () => { calls++; return 'done'; };
    const pending = runtime.resume('id', { scope }, { maxIterations: 1 });
    const rejected = assert.rejects(pending, /cancelled/);
    assert.equal(runtime.isRunning, true);
    runtime.cancel();
    release(checkpoint);
    await rejected;
    assert.equal(calls, 0);
    assert.equal(runtime.isRunning, false);
    const retry = runtime.resume('id', { scope }, { maxIterations: 1 });
    release(checkpoint);
    assert.equal(await retry, 'done');
  }],
  ['COLLECTION-INIT-01 legacy and sparse scene ids preserve mapping and fallbacks', async () => {
    const specs = collectionTabSpecs();
    const views = createEmptyCollectionViewModels();
    assert.equal(views.length, specs.length);
    assert.equal(collectionViewModelByTabIndex(views, 7).title, views[1].title);
    assert.equal(collectionViewModelByTabIndex(views, 12).title, views[specs.findIndex(spec => spec.tabIndex === 12)].title);
    assert.equal(collectionViewModelByTabIndex([], 12).title, views[specs.findIndex(spec => spec.tabIndex === 12)].title);
    assert.equal(collectionViewModelByTabIndex(views, 999).title, views[0].title);
    assert.notEqual(views[0].insights, views[1].insights);
  }],
  ['SYNC-SOURCE-07 calendar consent and mail settings are owned by source service', async () => {
    globalThis.__sourceSyncTest = { reads: [], configured: 0, offer: true, choice: { skipReminder: false, other: 'keep' },
      calendar: { enabled: false, other: 'keep' }, mail: { enabled: true, aiAllowed: false } };
    const service = new MainSourceSyncService(() => ({}));
    assert.equal(service.prepareCalendarConsent('/user'), true);
    assert.equal(globalThis.__sourceSyncTest.configured, 1);
    service.setCalendarConsentReminder('/user', true);
    assert.deepEqual(globalThis.__sourceSyncTest.choice, { skipReminder: true, other: 'keep' });
    service.enableCalendar('/user');
    assert.deepEqual(globalThis.__sourceSyncTest.calendar, { enabled: true, other: 'keep' });
    assert.equal(globalThis.__sourceSyncTest.configured, 2);
    assert.deepEqual(service.mailConfiguration('/user'), { enabled: true, aiAllowed: false });
    globalThis.__sourceSyncTest.offer = false;
    assert.equal(service.prepareCalendarConsent('/user'), false);
    assert.equal(globalThis.__sourceSyncTest.configured, 2);
  }],
  ['SYNC-SOURCE-06 invalidated calendar stage does not start mail', async () => {
    let finish, active = true, mailCalls = 0;
    globalThis.__sourceSyncTest = { marks: [], attempts: [], failures: [],
      calendarRefresh: () => new Promise(resolve => { finish = resolve; }), refresh: () => { mailCalls++; } };
    const service = new MainSourceSyncService(() => ({}), null,
      { refresh: (...args) => globalThis.__sourceSyncTest.calendarRefresh(...args) });
    const work = service.executeConfiguredSources('/user', {}, true, true, true, () => {}, () => {}, () => {},
      undefined, () => active);
    active = false; finish();
    await assert.rejects(work, /取消/);
    assert.equal(mailCalls, 0);
    assert.deepEqual(globalThis.__sourceSyncTest.marks, []);
    assert.deepEqual(globalThis.__sourceSyncTest.failures, []);
  }],
  ['SYNC-SOURCE-05 startup cancellation stops later sources without recording failure', async () => {
    globalThis.__startupSyncTest = {};
    const scheduler = new TestStartupSourceSync('/user');
    let calendarCalls = 0;
    await assert.rejects(scheduler.run({ mail: true, calendar: true, chat: false }, {
      async mail() { throw new TestSyncCancelledError(); },
      async calendar() { calendarCalls++; }, async chat() {}
    }, Date.now()), /取消/);
    const stored = globalThis.__startupSyncTest['/user/workflows/startup-source-sync.json'];
    assert.equal(calendarCalls, 0);
    assert.equal(stored.mail.failedAt || 0, 0);
    assert.equal(stored.mail.successAt, 0);
  }],
  ['SYNC-SOURCE-09 startup cancellation gates late success and failure', async () => {
    for (const fails of [false, true]) {
      globalThis.__startupSyncTest = {};
      const scheduler = new TestStartupSourceSync('/user');
      let active = true, settle, calendarCalls = 0;
      const progress = [];
      const work = scheduler.run({ mail: true, calendar: true, chat: false }, {
        mail: () => new Promise((resolve, reject) => { settle = fails ? () => reject(new Error('late')) : resolve; }),
        async calendar() { calendarCalls++; }, async chat() {}
      }, 1000, event => progress.push(event), false, () => active);
      active = false; settle();
      await assert.rejects(work, /取消/);
      const stored = globalThis.__startupSyncTest['/user/workflows/startup-source-sync.json'];
      assert.ok(stored.mail.attemptedAt >= 1000);
      assert.equal(stored.mail.successAt, 0);
      assert.equal(stored.mail.failedAt || 0, 0);
      assert.equal(calendarCalls, 0);
      assert.equal(progress.length, 1);
      assert.equal(progress[0].finished, false);
    }
    globalThis.__startupSyncTest = {};
    const scheduler = new TestStartupSourceSync('/user');
    await assert.rejects(scheduler.run({ mail: true, calendar: false, chat: false }, {
      async mail() {}, async calendar() {}, async chat() {}
    }, 1000, undefined, false, () => false), /取消/);
    assert.deepEqual(globalThis.__startupSyncTest, {});
  }],
  ['MAIL-05 late connect after cancellation is closed before completion', async () => {
    let finishConnect, closeCalls = 0;
    globalThis.__imapTest = { socket: { bind: async () => {}, close: async () => { closeCalls++; },
      connect: () => new Promise(resolve => { finishConnect = resolve; }), on() {} } };
    const client = new MailImapClient();
    const opening = client.open({ host: 'example.invalid', port: 993 });
    await Promise.resolve();
    let closed = false;
    const closing = client.close().then(() => { closed = true; });
    await Promise.resolve(); await Promise.resolve();
    assert.equal(closed, false);
    finishConnect();
    await assert.rejects(opening);
    await closing;
    assert.equal(closeCalls, 2);
  }],
  ['MAIL-04 cancellation during bind waits before closing and never connects', async () => {
    let finishBind, closeCalls = 0, connectCalls = 0;
    globalThis.__imapTest = { socket: { bind: () => new Promise(resolve => { finishBind = resolve; }),
      close: async () => { closeCalls++; }, connect: async () => { connectCalls++; }, on() {} } };
    const client = new MailImapClient();
    const opening = client.open({ host: 'example.invalid', port: 993 });
    let closed = false;
    const closing = client.close().then(() => { closed = true; });
    await Promise.resolve();
    assert.equal(closed, false);
    assert.equal(closeCalls, 0);
    finishBind();
    await assert.rejects(opening);
    await closing;
    assert.equal(closeCalls, 1);
    assert.equal(connectCalls, 0);
    await assert.rejects(client.open({ host: 'example.invalid', port: 993 }));
  }],
  ['MAIL-06 connection recovery runs independently of a new mail sync', async () => {
    let release, recovered = 0, closes = 0;
    MailService.unresolvedConnection = { retryClose() { closes++; return new Promise(resolve => { release = resolve; }); } };
    MailService.unresolvedOnRecovered = () => { recovered++; };
    const recovery = MailService.recoverConnection();
    await assert.rejects(MailService.recoverConnection(), /正在同步/);
    release();
    await recovery;
    assert.equal(closes, 1);
    assert.equal(recovered, 1);
    assert.equal(MailService.unresolvedConnection, null);
    await MailService.recoverConnection();
    assert.equal(closes, 1);
  }],
  ['MAIL-03 unresolved connection blocks new work until retry close succeeds', async () => {
    let release, attempts = 0, recovered = 0;
    MailService.unresolvedConnection = { retryClose() { attempts++; return new Promise((resolve, reject) => { release = { resolve, reject }; }); } };
    MailService.unresolvedOnRecovered = () => { recovered++; };
    const first = MailService.refresh('/user', {}, () => ({}));
    await assert.rejects(MailService.refresh('/user', {}, () => ({})), /正在同步/);
    release.reject(new Error('mail_socket_close_failed'));
    await assert.rejects(first, /邮箱连接尚未关闭/);
    assert.notEqual(MailService.unresolvedConnection, null);
    assert.equal(recovered, 0);
    const second = MailService.refresh('/user', {}, () => ({}));
    release.resolve();
    await second;
    assert.equal(attempts, 2);
    assert.equal(MailService.unresolvedConnection, null);
    assert.equal(recovered, 1);
  }],
  ['SYNC-SOURCE-04 failed TLS cleanup retains resource and emits alert', async () => {
    let reject, recovered;
    globalThis.__sourceSyncTest = { marks: [], attempts: [], failures: [], refresh: (...args) => {
      recovered = args[6]; return new Promise((_, r) => { reject = r; });
    } };
    const alerts = [];
    const operation = new ManagedOperation('mail-leak', 'trace', null,
      { resourceLeak(_id, _trace, active) { alerts.push(active); } });
    const service = new MainSourceSyncService(() => ({}), () => operation);
    const work = service.executeMail('/user', {}, () => {}, () => {});
    service.cancelMail();
    reject(new Error('mail_socket_close_failed'));
    await assert.rejects(work, /取消/);
    assert.equal(operation.resources.activeCount(), 1);
    assert.deepEqual(alerts, [1]);
    recovered();
    assert.equal(operation.resources.activeCount(), 0);
    recovered();
    assert.equal(operation.resources.activeCount(), 0);
  }],
  ['SYNC-SOURCE-03 managed mail cancellation waits for work cleanup', async () => {
    let finish, token;
    globalThis.__sourceSyncTest = { marks: [], attempts: [], failures: [], refresh: (...args) => {
      token = args[5]; return new Promise(resolve => { finish = resolve; });
    } };
    const operation = new ManagedOperation('mail-test', 'trace');
    const service = new MainSourceSyncService(() => ({}), () => operation);
    let settled = false;
    const work = service.executeMail('/user', {}, () => {}, () => {});
    work.catch(() => { settled = true; });
    service.cancelMail();
    assert.equal(token.cancelled, true);
    await Promise.resolve();
    assert.equal(settled, false);
    assert.equal(operation.resources.activeCount(), 1);
    finish();
    await assert.rejects(work, /取消/);
    assert.equal(operation.resources.activeCount(), 0);
    assert.deepEqual(globalThis.__sourceSyncTest.marks, []);
    assert.deepEqual(globalThis.__sourceSyncTest.failures, []);
  }],
  ['SYNC-SOURCE-10 invalidated mail cannot record late success or failure', async () => {
    for (const fails of [false, true]) {
      let active = true, settle, message, progress, observed = 0;
      globalThis.__sourceSyncTest = { marks: [], attempts: [], failures: [], refresh: (...args) => {
        message = args[3]; progress = args[4];
        return new Promise((resolve, reject) => { settle = fails ? () => reject(new Error('late')) : resolve; });
      } };
      const service = new MainSourceSyncService(() => ({}));
      const work = service.executeMail('/user', {}, () => { observed++; }, () => { observed++; }, undefined, () => active);
      active = false; message('late'); progress({ percent: 50 }); settle();
      await assert.rejects(work, /取消/);
      assert.equal(observed, 0);
      assert.deepEqual(globalThis.__sourceSyncTest.attempts, ['mail']);
      assert.deepEqual(globalThis.__sourceSyncTest.marks, []);
      assert.deepEqual(globalThis.__sourceSyncTest.failures, []);
    }
  }],
  ['SYNC-SOURCE-02 cancelled mail propagates token and never marks success or failure', async () => {
    let finish, received;
    globalThis.__sourceSyncTest = { marks: [], attempts: [], failures: [],
      refresh: (...args) => { received = args[5]; return new Promise(resolve => { finish = resolve; }); } };
    const service = new MainSourceSyncService(() => ({}));
    const token = { cancelled: false };
    const work = service.executeMail('/user', {}, () => {}, () => {}, token);
    assert.equal(received, token);
    token.cancelled = true;
    finish();
    await assert.rejects(work, /取消/);
    assert.deepEqual(globalThis.__sourceSyncTest.attempts, ['mail']);
    assert.deepEqual(globalThis.__sourceSyncTest.marks, []);
    assert.deepEqual(globalThis.__sourceSyncTest.failures, []);
    await assert.rejects(service.executeMail('/user', {}, () => {}, () => {}, token), /取消/);
    assert.deepEqual(globalThis.__sourceSyncTest.attempts, ['mail']);
  }],
  ['MAIL-02 cancelling analysis aborts its client and rejects late results', async () => {
    let resolve, listener, aborts = 0, writes = 0;
    globalThis.__mailCancelTest = { analyze: () => new Promise(r => { resolve = r; }) };
    const token = { cancelled: false, subscribe(fn) { listener = fn; return () => { listener = null; }; } };
    const settings = { enabled: true }, item = { id: 'm', analysisKey: '', analysisError: '', bodyError: '' };
    const saved = { accountKey: 'a', day: 'today', items: [item], error: '' };
    const store = { settings: () => settings, accountKey: () => 'a', current: () => ({ items: [] }),
      save() { writes++; }, analysisKey: () => 'key' };
    const running = MailService.analyzePending(store, saved, [item], settings, {}, 'model', Date.now(), () => {},
      () => ({ cancelActiveRequests() { aborts++; } }), token);
    assert.equal(writes, 1);
    token.cancelled = true; listener();
    resolve([{ id: 'm', relevant: true, summary: 'late', reason: 'late' }]);
    await assert.rejects(running, /取消/);
    assert.equal(aborts, 1);
    assert.equal(writes, 1);
    assert.equal(item.analysisKey, '');
  }],
  ['SYNC-SOURCE-01 source configuration and cached calendar timestamps', async () => {
    globalThis.__sourceSyncTest = { reads: [], marks: [], calendar: { enabled: true }, mail: { enabled: true },
      snapshot: { error: 'calendar error', syncedAt: 'invalid' } };
    const service = new MainSourceSyncService(() => ({}));
    assert.deepEqual(service.sourceConfiguration('/user', true), { calendarEnabled: false, calendarError: '', mailEnabled: false });
    assert.deepEqual(globalThis.__sourceSyncTest.reads, []);
    assert.deepEqual(service.sourceConfiguration('/user', false), { calendarEnabled: true, calendarError: 'calendar error', mailEnabled: true });
    service.recordCachedCalendarSync('/user');
    assert.deepEqual(globalThis.__sourceSyncTest.marks, []);
    globalThis.__sourceSyncTest.snapshot.syncedAt = '2026-01-01T00:00:00Z';
    service.recordCachedCalendarSync('/user');
    assert.deepEqual(globalThis.__sourceSyncTest.marks, [['/user', 'calendar', Date.parse('2026-01-01T00:00:00Z')]]);
  }],
  ['MAIL-01 injected model receives mail and propagates results and failures', async () => {
    const items = [{ id: 'm1', from: 'sender', subject: 'subject', body: 'body', truncated: false, bodyError: '' }];
    const settings = { interested: 'meetings', ignored: 'ads' };
    const config = { enabled: true, baseUrl: 'https://model.example', apiKey: 'key', model: 'model' };
    let request;
    const client = { async chatCompletion(options) {
      request = options;
      return { content: JSON.stringify({ items: [{ id: 'm1', relevant: true, summary: 'meeting', reason: 'relevant' }] }),
        finishReason: 'stop', assistantMessage: {} };
    } };
    const decisions = await MailAnalysis.analyze(items, settings, config, client, 1234);
    assert.equal(request.readTimeout, 1234);
    assert.equal(request.logResponseContent, false);
    assert.equal(JSON.parse(request.messages[1].content).messages[0].id, 'm1');
    assert.equal(decisions[0].summary, 'meeting');
    await assert.rejects(MailAnalysis.analyze(items, settings, config,
      { async chatCompletion() { throw new Error('provider failure'); } }), /provider failure/);
    await assert.rejects(MailAnalysis.analyze(items, settings, { ...config, enabled: false }, client), /配置云端模型/);
  }],
  ['CHAT-RUN-11 request cleanup failure fails operation and unlocks', async () => {
    const alerts = [];
    const limiter = new ManagedConcurrencyLimiter({ global: 1, user: 1, agent: 1, maxPending: 0 });
    const control = { createOperationId: () => 'leaking-chat', cancelOperation() {},
      finishOperation() { throw new Error('request remains active'); }, revokeAll() {} };
    const state = new MainChatRunStateService(control, limiter, null,
      { resourceLeak(id, _trace, count) { alerts.push([id, count]); } });
    await assert.rejects(state.run(async () => {}), /resource_leak/);
    assert.equal(state.isRunning, false);
    assert.equal(await state.settlePrevious(), false);
    assert.deepEqual(alerts, [['leaking-chat', 1]]);
    assert.equal(limiter.activeCount(), 1);
  }],
  ['CHAT-RUN-12 settlement waits for cancelled work and reports actual drain', async () => {
    let release, started;
    const running = new Promise(resolve => { started = resolve; });
    const state = new MainChatRunStateService();
    const work = state.run(() => { started(); return new Promise(resolve => { release = resolve; }); });
    await running;
    state.dispose();
    let settled = false;
    const pending = state.settlePrevious().then(result => { settled = true; return result; });
    await Promise.resolve(); await Promise.resolve();
    assert.equal(settled, false);
    release();
    await work;
    assert.equal(await pending, true);
    assert.equal(await state.settlePrevious(), true);
  }],
  ['CHAT-RUN-10 deadline cancels queued and active chat without early unlock', async () => {
    let now = 0, timeout;
    const deadline = { clock: { monotonicNow: () => now }, scheduler: { schedule(_delay, callback) {
      timeout = callback; return { cancel() {} };
    } }, deadlineMs: 120000 };
    const limiter = new ManagedConcurrencyLimiter({ global: 1, user: 1, agent: 1 });
    const blocker = new ManagedOperation('main-blocker', 'trace');
    const blockerLease = await limiter.acquire('local-user', 'home-ai', blocker.cancellation);
    const calls = [];
    const control = { createOperationId: () => 'main-deadline', cancelOperation(id) { calls.push('cancel:' + id); },
      finishOperation(id) { calls.push('finish:' + id); }, revokeAll() {} };
    const state = new MainChatRunStateService(control, limiter, deadline);
    let started = false;
    const queued = state.run(async () => { started = true; });
    now = 120000;
    timeout();
    await assert.rejects(queued, /请求超时/);
    assert.equal(started, false);
    assert.equal(limiter.pendingCount(), 0);
    blockerLease.release();

    now = 0;
    let release;
    const active = state.run(async () => { await new Promise(resolve => { release = resolve; });
      assert.equal(state.timedOut, true); });
    await Promise.resolve();
    now = 120000;
    timeout();
    assert.equal(state.isRunning, true);
    assert.equal(await state.run(async () => {}), false);
    release();
    assert.equal(await active, false);
    assert.equal(state.isRunning, false);
    assert.equal(limiter.activeCount(), 0);
    assert.deepEqual(calls, ['cancel:main-deadline', 'finish:main-deadline', 'cancel:main-deadline', 'finish:main-deadline']);
  }],
  ['CHAT-RUN-10 delayed request drain releases chat resources and budget', async () => {
    const limiter = new ManagedConcurrencyLimiter({ global: 1, user: 1, agent: 1, maxPending: 0 });
    let active = true, drained, operation;
    const control = { createOperationId: () => 'draining-chat', cancelOperation() {}, revokeAll() {},
      finishOperation() { if (active) throw new Error('request remains active'); },
      onOperationDrained(_id, callback) { drained = callback; } };
    const state = new MainChatRunStateService(control, limiter);
    await assert.rejects(state.run(async () => { operation = state.operation; }), /resource_leak/);
    assert.equal(operation.resources.activeCount(), 1);
    assert.equal(limiter.activeCount(), 1);
    let started = false, accepted = false;
    await assert.rejects(state.run(async () => { started = true; }, () => { accepted = true; }), /尚未释放/);
    assert.equal(started, false);
    assert.equal(accepted, false);
    active = false;
    drained();
    assert.equal(operation.resources.activeCount(), 0);
    assert.equal(limiter.activeCount(), 0);
    assert.equal(await state.run(async () => { started = true; }), true);
    assert.equal(started, true);
  }],
  ['CHAT-RUN-09 queued main chat cancellation never starts preparation', async () => {
    const limiter = new ManagedConcurrencyLimiter({ global: 1, user: 1, agent: 1, maxPending: 2 });
    const blocker = new ManagedOperation('blocker', 'trace');
    const lease = await limiter.acquire('local-user', 'home-ai', blocker.cancellation);
    const calls = [];
    const control = { createOperationId: () => 'main-op', cancelOperation(id) { calls.push('cancel:' + id); },
      finishOperation(id) { calls.push('finish:' + id); }, revokeAll() {} };
    const state = new MainChatRunStateService(control, limiter);
    let started = false, accepted = 0;
    const queued = state.run(async () => { started = true; }, () => { accepted++; });
    assert.equal(limiter.pendingCount(), 1);
    assert.equal(accepted, 1);
    assert.equal(await state.run(async () => {}, () => { accepted++; }), false);
    assert.equal(accepted, 1);
    assert.equal(state.requestCancel(), true);
    assert.equal(await queued, false);
    assert.equal(started, false);
    assert.equal(limiter.pendingCount(), 0);
    assert.deepEqual(calls, ['cancel:main-op', 'finish:main-op']);
    lease.release();
    assert.equal(limiter.activeCount(), 0);
    assert.equal(await state.run(async () => { started = true; }), true);
    assert.equal(started, true);
    assert.equal(limiter.activeCount(), 0);
  }],
  ['PERF-07 bounded queue rejects excess without blocking eligible owners', async () => {
    const limiter = new ManagedConcurrencyLimiter({ global: 2, user: 1, agent: 1, maxPending: 1 });
    const operations = Array.from({ length: 4 }, (_, i) => new ManagedOperation('queue-' + i, 'trace'));
    const first = await limiter.acquire('u1', 'a', operations[0].cancellation);
    const queued = limiter.acquire('u1', 'b', operations[1].cancellation);
    await assert.rejects(limiter.acquire('u1', 'c', operations[2].cancellation), /operation_busy/);
    const independent = await limiter.acquire('u2', 'd', operations[3].cancellation);
    assert.equal(limiter.activeCount(), 2);
    assert.equal(limiter.pendingCount(), 1);
    await operations[1].abort();
    await assert.rejects(queued, /cancelled/);
    first.release(); independent.release();
    assert.equal(limiter.activeCount(), 0);
    assert.equal(limiter.pendingCount(), 0);
    assert.throws(() => new ManagedConcurrencyLimiter({ global: 1, user: 1, agent: 1, maxPending: -1 }));
  }],
  ['PERF-08 full model queue reports busy and releases its operation', async () => {
    let release;
    const limiter = new ManagedConcurrencyLimiter({ global: 1, user: 1, agent: 1, maxPending: 0 });
    const deadline = { clock: { monotonicNow: () => 0 }, scheduler: { schedule: () => ({ cancel() {} }) }, deadlineMs: 120000 };
    const gateway = { cancelOperation() {}, finishOperation() { return true; } };
    const runner = new ScopedModelOperationRunner(gateway, 'home', deadline, { resourceLeak() {} }, limiter, 'user');
    const first = runner.run(() => new Promise(resolve => { release = resolve; }));
    await Promise.resolve();
    let started = false;
    await assert.rejects(runner.run(async () => { started = true; }), /当前请求较多/);
    assert.equal(started, false);
    assert.equal(limiter.pendingCount(), 0);
    release('ok');
    await first;
    assert.equal(limiter.activeCount(), 0);
  }],
  ['PERF-04 shared concurrency limits and queued cancellation', async () => {
    const limiter = new ManagedConcurrencyLimiter({ global: 4, user: 2, agent: 1 });
    const ops = Array.from({ length: 7 }, (_, i) => new ManagedOperation('limit-' + i, 'trace'));
    const first = await Promise.all([limiter.acquire('u1', 'a', ops[0].cancellation),
      limiter.acquire('u1', 'b', ops[1].cancellation), limiter.acquire('u2', 'c', ops[2].cancellation),
      limiter.acquire('u2', 'd', ops[3].cancellation)]);
    assert.equal(limiter.activeCount(), 4);
    const cancelled = limiter.acquire('u1', 'e', ops[4].cancellation);
    const next = limiter.acquire('u3', 'e', ops[5].cancellation);
    const sameAgent = limiter.acquire('u3', 'c', ops[6].cancellation);
    assert.equal(limiter.pendingCount(), 3);
    await ops[4].abort();
    await assert.rejects(cancelled, /cancelled/);
    first[0].release();
    const fifth = await next;
    assert.equal(limiter.activeCount(), 4);
    assert.equal(limiter.pendingCount(), 1);
    first[2].release();
    const sixth = await sameAgent;
    first.forEach(lease => lease.release());
    fifth.release(); sixth.release();
    assert.equal(limiter.activeCount(), 0);
    assert.equal(limiter.pendingCount(), 0);
  }],
  ['MODEL-CLEANUP-01 cancellation waits for pending model work', async () => {
    let release, started, settled = false;
    const ready = new Promise(resolve => { started = resolve; });
    const deadline = { clock: { monotonicNow: () => 0 }, scheduler: { schedule: () => ({ cancel() {} }) }, deadlineMs: 120000 };
    const runner = new ScopedModelOperationRunner({ cancelOperation() {}, finishOperation() { return true; } }, 'share',
      deadline, { resourceLeak() {} }, permissiveLimiter(), 'user');
    const work = runner.run(() => { started(); return new Promise(resolve => { release = resolve; }); });
    const rejected = assert.rejects(work, /请求已取消/);
    await ready;
    runner.cancelAll();
    const cleanup = runner.settleCleanup().then(result => { settled = true; return result; });
    await Promise.resolve();
    assert.equal(settled, false);
    release('late');
    await rejected;
    assert.equal(await cleanup, true);
  }],
  ['PERF-09 failed request cleanup retains its concurrency lease', async () => {
    const limiter = new ManagedConcurrencyLimiter({ global: 1, user: 1, agent: 1, maxPending: 0 });
    const deadline = { clock: { monotonicNow: () => 0 }, scheduler: { schedule: () => ({ cancel() {} }) }, deadlineMs: 120000 };
    let cleanupCalls = 0;
    const gateway = { cancelOperation() {}, finishOperation() { return ++cleanupCalls > 1; } };
    const alerts = [];
    const runner = new ScopedModelOperationRunner(gateway, 'one', deadline,
      { resourceLeak(id) { alerts.push(id); } }, limiter, 'user');
    await assert.rejects(runner.run(async () => 'done'), /resource_leak/);
    assert.equal(alerts.length, 1);
    assert.equal(limiter.activeCount(), 1);
    await assert.rejects(runner.run(async () => 'unexpected'), /请求较多/);
  }],
  ['PERF-10 drained request group restores retained capacity', async () => {
    const limiter = new ManagedConcurrencyLimiter({ global: 1, user: 1, agent: 1, maxPending: 0 });
    const groups = new RequestGroupRegistry();
    const request = {};
    const deadline = { clock: { monotonicNow: () => 0 }, scheduler: { schedule: () => ({ cancel() {} }) }, deadlineMs: 120000 };
    const gateway = { cancelOperation(id) { groups.takeOperation(id); },
      finishOperation(id) { return groups.finishOperation(id); },
      onOperationDrained(id, listener) { groups.onDrained(id, listener); } };
    const runner = new ScopedModelOperationRunner(gateway, 'one', deadline, { resourceLeak() {} }, limiter, 'user');
    let resources;
    const originalRegister = ModelResourceRegistry.prototype.register;
    ModelResourceRegistry.prototype.register = function(kind, resource) {
      if (kind === 'network') resources = this;
      return originalRegister.call(this, kind, resource);
    };
    let running;
    try { running = runner.run(async id => { groups.register(request, id); return 'done'; }); }
    finally { ModelResourceRegistry.prototype.register = originalRegister; }
    await assert.rejects(running, /resource_leak/);
    assert.equal(limiter.activeCount(), 1);
    assert.equal(resources.activeCount(), 1);
    assert.equal(await runner.settleCleanup(), false);
    groups.unregister(request);
    assert.equal(limiter.activeCount(), 0);
    assert.equal(resources.activeCount(), 0);
    assert.equal(await runner.settleCleanup(), true);
    assert.equal(await runner.run(async () => 'recovered'), 'recovered');
  }],
  ['PERF-05 queued model cancellation never starts the action', async () => {
    const limiter = new ManagedConcurrencyLimiter({ global: 1, user: 1, agent: 1 });
    const deadline = { clock: { monotonicNow: () => 0 }, scheduler: { schedule: () => ({ cancel() {} }) }, deadlineMs: 120000 };
    const gateway = { cancelOperation() {}, finishOperation() { return true; } };
    const alerts = { resourceLeak() {} };
    const first = new ScopedModelOperationRunner(gateway, 'one', deadline, alerts, limiter, 'user');
    const second = new ScopedModelOperationRunner(gateway, 'two', deadline, alerts, limiter, 'user');
    let release, started = false;
    const running = first.run(() => new Promise(resolve => { release = resolve; }));
    await Promise.resolve();
    const queued = second.run(async () => { started = true; return 'unexpected'; });
    second.cancelAll();
    await assert.rejects(queued, /请求已取消/);
    assert.equal(started, false);
    assert.equal(limiter.pendingCount(), 0);
    release('ok');
    assert.equal(await running, 'ok');
    assert.equal(limiter.activeCount(), 0);
  }],
  ['PERF-06 queued model timeout never starts the action', async () => {
    let now = 0, release, started = false;
    const timers = [];
    const limiter = new ManagedConcurrencyLimiter({ global: 1, user: 1, agent: 1 });
    const deadline = { clock: { monotonicNow: () => now }, scheduler: { schedule(_delay, callback) {
      timers.push(callback); return { cancel() {} };
    } }, deadlineMs: 120000 };
    const gateway = { cancelOperation() {}, finishOperation() { return true; } };
    const alerts = { resourceLeak() {} };
    const first = new ScopedModelOperationRunner(gateway, 'one', deadline, alerts, limiter, 'user');
    const second = new ScopedModelOperationRunner(gateway, 'two', deadline, alerts, limiter, 'user');
    const running = first.run(() => new Promise(resolve => { release = resolve; }));
    await Promise.resolve();
    const queued = second.run(async () => { started = true; return 'unexpected'; });
    now = 120000;
    timers[1]();
    await assert.rejects(queued, /请求超时/);
    assert.equal(started, false);
    assert.equal(limiter.pendingCount(), 0);
    release('ok');
    await assert.rejects(running, /请求超时/);
    assert.equal(limiter.activeCount(), 0);
  }],
  ['PERF-03 child policy cannot extend parent deadline', async () => {
    let now = 100;
    const deadline = { clock: { monotonicNow: () => now }, scheduler: { schedule: () => ({ cancel() {} }) }, deadlineMs: 1000 };
    const policy = { backgroundMode: 'cancel', resumable: false, checkpointRequired: false, deadlineMs: 1000, maxAttempts: 3 };
    const parent = new ManagedOperation('policy-parent', 'trace', deadline, null, 'parent', undefined, policy);
    assert.equal(parent.start(), true);
    now = 200;
    const short = parent.createChild('short-owner', { ...policy, deadlineMs: 50 });
    const long = parent.createChild('short-owner', { ...policy, deadlineMs: 5000 });
    assert.notEqual(short.operationId, long.operationId);
    assert.notEqual(short.operationId, parent.operationId);
    assert.equal(short.deadlineAt, 250);
    assert.equal(long.deadlineAt, 1100);
    assert.equal(short.policy.maxAttempts, 3);
    assert.throws(() => parent.createChild('bad', { ...policy, backgroundMode: 'pause', resumable: false }));
    assert.throws(() => parent.createChild('bad', { ...policy, maxAttempts: 0 }));
    await parent.abort();
  }],
  ['SESSION-17 invalid candidate identities preserve current conversation', () => {
    const storage = globalThis.__sessionControllerStorage;
    const sessions = [{ id: '', mode: 'local_inference' }];
    const currentRecord = { id: 'old', mode: 'cloud_agent', messages: [] };
    let creates = 0;
    storage.loadIndex = () => sessions;
    storage.loadSession = (_dir, id) => id === 'candidate' ? { id: 'other', mode: 'local_inference', messages: [] } : null;
    storage.createSession = () => { creates++; throw new Error('unexpected create'); };
    const current = { sessions, activeSessionId: 'old', activeMessages: [], mode: 'cloud_agent', activeSession: currentRecord };
    assert.equal(ChatSessionController.switchMode('/files', current, 'local_inference').activeSessionId, 'old');
    sessions[0].id = 'candidate';
    assert.equal(ChatSessionController.switchMode('/files', current, 'local_inference').activeSessionId, 'old');
    assert.equal(creates, 0);
  }],
  ['SESSION-16 mode mismatch preserves current conversation without creating a replacement', () => {
    const storage = globalThis.__sessionControllerStorage;
    const sessions = [{ id: 'mismatch', mode: 'local_inference' }];
    const wrong = { id: 'mismatch', mode: 'cloud_agent', messages: [] };
    const currentRecord = { id: 'old', mode: 'cloud_agent', messages: [] };
    let creates = 0;
    storage.loadIndex = () => sessions;
    storage.loadSession = () => wrong;
    storage.createSession = () => { creates++; throw new Error('unexpected create'); };
    const current = { sessions, activeSessionId: 'old', activeMessages: [], mode: 'cloud_agent', activeSession: currentRecord };
    const result = ChatSessionController.switchMode('/files', current, 'local_inference');
    assert.equal(result.activeSessionId, 'old');
    assert.equal(result.activeSession, currentRecord);
    assert.equal(creates, 0);
  }],
  ['SESSION-15 mode switch skips unreadable candidates without modifying them', () => {
    const storage = globalThis.__sessionControllerStorage;
    const sessions = [{ id: 'unreadable', mode: 'local_inference' }, { id: 'valid', mode: 'local_inference' }];
    const valid = { id: 'valid', mode: 'local_inference', messages: [] };
    let creates = 0, deletes = 0;
    storage.loadIndex = () => sessions;
    storage.loadSession = (_dir, id) => id === 'valid' ? valid : null;
    storage.createSession = () => { creates++; throw new Error('unexpected create'); };
    storage.deleteSession = () => { deletes++; };
    const current = { sessions, activeSessionId: 'old', activeMessages: [], mode: 'cloud_agent', activeSession: null };
    const result = ChatSessionController.switchMode('/files', current, 'local_inference');
    assert.equal(result.activeSessionId, 'valid');
    assert.equal(creates, 0);
    assert.equal(deletes, 0);
    assert.equal(result.sessions.length, 2);
  }],
  ['SESSION-04 deleting a background session preserves the active conversation', async () => {
    const storage = globalThis.__sessionControllerStorage;
    const active = { id: 'active', mode: 'cloud', messages: [{ id: 'm', content: 'hello' }] };
    let nextCalls = 0;
    storage.deleteSession = (_dir, id) => id === 'background';
    storage.loadIndex = () => [{ id: 'active' }];
    storage.nextSessionAfterDelete = () => { nextCalls++; return null; };
    const state = { sessions: [{ id: 'active' }, { id: 'background' }], activeSessionId: 'active',
      activeMessages: active.messages, mode: 'cloud', activeSession: active };
    const result = ChatSessionController.deleteSession('/files', state, 'background', 'cloud');
    assert.equal(result.activeSessionId, 'active');
    assert.equal(result.activeSession, active);
    assert.deepEqual(result.activeMessages, active.messages);
    assert.deepEqual(result.sessions, [{ id: 'active' }]);
    assert.equal(nextCalls, 0);
  }],
  ['SESSION-02 missing background messages never switch active session', async () => {
    const storage = globalThis.__sessionControllerStorage;
    const background = { id: 'background', mode: 'cloud_agent', messages: [createChatMessage('existing', 'assistant',
      CHAT_MESSAGE_KIND_CHAT, 'old', 1)], updatedAt: 0 };
    const active = { id: 'active', mode: 'cloud_agent', messages: [] };
    storage.loadSession = (_dir, id) => id === 'background' ? background : active;
    storage.loadIndex = () => [{ id: 'active' }, { id: 'background' }];
    let saves = 0;
    storage.saveSession = () => { saves++; };
    const state = { sessions: [{ id: 'active' }], activeSessionId: 'active', activeMessages: [],
      mode: 'cloud_agent', activeSession: active };
    assert.equal(ChatSessionController.updateMessageContentInSession('/files', state, 'background', 'missing', 'x'), state);
    assert.equal(ChatSessionController.updateMessageVoiceMetadataInSession('/files', state, 'background', 'missing'), state);
    assert.equal(ChatSessionController.appendTaskTraceLineToSession('/files', state, 'background', 'step', 'missing'), state);
    assert.equal(saves, 0);
    const updated = ChatSessionController.updateMessageContentInSession('/files', state, 'background', 'existing', 'new');
    assert.equal(updated.activeSessionId, 'active');
    assert.equal(background.messages[0].content, 'new');
    assert.equal(saves, 1);
  }],
  ['CHAT-TURN-03 disposed run ignores a late context preparation result', async () => {
    let finish, active = true, appended = 0, executions = 0;
    const state = { operationId: 'op', isDisposed: false, cancelRequested: false, timedOut: false,
      acceptsEvents: () => active, requireActive: () => { if (!active) throw new Error('cancelled'); } };
    const run = new MainChatStreamRun(new MainChatStreamViewModel(false), { reset() {} }, 's', 'm',
      { run: async () => { executions++; return {}; } }, state, 1);
    const work = run.runTurn({ prepare: () => new Promise(resolve => { finish = resolve; }) }, {}, 'task', false,
      { loadSession: () => ({}), onSummary() {}, onNotice() {}, append() { appended++; }, update() {}, log() {} });
    active = false; state.isDisposed = true;
    finish({ messages: [], imageDataUrls: [] });
    await work;
    assert.equal(appended, 0);
    assert.equal(executions, 0);
  }],
  ['CHAT-TURN-02 does not start execution after assistant callback invalidates run', async () => {
    let active = true, executions = 0;
    const state = { operationId: 'op', isDisposed: true, cancelRequested: true, timedOut: false,
      acceptsEvents: () => active, requireActive: () => { if (!active) throw new Error('cancelled'); } };
    const run = new MainChatStreamRun(new MainChatStreamViewModel(false), { reset() {} }, 's', 'm',
      { run: async () => { executions++; return {}; } }, state, 1);
    await run.runTurn({ prepare: async () => ({ messages: [], imageDataUrls: [] }) }, {}, 'task', false,
      { loadSession: () => ({}), onSummary() {}, onNotice() {}, append() { active = false; }, update() {}, log() {} });
    assert.equal(executions, 0);
  }],
  ['CHAT-TURN-01 prepares, executes and finalizes the same session', async () => {
    const calls = [];
    const state = { operationId: 'op', isDisposed: false, cancelRequested: false, timedOut: false,
      acceptsEvents: () => true, requireActive() {} };
    const persistence = { reset: () => calls.push('reset'), schedule: () => calls.push('schedule'),
      finish: (session, message, content) => calls.push(['finish', session, message, content]) };
    const execution = { run: async request => { request.onEvent({ kind: 'message_update', content: 'delta' });
      return { content: 'response', finishReason: 'stop' }; } };
    const run = new MainChatStreamRun(new MainChatStreamViewModel(false), persistence, 's', 'm', execution, state, 1);
    const preparation = { prepare: async (_session, _message, callbacks) => {
      callbacks.requireActive(); callbacks.onSummary('summary', 'id', 1); return { messages: [], imageDataUrls: [] };
    } };
    await run.runTurn(preparation, {}, 'task', false, { loadSession: () => ({}),
      onSummary: () => calls.push('summary'), onNotice() {}, append: value => calls.push(['append', value]),
      update() {}, log() {} });
    assert.deepEqual(calls, ['reset', 'summary', ['append', ''], 'schedule', ['finish', 's', 'm', 'delta']]);
    run.onEvent({ kind: 'message_update', content: 'late' });
    assert.equal(calls.length, 5);
  }],
  ['CHAT-STREAM-RUN-03 execution drops invalidated events and result', async () => {
    let request, finish, active = true;
    const calls = [];
    const execution = { run: value => { request = value; return new Promise(resolve => { finish = resolve; }); } };
    const state = { operationId: 'op', acceptsEvents: () => active,
      requireActive: () => { if (!active) throw new Error('cancelled'); } };
    const run = new MainChatStreamRun(new MainChatStreamViewModel(false),
      { schedule: () => calls.push('schedule'), finish: () => calls.push('finish') }, 's', 'm', execution, state, 1);
    const work = run.execute([], 'ask', [], value => calls.push(value));
    active = false;
    request.onEvent({ kind: 'message_update', content: 'late' });
    request.onPluginError('late');
    finish({ content: 'late', finishReason: 'stop' });
    await assert.rejects(work, /cancelled/);
    assert.deepEqual(calls, []);
  }],
  ['CHAT-STREAM-RUN-02 finalizes cancellation and failure according to message state', () => {
    const calls = [];
    const persistence = { reset: () => calls.push('reset'), schedule() {},
      finish: (_s, _m, content) => calls.push(['finish', content]) };
    const callbacks = { append: content => calls.push(['append', content]),
      update: (content, trace) => calls.push(['update', content, trace]), log: message => calls.push(['log', message]) };
    const run = new MainChatStreamRun(new MainChatStreamViewModel(false), persistence, 's', 'm');
    run.finishFailure(true, true, new Error('ignored'), false, callbacks);
    assert.deepEqual(calls.slice(0, 2), ['reset', ['append', '本次回复已超时。']]);
    calls.length = 0;
    run.finishFailure(false, false, new Error('offline'), true, callbacks);
    // 失败回复带一键重试卡片（错误不直接终止，由卡片承接重试）。
    const retryCard = '[错误] offline\n\n' + globalThis.__actionCard.buildChatActionCardBlock('本次回复失败，可一键重试', [{ label: '重试', message: '请重试刚才的请求。' }]);
    assert.deepEqual(calls.slice(0, 2), ['reset', ['update', retryCard, []]]);
    calls.length = 0;
    run.finishFailure(true, false, new Error('ignored'), true, callbacks);
    assert.deepEqual(calls[0], ['finish', '已取消本次回复。']);
  }],
  ['CHAT-STREAM-RUN-01 persists events and final response with tool trace', () => {
    const calls = [];
    const persistence = { schedule: (...args) => calls.push(['schedule', ...args]),
      finish: (...args) => calls.push(['finish', ...args]) };
    const run = new MainChatStreamRun(new MainChatStreamViewModel(false), persistence, 's', 'm');
    run.onEvent({ kind: 'message_update', content: 'answer' });
    run.onEvent({ kind: 'tool_end', toolName: 'lookup', argumentsText: '{}', content: 'ok' });
    run.finishResponse('fallback');
    assert.equal(calls.length, 3);
    assert.equal(calls[2][3], 'answer');
    assert.match(calls[2][4][0], /lookup/);
    run.close();
    run.onEvent({ kind: 'message_update', content: 'late' });
    assert.equal(calls.length, 3);
  }],
  ['SESSION-07 prepares and verifies the user message with adopted images', () => {
    const state = { sessions: [], activeSessionId: 's', activeMessages: [], mode: 'cloud', activeSession: null };
    let saved = null;
    const port = { emptyState: () => state, adoptImage: (_dir, session, path) => session + ':' + path,
      appendMessageToSession: (_dir, current, _session, message) => { saved = message; return current; },
      loadSession: () => ({ messages: saved === null ? [] : [saved] }) };
    let nextId = 0;
    const ids = { nextId: () => String(++nextId) };
    const vm = new MainChatSessionViewModel('/files', 'cloud', port, ids, { nowMs: () => 100 });
    assert.equal(vm.nextMessageId(), 'msg-1');
    assert.equal(vm.nextMessageId(), 'msg-2');
    const recreated = new MainChatSessionViewModel('/files', 'cloud', port, ids, { nowMs: () => 100 });
    assert.equal(recreated.nextMessageId('task-result'), 'task-result-3');
    assert.equal(vm.recordTaskCompletion('', 'Task completed'), null);
    assert.equal(vm.recordTaskCompletion('s', 'still running'), null);
    assert.ok(vm.recordTaskCompletion('s', 'Task completed'));
    assert.equal(saved.id, 'task-result-4');
    assert.equal(saved.createdAt, 100);
    assert.equal(saved.content, '任务执行完成。');
    const result = vm.prepareUserMessage('s', ' ', [' a ', 'a', 'b'], () => 'id', () => 42);
    assert.equal(result.status, 'appended');
    assert.equal(result.task, '请分析这张图片。');
    assert.deepEqual(result.message.imagePaths, ['s:a', 's:b']);
    assert.equal(result.message.createdAt, 42);
    port.loadSession = () => ({ messages: [] });
    assert.equal(vm.prepareUserMessage('s', 'text', [], () => 'next', () => 43).status, 'failed');
  }],
  ['SESSION-10 session commands reject mutations while busy', async () => {
    const state = { sessions: [{ id: 's', title: 'session' }], activeSessionId: 's', activeMessages: [],
      mode: 'cloud', activeSession: null };
    let mutations = 0, confirmations = 0;
    const port = { emptyState: () => state,
      createSession: () => { mutations++; return state; }, selectSession: () => { mutations++; return state; },
      switchMode: () => { mutations++; return state; }, renameSession: () => { mutations++; return state; },
      toggleSessionPinned: () => { mutations++; return state; }, deleteSession: () => { mutations++; return state; } };
    const vm = new MainChatSessionViewModel('/files', 'cloud', port, { nextId: () => 'test' }, { nowMs: () => 100 });
    const busy = () => true;
    assert.equal(vm.createChecked('cloud', busy).status, 'busy');
    assert.equal(vm.selectChecked('s', busy).status, 'busy');
    assert.equal(vm.switchModeChecked('local', busy).status, 'busy');
    assert.equal(vm.renameChecked('s', 'name', busy).status, 'busy');
    assert.equal(vm.togglePinnedChecked('s', busy).status, 'busy');
    assert.equal((await vm.deleteWithConfirmation('s', async () => { confirmations++; return true; },
      () => true, busy)).status, 'busy');
    assert.equal(mutations, 0); assert.equal(confirmations, 0);
  }],
  ['SESSION-09 confirmation cannot delete after owner changes or chat becomes busy', async () => {
    let resolveConfirm, current = true, busy = false, deletes = 0;
    const state = { sessions: [{ id: 's', title: 'session' }], activeSessionId: 's', activeMessages: [],
      mode: 'cloud', activeSession: null };
    const port = { emptyState: () => state, deleteSession: (_dir, value) => { deletes++; value.sessions = []; return value; } };
    const vm = new MainChatSessionViewModel('/files', 'cloud', port, { nextId: () => 'test' }, { nowMs: () => 100 });
    const run = () => vm.deleteWithConfirmation('s', () => new Promise(resolve => { resolveConfirm = resolve; }),
      () => current, () => busy);
    let pending = run();
    current = false;
    resolveConfirm(true);
    assert.equal((await pending).status, 'cancelled');
    current = true;
    pending = run();
    busy = true;
    resolveConfirm(true);
    assert.equal((await pending).status, 'busy');
    assert.equal(deletes, 0);
    busy = false;
    pending = run();
    resolveConfirm(true);
    assert.equal((await pending).status, 'deleted');
    assert.equal(deletes, 1);
  }],
  ['SESSION-08 selection and mode commands report outcomes and isolate summaries', () => {
    const record = { id: 's', title: 'session', mode: 'cloud_agent', createdAt: 1, updatedAt: 1, messages: [] };
    const state = { sessions: [{ id: 's', title: 'session' }], activeSessionId: 's', activeMessages: [],
      mode: 'cloud_agent', activeSession: record };
    let switches = 0;
    const port = { emptyState: () => state, selectSession: (_dir, current, id) =>
      id === 's' ? current : { ...current, activeSession: null },
      switchMode: (_dir, current, mode) => { switches++; return { ...current, mode, activeSession: { ...record, mode } }; } };
    const vm = new MainChatSessionViewModel('/files', 'cloud', port, { nextId: () => 'test' }, { nowMs: () => 100 });
    const summary = vm.sessionSummary('s');
    summary.title = 'modified';
    assert.equal(vm.sessionSummary('s').title, 'session');
    assert.equal(vm.switchModeChecked('cloud_agent').status, 'unchanged');
    assert.equal(switches, 0);
    assert.equal(vm.selectChecked('missing').status, 'missing');
    assert.equal(vm.switchModeChecked('local_inference').status, 'switched');
    assert.equal(switches, 1);
    port.switchMode = (_dir, current) => ({ ...current, mode: 'cloud_agent' });
    assert.equal(vm.switchModeChecked('unknown').status, 'switched');
  }],
  ['SESSION-14 mode switch rejects missing active session record', () => {
    const state = { sessions: [], activeSessionId: 's', activeMessages: [], mode: 'cloud_agent', activeSession: null };
    let calls = 0;
    const port = { emptyState: () => state, switchMode: () => { calls++; return state; } };
    const vm = new MainChatSessionViewModel('/files', 'cloud_agent', port, { nextId: () => 'test' }, { nowMs: () => 100 });
    assert.equal(vm.switchModeChecked('cloud_agent').status, 'failed');
    assert.equal(calls, 1);
  }],
  ['SESSION-12 failed mode switch is not reported as successful', () => {
    const state = { sessions: [], activeSessionId: 's', activeMessages: [], mode: 'cloud', activeSession: null };
    const port = { emptyState: () => state, switchMode: () => state };
    const vm = new MainChatSessionViewModel('/files', 'cloud', port, { nextId: () => 'test' }, { nowMs: () => 100 });
    const result = vm.switchModeChecked('local');
    assert.equal(result.status, 'failed');
    assert.equal(result.state.mode, 'cloud');
  }],
  ['SESSION-13 creation requires a consistent nonempty active session identity', () => {
    const record = { id: 'new', title: 'title', mode: 'cloud_agent', createdAt: 1, updatedAt: 1, messages: [] };
    const state = { sessions: [], activeSessionId: '', activeMessages: [], mode: 'cloud_agent', activeSession: null };
    let activeId = '';
    const port = { emptyState: () => state,
      createSession: () => ({ ...state, activeSessionId: activeId, activeSession: record }) };
    const vm = new MainChatSessionViewModel('/files', 'cloud_agent', port, { nextId: () => 'test' }, { nowMs: () => 100 });
    assert.equal(vm.createChecked('cloud_agent', () => false).status, 'failed');
    activeId = 'other';
    assert.equal(vm.createChecked('cloud_agent', () => false).status, 'failed');
  }],
  ['SESSION-11 failed creation does not rename existing conversation', () => {
    const record = { id: 'existing', title: 'old', mode: 'cloud', createdAt: 1, updatedAt: 1, messages: [] };
    const state = { sessions: [{ id: 'existing', title: 'old' }], activeSessionId: 'existing',
      activeMessages: [], mode: 'cloud', activeSession: record };
    let renames = 0;
    const port = { emptyState: () => state, createSession: () => state,
      renameSession: () => { renames++; return state; } };
    const vm = new MainChatSessionViewModel('/files', 'cloud', port, { nextId: () => 'test' }, { nowMs: () => 100 });
    assert.equal(vm.createChecked('cloud', () => false).status, 'failed');
    assert.equal(vm.createNamed('cloud', 'report').session, null);
    assert.equal(renames, 0);
    state.sessions = [];
    assert.equal(vm.createChecked('cloud', () => false).status, 'failed');
    assert.equal(vm.createNamed('cloud', 'report').session, null);
    assert.equal(renames, 0);
  }],
  ['SESSION-06 named creation returns created session if rename changes selection', () => {
    const empty = { sessions: [], activeSessionId: '', activeMessages: [], mode: 'cloud', activeSession: null };
    const record = { id: 'created', title: 'title', mode: 'cloud', createdAt: 1, updatedAt: 1, messages: [] };
    let renamed = false;
    const port = { emptyState: () => empty,
      createSession: () => ({ ...empty, activeSessionId: 'created', activeSession: record }),
      renameSession: (_dir, _state, id, title) => { renamed = id === 'created' && title === 'report'; return empty; } };
    const vm = new MainChatSessionViewModel('/files', 'cloud', port, { nextId: () => 'test' }, { nowMs: () => 100 });
    const result = vm.createNamed('cloud', 'report');
    assert.equal(renamed, true);
    assert.equal(result.session.id, 'created');
    assert.equal(result.state.activeSession, null);
  }],
  ['SESSION-01 fake port owns persistence and mode follows session state', async () => {
    const calls = [];
    const message = { id: 'm', role: 'user', kind: 'chat', content: 'original', thinkingContent: '',
      thinkingCollapsed: false, trace: ['trace'], collapsed: false, createdAt: 1, imagePaths: ['image'],
      voice: { input: 'asr', provider: 'provider', status: 'ready', transcript: 'original', confidence: 1,
        audioUri: '', voice: '', error: '', createdAt: 1 } };
    const record = { id: 's', title: 'title', mode: 'cloud', createdAt: 1, updatedAt: 1, messages: [message] };
    const makeState = mode => ({ sessions: [{ id: 's', title: 'title' }], activeSessionId: 's',
      activeMessages: [message], mode, activeSession: record });
    const port = { emptyState: makeState, init(_dir, mode) { return makeState(mode); },
      switchMode(_dir, _state, mode) { return makeState(mode); },
      ensureActive(dir, state, mode) { calls.push([dir, mode]); return state; },
      updateMessageVoiceMetadataInSession(dir, state, session, message, voice) {
        calls.push([dir, session, message, voice]); return state;
      },
      loadSession() { return record; }, adoptImage(_dir, id, path) { return id + ':' + path; } };
    const vm = new MainChatSessionViewModel('/files', 'cloud', port, { nextId: () => 'test' }, { nowMs: () => 100 });
    const snapshot = vm.initialize();
    snapshot.sessions.push({ id: 'external' });
    snapshot.sessions[0].title = 'changed';
    snapshot.activeMessages[0].trace.push('changed');
    snapshot.activeMessages[0].imagePaths[0] = 'changed';
    snapshot.activeMessages[0].voice.transcript = 'changed';
    snapshot.activeSession.messages[0].content = 'changed';
    assert.equal(vm.snapshot().sessions.length, 1);
    assert.equal(vm.snapshot().sessions[0].title, 'title');
    assert.deepEqual(vm.snapshot().activeMessages[0].trace, ['trace']);
    assert.deepEqual(vm.snapshot().activeMessages[0].imagePaths, ['image']);
    assert.equal(vm.snapshot().activeMessages[0].voice.transcript, 'original');
    assert.equal(vm.snapshot().activeSession.messages[0].content, 'original');
    vm.switchMode('local');
    vm.ensureActive();
    assert.deepEqual(calls, [['/files', 'local']]);
    vm.updateVoiceMetadata('s', 'm', { transcript: 'voice' });
    assert.deepEqual(calls[1], ['/files', 's', 'm', { transcript: 'voice' }]);
    const loaded = vm.loadSession('s');
    loaded.messages[0].content = 'mutated';
    assert.equal(record.messages[0].content, 'original');
    assert.deepEqual(vm.adoptImages('s', ['a', 'b']), ['s:a', 's:b']);
  }],
  ['SESSION-05 checked append detects missing persisted message', async () => {
    const state = { sessions: [{ id: 's' }], activeSessionId: 's', activeMessages: [], mode: 'cloud', activeSession: null };
    let stored = { id: 's', messages: [] };
    const port = { emptyState: () => state, init: () => state,
      appendMessageToSession(_dir, current) { return current; }, loadSession() { return stored; } };
    const vm = new MainChatSessionViewModel('/files', 'cloud', port, { nextId: () => 'test' }, { nowMs: () => 100 });
    vm.initialize();
    assert.equal(vm.appendToSessionChecked('s', { id: 'm' }).status, 'failed');
    stored = { id: 's', messages: [{ id: 'm' }] };
    assert.equal(vm.appendToSessionChecked('s', { id: 'm' }).status, 'appended');
    stored = null;
    assert.equal(vm.appendToSessionChecked('s', { id: 'm' }).status, 'failed');
  }],
  ['SESSION-03 command results validate persistence and reject missing sessions', async () => {
    const initial = () => ({ sessions: [{ id: 's', title: 'title', pinned: false }],
      activeSessionId: 's', activeMessages: [], mode: 'cloud', activeSession: null });
    let writes = 0, persist = false;
    const port = { emptyState: initial, init: initial,
      renameSession(_dir, state, id, title) { writes++; if (persist) state.sessions[0].customTitle = title; return state; },
      toggleSessionPinned(_dir, state) { writes++; if (persist) state.sessions[0].pinned = !state.sessions[0].pinned; return state; },
      deleteSession(_dir, state) { writes++; if (persist) state.sessions = []; return state; } };
    const vm = new MainChatSessionViewModel('/files', 'cloud', port, { nextId: () => 'test' }, { nowMs: () => 100 });
    vm.initialize();
    assert.equal(vm.renameChecked('s', '  ').status, 'empty');
    assert.equal(vm.togglePinnedChecked('missing').status, 'missing');
    assert.equal(writes, 0);
    assert.equal(vm.renameChecked('s', ' name ').status, 'failed');
    assert.equal(vm.togglePinnedChecked('s').status, 'failed');
    assert.equal(vm.deleteChecked('s').status, 'failed');
    persist = true;
    const renamed = vm.renameChecked('s', ' ' + 'x'.repeat(45) + ' ');
    assert.equal(renamed.status, 'renamed');
    assert.equal(renamed.state.sessions[0].customTitle.length, 40);
    assert.equal(vm.togglePinnedChecked('s').status, 'pinned');
    assert.equal(vm.togglePinnedChecked('s').status, 'unpinned');
    assert.equal(vm.deleteChecked('s').status, 'deleted');
    assert.equal(vm.deleteChecked('s').status, 'missing');
  }],
  ['RES-05 production alert emits counts without error details', async () => {
    const calls = [];
    globalThis.__operationAlertTest = { log: (...args) => calls.push(args), operation: (...args) => calls.push(args) };
    new OperationResourceAlertAdapter().resourceLeak('op', 'trace', 2,
      { closed: 0, failures: 1, failureDetails: [{ errorName: 'secret' }] });
    assert.deepEqual(calls[0], ['OperationLifecycle', 'op', 'failed', 'trace']);
    assert.match(calls[1][3], /resource_leak active=2 failures=1/);
    assert.equal(JSON.stringify(calls).includes('secret'), false);
    delete globalThis.__operationAlertTest;
  }],
  ['PERF-02 production timing adapter uses uptime and cancels timers once', async () => {
    const calls = [];
    globalThis.__operationTimingTest.getUptime = (type, nanos) => { calls.push(['clock', type, nanos]); return 1234; };
    globalThis.__operationTimingTest.schedule = (callback, delay) => { calls.push(['schedule', delay]); return 12; };
    globalThis.__operationTimingTest.clear = id => calls.push(['clear', id]);
    assert.equal(new OperationMonotonicClock().monotonicNow(), 1234);
    const task = new OperationScheduler().schedule(50, () => {});
    task.cancel();
    task.cancel();
    assert.deepEqual(calls, [['clock', 7, false], ['schedule', 50], ['clear', 12]]);
  }],
  ['RACE-11 parent waits for an already closing child', async () => {
    const parent = new ManagedOperation('parent-close', 'trace');
    parent.start();
    const child = parent.createChild('child-close');
    child.start();
    let release;
    child.resources.register('network', { close: () => new Promise(resolve => { release = resolve; }) });
    const childClose = child.close();
    const parentAbort = parent.abort();
    let parentDone = false;
    parentAbort.then(() => { parentDone = true; });
    await new Promise(resolve => setImmediate(resolve));
    assert.equal(parentDone, false);
    release();
    assert.equal(await childClose, true);
    assert.equal(await parentAbort, true);
    assert.equal(child.state, 'closed');
    assert.equal(parent.resources.activeCount(), 0);
  }],
  ['RES-09 late child operation cleanup releases every ancestor lease', async () => {
    const alerts = [];
    const parent = new ManagedOperation('late-child-parent', 'trace', null,
      { resourceLeak(id) { alerts.push(id); } });
    parent.start();
    const child = parent.createChild('child');
    child.start();
    const grandchild = child.createChild('grandchild');
    grandchild.start();
    const lease = grandchild.resources.register('network', { async close() { throw new Error('pending'); } });
    await parent.abort();
    assert.equal(parent.resources.activeCount(), 1);
    assert.equal(child.resources.activeCount(), 1);
    assert.equal(grandchild.resources.activeCount(), 1);
    assert.ok(alerts.includes('late-child-parent'));
    let drained = 0;
    parent.resources.onActiveCountAtMost(0, () => { drained++; });
    assert.equal(grandchild.resources.confirmClosed(lease), true);
    assert.equal(child.resources.activeCount(), 0);
    assert.equal(parent.resources.activeCount(), 0);
    assert.equal(drained, 1);
    assert.equal(grandchild.resources.confirmClosed(lease), false);
  }],
  ['RACE-10 close is idempotent and waits for in-progress cleanup', async () => {
    const operation = new ManagedOperation('close', 'trace');
    let release;
    operation.resources.register('network', { close: () => new Promise(resolve => { release = resolve; }) });
    operation.start();
    const finishing = operation.finishSuccess('value');
    const closing = operation.close();
    assert.equal(await operation.close(), false);
    await Promise.resolve();
    release();
    assert.equal(await finishing, true);
    assert.equal(await closing, true);
    assert.equal(operation.state, 'closed');
    assert.equal(await operation.result, 'value');
    assert.equal(operation.start(), false);
    assert.equal(await operation.abort(), false);
    assert.equal(await operation.finishSuccess('late'), false);
    const disposed = new ManagedOperation('disposed', 'trace');
    assert.equal(await disposed.close(), true);
    await assert.rejects(disposed.result, /disposed/);
    assert.equal(disposed.state, 'closed');
  }],
  ['RACE-09 cancellation token and parent identity follow operation lifetime', async () => {
    const parent = new ManagedOperation('parent-token', 'trace', null, null, 'parent-owner');
    parent.start();
    const child = parent.createChild('child-owner');
    assert.equal(child.ownerId, 'child-owner');
    assert.equal(child.parentOperationId, 'parent-token');
    child.start();
    const gate = new ManagedEventGate(child, { nowMs: () => 1 }, 0);
    const event = gate.emit({ kind: 'progress' });
    assert.equal(event.parentOperationId, 'parent-token');
    assert.equal(gate.accept({ ...event, eventId: 'bad', seq: 2, parentOperationId: 'other' }), false);
    let called = 0;
    const unsubscribe = child.cancellation.subscribe(() => { called++; });
    unsubscribe();
    child.cancellation.subscribe(() => { called++; throw new Error('listener'); });
    child.cancellation.subscribe(() => { called++; });
    await parent.abort();
    assert.equal(child.cancellation.cancelled, true);
    assert.equal(called, 2);
    child.cancellation.subscribe(() => { called++; });
    assert.equal(called, 3);
  }],
  ['RACE-08 operation result settles once after cleanup', async () => {
    const operation = new ManagedOperation('result', 'trace');
    let release;
    operation.resources.register('network', { close: () => new Promise(resolve => { release = resolve; }) });
    assert.equal(await operation.finishSuccess('early'), false);
    assert.equal(operation.start(), true);
    const finish = operation.finishSuccess('value');
    let settled = false;
    operation.result.then(() => { settled = true; });
    await Promise.resolve();
    assert.equal(settled, false);
    assert.equal(await operation.abort(), false);
    release();
    assert.equal(await finish, true);
    assert.equal(await operation.result, 'value');
    assert.equal(await operation.finishFailure(new Error('late')), false);

    const failed = new ManagedOperation('failed-result', 'trace');
    failed.start();
    assert.equal(await failed.finishFailure(new Error('failure')), true);
    await assert.rejects(failed.result, /failure/);
    const cancelled = new ManagedOperation('cancel-result', 'trace');
    assert.equal(await cancelled.abort(), true);
    await assert.rejects(cancelled.result, /cancelled/);
    const leaked = new ManagedOperation('leak-result', 'trace');
    leaked.resources.register('timer', { async close() { throw new Error('leak'); } });
    leaked.start();
    await leaked.finishSuccess('ignored');
    await assert.rejects(leaked.result, /resource_leak/);
  }],
  ['HOME-CHAT-03 cancelled pending conversation ignores late response', async () => {
    const store = new HomeComfortChatStore();
    const concern = { id: 'concern', opening: 'hello' };
    store.open(concern);
    let resolve;
    const pending = store.send(concern, 'question', () => new Promise(done => { resolve = done; }));
    assert.equal(store.get('concern').sending, true);
    store.cancelPending();
    assert.equal(store.get('concern').sending, false);
    assert.equal(store.get('concern').error, '');
    resolve('stale');
    await pending;
    assert.deepEqual(store.get('concern').messages.map(message => message.content), ['hello', 'question']);
    await store.send(concern, 'retry', async () => 'answer');
    assert.deepEqual(store.get('concern').messages.map(message => message.content), ['hello', 'question', 'retry', 'answer']);
  }],
  ['SHARE-03 snapshot uses one injected time and limits shared context', async () => {
    let reads = 0;
    const time = new Date(2026, 0, 2, 12, 30).getTime();
    const service = new ProfileShareSnapshotService(new ProfileShareTextService(), new ProfileShareContextService(),
      { nowMs() { reads++; return time; } });
    const domains = Array.from({ length: 14 }, (_, i) => ({ domain: 'd' + i, title: 'title', desc: 'desc',
      fullDesc: '', claims: Array(8).fill('claim'), eventCount: 1 }));
    const input = { homeProfile: { domains, recommendations: [], updatedLabel: '', completeness: 10, totalEvents: 2, empty: false },
      sessions: [{ id: 's', title: 'session' }], activeSessionId: 's',
      activeMessages: [{ kind: 'chat', role: 'user', content: ' hello  world ' }] };
    const envelope = service.buildEnvelope(input);
    assert.equal(reads, 1);
    assert.equal(envelope.generatedAt, new Date(time).toISOString());
    assert.equal(envelope.aiContentMetadata.id, 'profile-' + time);
    assert.ok(envelope.profileText.includes(new Date(time).toLocaleString()));
    assert.equal(envelope.profile.domains.length, 12);
    assert.equal(envelope.profile.domains[0].claims.length, 6);
    assert.deepEqual(envelope.profile.recentChatMessages, ['user：hello world']);
  }],
  ['SHARE-02 cancellation persists partial content and rejects stale message updates', async () => {
    let nextId = 0;
    const timers = new Map();
    globalThis.__streamTestTimers = { schedule(fn) { timers.set(++nextId, fn); return nextId; }, clear() {} };
    try {
      const flushed = [];
      const stream = new ProfileShareStreamService(new MainChatStreamPersistenceService(
        (session, message, content) => flushed.push({ session, message, content }), () => {}, streamTestClock, streamTestScheduler));
      stream.begin('old', 'm1');
      stream.schedule('old', 'm1', 'partial');
      const staleTimers = [...timers.values()];
      stream.cancel();
      assert.deepEqual(flushed.at(-1), { session: 'old', message: 'm1', content: 'partial\n\n[已取消]' });
      stream.begin('new', 'm2');
      stream.schedule('old', 'm1', 'late');
      const count = flushed.length;
      staleTimers.forEach(fn => fn());
      assert.equal(flushed.length, count);
      stream.cancel();
      assert.deepEqual(flushed.at(-1), { session: 'new', message: 'm2', content: '[已取消] 同频报告生成已取消。' });
    } finally { delete globalThis.__streamTestTimers; }
  }],
  ['SHARE-01 cancel targets current analysis and old cleanup preserves new operation', async () => {
    const pending = [], cancelled = [], finished = [];
    const gateway = { chatCompletionStream(options, callbacks) { return new Promise((resolve, reject) =>
      pending.push({ id: options.operationId, callbacks, resolve, reject })); },
      cancelOperation(id) { cancelled.push(id); }, finishOperation(id) { finished.push(id); return true; } };
    const deadline = { clock: { monotonicNow: () => 0 }, scheduler: { schedule: () => ({ cancel() {} }) }, deadlineMs: 120000 };
    const runner = new ScopedModelOperationRunner(gateway, 'share', deadline, { resourceLeak() {} }, permissiveLimiter(), 'user');
    const analysis = new ProfileShareAnalysisService(gateway, runner);
    const config = { baseUrl: 'url', apiKey: 'key', model: 'model' };
    const deltas = [];
    const first = analysis.analyze('a', 'b', config, delta => deltas.push(delta));
    await Promise.resolve();
    analysis.cancel();
    pending[0].callbacks.onContentDelta('late');
    assert.deepEqual(deltas, []);
    const second = analysis.analyze('c', 'd', config, () => {});
    await Promise.resolve();
    assert.notEqual(pending[0].id, pending[1].id);
    pending[0].resolve({ content: 'old' });
    await assert.rejects(first, /请求已取消/);
    analysis.cancel();
    assert.deepEqual(cancelled, [pending[0].id, pending[1].id]);
    pending[1].resolve({ content: 'new' });
    await assert.rejects(second, /请求已取消/);
    analysis.cancel();
    assert.deepEqual(finished, [pending[0].id, pending[1].id]);
    assert.equal(cancelled.length, 2);
  }],
  ['HOME-AI-01 cancellation isolates and releases concurrent operations', async () => {
    const pending = new Map(), cancelled = [], finished = [];
    const gateway = { chatPlanner(_prompt, _config, id) { return new Promise((resolve, reject) => pending.set(id, { resolve, reject })); },
      chatPlannerMessages(_messages, _config, id) { return new Promise((resolve, reject) => pending.set(id, { resolve, reject })); },
      cancelOperation(id) { cancelled.push(id); pending.get(id)?.reject(new Error('cancelled')); },
      finishOperation(id) { finished.push(id); return true; } };
    const config = () => ({ plannerBaseUrl: 'url', key: 'key' });
    const deadline = { clock: { monotonicNow: () => 0 }, scheduler: { schedule: () => ({ cancel() {} }) }, deadlineMs: 120000 };
    const alerts = { resourceLeak() {} };
    const first = new HomeAiAdapter(gateway, config, new ScopedModelOperationRunner(gateway, 'home-ai', deadline, alerts, permissiveLimiter(), 'user'));
    const second = new HomeAiAdapter(gateway, config, new ScopedModelOperationRunner(gateway, 'home-ai', deadline, alerts, permissiveLimiter(), 'user'));
    const requests = [first.suggest([], [], [], '', () => ''), first.concerns([], '', () => ''),
      second.reply({}, [], [], '')];
    await Promise.resolve();
    const ids = [...pending.keys()];
    assert.equal(new Set(ids).size, 3);
    first.cancelAll();
    assert.deepEqual(cancelled, ids.slice(0, 2));
    pending.get(ids[2]).resolve('ok');
    const results = await Promise.allSettled(requests);
    assert.deepEqual(results.map(result => result.status), ['rejected', 'rejected', 'fulfilled']);
    assert.deepEqual(new Set(finished), new Set(ids));
    first.cancelAll();
    assert.equal(cancelled.length, 2);
  }],
  ['HOME-AI-02 cancelled requests reject even when gateway resolves late', async () => {
    let resolveRequest;
    const calls = [];
    const gateway = { chatPlanner(_prompt, _config, id) {
      calls.push('start:' + id);
      return new Promise(resolve => { resolveRequest = resolve; });
    }, cancelOperation(id) { calls.push('cancel:' + id); }, finishOperation(id) { calls.push('finish:' + id); return true; } };
    const deadline = { clock: { monotonicNow: () => 0 }, scheduler: { schedule: () => ({ cancel() {} }) }, deadlineMs: 120000 };
    const ai = new HomeAiAdapter(gateway, () => ({ plannerBaseUrl: 'url', key: 'key' }),
      new ScopedModelOperationRunner(gateway, 'home-ai', deadline, { resourceLeak() {} }, permissiveLimiter(), 'user'));
    const pending = ai.suggest([], [], [], '', () => '');
    await Promise.resolve();
    const home = new MainHomeViewModel({}, ai);
    home.dispose();
    let settled = false;
    const cleanup = home.settleCleanup().then(result => { settled = true; return result; });
    await Promise.resolve();
    assert.equal(settled, false);
    resolveRequest('{"action":"error","reason":"cancelled"}');
    await assert.rejects(pending, /请求已取消/);
    assert.equal(await cleanup, true);
    assert.deepEqual(calls.map(call => call.split(':')[0]), ['start', 'cancel', 'finish']);
  }],
  ['HOME-AI-03 deadline aborts the request and releases its resources', async () => {
    let now = 0, timeout, rejectRequest;
    const events = [];
    const deadline = { clock: { monotonicNow: () => now }, scheduler: { schedule(delay, callback) {
      assert.equal(delay, 120000); timeout = callback; return { cancel() { events.push('timer-cancel'); } };
    } }, deadlineMs: 120000 };
    const gateway = { chatPlanner(_prompt, _config, id) { events.push('start:' + id);
      return new Promise((_resolve, reject) => { rejectRequest = reject; }); },
      cancelOperation(id) { events.push('cancel:' + id); rejectRequest(new Error('network cancelled')); },
      finishOperation(id) { events.push('finish:' + id); return true; } };
    const ai = new HomeAiAdapter(gateway, () => ({ plannerBaseUrl: 'url', key: 'key' }),
      new ScopedModelOperationRunner(gateway, 'home-ai', deadline, { resourceLeak() {} }, permissiveLimiter(), 'user'));
    const pending = ai.suggest([], [], [], '', () => '');
    await Promise.resolve();
    now = 120000;
    timeout();
    await assert.rejects(pending, /请求超时/);
    assert.deepEqual(events.map(event => event.split(':')[0]), ['start', 'cancel', 'finish', 'timer-cancel']);
  }],
  ['HOME-AI-04 request group cleanup failure rejects and alerts', async () => {
    const alerts = [];
    const gateway = { async chatPlanner() { return 'success'; }, finishOperation() { return false; }, cancelOperation() {} };
    const deadline = { clock: { monotonicNow: () => 0 }, scheduler: { schedule: () => ({ cancel() {} }) }, deadlineMs: 120000 };
    const ai = new HomeAiAdapter(gateway, () => ({ plannerBaseUrl: 'url', key: 'secret' }),
      new ScopedModelOperationRunner(gateway, 'home-ai', deadline,
        { resourceLeak(id, trace, active, report) { alerts.push({ id, trace, active, report }); } }, permissiveLimiter(), 'user'));
    await assert.rejects(ai.suggest([], [], [], '', () => ''), /resource_leak/);
    assert.equal(alerts.length, 1);
    assert.equal(alerts[0].active, 1);
    assert.equal(alerts[0].report.failures, 1);
    assert.equal(JSON.stringify(alerts).includes('secret'), false);
  }],
  ['HTTP-06 cancelled group remains marked until its operation finishes', async () => {
    const groups = new RequestGroupRegistry();
    const request = {};
    assert.equal(groups.register(request, 'home-1'), true);
    assert.deepEqual(groups.takeOperation('home-1'), [request]);
    assert.equal(groups.isCancelled('home-1'), true);
    assert.equal(groups.register({}, 'home-1'), false);
    assert.equal(groups.isCancelled('other'), false);
    assert.equal(groups.finishOperation('home-1'), false);
    groups.unregister(request);
    assert.equal(groups.finishOperation('home-1'), true);
    assert.equal(groups.isCancelled('home-1'), false);
  }],
  ['HTTP-07 request group notifies once after the last request unregisters', async () => {
    const groups = new RequestGroupRegistry();
    const first = {}, second = {};
    groups.register(first, 'op'); groups.register(second, 'op');
    let notifications = 0;
    groups.onDrained('op', () => { notifications++; });
    groups.unregister(first);
    assert.equal(notifications, 0);
    groups.unregister(second);
    groups.unregister(second);
    assert.equal(notifications, 1);
    groups.onDrained('op', () => { notifications++; });
    assert.equal(notifications, 2);
  }],
  ['HTTP-08 failed destroy keeps the request registered until retry succeeds', async () => {
    const groups = new RequestGroupRegistry();
    const request = AppRequests.createHttp();
    let attempts = 0;
    request.destroy = () => { if (++attempts === 1) throw new Error('destroy failed'); };
    groups.register(request, 'op');
    AppRequests.onHttpDestroyed(request, () => groups.unregister(request));
    let drained = 0;
    groups.onDrained('op', () => { drained++; });
    assert.equal(AppRequests.destroyHttp(request), false);
    assert.equal(groups.finishOperation('op'), false);
    assert.equal(drained, 0);
    assert.equal(AppRequests.destroyHttp(request), true);
    assert.equal(drained, 1);
    assert.equal(groups.finishOperation('op'), true);
  }],
  ['HOME-VM-03 invalidation rejects stale AI results and disposal is final', async () => {
    const vm = new MainHomeViewModel({});
    const old = vm.currentAiGeneration();
    assert.equal(vm.acceptsAiResult(old), true);
    vm.invalidateAi();
    const current = vm.currentAiGeneration();
    assert.equal(vm.acceptsAiResult(old), false);
    assert.equal(vm.acceptsAiResult(current), true);
    vm.dispose();
    assert.equal(vm.acceptsAiResult(current), false);
    assert.equal(vm.acceptsAiResult(vm.currentAiGeneration()), false);
  }],
  ['CHAT-RUN-08 disposal cancels active operation and rejects late events', async () => {
    const calls = [];
    const control = { createOperationId: () => 'op', cancelOperation(id) { calls.push('cancel:' + id); },
      finishOperation(id) { calls.push('finish:' + id); }, revokeAll() {} };
    const state = new MainChatRunStateService(control);
    let release;
    const wait = new Promise(resolve => { release = resolve; });
    const running = state.run(async () => { await wait; assert.equal(state.acceptsEvents(state.generation), false); });
    assert.equal(state.acceptsEvents(state.generation), true);
    state.dispose();
    state.dispose();
    assert.equal(state.isDisposed, true);
    assert.equal(state.begin(), false);
    assert.deepEqual(calls, ['cancel:op']);
    release();
    await running;
    assert.deepEqual(calls, ['cancel:op', 'finish:op']);
    assert.equal(state.begin(), false);
  }],
  ['CHAT-RUN-07 file store is injected lazily and override is respected', async () => {
    let created = 0;
    let seen;
    const injected = { id: 'injected' }, override = { id: 'override' };
    const runner = { async run(options) { seen = options.fileStore; return { content: 'ok' }; } };
    let scopeInput;
    const scopeFactory = { create(input) { scopeInput = input; return { runId: input.runId }; } };
    const service = new MainChatRunService(runner, () => { created++; return injected; }, scopeFactory);
    const options = { tools: [], sessionId: 'session', operationId: 'operation', config: {}, messages: [], imageDataUrls: [] };
    await service.run({ ...options, fileStore: override });
    assert.equal(seen, override);
    assert.deepEqual(scopeInput, { agentId: 'main', userId: 'local-user', sessionId: 'session', runId: 'operation' });
    assert.equal(created, 0);
    await service.run(options);
    assert.equal(seen, injected);
    assert.equal(created, 1);
  }],
  ['REC-04 scenario inputs filter profile, query events and select signals', async () => {
    globalThis.__recScenarioTest.profile = { hobbies: { text: ' tea ' }, private: { text: 'secret' },
      personality: { text: ' calm ' } };
    let query;
    const data = { queryEvents(options) { query = options; return [
      { event_id: 'e', event_date: '2026-01-01', normalized_fact: '', summary: 'meal',
        domains: ['eat'], keywords: ['1', '2', '3', '4', '5', '6', '7'] }
    ]; } };
    const adapter = new RecommendationScenarioAdapter('/files', {}, data, () => ({}), () => ['health']);
    const trip = adapter.forScenario('trip');
    assert.deepEqual(trip.profileLines(), ['爱好：tea', '性格：calm']);
    assert.deepEqual(trip.readHealthMemory(), ['health']);
    assert.deepEqual(trip.readSignals(), ['trip.json']);
    assert.deepEqual(adapter.forScenario('meal').readSignals(), ['express.json']);
    const events = trip.queryEatEvents(7, 3);
    assert.deepEqual(query.domains, ['eat']);
    assert.equal(query.limit, 3);
    assert.equal(events[0].text, 'meal');
    assert.equal(events[0].keywords.length, 6);
    data.queryEvents = () => null;
    assert.deepEqual(trip.queryEatEvents(7, 3), []);
    data.queryEvents = () => { throw new Error('read failed'); };
    assert.deepEqual(trip.queryEatEvents(7, 3), []);
  }],
  ['REC-03 trip arrival persists before firing and restores without search', async () => {
    const calls = [];
    let signals = [{ id: 'new', kind: 'trip', place: '杭州', order: '', time: '', detectedAt: '', ttlDays: 1 },
      { id: 'old', kind: 'trip', place: '上海', arrived: true, arrivedCity: '上海', arrivedPois: ['站'] }];
    const port = { enabled: () => true, loadSignals: () => signals,
      async probe() { return { ok: true, throttled: false, label: 'home', hasTransition: false,
        city: '杭州市', amapPoint: { latitude: 1, longitude: 2 } }; },
      async search() { calls.push('search'); return ['公园']; }, save(signal) { calls.push('save:' + signal.id); },
      now: () => new Date(0), warn(message) { calls.push('warn:' + message); } };
    const service = { async onTrigger(trigger) { calls.push('emit:' + JSON.parse(trigger.payload).arrivedCity); } };
    await new TripProbeService(port).run(service);
    assert.deepEqual(calls, ['search', 'save:new', 'emit:杭州', 'emit:上海']);
    calls.length = 0;
    signals = [signals[0]];
    port.save = () => { calls.push('save'); throw new Error('disk'); };
    await new TripProbeService(port).run(service);
    assert.deepEqual(calls, ['search', 'save', 'warn:trip probe chain failed']);
  }],
  ['REC-07 invalidated trip search cannot save arrival or emit trigger', async () => {
    let active = true, release, saves = 0, emissions = 0;
    const port = { enabled: () => true, loadSignals: () => [{ id: 'trip', kind: 'trip', place: '杭州' }],
      async probe() { return { ok: true, throttled: false, label: '', hasTransition: false,
        city: '杭州市', amapPoint: { latitude: 1, longitude: 2 } }; },
      search: () => new Promise(resolve => { release = resolve; }), save() { saves++; }, now: () => new Date(0), warn() {} };
    const pending = new TripProbeService(port).run({ async onTrigger() { emissions++; } }, () => active);
    await Promise.resolve();
    active = false;
    release(['公园']);
    await pending;
    assert.equal(saves, 0);
    assert.equal(emissions, 0);
  }],
  ['REC-02 trigger policy respects local meal boundaries', async () => {
    for (const [hour, meal] of [[1, true], [2, false], [5, true], [14, false], [16, true], [21, true]]) {
      const now = new Date(2026, 0, 10, hour, 0, 0);
      const triggers = buildRecommendationTriggers(now);
      assert.deepEqual(triggers.map(trigger => trigger.kind), ['meal_logged', 'express_detected', 'trip_planned',
        ...(meal ? ['time_window'] : [])]);
      assert.ok(triggers.every(trigger => trigger.firedAt === now.toISOString() && trigger.payload === ''));
      assert.deepEqual(triggers.map(trigger => trigger.scenarioId), ['meal', 'express', 'trip', ...(meal ? ['meal'] : [])]);
    }
  }],
  ['GALLERY-01 progress observer errors do not interrupt batch commit', async () => {
    const calls = [];
    globalThis.__galleryAnalyzerTest = { async persist(_dir, _input, result) { calls.push('persist'); return result; } };
    try {
      const analyzer = new GalleryAnalyzer('/files', {});
      analyzer.logInfo = () => {};
      analyzer.elapsed = () => 0;
      analyzer.analyzeOne = async (_input, _config, _gates, progress, notify) => {
        notify(progress);
        return { result: { id: 'one', error: '' }, cached: false };
      };
      await analyzer.analyzeInputs([{ uri: 'one' }], { ocrConcurrency: 1, modelConcurrency: 1 },
        () => { throw new Error('observer'); }, () => { calls.push('result'); },
        { onItemPrepared() { calls.push('prepared'); }, onItemDone() { calls.push('done'); } });
      assert.deepEqual(calls, ['prepared', 'persist', 'done', 'result']);
    } finally { delete globalThis.__galleryAnalyzerTest; }
  }],
  ['GALLERY-05 cancel while waiting for OCR does not start recognition', async () => {
    let releaseGate, stopped = false, recognized = 0, released = 0, closed = 0;
    globalThis.__galleryAnalyzerTest = { async open() { return { fd: 1 }; }, async close() { closed++; },
      imageSource() { return { async createPixelMap() { return { async release() { released++; } }; }, async release() {} }; } };
    try {
      const analyzer = new GalleryAnalyzer('/files', {});
      analyzer.logInfo = () => {}; analyzer.logError = () => {}; analyzer.elapsed = () => 0;
      analyzer.readExifMetadata = async () => undefined;
      analyzer.scaleForAnalysis = async () => {};
      analyzer.resolveLocationForCoordinates = async () => undefined;
      analyzer.ocrService = { async recognize() { recognized++; return ''; } };
      const gates = { ocr: { acquire: () => new Promise(resolve => { releaseGate = resolve; }), release() { released++; } } };
      const progress = { failed: 0 };
      const pending = analyzer.analyzeOne({ uri: 'image' }, { imageScale: 1 }, gates, progress, () => {}, false, () => stopped);
      while (!releaseGate) await Promise.resolve();
      stopped = true;
      releaseGate();
      const outcome = await pending;
      assert.equal(outcome.result.error, '请求已取消');
      assert.equal(recognized, 0);
      assert.equal(released, 2);
      assert.equal(closed, 1);
    } finally { delete globalThis.__galleryAnalyzerTest; }
  }],
  ['REC-POI-01 cancellation isolates requests and prevents starting cancelled work', async () => {
    const original = AppRequests.createHttp, requests = [];
    AppRequests.createHttp = () => {
      const request = original.call(AppRequests);
      request.request = () => new Promise(() => {});
      requests.push(request);
      return request;
    };
    try {
      const first = new ManagedOperation('poi-1', 'trace-1'), second = new ManagedOperation('poi-2', 'trace-2');
      first.start(); second.start();
      const a = AmapPoiSearch.searchAroundNames(1, 2, 3000, 3, 'key', first.cancellation, first.resources);
      const b = AmapPoiSearch.searchAroundNames(1, 2, 3000, 3, 'key', second.cancellation, second.resources);
      const rejectedA = assert.rejects(a, /请求已取消/);
      await first.abort('cancelled');
      await rejectedA;
      assert.equal(requests[0].destroyCount, 1);
      assert.equal(requests[1].destroyCount, undefined);
      await assert.rejects(AmapPoiSearch.searchAroundNames(1, 2, 3000, 3, 'key', first.cancellation, first.resources), /请求已取消/);
      assert.equal(requests.length, 2);
      const rejectedB = assert.rejects(b, /请求已取消/);
      await second.abort('cancelled');
      await rejectedB;
    } finally { AppRequests.createHttp = original; }
  }],
  ['REC-POI-02 failed destruction retains the lease and emits an alert', async () => {
    const original = AppRequests.createHttp, alerts = [];
    let request, fail = true;
    AppRequests.createHttp = () => {
      request = original.call(AppRequests);
      request.request = () => new Promise(() => {});
      request.destroy = () => { if (fail) throw new Error('destroy failed'); };
      return request;
    };
    try {
      const operation = new ManagedOperation('poi-leak', 'trace', null, { resourceLeak(...args) { alerts.push(args); } });
      operation.start();
      const pending = AmapPoiSearch.searchAroundNames(1, 2, 3000, 3, 'key', operation.cancellation, operation.resources);
      const rejected = assert.rejects(pending, /请求已取消/);
      await operation.abort('cancelled');
      await rejected;
      assert.equal(operation.resources.activeCount(), 1);
      assert.equal(alerts.length, 1);
      fail = false;
      assert.equal(AppRequests.destroyHttp(request), true);
      assert.equal(operation.resources.activeCount(), 0);
    } finally { AppRequests.createHttp = original; }
  }],
  ['GALLERY-04 location cancellation isolates requests and prevents later stages', async () => {
    const original = AppRequests.createHttp;
    const requests = [];
    AppRequests.createHttp = () => {
      const request = original.call(AppRequests);
      request.request = () => new Promise(() => {});
      requests.push(request);
      return request;
    };
    try {
      const first = new GalleryReverseGeocoder(), second = new GalleryReverseGeocoder();
      const firstCall = first.reverse(1, 2, 'key'), secondCall = second.reverse(3, 4, 'key');
      first.cancel();
      await assert.rejects(firstCall, /请求已取消/);
      assert.equal(requests[0].destroyCount, 1);
      assert.equal(requests[1].destroyCount, undefined);
      await assert.rejects(first.reverse(1, 2, 'key'), /请求已取消/);
      assert.equal(requests.length, 2);
      second.cancel();
      await assert.rejects(secondCall, /请求已取消/);
    } finally { AppRequests.createHttp = original; }
  }],
  ['REC-GEOCODE-01 cancellation isolates operations and stops the second request', async () => {
    const original = AppRequests.createHttp, requests = [];
    AppRequests.createHttp = () => {
      const request = original.call(AppRequests);
      request.request = () => new Promise(() => {});
      requests.push(request);
      return request;
    };
    try {
      const first = new ManagedOperation('geo-1', 'trace-1'), second = new ManagedOperation('geo-2', 'trace-2');
      first.start(); second.start();
      const a = new GalleryReverseGeocoder(first.cancellation, first.resources).reverse(1, 2, 'key');
      const b = new GalleryReverseGeocoder(second.cancellation, second.resources).reverse(3, 4, 'key');
      const rejectedA = assert.rejects(a, /请求已取消/);
      await first.abort('cancelled');
      await rejectedA;
      assert.equal(requests.length, 2);
      assert.equal(requests[0].destroyCount, 1);
      assert.equal(requests[1].destroyCount, undefined);
      await assert.rejects(new GalleryReverseGeocoder(first.cancellation, first.resources).reverse(1, 2, 'key'), /请求已取消/);
      assert.equal(requests.length, 2);
      const rejectedB = assert.rejects(b, /请求已取消/);
      await second.abort('cancelled');
      await rejectedB;
    } finally { AppRequests.createHttp = original; }
  }],
  ['REC-GEOCODE-02 failed destruction remains registered until confirmed', async () => {
    const original = AppRequests.createHttp, alerts = [];
    let request, fail = true;
    AppRequests.createHttp = () => {
      request = original.call(AppRequests);
      request.request = () => new Promise(() => {});
      request.destroy = () => { if (fail) throw new Error('destroy failed'); };
      return request;
    };
    try {
      const operation = new ManagedOperation('geo-leak', 'trace', null, { resourceLeak(...args) { alerts.push(args); } });
      operation.start();
      const pending = new GalleryReverseGeocoder(operation.cancellation, operation.resources).reverse(1, 2, 'key');
      const rejected = assert.rejects(pending, /请求已取消/);
      await operation.abort('cancelled');
      await rejected;
      assert.equal(operation.resources.activeCount(), 1);
      assert.equal(alerts.length, 1);
      fail = false;
      assert.equal(AppRequests.destroyHttp(request), true);
      assert.equal(operation.resources.activeCount(), 0);
    } finally { AppRequests.createHttp = original; }
  }],
  ['REC-GEOCODE-03 cancellation stops an in-flight address lookup', async () => {
    const original = AppRequests.createHttp, requests = [];
    let secondStarted;
    const started = new Promise(resolve => { secondStarted = resolve; });
    AppRequests.createHttp = () => {
      const request = original.call(AppRequests);
      requests.push(request);
      request.request = requests.length === 1
        ? async () => ({ responseCode: 200, result: JSON.stringify({ status: '1', locations: '2,1' }) })
        : () => { secondStarted(); return new Promise(() => {}); };
      return request;
    };
    try {
      const operation = new ManagedOperation('geo-second', 'trace');
      operation.start();
      const pending = new GalleryReverseGeocoder(operation.cancellation, operation.resources).reverse(1, 2, 'key');
      const rejected = assert.rejects(pending, /请求已取消/);
      await started;
      assert.equal(requests[0].destroyCount, 1);
      await operation.abort('cancelled');
      await rejected;
      assert.equal(requests[1].destroyCount, 1);
      assert.equal(operation.resources.activeCount(), 0);
    } finally { AppRequests.createHttp = original; }
  }],
  ['GALLERY-03 transient location lookup does not write cache', async () => {
    let writes = 0, requests = 0;
    globalThis.__galleryAnalyzerTest = { saveLocation() { writes++; } };
    try {
      const analyzer = new GalleryAnalyzer('/files', {});
      analyzer.logInfo = () => {};
      analyzer.reverseGeocoder = { async reverse() { requests++; return { address: 'address' }; } };
      const config = { amapWebKey: 'key' };
      await Promise.all([analyzer.resolveLocationForCoordinates(1, 2, config, 'one', false),
        analyzer.resolveLocationForCoordinates(1, 2, config, 'two', true)]);
      assert.equal(requests, 2);
      assert.equal(writes, 1);
    } finally { delete globalThis.__galleryAnalyzerTest; }
  }],
  ['GALLERY-02 transient analysis never persists gallery results', async () => {
    let writes = 0;
    globalThis.__galleryAnalyzerTest = { async persist(_dir, _input, result) { writes++; return result; } };
    try {
      const analyzer = new GalleryAnalyzer('/files', {});
      analyzer.logInfo = () => {};
      analyzer.elapsed = () => 0;
      analyzer.analyzeOne = async () => ({ result: { id: 'share-one', error: '' }, cached: false });
      const results = await analyzer.analyzeInputs([{ uri: 'one' }], { ocrConcurrency: 1, modelConcurrency: 1 },
        () => {}, undefined, { persistResults: false });
      assert.equal(writes, 0);
      assert.deepEqual(results, [{ id: 'share-one', error: '' }]);
    } finally { delete globalThis.__galleryAnalyzerTest; }
  }],
  ['SHARE-06 insight uses injected model and falls back on failure', async () => {
    let calls = 0;
    const client = { async chatPlanner(prompt, config) { calls++; assert.match(prompt, /标题/); assert.equal(config.key, 'key'); throw new Error('offline'); } };
    const insight = await ShareInsightService.analyze({ title: 'title', category: '出行', summary: 'summary',
      details: [], ocrText: '' }, { key: 'key' }, client);
    assert.equal(calls, 1);
    assert.deepEqual(insight.domains, ['旅游', '日程']);
    assert.equal(insight.modelGenerated, false);
  }],
  ['SHARE-06 failed unregister is retained, blocks replacement and can recover', async () => {
    let fail = true;
    const removed = [];
    globalThis.__knockTest.platform.off = kind => { if (kind === 'knockShare' && fail) throw new Error('busy'); removed.push(kind); };
    const service = new ProfileKnockShareService();
    service.sendCapability = { windowId: 1 };
    service.knockShareCallback = () => {};
    service.recvCapability = { windowId: 1 };
    service.dataReceiveCallback = () => {};
    service.dispose();
    assert.deepEqual(removed, ['dataReceive']);
    assert.equal(await service.settleCleanup(), false);
    assert.throws(() => service.configure({ filesDir: '/files', windowId: 2 }), /尚未注销/);
    fail = false;
    assert.equal(await service.settleCleanup(), true);
    assert.deepEqual(removed, ['dataReceive', 'knockShare']);
  }],
  ['SHARE-04 registration failure rolls back installed callbacks', async () => {
    const events = [];
    globalThis.__knockTest.platform.on = (kind) => { events.push('on:' + kind); if (kind === 'dataReceive') throw new Error('registration failed'); };
    globalThis.__knockTest.platform.off = (kind) => { events.push('off:' + kind); };
    const service = new ProfileKnockShareService();
    assert.throws(() => service.configure({ filesDir: '/files', windowId: 1 }), /registration failed/);
    assert.deepEqual(events, ['on:knockShare', 'on:dataReceive', 'off:knockShare', 'off:dataReceive']);
    service.dispose();
    assert.equal(events.length, 4);
  }],
  ['SHARE-05 disposed receive callbacks cannot start processing', async () => {
    const service = new ProfileKnockShareService();
    service.options = { filesDir: '/files' };
    service.inboxDir = () => '/files/inbox';
    service.inboxDirUri = () => 'file://inbox';
    let handlers;
    let processed = 0;
    service.handleSharedData = async () => { processed++; return false; };
    service.scanInboxForProfile = async () => { processed++; return false; };
    await service.receiveProfileData({ async receive(_uri, callbacks) { handlers = callbacks; } }, service.generation);
    service.dispose();
    handlers.onDataReceived({});
    handlers.onResult(0);
    await Promise.resolve();
    assert.equal(processed, 0);
  }],
  ['AVATAR-03 network calls settle when globally cancelled', async () => {
    const original = AppRequests.createHttp;
    const requests = [];
    AppRequests.createHttp = () => {
      const request = original.call(AppRequests);
      request.request = () => new Promise(() => {});
      requests.push(request);
      return request;
    };
    try {
      const provider = new SeedreamAvatarProvider();
      const download = provider.downloadImageToBase64('https://example.invalid/image', 1000);
      AppRequests.cancelAll();
      await assert.rejects(download, /请求已取消/);
      const generation = provider.generateTextToImage({ imageBaseUrl: 'https://example.invalid', apiKey: 'key',
        textToImageModel: 'model', timeoutMs: 1000 }, { prompt: 'prompt', model: 'model', params: {} });
      AppRequests.cancelAll();
      await assert.rejects(generation, /请求已取消/);
      assert.deepEqual(requests.map(request => request.destroyCount), [1, 1]);
    } finally {
      AppRequests.createHttp = original;
    }
  }],
  ['AVATAR-04 operation cancellation isolates pending downloads', async () => {
    const original = AppRequests.createHttp;
    const requests = [];
    AppRequests.createHttp = () => {
      const request = original.call(AppRequests);
      request.request = () => new Promise(() => {});
      requests.push(request);
      return request;
    };
    try {
      const first = new ManagedOperation('avatar-first', 'trace');
      const second = new ManagedOperation('avatar-second', 'trace');
      const provider = new SeedreamAvatarProvider();
      const firstCall = provider.downloadImageToBase64('https://example.invalid/one', 1000, first.cancellation);
      const secondCall = provider.downloadImageToBase64('https://example.invalid/two', 1000, second.cancellation);
      await first.abort();
      await assert.rejects(firstCall, /请求已取消/);
      assert.equal(requests[0].destroyCount, 1);
      assert.equal(requests[1].destroyCount, undefined);
      await assert.rejects(provider.downloadImageToBase64('https://example.invalid/late', 1000, first.cancellation), /请求已取消/);
      assert.equal(requests.length, 2);
      await second.abort();
      await assert.rejects(secondCall, /请求已取消/);
      assert.equal(requests[1].destroyCount, 1);
    } finally {
      AppRequests.createHttp = original;
    }
  }],
  ['AVATAR-09 closed resource registry prevents request creation', async () => {
    const registry = new ManagedResourceRegistry();
    await registry.closeAll();
    const original = AppRequests.createHttp;
    let created = 0;
    AppRequests.createHttp = () => { created++; return original.call(AppRequests); };
    try {
      const provider = new SeedreamAvatarProvider();
      await assert.rejects(provider.downloadImageToBase64('https://example.invalid/image', 1000, undefined, registry), /registry is closed/);
      assert.equal(created, 0);
    } finally {
      AppRequests.createHttp = original;
    }
  }],
  ['AVATAR-08 failed HTTP destruction retains the concurrency lease', async () => {
    const original = AppRequests.createHttp;
    let request;
    AppRequests.createHttp = () => {
      request = original.call(AppRequests);
      request.request = () => new Promise(() => {});
      request.destroy = () => { throw new Error('destroy failed'); };
      return request;
    };
    try {
      const limiter = new ManagedConcurrencyLimiter({ global: 1, user: 1, agent: 1 });
      const alerts = [];
      const provider = new SeedreamAvatarProvider();
      const data = { buildRequest() { return {}; }, generate(_config, _request, token, resources) {
        return provider.downloadImageToBase64('https://example.invalid/image', 1000, token, resources);
      } };
      const service = new MainAvatarService(data, null, { resourceLeak(_id, _trace, active) { alerts.push(active); } }, limiter);
      const running = service.generateFromPort('mode', '', '', { read() { return {}; }, onOperationEvent() {} });
      await Promise.resolve();
      service.cancel();
      await assert.rejects(running, /已取消生成/);
      assert.equal(limiter.activeCount(), 1);
      assert.equal(alerts.length, 1);
      request.destroy = () => {};
      AppRequests.destroyHttp(request);
      assert.equal(limiter.activeCount(), 0);
    } finally {
      AppRequests.createHttp = original;
    }
  }],
  ['AVATAR-05 cancellation restores the previous persisted state', async () => {
    const service = new AvatarService({}, {});
    const previous = { current_version_id: 'old', profile_snapshot_hash: 'hash', status: 'current',
      last_error_code: '', last_error_message: '', updated_at: 'before', reference_photo_path: '' };
    const states = [];
    let release, saves = 0;
    service.avatarStorage = { ensureReady() {}, loadState() { return previous; }, saveState(state) { states.push(state); },
      saveAssetBase64() { saves++; return ''; } };
    service.provider = { generateTextToImage(_config, _request, token) {
      assert.ok(token);
      return new Promise(resolve => { release = resolve; });
    } };
    const operation = new ManagedOperation('avatar-cancel', 'trace');
    const pending = service.generate({ size: '', responseFormat: '', outputFormat: '', sequentialImageGeneration: '',
      stream: false, textToImageModel: 'model' }, { mode: 'text_to_image', prompt: 'prompt', sourceImage: '' }, operation.cancellation);
    await operation.abort();
    release({ imageBytesBase64: 'image' });
    await assert.rejects(pending, /请求已取消/);
    assert.equal(saves, 0);
    assert.equal(states.length, 2);
    assert.deepEqual(states[1], previous);
    assert.equal(states[0].status, 'generating');
    let writes = 0;
    service.avatarStorage.saveState = () => { if (++writes === 2) throw new Error('disk failure'); };
    const failedOperation = new ManagedOperation('avatar-rollback-fail', 'trace');
    const failed = service.generate({ size: '', responseFormat: '', outputFormat: '', sequentialImageGeneration: '',
      stream: false, textToImageModel: 'model' }, { mode: 'text_to_image', prompt: 'prompt', sourceImage: '' }, failedOperation.cancellation);
    await failedOperation.abort();
    release({ imageBytesBase64: 'image' });
    await assert.rejects(failed, /avatar_rollback_failed/);
  }],
  ['AVATAR-12 rollback recovery refuses to overwrite newer state', async () => {
    const service = new AvatarService({}, {});
    const previous = { current_version_id: 'old', profile_snapshot_hash: 'hash', status: 'current',
      last_error_code: '', last_error_message: '', updated_at: 'before', reference_photo_path: '' };
    let state = previous, fail = false, release;
    service.avatarStorage = { ensureReady() {}, loadState() { return state; }, saveState(value) {
      if (fail) throw new Error('disk'); state = value;
    } };
    service.provider = { generateTextToImage() { return new Promise(resolve => { release = resolve; }); } };
    const operation = new ManagedOperation('avatar-recover', 'trace');
    const pending = service.generate({ size: '', responseFormat: '', outputFormat: '', sequentialImageGeneration: '',
      stream: false, textToImageModel: 'model' }, { mode: 'text_to_image', prompt: 'prompt', sourceImage: '' }, operation.cancellation);
    await operation.abort();
    fail = true;
    release({ imageBytesBase64: 'image' });
    await assert.rejects(pending, /avatar_rollback_failed/);
    assert.equal(service.recoverCancelledGeneration(), false);
    fail = false;
    const generating = state;
    state = { ...state, reference_photo_path: 'new-photo' };
    assert.equal(service.recoverCancelledGeneration(), false);
    assert.equal(state.reference_photo_path, 'new-photo');
    state = { ...generating, profile_snapshot_hash: 'new-hash' };
    assert.equal(service.recoverCancelledGeneration(), false);
    assert.equal(state.profile_snapshot_hash, 'new-hash');
    state = generating;
    assert.equal(service.recoverCancelledGeneration(), true);
    assert.deepEqual(state, previous);
  }],
  ['AVATAR-07 post-commit cancellation cannot restore old state', async () => {
    const service = new AvatarService({}, {});
    const previous = { current_version_id: 'old', profile_snapshot_hash: 'hash', status: 'current',
      last_error_code: '', last_error_message: '', updated_at: 'before', reference_photo_path: '' };
    const states = [];
    let release;
    service.avatarStorage = { ensureReady() {}, loadState() { return previous; }, saveState(state) { states.push(state); },
      saveAssetBase64() { return 'path'; }, saveVersion() {}, homeViewFromState() { throw new Error('projection failed'); } };
    service.nextVersionId = () => 'new';
    service.provider = { async generateTextToImage() { return { imageBytesBase64: 'image' }; } };
    service.ensureForegroundBestEffort = () => new Promise(resolve => { release = resolve; });
    const operation = new ManagedOperation('avatar-post-commit', 'trace');
    const pending = service.generate({ size: '', responseFormat: '', outputFormat: '', sequentialImageGeneration: '',
      stream: false, textToImageModel: 'model' }, { mode: 'text_to_image', prompt: 'prompt', sourceImage: '' }, operation.cancellation);
    await Promise.resolve();
    await operation.abort();
    release();
    await assert.rejects(pending, /projection failed/);
    assert.equal(states.at(-1).current_version_id, 'new');
    assert.equal(states.at(-1).status, 'current');
    assert.equal(states.length, 2);
  }],
  ['AVATAR-01 observer failures cannot change generation outcome', async () => {
    let fail = false;
    const data = { buildRequest() { return {}; }, async generate() { if (fail) throw new Error('provider failed'); return { id: 'avatar' }; } };
    const config = { read() { return {}; }, onOperationEvent() { throw new Error('observer failed'); } };
    const service = new MainAvatarService(data);
    assert.deepEqual(await service.generateFromPort('mode', '', '', config), { id: 'avatar' });
    fail = true;
    await assert.rejects(service.generateFromPort('mode', '', '', config), /provider failed/);
  }],
  ['AVATAR-02 concurrent generation is rejected and lock recovers', async () => {
    let release, calls = 0;
    const events = [];
    const data = { buildRequest() { return {}; }, async generate() {
      calls++;
      if (calls === 1) await new Promise(resolve => { release = resolve; });
      if (calls === 2) throw new Error('provider failed');
      return { id: 'avatar' };
    } };
    const config = { read() { return {}; }, onOperationEvent(id, status) { events.push({ id, status }); } };
    const service = new MainAvatarService(data);
    const first = service.generateFromPort('mode', '', '', config);
    await assert.rejects(service.generateFromPort('mode', '', '', config), /正在生成/);
    assert.equal(calls, 1);
    release();
    await first;
    await assert.rejects(service.generateFromPort('mode', '', '', config), /provider failed/);
    await service.generateFromPort('mode', '', '', config);
    const starts = events.filter(event => event.status === 'started').map(event => event.id);
    assert.equal(new Set(starts).size, 3);
    assert.equal(calls, 3);
  }],
  ['AVATAR-11 failed rollback is reported and retains capacity', async () => {
    let failWork;
    const alerts = [];
    let canRecover = false;
    const limiter = new ManagedConcurrencyLimiter({ global: 1, user: 1, agent: 1 });
    const service = new MainAvatarService({ recoverCancelledGeneration() { return canRecover; }, buildRequest() { return {}; }, generate() {
      return new Promise((_resolve, reject) => { failWork = reject; });
    } }, null, { resourceLeak(_id, _trace, count, report) { alerts.push({ count, report }); } }, limiter);
    const running = service.generateFromPort('mode', '', '', { read() { return {}; }, onOperationEvent() {} });
    await Promise.resolve();
    service.cancel();
    failWork(new Error('avatar_rollback_failed'));
    await assert.rejects(running, /已取消生成/);
    assert.equal(alerts.length, 1);
    assert.equal(alerts[0].report.failures, 1);
    assert.equal(limiter.activeCount(), 1);
    assert.equal(await service.settlePrevious(), false);
    await assert.rejects(service.generateFromPort('mode', '', '', { read() { return {}; }, onOperationEvent() {} }), /状态恢复失败/);
    canRecover = true;
    const next = service.generateFromPort('mode', '', '', { read() { return {}; }, onOperationEvent() {} });
    await Promise.resolve();
    assert.equal(limiter.activeCount(), 1);
    service.cancel();
    failWork(new Error('cancelled'));
    await assert.rejects(next, /已取消生成/);
    assert.equal(limiter.activeCount(), 0);
  }],
  ['VOICE-TTS-01 immediate stream cancellation prevents HTTP start', async () => {
    let started = 0, destroyed = 0, listeners = 0;
    const request = { on() { listeners++; }, off() {}, requestInStream() { started++; return Promise.resolve(200); } };
    Object.assign(globalThis.__mimoRequests, { createHttp: () => request, onHttpCancel() {}, destroyHttp() { destroyed++; return true; } });
    const client = new MimoVoiceClient();
    await assert.rejects(client.synthesizeSpeechStream('hello', { baseUrl: 'https://example.test', apiKey: '',
      model: 'model', voice: 'voice', stylePrompt: '' }, { onRequest(control) { control.cancel(); } }), /cancelled/);
    assert.equal(started, 0);
    assert.equal(listeners, 0);
    assert.equal(destroyed, 1);
  }],
  ['VOICE-TTS-04 cleanup waits for an active nonstream request to finish', async () => {
    let finish, done = false;
    const request = { request() { return new Promise((_resolve, reject) => { finish = reject; }); } };
    Object.assign(globalThis.__mimoRequests, { createHttp: () => request, onHttpCancel() {}, destroyHttp: () => true });
    const client = new MimoVoiceClient();
    const work = client.synthesizeSpeech('hello', { baseUrl: 'https://example.test', apiKey: '', model: 'm', voice: 'v' });
    const rejected = assert.rejects(work, /network/);
    const cleanup = client.waitTtsCleanup().then(value => { done = true; return value; });
    await Promise.resolve();
    assert.equal(done, false);
    finish(new Error('network'));
    await rejected;
    assert.equal(await cleanup, true);
  }],
  ['VOICE-TTS-05 nonstream cancellation aborts request and ignores late response', async () => {
    let rejectCancel, resolveRequest, destroyed = 0, cancel;
    const request = { request() { return new Promise(resolve => { resolveRequest = resolve; }); } };
    Object.assign(globalThis.__mimoRequests, { createHttp: () => request,
      onHttpCancel(_request, callback) { rejectCancel = callback; },
      cancelHttp() { rejectCancel(); destroyed++; }, destroyHttp() { return true; } });
    const client = new MimoVoiceClient();
    const work = client.synthesizeSpeech('hello', { baseUrl: 'https://example.test', apiKey: '', model: 'm', voice: 'v' },
      control => { cancel = control.cancel; });
    const rejected = assert.rejects(work, /已取消/);
    cancel();
    await rejected;
    assert.equal(destroyed, 1);
    resolveRequest({ responseCode: 200, result: '{}' });
    assert.equal(await client.waitTtsCleanup(), true);
    resolveRequest = null;
    await assert.rejects(client.synthesizeSpeech('hello', { baseUrl: 'https://example.test', apiKey: '', model: 'm', voice: 'v' },
      control => control.cancel()), /已取消/);
    assert.equal(resolveRequest, null);
  }],
  ['VOICE-TTS-03 failed HTTP destruction stays tracked until retry succeeds', async () => {
    let attempts = 0, started = 0;
    const request = { on() {}, off() {}, requestInStream() { started++; return Promise.resolve(200); } };
    Object.assign(globalThis.__mimoRequests, { createHttp: () => request, onHttpCancel() {},
      destroyHttp() { attempts++; return attempts > 2; } });
    const client = new MimoVoiceClient();
    await assert.rejects(client.synthesizeSpeechStream('hello', { baseUrl: 'https://example.test', apiKey: '',
      model: 'model', voice: 'voice', stylePrompt: '' }, { onRequest(control) { control.cancel(); } }), /voice_tts_cleanup_failed/);
    assert.equal(started, 0);
    assert.equal(client.settleTtsCleanup(), false);
    assert.equal(client.settleTtsCleanup(), true);
  }],
  ['VOICE-TTS-06 old stream completion cannot clear a newer cancel handle', async () => {
    let current = 1;
    const completions = [], cancels = [];
    const voice = new VoiceStreamStartTest();
    voice.host = { ttsConfig: () => ({ voice: 'voice' }) };
    voice.voiceController = { beginSynthesizing() {} };
    voice.emitSnapshot = () => {};
    voice.updateMessageVoiceMetadataForSession = () => {};
    voice.voicePlaybackGenerationActive = generation => generation === current;
    voice.voicePcmStreamPlayback = { async start() {} };
    voice.voiceTtsClient = { synthesizeSpeechStream(_text, _config, callbacks) {
      const cancel = () => {};
      cancels.push(cancel); callbacks.onRequest({ cancel });
      return new Promise(resolve => { completions.push(resolve); });
    } };
    const old = voice.playStreamingVoiceAudio('s', 'old', 'hello', 1);
    while (completions.length < 1) await Promise.resolve();
    current = 2;
    const next = voice.playStreamingVoiceAudio('s', 'new', 'hello', 2);
    while (completions.length < 2) await Promise.resolve();
    completions[0]();
    await old;
    assert.equal(voice.voiceTtsStreamCancel, cancels[1]);
    current = 3;
    completions[1]();
    await next;
  }],
  ['VOICE-TTS-02 invalidated renderer startup cannot begin a TTS request', async () => {
    let release, requests = 0, active = true;
    const voice = new VoiceStreamStartTest();
    voice.host = { ttsConfig: () => ({ voice: 'voice' }) };
    voice.voiceController = { beginSynthesizing() {} };
    voice.emitSnapshot = () => {};
    voice.updateMessageVoiceMetadataForSession = () => {};
    voice.voicePlaybackGenerationActive = () => active;
    voice.voicePcmStreamPlayback = { start: () => new Promise(resolve => { release = resolve; }) };
    voice.voiceTtsClient = { async synthesizeSpeechStream() { requests++; } };
    const pending = voice.playStreamingVoiceAudio('s', 'm', 'hello', 1);
    active = false;
    release();
    await pending;
    assert.equal(requests, 0);
  }],
  ['VOICE-ASR-01 shutdown rejects late engine and retries failed cleanup', async () => {
    let created, shutdowns = 0, starts = 0, fail = true;
    globalThis.__asrRecognizer.createEngine = (_options, callback) => { created = callback; };
    const provider = new HarmonySpeechRecognizerAsrProvider();
    const pending = provider.start({}, { language: 'zh-CN', sessionId: 's' });
    const rejected = assert.rejects(pending, /取消/);
    provider.shutdown();
    let settled = false;
    const cleanup = provider.settleCleanup().then(value => { settled = true; return value; });
    await Promise.resolve();
    assert.equal(settled, false);
    created(null, { shutdown() { shutdowns++; if (fail) throw new Error('shutdown'); },
      setListener() {}, startListening() { starts++; } });
    await rejected;
    assert.equal(await cleanup, false);
    assert.equal(starts, 0);
    await assert.rejects(provider.start({}, { language: 'zh-CN', sessionId: 'next' }), /尚未释放/);
    fail = false;
    provider.shutdown();
    assert.equal(shutdowns, 2);
    assert.equal(await provider.settleCleanup(), true);
    provider.engine = { cancel() { throw new Error('cancel'); }, shutdown() { shutdowns++; } };
    provider.sessionId = 'active';
    provider.shutdown();
    assert.equal(shutdowns, 3);
    assert.equal(provider.engine, null);
  }],
  ['VOICE-PCM-02 stop during renderer start releases the renderer once', async () => {
    let finishStart, releases = 0, stopped = false;
    globalThis.__pcmAudio.createAudioRenderer = async () => ({ on() {}, off() {}, async stop() {},
      start() { return new Promise(resolve => { finishStart = resolve; }); }, async release() { releases++; } });
    const playback = new HarmonyPcmStreamPlayback();
    const starting = playback.start();
    while (!finishStart) await Promise.resolve();
    const stopping = playback.stop().then(() => { stopped = true; });
    await Promise.resolve();
    assert.equal(stopped, false);
    finishStart();
    await Promise.all([starting, stopping]);
    assert.equal(releases, 1);
  }],
  ['VOICE-PCM-01 stop waits for late creation and retries failed renderer release', async () => {
    let create, releaseCalls = 0, fail = true, stopped = false;
    globalThis.__pcmAudio.createAudioRenderer = () => new Promise(resolve => { create = resolve; });
    const playback = new HarmonyPcmStreamPlayback();
    const starting = playback.start();
    while (!create) await Promise.resolve();
    const stopping = playback.stop().then(() => { stopped = true; });
    await Promise.resolve();
    assert.equal(stopped, false);
    create({ off() {}, async stop() {}, async release() { releaseCalls++; if (fail) throw new Error('release'); } });
    await assert.rejects(starting, /voice_pcm_cleanup_failed/);
    await assert.rejects(stopping, /voice_pcm_cleanup_failed/);
    fail = false;
    await playback.stop();
    assert.equal(releaseCalls >= 2, true);
  }],
  ['VOICE-PLAYER-02 failed player and file cleanup is reported and retried', async () => {
    let playerAttempts = 0, fileAttempts = 0;
    Object.assign(globalThis.__audioFiles, { async close() { fileAttempts++; if (fileAttempts === 1) throw new Error('close failed'); } });
    const playback = new HarmonyAudioPlayback();
    playback.avPlayer = { async stop() {}, async release() { playerAttempts++; if (playerAttempts === 1) throw new Error('release failed'); } };
    playback.openedFile = { fd: 1 };
    await assert.rejects(playback.stop(), /voice_audio_cleanup_failed/);
    assert.equal(playerAttempts, 1);
    assert.equal(fileAttempts, 1);
    await playback.stop();
    assert.equal(playerAttempts, 2);
    assert.equal(fileAttempts, 2);
    await playback.stop();
    assert.equal(playerAttempts, 2);
  }],
  ['VOICE-PLAYER-01 stop closes late file and releases late player creation', async () => {
    let resolveOpen, resolvePlayer, creates = 0, closed = 0, released = 0;
    Object.assign(globalThis.__audioFiles, { OpenMode: { READ_ONLY: 0 },
      open: () => new Promise(resolve => { resolveOpen = resolve; }), async close() { closed++; } });
    Object.assign(globalThis.__audioMedia, { createAVPlayer: () => { creates++; return new Promise(resolve => { resolvePlayer = resolve; }); } });
    const playback = new HarmonyAudioPlayback();
    const first = playback.playFile('/voice');
    while (!resolveOpen) await Promise.resolve();
    let stopped = false;
    const firstStop = playback.stop().then(() => { stopped = true; });
    await Promise.resolve();
    assert.equal(stopped, false);
    resolveOpen({ fd: 1 });
    await first;
    await firstStop;
    assert.equal(closed, 1);
    assert.equal(creates, 0);
    resolveOpen = null;
    const second = playback.playFile('/voice');
    while (!resolveOpen) await Promise.resolve();
    resolveOpen({ fd: 2 });
    await Promise.resolve();
    assert.equal(creates, 1);
    stopped = false;
    const secondStop = playback.stop().then(() => { stopped = true; });
    await Promise.resolve();
    assert.equal(stopped, false);
    resolvePlayer({ async release() { released++; } });
    await second;
    await secondStop;
    assert.equal(closed, 2);
    assert.equal(released, 1);
    let finishRelease, secondFinished = false;
    playback.avPlayer = { async stop() {}, release() { return new Promise(resolve => { finishRelease = resolve; }); } };
    const one = playback.stop();
    while (!finishRelease) await Promise.resolve();
    const two = playback.stop().then(() => { secondFinished = true; });
    await Promise.resolve();
    assert.equal(secondFinished, false);
    finishRelease();
    await Promise.all([one, two]);
    assert.equal(secondFinished, true);
  }],
  ['AVATAR-REFERENCE-02 invalidated encoding does not persist a reference photo', async () => {
    let release, writes = 0;
    const service = new AvatarService({}, {});
    service.ensureReady = () => {};
    service.encodeReferencePhotoToJpeg = () => new Promise(resolve => { release = resolve; });
    service.avatarStorage = { saveReferencePhotoBytes() { writes++; return 'reference.jpg'; } };
    let current = true;
    const pending = service.saveReferencePhoto('source', () => current);
    current = false;
    release(new Uint8Array([1]));
    await assert.rejects(pending, /取消保存/);
    assert.equal(writes, 0);
  }],
  ['AVATAR-REFERENCE-01 cancellation waits for encoding and rejects stale commit', async () => {
    let release, commit = 0;
    const service = new MainAvatarService({ async saveReferencePhoto(_source, canCommit) {
      await new Promise(resolve => { release = resolve; });
      if (!canCommit()) throw new Error('cancelled');
      commit++;
      return { avatarReferencePhotoUri: 'saved' };
    } });
    const saving = service.saveReferencePhoto('source');
    const rejected = assert.rejects(saving, /cancelled/);
    service.cancel();
    let settled = false;
    const cleanup = service.settlePrevious().then(value => { settled = true; return value; });
    await Promise.resolve();
    assert.equal(settled, false);
    release();
    await rejected;
    assert.equal(await cleanup, true);
    assert.equal(commit, 0);
  }],
  ['AVATAR-06 cancellation waits for work cleanup before unlocking', async () => {
    let release, receivedToken;
    const data = { buildRequest() { return {}; }, generate(_config, _request, token) {
      receivedToken = token;
      return new Promise(resolve => { release = resolve; });
    } };
    const config = { read() { return {}; }, onOperationEvent() {} };
    const service = new MainAvatarService(data);
    const running = service.generateFromPort('mode', '', '', config);
    service.cancel();
    assert.equal(receivedToken.cancelled, true);
    await assert.rejects(service.generateFromPort('mode', '', '', config), /正在生成/);
    let settled = false;
    const cleanup = service.settlePrevious().then(value => { settled = true; return value; });
    await Promise.resolve(); await Promise.resolve();
    assert.equal(settled, false);
    release({ id: 'late' });
    await assert.rejects(running, /已取消生成/);
    assert.equal(await cleanup, true);
  }],
  ['AVATAR-10 timeout waits for cleanup and reports timed out', async () => {
    let now = 0, fire, release;
    const deadline = { clock: { monotonicNow: () => now }, scheduler: { schedule(_delay, callback) {
      fire = callback; return { cancel() {} };
    } }, deadlineMs: 100 };
    const events = [];
    const service = new MainAvatarService({ buildRequest() { return {}; }, generate() {
      return new Promise(resolve => { release = resolve; });
    } }, deadline);
    const running = service.generateFromPort('mode', '', '', { read() { return {}; },
      onOperationEvent(_id, status) { events.push(status); } });
    now = 100;
    fire();
    await assert.rejects(service.generateFromPort('mode', '', '', { read() { return {}; }, onOperationEvent() {} }), /正在生成/);
    release({ id: 'late' });
    await assert.rejects(running, /生成超时/);
    assert.deepEqual(events, ['started', 'timed_out']);
  }],
  ['VOICE-OWNER-03 failed synchronous disposal releases ownership after confirmed recovery', async () => {
    let first = true;
    const service = new MainVoiceService(() => ({ dispose() { if (first) { first = false; throw new Error('cleanup'); } },
      async settleCleanup() { return true; } }));
    const port = { contract: {}, config: { readTtsConfig() {} } };
    assert.ok(service.acquire('first', port));
    assert.throws(() => service.release('first'), /cleanup/);
    assert.equal(await service.settleCleanup(), true);
    assert.ok(service.acquire('second', port));
    service.release('second');
    await service.settleCleanup();
  }],
  ['VOICE-OWNER-02 cleanup blocks new ownership until resources settle', async () => {
    let release, clean = false;
    const service = new MainVoiceService(() => ({ dispose() {}, settleCleanup() {
      return clean ? Promise.resolve(true) : new Promise(resolve => { release = resolve; });
    } }));
    const port = { contract: {}, config: { readTtsConfig() {} } };
    assert.ok(service.acquire('first', port));
    assert.equal(service.release('first'), true);
    assert.equal(service.acquire('second', port), null);
    clean = true;
    release(true);
    assert.equal(await service.settleCleanup(), true);
    assert.ok(service.acquire('second', port));
    service.release('second');
    await service.settleCleanup();
  }],
  ['VOICE-OWNER-01 failed creation does not reserve ownership', async () => {
    globalThis.__voiceServiceTest = { fail: true, failDispose: false };
    try {
      const service = new MainVoiceService(() => {
        if (globalThis.__voiceServiceTest.fail) throw new Error('create failed');
        return { dispose() { if (globalThis.__voiceServiceTest.failDispose) throw new Error('dispose failed'); },
          async settleCleanup() { return true; } };
      });
      const port = { contract: {}, config: { readTtsConfig() {} } };
      assert.throws(() => service.acquire('first', port), /create failed/);
      globalThis.__voiceServiceTest.fail = false;
      assert.ok(service.acquire('second', port));
      assert.equal(service.acquire('first', port), null);
      globalThis.__voiceServiceTest.failDispose = true;
      assert.throws(() => service.release('second'), /dispose failed/);
      assert.equal(service.acquire('first', port), null);
      globalThis.__voiceServiceTest.failDispose = false;
      assert.equal(service.release('second'), true);
      await service.settleCleanup();
      assert.ok(service.acquire('first', port));
      service.release('first');
    } finally {
      delete globalThis.__voiceServiceTest;
    }
  }],
  ['REC-01 coordinator serializes refresh and publishes trigger results', async () => {
    const calls = [];
    let release;
    const wait = new Promise(resolve => { release = resolve; });
    const service = { async onTrigger(trigger) { calls.push(trigger.kind); if (trigger.kind === 'first') await wait; },
      poolItems() { return [calls.length]; }, async recordFeedback(id, kind) { calls.push(id + ':' + kind); } };
    const callbacks = { setRefreshing(value) { calls.push('refresh:' + value); },
      setItems(items) { calls.push('items:' + items[0]); },
      buildTriggers() { return [{ kind: 'first' }, { kind: 'second' }]; },
      async runProbe() { calls.push('probe'); }, logError(scope) { calls.push('error:' + scope); } };
    const coordinator = new RecommendationCoordinatorService(service, callbacks);
    const running = coordinator.refresh();
    await coordinator.refresh();
    assert.deepEqual(calls, ['refresh:true', 'first']);
    release();
    await running;
    assert.deepEqual(calls, ['refresh:true', 'first', 'second', 'items:3', 'probe', 'items:5', 'refresh:false']);
    coordinator.trigger({ kind: 'express' });
    await new Promise(resolve => setImmediate(resolve));
    assert.equal(calls.at(-1), 'items:8');
    coordinator.recordFeedback('item', 'like');
    await new Promise(resolve => setImmediate(resolve));
    assert.equal(calls.at(-1), 'items:10');
  }],
  ['REC-05 disposal stops later triggers and suppresses late callbacks', async () => {
    const calls = [];
    let release;
    const wait = new Promise(resolve => { release = resolve; });
    const service = { async onTrigger(trigger) { calls.push(trigger.kind); await wait; },
      poolItems() { return []; }, async recordFeedback() { calls.push('feedback'); } };
    const callbacks = { setRefreshing(value) { calls.push('refresh:' + value); },
      setItems() { calls.push('items'); }, buildTriggers() { return [{ kind: 'first' }, { kind: 'second' }]; },
      async runProbe() { calls.push('probe'); }, logError() { calls.push('error'); } };
    const coordinator = new RecommendationCoordinatorService(service, callbacks);
    const running = coordinator.refresh();
    coordinator.dispose();
    coordinator.trigger({ kind: 'late' });
    coordinator.recordFeedback('item', 'like');
    release();
    await running;
    await coordinator.refresh();
    assert.deepEqual(calls, ['refresh:true', 'first']);
  }],
  ['REC-06 observer failures do not lock refresh and disposed queued commands never start', async () => {
    let triggers = 0, probes = 0, feedback = 0;
    const service = { async onTrigger() { triggers++; }, poolItems() { return []; }, async recordFeedback() { feedback++; } };
    const callbacks = { setRefreshing() { throw new Error('observer'); }, setItems() { throw new Error('observer'); },
      buildTriggers() { return [{ kind: 'tick' }]; }, async runProbe() { probes++; }, logError() { throw new Error('observer'); } };
    const coordinator = new RecommendationCoordinatorService(service, callbacks);
    await coordinator.refresh();
    await coordinator.refresh();
    assert.equal(triggers, 2);
    assert.equal(probes, 2);
    coordinator.trigger({ kind: 'queued' });
    coordinator.recordFeedback('id', 'like');
    coordinator.dispose();
    await new Promise(resolve => setImmediate(resolve));
    assert.equal(triggers, 2);
    assert.equal(feedback, 0);
  }],
  ['REC-08 hidden refresh is invalidated and next refresh waits for its work to settle', async () => {
    let pending = [], published = 0;
    const service = { onTrigger(_trigger, canContinue) { return new Promise(resolve => pending.push({ resolve, canContinue })); },
      poolItems: () => [], async recordFeedback() {} };
    const callbacks = { setRefreshing() {}, setItems() { published++; }, buildTriggers: () => [{ kind: 'tick' }],
      async runProbe() {}, logError() {} };
    const coordinator = new RecommendationCoordinatorService(service, callbacks);
    const first = coordinator.refresh();
    coordinator.invalidate();
    await coordinator.refresh();
    assert.equal(pending.length, 1);
    assert.equal(pending[0].canContinue(), false);
    pending[0].resolve();
    await first;
    assert.equal(pending.length, 2);
    assert.equal(pending[1].canContinue(), true);
    assert.equal(published, 0);
    pending[1].resolve();
    await new Promise(resolve => setImmediate(resolve));
    assert.equal(published, 2);
  }],
  ['REC-09 leaked resource keeps refresh occupied until closure is confirmed', async () => {
    let calls = 0, registry, lease, alerts = 0;
    const service = { async onTrigger() {}, poolItems: () => [], async recordFeedback() {} };
    const callbacks = { setRefreshing() {}, setItems() {}, buildTriggers: () => [], logError() {},
      async runProbe(_service, _canContinue, operation) {
        calls++;
        if (calls === 1) {
          registry = operation.resources;
          lease = registry.register('network', { async close() { throw new Error('still active'); } });
        }
      } };
    const coordinator = new RecommendationCoordinatorService(service, callbacks, { resourceLeak() { alerts++; } });
    await coordinator.refresh();
    assert.equal(alerts, 1);
    assert.equal(await coordinator.settleCleanup(), false);
    coordinator.invalidate();
    await coordinator.refresh();
    assert.equal(calls, 1);
    registry.confirmClosed(lease);
    await new Promise(resolve => setImmediate(resolve));
    assert.equal(calls, 2);
    assert.equal(await coordinator.settleCleanup(), true);
  }],
  ['REC-10 disposal waits for started feedback and suppresses stale publication', async () => {
    let release, published = 0, settled = false;
    const service = { async onTrigger() {}, poolItems: () => [], recordFeedback() {
      return new Promise(resolve => { release = resolve; });
    } };
    const coordinator = new RecommendationCoordinatorService(service, { setRefreshing() {}, setItems() { published++; },
      buildTriggers: () => [], async runProbe() {}, logError() {} });
    coordinator.recordFeedback('id', 'like');
    while (!release) await Promise.resolve();
    coordinator.dispose();
    const cleanup = coordinator.settleCleanup().then(result => { settled = true; return result; });
    await Promise.resolve();
    assert.equal(settled, false);
    release();
    assert.equal(await cleanup, true);
    assert.equal(published, 0);
  }],
  ['CAMERA-01 capture preserves URI and cleans cancelled or failed files', async () => {
    const fixture = globalThis.__cameraTest;
    const adapter = new ChatCameraAdapter({});
    fixture.calls = [];
    fixture.outcome = { resultCode: 0, mediaType: 1, resultUri: 'content://photo' };
    assert.equal(await adapter.capture('/files'), 'content://photo');
    assert.deepEqual(fixture.calls.map(call => call[0]), ['open', 'close']);
    fixture.calls = [];
    fixture.outcome = { resultCode: 0, mediaType: 1, resultUri: '' };
    assert.match(await adapter.capture('/files'), /^file:\/\/\/files\/chat-camera-.*\.jpg$/);
    fixture.calls = [];
    fixture.outcome = { resultCode: 1, mediaType: 1, resultUri: '' };
    assert.equal(await adapter.capture('/files'), null);
    assert.deepEqual(fixture.calls.map(call => call[0]), ['open', 'close', 'unlink']);
    fixture.calls = [];
    fixture.outcome = new Error('camera failed');
    await assert.rejects(adapter.capture('/files'), /camera failed/);
    assert.deepEqual(fixture.calls.map(call => call[0]), ['open', 'close', 'unlink']);
    fixture.calls = [];
    await assert.rejects(adapter.capture(''), /文件目录未初始化/);
    assert.deepEqual(fixture.calls, []);
  }],
  ['RACE-01 terminal transition is unique', async () => {
    const operation = new ManagedOperation('operation-1', 'trace-1');
    let closed = 0;
    operation.resources.register('network', { async close() { closed++; } });
    assert.equal(operation.start(), true);
    const cancellation = operation.abort();
    assert.equal(await operation.finishSuccess(undefined), false);
    assert.equal(await cancellation, true);
    assert.equal(await operation.abort(), false);
    assert.equal(operation.state, 'cancelled');
    assert.equal(operation.resources.activeCount(), 0);
    assert.equal(closed, 1);
  }],
  ['RES-01 cleanup order and failure isolation', async () => {
    const registry = new ManagedResourceRegistry();
    const closed = [];
    registry.register('timer', { async close() { closed.push('timer'); } });
    registry.register('network', { async close() { closed.push('network'); throw new Error('close failed'); } });
    registry.register('child', { async close() { closed.push('child'); } });
    const first = registry.closeAll();
    const second = registry.closeAll();
    assert.equal(first, second);
    const report = await first;
    assert.deepEqual(closed, ['child', 'network', 'timer']);
    assert.equal(report.failures, 1);
    assert.equal(registry.activeCount(), 1);
  }],
  ['RES-02 cleanup failure prevents success', async () => {
    const operation = new ManagedOperation('operation-2', 'trace-2');
    operation.resources.register('stream', { async close() { throw new Error('close failed'); } });
    assert.equal(operation.start(), true);
    assert.equal(await operation.finishSuccess(undefined), true);
    assert.equal(operation.state, 'failed');
  }],
  ['RES-04 cleanup failures are reported without exposing messages', async () => {
    const alerts = [];
    const sink = { resourceLeak(id, trace, active, report) {
      alerts.push({ id, trace, active, report });
      throw new Error('sink failure');
    } };
    const operation = new ManagedOperation('leak', 'trace', null, sink);
    operation.resources.register('network', { async close() { throw new TypeError('secret'); } });
    operation.resources.register('timer', { async close() {} });
    operation.start();
    assert.equal(await operation.finishSuccess(undefined), true);
    assert.equal(operation.state, 'failed');
    assert.equal(alerts.length, 1);
    assert.equal(alerts[0].active, 1);
    assert.deepEqual(alerts[0].report.failureDetails, [{ leaseId: 1, kind: 'network', errorName: 'TypeError' }]);
    assert.equal(JSON.stringify(alerts).includes('secret'), false);
  }],
  ['RES-06 delayed closure notification waits for all resources', async () => {
    const registry = new ManagedResourceRegistry();
    const one = registry.register('network', { async close() { throw new Error('pending'); } });
    const two = registry.register('network', { async close() { throw new Error('pending'); } });
    await registry.closeAll();
    let notifications = 0;
    registry.onActiveCountAtMost(0, () => { notifications++; });
    registry.confirmClosed(one);
    assert.equal(notifications, 0);
    registry.confirmClosed(two);
    assert.equal(notifications, 1);
    assert.equal(registry.confirmClosed(two), false);
  }],
  ['RES-08 confirmed resource is not closed twice', async () => {
    const registry = new ManagedResourceRegistry();
    let laterLease;
    let laterCloseCalls = 0;
    registry.register('stream', { async close() { registry.confirmClosed(laterLease); } });
    laterLease = registry.register('network', { async close() { laterCloseCalls++; throw new Error('already closed'); } });
    const report = await registry.closeAll();
    assert.equal(report.failures, 0);
    assert.equal(laterCloseCalls, 0);
    assert.equal(registry.activeCount(), 0);
    assert.doesNotThrow(() => registry.onActiveCountAtMost(0, () => { throw new Error('observer'); }));
  }],
  ['RES-07 nested late closure updates parent listeners', async () => {
    const parent = new ManagedResourceRegistry();
    const child = parent.createChild('child');
    const grandchild = child.createChild('grandchild');
    const lease = grandchild.register('network', { async close() { throw new Error('pending'); } });
    const report = await parent.closeAll();
    assert.equal(report.failures, 1);
    let notifications = 0;
    parent.onActiveCountAtMost(0, () => { notifications++; });
    grandchild.confirmClosed(lease);
    assert.equal(parent.activeCount(), 0);
    assert.equal(notifications, 1);
  }],
  ['RES-03 child registries close first and propagate nested leaks', async () => {
    const registry = new ManagedResourceRegistry();
    const closed = [];
    registry.register('network', { async close() { closed.push('parent network'); } });
    const child = registry.createChild('child-owner');
    child.register('timer', { async close() { closed.push('child timer'); } });
    child.createChild('grandchild-owner').register('stream', { async close() { closed.push('grandchild stream'); } });
    assert.equal(registry.activeCount(), 5);
    assert.equal((await registry.closeAll()).failures, 0);
    assert.deepEqual(closed, ['grandchild stream', 'child timer', 'parent network']);
    assert.equal(registry.activeCount(), 0);
    assert.throws(() => registry.createChild('late'));

    const leaking = new ManagedResourceRegistry();
    const failedChild = leaking.createChild('child');
    failedChild.register('network', { async close() { throw new TypeError('secret'); } });
    failedChild.createChild('grandchild').register('stream', { async close() { throw new Error('secret'); } });
    let parentClosed = false;
    leaking.register('timer', { async close() { parentClosed = true; } });
    const report = await leaking.closeAll();
    assert.equal(report.failures, 2);
    assert.deepEqual(report.failureDetails, [
      { leaseId: 1, kind: 'stream', errorName: 'Error', registryPath: '1/2' },
      { leaseId: 1, kind: 'network', errorName: 'TypeError', registryPath: '1' }
    ]);
    assert.equal(JSON.stringify(report).includes('secret'), false);
    assert.equal(parentClosed, true);
    assert.equal(leaking.activeCount(), 4);
  }],
  ['RACE-02 cancel before start and timeout are terminal', async () => {
    const operation = new ManagedOperation('operation-3', 'trace-3');
    let notifications = 0;
    operation.onCancel(() => { notifications++; });
    assert.equal(await operation.abort('timeout'), true);
    assert.equal(operation.start(), false);
    assert.equal(await operation.finishSuccess(undefined), false);
    assert.equal(operation.state, 'timed_out');
    assert.equal(notifications, 1);
  }],
  ['RACE-06 injected deadline cancels work and cleans its timer', async () => {
    let now = 100;
    const scheduled = [];
    const clock = { monotonicNow: () => now };
    const scheduler = { schedule(delay, callback) {
      const task = { delay, callback, cancelled: false, cancel() { this.cancelled = true; } };
      scheduled.push(task);
      return task;
    } };
    const operation = new ManagedOperation('deadline', 'trace', { clock, scheduler, deadlineMs: 50 });
    assert.equal(operation.deadlineAt, 150);
    now = 110;
    assert.equal(operation.start(), true);
    assert.equal(scheduled[0].delay, 40);
    const child = operation.createChild('deadline-child');
    assert.equal(child.deadlineAt, 150);
    assert.equal(child.start(), true);
    now = 150;
    scheduled[0].callback();
    await operation.close();
    assert.equal(operation.state, 'closed');
    await assert.rejects(operation.result, /timeout/);
    assert.equal(child.state, 'closed');
    assert.equal(operation.resources.activeCount(), 0);
    assert.equal(scheduled[0].cancelled, true);
    assert.equal(scheduled[1].cancelled, true);

    const expired = new ManagedOperation('expired', 'trace', { clock, scheduler, deadlineMs: 10 });
    now = 160;
    assert.equal(expired.start(), false);
    await expired.close();
    assert.equal(expired.state, 'closed');
    await assert.rejects(expired.result, /timeout/);
    assert.equal(scheduled.length, 2);
  }],
  ['RACE-13 invalid deadline inputs cannot create an unbounded operation', async () => {
    const scheduler = { schedule() { throw new Error('must not schedule'); } };
    const clock = { monotonicNow: () => 1 };
    for (const absoluteDeadlineAt of [NaN, Infinity, -Infinity]) {
      assert.throws(() => new ManagedOperation('invalid', 'trace',
        { clock, scheduler, deadlineMs: 10, absoluteDeadlineAt }), /deadline/);
    }
    assert.throws(() => new ManagedOperation('invalid-clock', 'trace',
      { clock: { monotonicNow: () => NaN }, scheduler, deadlineMs: 10 }), /clock/);
    assert.throws(() => new ManagedOperation('overflow', 'trace',
      { clock: { monotonicNow: () => Number.MAX_VALUE }, scheduler, deadlineMs: Number.MAX_VALUE }), /deadline/);
  }],
  ['RACE-07 late scheduler cannot permit success beyond deadline', async () => {
    let now = 0;
    const tasks = [];
    const clock = { monotonicNow: () => now++ };
    const scheduler = { schedule(delay, callback) {
      const task = { delay, callback, cancel() {} };
      tasks.push(task);
      return task;
    } };
    const parent = new ManagedOperation('late-parent', 'trace', { clock, scheduler, deadlineMs: 20 });
    assert.equal(parent.start(), true);
    const child = parent.createChild('late-child');
    assert.equal(child.deadlineAt, parent.deadlineAt);
    now = parent.deadlineAt;
    assert.equal(await parent.finishSuccess(undefined), false);
    assert.equal(parent.state, 'timed_out');
    assert.equal(child.state, 'closed');
    tasks[0].callback();
    assert.equal(parent.state, 'timed_out');

    let cancelled = false;
    const immediate = new ManagedOperation('immediate', 'trace', { clock: { monotonicNow: () => 0 },
      deadlineMs: 1, scheduler: { schedule(_delay, callback) {
        callback();
        return { cancel() { cancelled = true; } };
      } } });
    assert.equal(immediate.start(), false);
    await immediate.close();
    assert.equal(immediate.state, 'closed');
    await assert.rejects(immediate.result, /timeout/);
    assert.equal(cancelled, true);
  }],
  ['RACE-03 parent cancellation waits for child cleanup', async () => {
    const parent = new ManagedOperation('parent', 'trace');
    parent.start();
    const child = parent.createChild('child');
    child.start();
    let release;
    const wait = new Promise(resolve => { release = resolve; });
    let closed = false;
    child.resources.register('network', { async close() { await wait; closed = true; } });
    const cancellation = parent.abort();
    await Promise.resolve();
    assert.equal(closed, false);
    release();
    assert.equal(await cancellation, true);
    assert.equal(child.state, 'closed');
    assert.equal(parent.resources.activeCount(), 0);
    assert.equal(child.resources.activeCount(), 0);
    assert.equal(closed, true);
  }],
  ['RACE-04 parent waits for an already finishing child', async () => {
    const parent = new ManagedOperation('parent-2', 'trace');
    parent.start();
    const child = parent.createChild('child-2');
    child.start();
    let release;
    const wait = new Promise(resolve => { release = resolve; });
    child.resources.register('stream', { async close() { await wait; } });
    const finish = child.finishSuccess(undefined);
    const cancellation = parent.abort();
    release();
    assert.equal(await finish, true);
    assert.equal(await cancellation, true);
    assert.equal(child.state, 'closed');
    assert.equal(parent.resources.activeCount(), 0);
  }],
  ['RACE-05 event gate rejects duplicates and late callbacks', async () => {
    const operation = new ManagedOperation('gate-op', 'gate-trace');
    operation.start();
    const gate = new ManagedEventGate(operation, { nowMs: () => 42 }, 2);
    const first = gate.emit({ kind: 'progress', completed: 3 });
    assert.equal(first.seq, 1);
    assert.equal(first.at, 42);
    assert.deepEqual(first.payload, { kind: 'progress', completed: 3 });
    assert.equal(gate.accept(first), false);
    assert.equal(gate.accept({ ...first, eventId: 'old-generation', generation: 1, seq: 2 }), false);
    assert.equal(gate.accept({ ...first, eventId: 'nan', seq: NaN }), false);
    assert.equal(gate.accept({ ...first, eventId: 'fraction', seq: 1.5 }), false);
    assert.equal(gate.accept({ ...first, eventId: 'overflow', seq: Number.MAX_SAFE_INTEGER + 1 }), false);
    assert.equal(gate.accept({ ...first, eventId: 'bad-time', seq: 2, at: Infinity }), false);
    assert.equal(gate.accept({ ...first, eventId: 'bad-version', seq: 2, payloadVersion: 0 }), false);
    assert.equal(gate.accept({ ...first, eventId: 'bad-payload', seq: 2, payload: { kind: '' } }), false);
    assert.equal(gate.accept({ ...first, eventId: 'second', seq: 2 }), true);
    let release;
    const wait = new Promise(resolve => { release = resolve; });
    operation.resources.register('network', { async close() { await wait; } });
    const cancellation = operation.abort();
    assert.equal(gate.emit({ kind: 'late' }), null);
    assert.equal(gate.accept({ ...first, eventId: 'late', seq: 3 }), false);
    release();
    await cancellation;
    assert.equal(gate.emit({ kind: 'after-terminal' }), null);
  }],
  ['RACE-12 generated event IDs skip IDs already accepted from external events', async () => {
    const operation = new ManagedOperation('collision-op', 'trace');
    operation.start();
    const gate = new ManagedEventGate(operation, { nowMs: () => 42 }, 1);
    assert.equal(gate.accept({ eventId: 'collision-op:1:2', operationId: 'collision-op', traceId: 'trace',
      generation: 1, seq: 1, at: 42, payloadVersion: 1, payload: { kind: 'progress' } }), true);
    const emitted = gate.emit({ kind: 'progress' });
    assert.equal(emitted.seq, 3);
    assert.equal(emitted.eventId, 'collision-op:1:3');
    assert.equal(gate.emit({ kind: 'progress' }).seq, 4);
    await operation.abort();
  }],
  ['HOME-CHAT-01 validates input and sends context via port', async () => {
    let calls = 0;
    let received;
    const planner = { async completeMessages(messages) { calls++; received = messages; return '<think>hidden</think>  reply  '; } };
    const useCase = new HomeComfortChatUseCase(planner);
    const concern = { title: 'test concern', summary: 'summary', category: 'life', evidence: [] };
    await assert.rejects(useCase.send(concern, [], [], '2026-01-01'), /请先输入想聊的内容/);
    assert.equal(calls, 0);
    const result = await useCase.send(concern, [{ role: 'user', content: 'hello' }], [], '2026-01-01');
    assert.equal(result.reply, 'reply');
    assert.equal(result.contextMessageCount, 2);
    assert.deepEqual(received[1], { role: 'user', content: 'hello' });
    assert.match(received[0].content, /test concern/);
    assert.equal(calls, 1);
  }],
  ['HOME-CHAT-02 propagates planner failure', async () => {
    const useCase = new HomeComfortChatUseCase({ async completeMessages() { throw new Error('planner failed'); } });
    const concern = { title: 'test', summary: 'summary', category: 'life', evidence: [] };
    await assert.rejects(useCase.send(concern, [{ role: 'user', content: 'hello' }], [], '2026-01-01'), /planner failed/);
  }],
  ['CHAT-SUMMARY-01 formats context and avoids empty requests', async () => {
    let requests = 0;
    let prompt = '';
    const useCase = new ChatContextSummaryUseCase({ async summarize(_system, user) { requests++; prompt = user; return ' summary '; } });
    assert.equal(await useCase.summarize('', []), '');
    assert.equal(requests, 0);
    assert.equal(await useCase.summarize(' old ', [{ role: 'user', content: 'hello\n world' }]), 'summary');
    assert.match(prompt, /已有摘要】\nold/);
    assert.match(prompt, /\[用户\] hello world/);
    assert.equal(requests, 1);
  }],
  ['CHAT-SUMMARY-02 propagates model failures', async () => {
    const useCase = new ChatContextSummaryUseCase({ async summarize() { throw new Error('model failure'); } });
    await assert.rejects(useCase.summarize('old', []), /model failure/);
  }],
  ['PLANNER-01 diagnostic uses injectable model and propagates failure', async () => {
    let prompt = '';
    const useCase = new PlannerConnectionTestUseCase({ async completePrompt(value) { prompt = value; return 'ok'; } });
    assert.equal(await useCase.test(), 'ok');
    assert.equal(prompt, '请只回复 ok');
    const failing = new PlannerConnectionTestUseCase({ async completePrompt() { throw new Error('offline'); } });
    await assert.rejects(failing.test(), /offline/);
  }],
  ['CHAT-RUN-01 cancellation is idempotent and next run can start', async () => {
    const state = new MainChatRunStateService();
    assert.equal(state.begin(), true);
    assert.equal(state.begin(), false);
    assert.equal(state.requestCancel(), true);
    assert.equal(state.requestCancel(), false);
    await state.finish();
    assert.equal(state.cancelRequested, false);
    assert.equal(state.begin(), true);
    await state.finish();
  }],
  ['MODEL-01 scripted streaming matches non-streaming result', async () => {
    const steps = [{ content: 'hello world', toolCalls: [scriptedToolCall('call-1', 'lookup', '{}')] }];
    const direct = new ScriptedModelPort(steps);
    const streamed = new ScriptedModelPort(steps, { streamChunkSize: 3 });
    let content = '';
    const first = await direct.chatCompletion({});
    const second = await streamed.chatCompletionStream({}, { onContentDelta(delta) { content += delta; } });
    assert.deepEqual(second, first);
    assert.equal(content, first.content);
    assert.equal(second.finishReason, 'tool_calls');
  }],
  ['MODEL-02 scripted cancellation rejects pending requests', async () => {
    const model = new ScriptedModelPort([], { hangOnStep: 0 });
    const pending = model.chatCompletion({});
    model.cancelActiveRequests();
    await assert.rejects(pending, /cancelled/);
    assert.equal(model.wasCancelRequested(), true);
  }],
  ['HTTP-01 cancel notifies and destroys a request exactly once', async () => {
    const request = AppRequests.createHttp();
    let notifications = 0;
    AppRequests.onHttpCancel(request, () => { notifications++; AppRequests.destroyHttp(request); });
    AppRequests.cancelHttp(request);
    AppRequests.cancelHttp(request);
    assert.equal(notifications, 1);
    assert.equal(request.destroyCount, 1);
  }],
  ['HTTP-02 failing cancellation still destroys request', async () => {
    const request = AppRequests.createHttp();
    AppRequests.onHttpCancel(request, () => { throw new Error('cancel callback failed'); });
    AppRequests.cancelHttp(request);
    assert.equal(request.destroyCount, 1);
  }],
  ['HTTP-03 operation cancellation isolates concurrent request groups', async () => {
    const groups = new RequestGroupRegistry();
    const chat = AppRequests.createHttp();
    const home = AppRequests.createHttp();
    let chatCancelled = 0;
    let homeCancelled = 0;
    AppRequests.onHttpCancel(chat, () => { chatCancelled++; });
    AppRequests.onHttpCancel(home, () => { homeCancelled++; });
    groups.register(chat, 'chat-run');
    groups.register(home, 'home-run');
    for (const request of groups.takeOperation('chat-run')) AppRequests.cancelHttp(request);
    assert.equal(chatCancelled, 1);
    assert.equal(homeCancelled, 0);
    assert.deepEqual(groups.takeOperation('chat-run'), []);
    assert.equal(groups.finishOperation('chat-run'), false);
    groups.unregister(chat);
    assert.equal(groups.finishOperation('chat-run'), true);
    for (const request of groups.takeAll()) AppRequests.cancelHttp(request);
    assert.equal(homeCancelled, 1);
    assert.equal(groups.finishOperation('home-run'), false);
    groups.unregister(home);
    assert.equal(groups.finishOperation('home-run'), true);
  }],
  ['HTTP-04 cancelled operation rejects late request registration', async () => {
    const groups = new RequestGroupRegistry();
    assert.deepEqual(groups.takeOperation('cancelled'), []);
    assert.equal(groups.register('late', 'cancelled'), false);
    assert.equal(groups.register('other', 'active'), true);
    assert.equal(groups.finishOperation('active'), false);
    assert.equal(groups.finishOperation('cancelled'), true);
    assert.equal(groups.register('new', 'cancelled'), true);
    assert.deepEqual(groups.takeAll(), ['other', 'new']);
  }],
  ['HTTP-05 cancellation settles a pending non-stream request before late success', async () => {
    const request = AppRequests.createHttp();
    let complete;
    request.request = () => new Promise(resolve => { complete = resolve; });
    const pending = AppRequests.requestCancellable(request, 'https://example.invalid', {});
    AppRequests.cancelHttp(request);
    await assert.rejects(pending, /请求已取消/);
    complete({ responseCode: 200, result: 'late' });
    await Promise.resolve();
    assert.equal(request.destroyCount, 1);
  }],
  ['MODEL-03 scoped cancellation leaves another request pending', async () => {
    const model = new ScriptedModelPort([], { hangOnStep: 0 });
    const first = model.chatCompletion({ operationId: 'first' });
    const second = model.chatCompletion({ operationId: 'second' });
    let secondSettled = false;
    const observedSecond = second.catch(error => { secondSettled = true; throw error; });
    model.cancelOperation('first');
    await assert.rejects(first, /cancelled/);
    await Promise.resolve();
    assert.equal(secondSettled, false);
    await assert.rejects(model.chatCompletion({ operationId: 'first' }), /cancelled/);
    model.cancelOperation('second');
    await assert.rejects(observedSecond, /cancelled/);
  }],
  ['CHAT-RUN-02 preparation failure releases the run lock', async () => {
    const state = new MainChatRunStateService();
    await assert.rejects(state.run(async () => { throw new Error('preparation failed'); }), /preparation failed/);
    assert.equal(state.isRunning, false);
    assert.equal(await state.run(async () => {}), true);
    assert.equal(state.isRunning, false);
  }],
  ['CHAT-RUN-03 concurrent run is rejected until the active run finishes', async () => {
    const state = new MainChatRunStateService();
    let release;
    const wait = new Promise(resolve => { release = resolve; });
    const first = state.run(async () => { await wait; });
    let ran = false;
    assert.equal(await state.run(async () => { ran = true; }), false);
    assert.equal(ran, false);
    release();
    assert.equal(await first, true);
  }],
  ['CHAT-RUN-04 late events cannot cross cancellation or a later run', async () => {
    const state = new MainChatRunStateService();
    assert.equal(state.begin(), true);
    const first = state.generation;
    assert.equal(state.acceptsEvents(first), true);
    state.requestCancel();
    assert.equal(state.acceptsEvents(first), false);
    await state.finish();
    assert.equal(state.begin(), true);
    const second = state.generation;
    assert.notEqual(second, first);
    assert.equal(state.acceptsEvents(first), false);
    assert.equal(state.acceptsEvents(second), true);
    await state.finish();
    assert.equal(state.acceptsEvents(second), false);
  }],
  ['CHAT-RUN-05 cancelled preparation cannot commit results', async () => {
    const state = new MainChatRunStateService();
    state.begin();
    const generation = state.generation;
    let release;
    const pending = new Promise(resolve => { release = resolve; });
    let committed = false;
    const prepare = (async () => { await pending; state.requireActive(generation); committed = true; })();
    state.requestCancel();
    release();
    await assert.rejects(prepare, /已取消/);
    assert.equal(committed, false);
    await state.finish();
  }],
  ['CHAT-STREAM-04 closed stream ignores late content and tool events', async () => {
    const first = new MainChatStreamViewModel(false);
    const second = new MainChatStreamViewModel(false);
    first.apply('message_update', 'first');
    first.apply('tool_end', 'ok', 'tool', '{}');
    first.close();
    first.apply('message_update', 'late');
    first.apply('tool_end', 'late', 'other', '{}');
    second.apply('message_update', 'second');
    assert.equal(first.snapshot().content, 'first');
    assert.equal(first.snapshot().toolTraceLines.length, 1);
    assert.equal(second.snapshot().content, 'second');
    assert.deepEqual(second.snapshot().toolTraceLines, []);
  }],
  ['AGENT-ROUTE-01 consumes only matching requests and maps domain targets', () => {
    let pending = '行程#2';
    const vm = new AgentRouteViewModel({ consumeIfMatches(request) {
      if (!request || request !== pending) return false;
      pending = ''; return true;
    } });
    assert.equal(vm.consume('health#1'), '');
    assert.equal(pending, '行程#2');
    assert.equal(vm.consume('行程#2'), 'travel');
    assert.equal(vm.consume('行程#2'), '');
    pending = ' HEALTH#3 ';
    assert.equal(vm.consume(' HEALTH#3 '), 'health');
  }],
  ['PAGE-WINDOW-01 deduplicates updates and reapplies after invalidation', () => {
    const calls = [];
    const vm = new PageWindowViewModel({ apply: (background, navigation) => calls.push([background, navigation]) });
    vm.update('#111111', '#222222');
    vm.update('#111111', '#222222');
    vm.invalidate();
    vm.restore();
    vm.update('#111111', '#222222');
    assert.deepEqual(calls, [['#111111', '#222222'], ['#FFFFFF', '#FFFFFF'], ['#111111', '#222222']]);
  }],
  ['SYNC-REMINDER-02 owns display and suppression selection', () => {
    const vm = new SyncReminderViewModel({ isReady: () => true, hasActiveBatch: () => false,
      nowMs: () => 42, nowIso: () => 'first', shouldRemind: () => true });
    assert.deepEqual(vm.viewSnapshot(), { visible: false, dontRemindAgain: false });
    vm.evaluate({ collectionRequest: '', suppressed: false, refreshing: false, onboarding: false, firstOpenedAt: '' });
    assert.deepEqual(vm.viewSnapshot(), { visible: true, dontRemindAgain: false });
    const selected = vm.toggleSuppression();
    assert.deepEqual(selected, { visible: true, dontRemindAgain: true });
    selected.visible = false;
    assert.equal(vm.viewSnapshot().visible, true);
    assert.deepEqual(vm.dismiss(), { visible: false, dontRemindAgain: true });
  }],
  ['SYNC-REMINDER-01 respects blockers, records first open and shows only once', () => {
    let batch = false, ready = true, fail = false, checks = 0;
    const vm = new SyncReminderViewModel({ isReady: () => ready, hasActiveBatch: () => batch,
      nowMs: () => 42, nowIso: () => 'first', shouldRemind(now, first) {
        checks++; assert.equal(now, 42); assert.equal(first, 'first');
        if (fail) throw new Error('read failed');
        return true;
      } });
    const input = { collectionRequest: '', suppressed: false, refreshing: false, onboarding: false, firstOpenedAt: '' };
    batch = true;
    assert.equal(vm.evaluate(input).show, false);
    batch = false; ready = false;
    assert.equal(vm.evaluate(input).show, false);
    ready = true; fail = true;
    const failed = vm.evaluate(input);
    assert.equal(failed.firstOpenedAt, 'first');
    assert.equal(failed.error.message, 'read failed');
    fail = false;
    assert.equal(vm.evaluate({ ...input, firstOpenedAt: failed.firstOpenedAt }).show, true);
    assert.equal(vm.evaluate(input).show, false);
    assert.equal(checks, 2);
  }],
  ['SYNC-SETTING-01 publishes persisted state only after a successful write', () => {
    const calls = [];
    let fail = false;
    const vm = new StartupSyncSettingViewModel({ readEnabled: dir => { calls.push(['read', dir]); return true; },
      writeEnabled: (dir, value) => { calls.push(['write', dir, value]); if (fail) throw new Error('write failed'); },
      publishEnabled: value => calls.push(['publish', value]) });
    vm.refresh('/files');
    vm.disable('/files');
    assert.deepEqual(calls, [['read', '/files'], ['publish', true], ['write', '/files', false], ['publish', false]]);
    fail = true;
    assert.throws(() => vm.disable('/files'), /write failed/);
    assert.deepEqual(calls.at(-1), ['write', '/files', false]);
  }],
  ['SHARE-SAVE-01 consumes only the current request and stops after disposal', () => {
    let pending = 'new';
    const scheduler = { schedule() { return { cancel() {} }; } };
    const route = { readPending: () => '', open: async () => {}, consumeSaveRequest(token) {
      if (!token || token !== pending) return false;
      pending = '';
      return true;
    } };
    const coordinator = new ShareImageNavigationCoordinator(scheduler, route);
    assert.equal(coordinator.consumeSaveRequest('old'), false);
    assert.equal(pending, 'new');
    assert.equal(coordinator.consumeSaveRequest('new'), true);
    assert.equal(coordinator.consumeSaveRequest('new'), false);
    pending = 'later';
    coordinator.dispose();
    assert.equal(coordinator.consumeSaveRequest('later'), false);
    assert.equal(pending, 'later');
  }],
  ['SESSION-BUSY-01 all active chat operations prevent session mutations', () => {
    assert.equal(chatSessionMutationIsBusy(false, false, false), false);
    assert.equal(chatSessionMutationIsBusy(true, false, false), true);
    assert.equal(chatSessionMutationIsBusy(false, true, false), true);
    assert.equal(chatSessionMutationIsBusy(false, false, true), true);
  }],
  ['CLOUD-LOG-01 debug gating, projection and storage use the injected port', () => {
    let enabled = false;
    const published = [], logged = [];
    const vm = new CloudLogViewModel({ isEnabled: () => enabled, timestamp: () => '12:00',
      publish: value => published.push(value), log: value => logged.push(value) });
    assert.equal(vm.append('old', 'hidden', false), null);
    assert.deepEqual(published, []);
    assert.deepEqual(logged, []);
    enabled = true;
    const result = vm.append('old', 'model response {"action":"tap"}', false);
    assert.equal(result.output, 'old\n[12:00] model response {"action":"tap"}');
    assert.equal(result.trace, '动作：tap');
    assert.deepEqual(published, [result.output]);
    assert.deepEqual(logged, ['model response {"action":"tap"}']);
    assert.equal(vm.append(result.output, 'fresh', true).output, '[12:00] fresh');
  }],
  ['VOICE-FALLBACK-01 cancelled timer cannot displace the next turn', async () => {
    const tasks = [];
    const scheduler = { schedule(delay, callback) {
      const task = { delay, callback, cancelled: false, cancel() { this.cancelled = true; } };
      tasks.push(task);
      return task;
    } };
    const service = new VoiceFallbackTest(scheduler);
    service.current = { turnId: 'old', status: 'transcribing', finalTranscript: '', partialTranscript: '' };
    service.scheduleVoiceInputStopFallback('old');
    service.current = { turnId: 'new', status: 'transcribing', finalTranscript: '', partialTranscript: '' };
    service.scheduleVoiceInputStopFallback('new');
    assert.equal(tasks[0].cancelled, true);
    tasks[0].callback();
    service.clearVoiceInputStopFallbackTimer();
    assert.equal(tasks[1].cancelled, true);
    tasks[1].callback();
    assert.equal(service.finished, 0);
  }],
  ['CHAT-STREAM-06 reentrant newer update is not overwritten by older publication', () => {
    const writes = [];
    let service, reentered = false;
    globalThis.__streamTestTimers = { schedule: () => 1, clear() {} };
    try {
      service = new MainChatStreamPersistenceService((_session, _message, content) => writes.push(content), () => {
        if (!reentered) { reentered = true; service.schedule('s', 'm', 'new', []); }
      }, { nowMs: () => 1000 }, streamTestScheduler);
      service.schedule('s', 'm', 'old', []);
      service.dispose();
      assert.deepEqual(writes, ['new']);
    } finally { delete globalThis.__streamTestTimers; }
  }],
  ['CHAT-STREAM-05 reset during display publication prevents stale persistence', () => {
    const writes = [];
    let service, reset = false;
    globalThis.__streamTestTimers = { schedule: () => 1, clear() {} };
    try {
      service = new MainChatStreamPersistenceService((_session, _message, content) => writes.push(content), () => {
        if (!reset) { reset = true; service.reset(); }
      }, streamTestClock, streamTestScheduler);
      service.schedule('old', 'message', 'stale', []);
      service.dispose();
      assert.deepEqual(writes, []);
    } finally { delete globalThis.__streamTestTimers; }
  }],
  ['CHAT-STREAM-01 stale timers cannot flush or displace a new run', async () => {
    let nextId = 0;
    const timers = new Map();
    globalThis.__streamTestTimers = {
      schedule(fn, delay) { const id = ++nextId; timers.set(id, { fn, delay, cleared: false }); return id; },
      clear(id) { const timer = timers.get(id); if (timer) timer.cleared = true; }
    };
    try {
      const flushed = [];
      const service = new MainChatStreamPersistenceService((session, message, content) => {
        flushed.push({ session, message, content });
      }, () => {}, streamTestClock, streamTestScheduler);
      service.schedule('old', 'old-message', 'a', []);
      service.schedule('old', 'old-message', 'ab', []);
      const oldDisplay = timers.get(1).fn;
      const oldFlush = timers.get(2).fn;
      service.reset();
      service.schedule('new', 'new-message', 'x', []);
      service.schedule('new', 'new-message', 'xy', []);
      const newDisplay = timers.get(3);
      const newFlush = timers.get(4);
      assert.ok(newDisplay && newFlush);
      const before = flushed.length;
      oldDisplay();
      oldFlush();
      assert.equal(flushed.length, before);
      service.schedule('new', 'new-message', 'xyz', []);
      assert.equal(timers.size, 4);
      newFlush.fn();
      assert.deepEqual(flushed.at(-1), { session: 'new', message: 'new-message', content: 'xyz' });
      service.reset();
    } finally {
      delete globalThis.__streamTestTimers;
    }
  }],
  ['CHAT-STREAM-07 dispose rejects reentrant updates from final persistence', () => {
    let nextId = 0, service, displays = 0;
    const writes = [];
    globalThis.__streamTestTimers = { schedule() { return ++nextId; }, clear() {} };
    try {
      service = new MainChatStreamPersistenceService((_session, _message, content) => {
        writes.push(content);
        if (content === 'ab') service.schedule('s', 'm', 'late', []);
      }, () => { displays++; }, { nowMs: () => 1000 }, streamTestScheduler);
      service.schedule('s', 'm', 'a', []);
      service.schedule('s', 'm', 'ab', []);
      const before = displays;
      service.dispose();
      assert.deepEqual(writes, ['a', 'ab']);
      assert.equal(displays, before);
    } finally { delete globalThis.__streamTestTimers; }
  }],
  ['CHAT-STREAM-02 dispose flushes pending content and ignores late callbacks', async () => {
    let nextId = 0;
    const timers = new Map();
    globalThis.__streamTestTimers = {
      schedule(fn) { const id = ++nextId; timers.set(id, fn); return id; }, clear() {}
    };
    try {
      const flushed = [];
      const displayed = [];
      const service = new MainChatStreamPersistenceService((session, message, content) => {
        flushed.push(content);
      }, snapshot => displayed.push(snapshot), streamTestClock, streamTestScheduler);
      service.schedule('session', 'message', 'a', []);
      service.schedule('session', 'message', 'ab', []);
      service.dispose();
      assert.deepEqual(flushed, ['a', 'ab']);
      const displayCount = displayed.length;
      for (const callback of timers.values()) callback();
      service.schedule('session', 'message', 'late', []);
      service.finish('session', 'message', 'late', []);
      service.dispose();
      assert.deepEqual(flushed, ['a', 'ab']);
      assert.equal(displayed.length, displayCount);
    } finally {
      delete globalThis.__streamTestTimers;
    }
  }],
  ['CHAT-STREAM-03 cleanup survives a failing final persistence callback', async () => {
    let nextId = 0;
    const timers = new Map();
    globalThis.__streamTestTimers = {
      schedule(fn) { const id = ++nextId; timers.set(id, fn); return id; }, clear() {}
    };
    try {
      let writes = 0;
      let displays = 0;
      const service = new MainChatStreamPersistenceService(() => {
        if (++writes === 2) throw new Error('write failed');
      }, () => { displays++; }, streamTestClock, streamTestScheduler);
      service.schedule('session', 'message', 'a', []);
      service.schedule('session', 'message', 'ab', []);
      assert.throws(() => service.dispose(), /write failed/);
      const displayCount = displays;
      for (const callback of timers.values()) callback();
      service.schedule('session', 'message', 'late', []);
      service.dispose();
      assert.equal(writes, 2);
      assert.equal(displays, displayCount);
    } finally {
      delete globalThis.__streamTestTimers;
    }
  }],
  ['CHAT-CONTEXT-03 summary fallback respects cancellation', async () => {
    let cancelled = false, warnings = 0, fail = false, calls = 0;
    const model = { async summarize() { calls++; if (fail) throw new Error('offline'); return 'summary'; } };
    const fallback = new ChatContextSummaryFallbackUseCase(model, () => cancelled, () => { warnings++; });
    const messages = [createChatMessage('id', 'user', CHAT_MESSAGE_KIND_CHAT, 'hello', 1)];
    assert.equal(await fallback.summarize('', messages), 'summary');
    fail = true;
    assert.match(await fallback.summarize('', messages), /hello/);
    assert.equal(warnings, 1);
    cancelled = true;
    await assert.rejects(fallback.summarize('', messages), /cancelled/);
    assert.equal(calls, 2);
    assert.equal(warnings, 1);
    cancelled = false;
    let complete;
    const waiting = new ChatContextSummaryFallbackUseCase({ summarize: () => new Promise(resolve => { complete = resolve; }) },
      () => cancelled, () => { warnings++; });
    const pending = waiting.summarize('', messages);
    cancelled = true;
    complete('late');
    await assert.rejects(pending, /cancelled/);
    assert.equal(warnings, 1);
  }],
  ['CHAT-CONTEXT-02 invalid numeric budgets use defaults', async () => {
    const settings = normalizeChatContextBudgetSettings({ maxContextTokens: NaN, thresholdPercent: Infinity,
      keepRecentTurns: NaN, reservedOutputTokens: -Infinity });
    assert.deepEqual(settings, { maxContextTokens: 256000, thresholdPercent: 85,
      keepRecentTurns: 8, reservedOutputTokens: 32768 });
    assert.equal(normalizeChatContextBudgetSettings({ reservedOutputTokens: 0 }).reservedOutputTokens, 0);
    assert.equal(normalizeChatContextBudgetSettings({ maxContextTokens: 0.5 }).maxContextTokens, 1);
  }],
  ['CHAT-CONTEXT-01 oversized local summary preserves uncovered history', async () => {
    const history = [];
    for (let i = 0; i < 4; i++) {
      history.push(createChatMessage('user-' + i, 'user', CHAT_MESSAGE_KIND_CHAT, 'u'.repeat(3000), i * 2));
      history.push(createChatMessage('assistant-' + i, 'assistant', CHAT_MESSAGE_KIND_CHAT, 'a'.repeat(3000), i * 2 + 1));
    }
    const current = createChatMessage('current', 'user', CHAT_MESSAGE_KIND_CHAT, 'question', 10);
    const summarized = [];
    const composer = new ChatContextComposer({ settings: { maxContextTokens: 1000, thresholdPercent: 50,
      keepRecentTurns: 3, reservedOutputTokens: 0 }, systemMessage: { role: 'system', content: 'system' },
      async summarize(_previous, messages) { summarized.push(messages.map(message => message.id)); return 'summary'; } });
    const result = await composer.compose({ messages: [...history, current] }, current);
    assert.equal(summarized.length, 1);
    assert.deepEqual(summarized[0], history.slice(0, 2).map(message => message.id));
    assert.equal(result.summaryUntilMessageId, 'assistant-0');
    assert.equal(result.retainedRounds, 3);
    assert.equal(result.overBudgetAfterCompression, true);
    assert.ok(result.messages.some(message => message.content === history[7].content));
    assert.equal(result.currentRequestAtTail, true);
  }],
  ['CHAT-DOMAIN-01 message normalization preserves reasoning and attachments', async () => {
    const message = createChatMessage('id', 'assistant', CHAT_MESSAGE_KIND_CHAT,
      '<think>reason</think>answer', 10, [], ' image ', ['image', 'second']);
    assert.equal(message.content, 'answer');
    assert.equal(message.thinkingContent, 'reason');
    assert.deepEqual(message.imagePaths, ['image', 'second']);
  }],
  ['CHAT-CONTEXT-TRANSCRIPT-01 a turn that used a tool is replayed as call, result, then the answer', async () => {
    // 真机故障的形状：助手消息的正文是“任务已完成”的叙述，工具调用只留在 trace 里。
    const history = [
      createChatMessage('u1', 'user', CHAT_MESSAGE_KIND_CHAT, '购买华为Mate 80 Pro', 1),
      createChatMessage('a1', 'assistant', CHAT_MESSAGE_KIND_CHAT,
        '<think>任务执行成功了。</think> **淘宝购买任务已完成**', 2,
        [buildChatToolTraceLine('run_mobile_gui_task', '{"task":"在淘宝搜索华为Mate 80 Pro，不下单"}', '{"ok":true,"actions":["打开淘宝"]}')]),
      createChatMessage('u2', 'user', CHAT_MESSAGE_KIND_CHAT, '购买华为Mate 80 Pro', 3)
    ];
    const context = buildCloudContextMessages(history);
    assert.deepEqual(context.map(message => message.role), ['user', 'assistant', 'tool', 'assistant', 'user']);
    assert.equal(context[1].content, '');
    assert.equal(context[1].tool_calls.length, 1);
    assert.equal(context[1].tool_calls[0].type, 'function');
    assert.equal(context[1].tool_calls[0].function.name, 'run_mobile_gui_task');
    assert.equal(context[1].tool_calls[0].function.arguments, '{"task":"在淘宝搜索华为Mate 80 Pro，不下单"}');
    assert.equal(context[2].tool_call_id, context[1].tool_calls[0].id);
    assert.match(context[2].tool_call_id, /^call_[A-Za-z0-9_]+$/);
    assert.ok(context[2].tool_call_id.length <= 40, 'tool_call_id stays within the common provider limit');
    assert.equal(context[2].content, '{"ok":true,"actions":["打开淘宝"]}');
    assert.equal(context[3].content, '**淘宝购买任务已完成**', 'only the answer is replayed, never the reasoning');
    assert.equal(context.some(message => String(message.content).includes('<think>')), false);
    assert.equal(context[4].content, '购买华为Mate 80 Pro');
  }],
  ['CHAT-CONTEXT-TRANSCRIPT-02 every replayed call is paired with exactly one result', async () => {
    const history = [
      createChatMessage('u1', 'user', CHAT_MESSAGE_KIND_CHAT, '查看今天的营养统计', 1),
      createChatMessage('a1', 'assistant', CHAT_MESSAGE_KIND_CHAT, '已记录。', 2, [
        buildChatToolTraceLine('query_events', '{"limit":5}', '[]'),
        buildChatToolTraceLine('ask_sub_agent', '{"agent_id":"health"}', '{"ok":true,"meal_saved":true}')
      ]),
      createChatMessage('u2', 'user', CHAT_MESSAGE_KIND_CHAT, '谢谢', 3),
      createChatMessage('a2', 'assistant', CHAT_MESSAGE_KIND_CHAT, '不客气。', 4,
        [buildChatToolTraceLine('run_mobile_gui_task', '{"task":"打开设置"}', '{"ok":true}')])
    ];
    const context = buildCloudContextMessages(history);
    const pending = [];
    for (let i = 0; i < context.length; i++) {
      const message = context[i];
      if (message.role === 'tool') {
        assert.equal(pending.shift(), message.tool_call_id, 'a result always answers the call right before it');
      } else {
        assert.equal(pending.length, 0, 'no call is left without its result');
        for (const call of message.tool_calls || []) pending.push(call.id);
      }
    }
    assert.equal(pending.length, 0);
    assert.deepEqual(context[1].tool_calls.map(call => call.function.name), ['query_events', 'ask_sub_agent']);
    const ids = context.flatMap(message => (message.tool_calls || []).map(call => call.id));
    assert.equal(new Set(ids).size, ids.length, 'replayed call ids never collide');
    assert.equal(context.filter(message => message.role === 'tool' && message.content.includes('meal_saved')).length, 1);
  }],
  ['CHAT-CONTEXT-TRANSCRIPT-03 reasoning, empty turns and unrelated trace lines stay out of the transcript', async () => {
    const history = [
      createChatMessage('u1', 'user', CHAT_MESSAGE_KIND_CHAT, '帮我记录这一餐', 1),
      createChatMessage('a1', 'assistant', CHAT_MESSAGE_KIND_CHAT, '<think>只有推理</think>', 2),
      createChatMessage('a2', 'assistant', CHAT_MESSAGE_KIND_CHAT, '', 3,
        [buildChatToolTraceLine('ask_sub_agent', '{"task":"记录"}', '{"ok":false}')]),
      createChatMessage('u2', 'user', CHAT_MESSAGE_KIND_CHAT, '步骤说明？', 4),
      createChatMessage('a3', 'assistant', CHAT_MESSAGE_KIND_CHAT, '先打开淘宝，再搜索。', 5, ['步骤 1/3：打开淘宝']),
      createChatMessage('u3', 'user', CHAT_MESSAGE_KIND_CHAT, '<think>不是助手内容</think>', 6),
      createChatMessage('a4', 'assistant', CHAT_MESSAGE_KIND_CHAT, '让我先查询。<think>结果为空</think> 没有记录。', 7,
        [buildChatToolTraceLine('query_events', '{}', '[]')])
    ];
    const context = buildCloudContextMessages(history);
    assert.deepEqual(context.map(message => message.role), ['user', 'user', 'assistant', 'user', 'assistant', 'tool', 'assistant']);
    // 没有最终回答的一轮整体不回放：不留一条后面没有助手消息的 tool 结果。
    assert.equal(context.some(message => message.role === 'tool' && message.content === '{"ok":false}'), false);
    assert.equal(context[2].content, '先打开淘宝，再搜索。');
    assert.equal(context[2].tool_calls, undefined);
    assert.equal(context[3].content, '<think>不是助手内容</think>', 'user text is never rewritten');
    assert.equal(context[4].content, '');
    assert.equal(context[5].content, '[]');
    // 调用过工具的一轮：工具调用前后会各有一段推理，两段都不回放。
    assert.equal(context[6].content, '让我先查询。\n\n没有记录。');
    assert.equal(chatMessageContextText(history[1]), '');
    // 真机会话里的原始形状：推理标签仍留在正文中，前后各一段。
    const raw = { ...history[6], content: '让我先查询。<think>第一段</think><think>第二段</think> 没有记录。' };
    assert.equal(chatMessageContextText(raw), '让我先查询。 没有记录。');
    const unfinished = { ...createChatMessage('a', 'assistant', CHAT_MESSAGE_KIND_CHAT, 'x', 1), content: '前文<think>未结束的推理' };
    assert.equal(chatMessageContextText(unfinished), '前文');
    assert.equal(chatMessageContextText(createChatMessage('b', 'assistant', CHAT_MESSAGE_KIND_CHAT,
      '<think>第一段</think>中间<THINK>第二段</THINK>结论', 1)), '中间结论');
  }],
  ['CHAT-CONTEXT-TRANSCRIPT-04 the stored tool record round-trips and rejects other formats', async () => {
    const stream = new MainChatStreamViewModel(false);
    stream.apply('tool_end', '{"ok":true}', 'run_mobile_gui_task', '{"task":"打开淘宝"}');
    const parsed = parseChatToolTraceLine(stream.snapshot().toolTraceLines[0]);
    assert.deepEqual(parsed, { toolName: 'run_mobile_gui_task', argumentsText: '{"task":"打开淘宝"}', content: '{"ok":true}' });
    const multiline = parseChatToolTraceLine(buildChatToolTraceLine('ask_sub_agent', '{"task":"a\\nb"}', '第一行\n结果：第二行'));
    assert.equal(multiline.argumentsText, '{"task":"a\\nb"}');
    assert.equal(multiline.content, '第一行\n结果：第二行');
    for (const line of ['', '步骤 1/3：打开淘宝', '工具：run_mobile_gui_task', '工具：\n参数：{}\n结果：x', '工具：x结果：y']) {
      assert.equal(parseChatToolTraceLine(line), null, JSON.stringify(line));
    }
    assert.equal(buildCloudContextMessages([
      createChatMessage('u1', 'user', CHAT_MESSAGE_KIND_CHAT, '问题', 1),
      createChatMessage('a1', 'assistant', CHAT_MESSAGE_KIND_CHAT, '回答', 2, ['工具：没有参数段'])
    ]).length, 2);
  }],
  ['MIG-AUDIT-02 existing unreadable or future records are never overwritten', async () => {
    const legacy = JSON.parse(await fs.readFile(new URL('./fixtures/legacy-agent-audit.json', import.meta.url), 'utf8'));
    const record = normalizeAgentAuditRecord(legacy, 'health', 'legacy-run');
    let existing = null, writes = 0;
    const writer = new SandboxAuditWriter({ readTextForUpdate: () => existing === null ? '{invalid' : JSON.stringify(existing), resolve: path => path,
      storageRef: () => ({ async writeAtomic() { writes++; } }) });
    assert.equal(await writer.writeFinish({ ...record, schemaVersion: 2 }), false);
    assert.equal(await writer.writeFinish(record), false);
    existing = { ...legacy, schemaVersion: 2 };
    assert.equal(await writer.writeFinish(record), false);
    existing = { ...legacy, agentId: 'travel' };
    assert.equal(await writer.writeFinish(record), false);
    assert.equal(writes, 0);
    const unreadable = new SandboxAuditWriter({ readTextForUpdate() { throw new Error('permission denied'); },
      resolve: path => path, storageRef: () => ({ async writeAtomic() { writes++; } }) });
    assert.equal(await unreadable.writeFinish(record), false);
    assert.equal(writes, 0);
    existing = legacy;
    assert.equal(await writer.writeFinish(record), true);
    assert.equal(writes, 1);
  }],
  ['MIG-AUDIT-01 legacy audit is normalized and writes a versioned safe record', async () => {
    const legacy = JSON.parse(await fs.readFile(new URL('./fixtures/legacy-agent-audit.json', import.meta.url), 'utf8'));
    const migrated = normalizeAgentAuditRecord(legacy, 'health', 'legacy-run');
    assert.equal(migrated.schemaVersion, 1);
    assert.equal(migrated.toolCalls[0].toolName, 'lookup');
    assert.equal(migrated.toolCalls[0].argumentsText, '');
    assert.deepEqual(migrated.registeredTools, []);
    assert.equal(Object.hasOwn(migrated, 'unknownLegacyField'), false);
    assert.equal(normalizeAgentAuditRecord({ ...legacy, schemaVersion: 2 }, 'health', 'legacy-run'), null);
    assert.equal(normalizeAgentAuditRecord(legacy, 'travel', 'legacy-run'), null);
    let written;
    const writer = new SandboxAuditWriter({ readTextForUpdate() { return null; }, resolve: path => path,
      storageRef: () => ({ async writeAtomic(_path, text) { written = JSON.parse(text); } }) });
    assert.equal(await writer.writeFinish(migrated), true);
    assert.equal(written.schemaVersion, 1);
    assert.deepEqual(normalizeAgentAuditRecord(written, 'health', 'legacy-run'), migrated);
  }],
  ['MIG-CONFIG-01 legacy settings preserve MCP and avoid cross-provider credentials', async () => {
    const legacy = JSON.parse(await fs.readFile(new URL('./fixtures/legacy-cloud-config.json', import.meta.url), 'utf8'));
    const defaults = { plannerBaseUrl: 'https://default.example/v1', deciderBaseUrl: 'https://default.example/v1',
      plannerModel: 'default', deciderModel: 'default', plannerApiKey: 'builtin', deciderApiKey: 'builtin', apiKey: 'builtin',
      mcpBaseUrl: '', mcpApiKey: '' };
    const resolved = testResolveCloudSettings(legacy, defaults);
    assert.equal(resolved.plannerApiKey, 'legacy-user-key');
    assert.equal(resolved.mcpBaseUrl, 'https://mcp.example');
    assert.equal(resolved.mcpApiKey, 'mcp-user-key');
    assert.equal(Object.hasOwn(resolved, 'unknownLegacyField'), false);
    const updated = testUpdateUnifiedCloudSetting(resolved, 'model', 'new-model');
    assert.equal(updated.mcpBaseUrl, resolved.mcpBaseUrl);
    assert.equal(updated.mcpApiKey, resolved.mcpApiKey);
    const unsafe = testResolveCloudSettings({ ...legacy, plannerApiKey: 'builtin', apiKey: 'builtin' }, defaults);
    assert.equal(unsafe.plannerApiKey, '');
    const cleared = testResolveCloudSettings({ ...legacy, plannerApiKey: '' }, defaults);
    assert.equal(cleared.plannerApiKey, '');
  }],
  ['MODEL-CONFIG-02 shared readiness and sync projection respect legacy and explicit keys', async () => {
    globalThis.__cloudConfigAdapterValue = { plannerBaseUrl: ' planner ', plannerModel: 'model',
      deciderBaseUrl: ' decider ', apiKey: ' shared ' };
    const config = new TestCloudConfigAdapter();
    assert.deepEqual(config.syncModel(), { baseUrl: ' planner ', apiKey: 'shared', model: 'model', enabled: true });
    assert.equal(config.plannerReady(), true);
    assert.equal(config.chatReady(), true);
    globalThis.__cloudConfigAdapterValue.deciderApiKey = '';
    assert.equal(config.plannerReady(), true);
    assert.equal(config.chatReady(), false);
    globalThis.__cloudConfigAdapterValue.plannerBaseUrl = ' ';
    assert.equal(config.syncModel().enabled, false);
  }],
  ['MODEL-CONFIG-01 retains legacy shared key fallback', async () => {
    const config = { apiKey: ' shared ' };
    assert.equal(cloudPlannerApiKey(config), 'shared');
    assert.equal(cloudDeciderApiKey(config), 'shared');
    assert.equal(cloudPlannerApiKey({ ...config, plannerApiKey: ' planner ' }), 'planner');
    assert.equal(cloudDeciderApiKey({ ...config, deciderApiKey: '' }), '');
  }],
  ['CHAT-RUN-06 operation control owns cancel and cleanup', async () => {
    const events = [];
    const control = {
      createOperationId(generation) { return `run-${generation}`; },
      cancelOperation(id) { events.push(`cancel:${id}`); },
      finishOperation(id) { events.push(`finish:${id}`); },
      revokeAll() { events.push('revoke'); }
    };
    const state = new MainChatRunStateService(control);
    await assert.rejects(state.run(async () => {
      assert.equal(state.operationId, 'run-1');
      assert.equal(state.requestCancel(), true);
      assert.equal(state.requestCancel(), false);
      throw new Error('failure');
    }), /failure/);
    assert.equal(state.operationId, '');
    assert.equal(state.isRunning, false);
    state.revokeAll();
    assert.deepEqual(events, ['cancel:run-1', 'finish:run-1', 'revoke']);
  }],
  ['SYNC-VM-01 forwards retries through an injected command port', async () => {
    const calls = [];
    const viewModel = new MainDataSyncViewModel({ async retry(kind, handlers) { calls.push(kind); await handlers.mail(); } });
    await viewModel.retry('mail', { async mail() { calls.push('mail'); }, async calendar() {}, async startup() {}, async refresh() {} });
    assert.deepEqual(calls, ['mail', 'mail']);
    await assert.rejects(new MainDataSyncViewModel().retry('mail', {}), /not configured/);
  }],
  ['SYNC-VM-05 retry uses the last accepted operation kind', async () => {
    const kinds = [];
    const commands = { async retry(kind) { kinds.push(kind); } };
    const lifecycle = { begin() { return 1; }, end() { return true; }, currentOperationId() { return 'op'; },
      isActive() { return true; } };
    const vm = new MainDataSyncViewModel(commands, lifecycle);
    vm.begin('calendar', '', '', {});
    await vm.retryLast({});
    assert.deepEqual(kinds, ['calendar']);
  }],
  ['SYNC-MANUAL-OUTCOME-01 projects login, empty, partial and completed results', async () => {
    const policy = new DataSyncManualOutcomePolicy();
    const base = { status: 'login_required', sourceError: '', calendarEnabled: true, mailEnabled: false, summary: null };
    assert.deepEqual([policy.project(base).stage, policy.project(base).success, policy.project(base).percent], ['等待登录', false, -1]);
    const empty = policy.project({ ...base, status: 'no_data', mailEnabled: true });
    assert.equal(empty.toast, '近三天邮件已更新，暂无其他待同步数据');
    assert.equal(empty.toastMs, 2000);
    const summary = { message: 'done', skipped: false, failedEventCount: 2 };
    const completed = policy.project({ ...base, status: 'refreshed', summary });
    assert.equal(completed.toast, '同步完成，本次跳过 2 条失败事件');
    assert.equal(completed.toastMs, 3000);
    const partial = policy.project({ ...base, status: 'refreshed', sourceError: 'mail failed', summary });
    assert.equal(partial.message, '其他记忆已同步；mail failed');
    assert.equal(partial.failed, true);
    assert.equal(partial.success, false);
    assert.throws(() => policy.project({ ...base, status: 'refreshed' }), /同步结果缺失/);
    const lifecycle = { begin: () => 1, end: () => true, isActive: () => true, currentOperationId: () => 'id' };
    const vm = new MainDataSyncViewModel(null, lifecycle, null, null, null, policy);
    vm.begin('manual', '', '', {});
    assert.equal(vm.projectManualOutcome(1, base).stage, '等待登录');
    vm.invalidateCurrent();
    assert.equal(vm.projectManualOutcome(1, base), null);
  }],
  ['SYNC-VM-09 startup outcomes preserve partial progress and reject stale results', () => {
    const lifecycle = { begin: () => 1, end: () => true, currentOperationId: () => 'op', isActive: () => true };
    const vm = new MainDataSyncViewModel(null, lifecycle);
    vm.begin('startup', '', '', {}); vm.resetProgress('working', '');
    vm.updateOperationProgress(1, { percent: 35 });
    let snapshot = vm.commitStartupOutcome(1, { failed: true, stage: 'partial', message: 'mail', percent: 100 });
    assert.equal(snapshot.failed, true); assert.equal(snapshot.progress.percent, 35);
    snapshot = vm.commitStartupOutcome(1, { failed: false, stage: 'done', message: '', percent: 100 });
    assert.equal(snapshot.failed, false); assert.equal(snapshot.progress.percent, 100);
    snapshot = vm.recordStartupFailure(1, 'offline');
    assert.equal(snapshot.failed, true); assert.equal(snapshot.progress.message, 'offline');
    vm.invalidateCurrent();
    assert.equal(vm.commitStartupOutcome(1, { failed: false, stage: 'late', message: '', percent: 100 }), null);
    assert.equal(vm.recordStartupFailure(1, 'late'), null);
    assert.equal(vm.viewSnapshot().progress.message, 'offline');
  }],
  ['SYNC-VM-08 manual outcomes commit atomically only for the active operation', () => {
    const lifecycle = { begin: () => 1, end: () => true, currentOperationId: () => 'op', isActive: () => true };
    const vm = new MainDataSyncViewModel(null, lifecycle);
    vm.begin('manual', '', '', {});
    vm.resetProgress('working', 'start');
    const outcome = { stage: 'partial', message: 'mail failed', failed: true, percent: 75 };
    let snapshot = vm.commitManualOutcome(1, outcome);
    assert.equal(snapshot.failed, true); assert.equal(snapshot.progress.stage, 'partial');
    assert.equal(snapshot.progress.percent, 75);
    snapshot = vm.commitManualOutcome(1, { ...outcome, failed: false, percent: -1 });
    assert.equal(snapshot.failed, false); assert.equal(snapshot.progress.percent, 75);
    snapshot = vm.recordManualFailure(1, 'offline');
    assert.equal(snapshot.failed, true); assert.equal(snapshot.progress.message, 'offline');
    vm.invalidateCurrent();
    assert.equal(vm.commitManualOutcome(1, outcome), null);
    assert.equal(vm.recordManualFailure(1, 'late'), null);
    assert.equal(vm.viewSnapshot().progress.message, 'offline');
  }],
  ['SYNC-VM-06 outcome projection is scoped to the active operation', async () => {
    let active = true;
    const lifecycle = { begin() { return 1; }, end() { active = false; return true; },
      currentOperationId() { return 'op'; }, isActive(epoch) { return active && epoch === 1; } };
    const source = { sourceError(calendar, mail) { return `${calendar}:${mail}`; } };
    const startup = { project(result) { return { failed: result.failed.length > 0, stage: 'done', message: '', percent: 100 }; } };
    const vm = new MainDataSyncViewModel(null, lifecycle, null, source, startup);
    vm.begin('startup', '', '', {});
    assert.equal(vm.sourceError('calendar', 'mail'), 'calendar:mail');
    assert.equal(vm.projectStartupOutcome(1, { updated: [], failed: ['mail'] }, false, true).failed, true);
    vm.end(1, {});
    assert.equal(vm.projectStartupOutcome(1, { updated: [], failed: [] }, false, true), null);
  }],
  ['SYNC-PAGE-01 invalidated completion unlocks without publishing after foreground return', async () => {
    const viewModel = new MainDataSyncViewModel(null, new DataSyncLifecycleService());
    let published = 0;
    const callbacks = { setRunning: () => {}, setStartupRunning: () => {}, clearActivities: () => {},
      stopProgressTimer: () => {}, startProgressTimer: () => {}, refreshActivities: () => {}, resetProgress: () => {} };
    const first = viewModel.begin('mail', 'mail', '', callbacks);
    assert.notEqual(first, null);
    viewModel.invalidateCurrent();
    assert.equal(viewModel.acceptsProgress(first), false);
    assert.equal(viewModel.end(first, callbacks), true);
    assert.equal(await viewModel.settlePrevious(), true);
    const second = viewModel.begin('calendar', 'calendar', '', callbacks);
    assert.notEqual(second, first);
    assert.equal(viewModel.end(first, callbacks), false);
    assert.equal(viewModel.end(second, callbacks), true);
    assert.equal(published, 0);
  }],
  ['SYNC-READINESS-HIDDEN-01 hidden page does not start or publish readiness', async () => {
    let reads = 0, visible = false;
    const vm = new MainDataSyncViewModel(null, null, null, null, null, null,
      { async readiness() { reads++; return [true, true]; } });
    assert.equal(await vm.refreshReadiness('/files', () => visible), null);
    assert.equal(await vm.refreshReadiness('', () => visible), null);
    assert.equal(reads, 0);
    visible = true;
    const snapshot = await vm.refreshReadiness('/files', () => visible);
    assert.deepEqual([snapshot.calendar, snapshot.mail], [true, true]);
    assert.equal(reads, 1);
  }],
  ['SYNC-QUICK-REENTRANT-01 cancellation during pending notification prevents readiness', async () => {
    let reads = 0, runs = 0;
    const pending = [];
    const vm = new MainDataSyncViewModel(null, null, null, null, null, null,
      { async readiness() { reads++; return [true, true]; } });
    await vm.runQuickSync('calendar', '/files', {
      isVisible: () => true,
      onPending(value) { pending.push(value); if (value) vm.invalidateReadiness(); },
      onReadiness() {}, onUnavailable() {}, async run() { runs++; }
    });
    assert.equal(reads, 0);
    assert.equal(runs, 0);
    assert.deepEqual(pending, ['calendar', '']);
    assert.equal(vm.viewSnapshot().sourcePending, '');
  }],
  ['ACCOUNT-CLEANUP-01 logout continues revocation after a failing cancellation', async () => {
    const calls = [];
    globalThis.__accountAllowed = false;
    const watcher = new AccountWatcherTest({ invalidateReadiness() { calls.push('readiness'); },
      invalidateCurrent() { calls.push('sync'); throw new Error('sync failed'); } });
    let avatarInvalidations = 0;
    watcher.mainAvatar = { invalidate() { avatarInvalidations++; } }; watcher.avatarActions = watcher.mainAvatar;
    watcher.mainSourceSyncService = { cancelMail() { calls.push('mail'); } };
    watcher.mainDataManagerService = { cancelSync() { calls.push('data'); } };
    watcher.mainAvatarService = null;
    watcher.cancelProfileShareAnalysis = () => calls.push('share');
    watcher.invalidateHomeAi = () => calls.push('home');
    watcher.cancelCurrentCloudChat = () => calls.push('chat');
    watcher.mainChatRunState = { revokeAll() { calls.push('revoke'); } };
    watcher.mainVoiceService = { release() { calls.push('voice'); } };
    try {
      watcher.onAiAccountSessionChanged();
      assert.deepEqual(calls, ['readiness', 'sync', 'mail', 'data', 'share', 'home', 'chat', 'revoke', 'voice']);
      assert.equal(avatarInvalidations, 1);
      // 登录失效后不再允许手机 Agent 继续操作其他应用（有意变更：取消信号交给 Harness，并记录为 login_revoked）
      assert.equal(watcher.agentCancels, 1);
      assert.equal(watcher.cancelReason, 'login_revoked');
    } finally { globalThis.__accountAllowed = true; }
  }],
  ['SYNC-QUICK-02 account change invalidates a pending source command', async () => {
    let release, runs = 0;
    const vm = new MainDataSyncViewModel(null, null, null, null, null, null,
      { readiness: () => new Promise(resolve => { release = resolve; }) });
    const watcher = new AccountWatcherTest(vm);
    const pending = vm.runQuickSync('mail', '/files', { isVisible: () => true, onPending() {}, onReadiness() {},
      onUnavailable() {}, async run() { runs++; } });
    watcher.onAiAccountSessionChanged();
    release([true, true]);
    await pending;
    assert.equal(watcher.starts, 1);
    assert.equal(watcher.pageLifecycle.accountGeneration, 1);
    assert.equal(runs, 0);
    assert.equal(watcher.agentCancels, 0);
    // 账号仍有效时重新读取首页旅程区；账号失效后不再显示上一个账号的旅程。
    assert.equal(watcher.travelRefreshes, 1);
    globalThis.__accountAllowed = false;
    try {
      watcher.onAiAccountSessionChanged();
    } finally {
      globalThis.__accountAllowed = true;
    }
    assert.deepEqual(watcher.travelJourneys, []);
    assert.equal(watcher.agentCancels, 1);
  }],
  ['SYNC-QUICK-01 serializes source commands and suppresses stale readiness errors', async () => {
    let release, rejectReadiness, visible = true, runs = 0;
    const pending = [], unavailable = [], snapshots = [];
    const port = { readiness: () => new Promise((resolve, reject) => { release = resolve; rejectReadiness = reject; }) };
    const vm = new MainDataSyncViewModel(null, null, null, null, null, null, port);
    const bindings = { isVisible: () => visible, onPending: value => pending.push(value),
      onReadiness: snapshot => snapshots.push(snapshot), onUnavailable: source => unavailable.push(source),
      async run() { runs++; } };
    const first = vm.runQuickSync('mail', '/files', bindings);
    await vm.runQuickSync('calendar', '/files', bindings);
    release([true, false]);
    await first;
    assert.deepEqual(pending, ['mail', '']);
    assert.deepEqual(unavailable, ['mail']);
    assert.equal(runs, 0);
    const stale = vm.runQuickSync('calendar', '/files', bindings);
    visible = false; vm.invalidateReadiness(); visible = true;
    rejectReadiness(new Error('late error'));
    await stale;
    assert.equal(runs, 0);
    const success = vm.runQuickSync('calendar', '/files', bindings);
    release([true, true]);
    await success;
    assert.equal(runs, 1);
    assert.equal(snapshots.length, 2);
    assert.deepEqual(pending, ['mail', '', 'calendar', '', 'calendar', '']);
  }],
  ['SYNC-READINESS-01 view model isolates concurrent and invalidated source checks', async () => {
    const pending = [];
    const port = { readiness(_dir, canContinue) { return new Promise(resolve => pending.push({ resolve, canContinue })); } };
    const vm = new MainDataSyncViewModel(null, null, null, null, null, null, port);
    let visible = true;
    const old = vm.refreshReadiness('/files', () => visible);
    const current = vm.refreshReadiness('/files', () => visible);
    assert.equal(pending[0].canContinue(), false);
    pending[1].resolve([true, false]);
    const snapshot = await current;
    assert.deepEqual([snapshot.calendar, snapshot.mail], [true, false]);
    pending[0].resolve([false, true]);
    assert.equal(await old, null);
    assert.equal(vm.isReadinessCurrent(snapshot.generation), true);
    const hidden = vm.refreshReadiness('/files', () => visible);
    visible = false; vm.invalidateReadiness(); visible = true;
    pending[2].resolve([true, true]);
    assert.equal(await hidden, null);
    const empty = await vm.refreshReadiness('', () => true);
    assert.deepEqual([empty.calendar, empty.mail], [false, false]);
    vm.dispose();
    assert.equal(vm.isReadinessCurrent(empty.generation), false);
    assert.equal(await vm.refreshReadiness('/files', () => true), null);
  }],
  ['SYNC-OPERATION-02 page operation cancellation reaches mail and waits for cleanup', async () => {
    let finish, mailToken, settled = false;
    globalThis.__sourceSyncTest = { marks: [], attempts: [], failures: [], refresh: (...args) => {
      mailToken = args[5]; return new Promise(resolve => { finish = resolve; });
    } };
    const mailOperation = new ManagedOperation('mail-child', 'trace');
    const sources = new MainSourceSyncService(() => ({}), () => mailOperation);
    const useCase = new SingleSourceSyncUseCase(sources, {});
    const lifecycle = new DataSyncLifecycleService(id => new ManagedOperation(id, id));
    const vm = new MainDataSyncViewModel(null, lifecycle);
    const callbacks = { clearActivities() {}, stopProgressTimer() {}, startProgressTimer() {}, refreshActivities() {},
      setStartupRunning() {}, resetProgress() {}, setRunning() {} };
    const epoch = vm.begin('mail', '', '', callbacks);
    const work = useCase.mail({ filesDir: '/files', config: () => ({}), cancellation: vm.cancellation(epoch),
      parentResources: vm.resources(epoch),
      canContinue: () => vm.acceptsProgress(epoch), onProgress() {} });
    const rejected = assert.rejects(work, /取消/).then(() => { settled = true; });
    vm.invalidateCurrent();
    assert.equal(mailToken.cancelled, true);
    await Promise.resolve();
    assert.equal(settled, false);
    assert.equal(vm.begin('calendar', '', '', callbacks), null);
    finish();
    await rejected;
    assert.equal(vm.end(epoch, callbacks), true);
    assert.deepEqual(globalThis.__sourceSyncTest.marks, []);
    assert.deepEqual(globalThis.__sourceSyncTest.failures, []);
    assert.equal(await vm.settlePrevious(), true);
    assert.notEqual(vm.begin('calendar', '', '', callbacks), null);
    vm.end(vm.epoch, callbacks);
  }],
  ['SYNC-OPERATION-03 parent tracks leaked mail resource until recovery', async () => {
    let reject, recovered, parent;
    globalThis.__sourceSyncTest = { marks: [], attempts: [], failures: [], refresh: (...args) => {
      recovered = args[6]; return new Promise((_, fail) => { reject = fail; });
    } };
    const child = new ManagedOperation('mail-child-leak', 'trace');
    const sources = new MainSourceSyncService(() => ({}), () => child);
    const useCase = new SingleSourceSyncUseCase(sources, {});
    const lifecycle = new DataSyncLifecycleService(id => { parent = new ManagedOperation(id, id); return parent; });
    const vm = new MainDataSyncViewModel(null, lifecycle);
    const callbacks = { clearActivities() {}, stopProgressTimer() {}, startProgressTimer() {}, refreshActivities() {},
      setStartupRunning() {}, resetProgress() {}, setRunning() {} };
    const epoch = vm.begin('mail', '', '', callbacks);
    const work = useCase.mail({ filesDir: '/files', config: () => ({}), cancellation: vm.cancellation(epoch),
      parentResources: vm.resources(epoch), canContinue: () => vm.acceptsProgress(epoch), onProgress() {} });
    const rejected = assert.rejects(work, /取消/);
    vm.invalidateCurrent();
    reject(new Error('mail_socket_close_failed'));
    await rejected;
    assert.equal(vm.end(epoch, callbacks), true);
    await parent.whenTerminal();
    assert.equal(parent.resources.activeCount(), 1);
    assert.equal(await vm.settlePrevious(), false);
    assert.equal(vm.begin('calendar', '', '', callbacks), null);
    recovered();
    assert.equal(child.resources.activeCount(), 0);
    assert.equal(parent.resources.activeCount(), 0);
    assert.equal(await vm.settlePrevious(), true);
    const next = vm.begin('calendar', '', '', callbacks);
    assert.notEqual(next, null);
    vm.end(next, callbacks);
  }],
  ['SYNC-OPERATION-05 settling a cancelled active operation waits for work to end', async () => {
    const lifecycle = new DataSyncLifecycleService();
    const callbacks = { clearActivities() {}, stopProgressTimer() {}, startProgressTimer() {}, refreshActivities() {},
      setStartupRunning() {}, resetProgress() {}, setRunning() {} };
    const epoch = lifecycle.begin('manual', '', '', callbacks);
    lifecycle.cancelCurrent();
    let settled = false;
    const pending = lifecycle.settlePrevious().then(result => { settled = true; return result; });
    await Promise.resolve(); await Promise.resolve();
    assert.equal(settled, false);
    assert.equal(lifecycle.end(epoch, callbacks), true);
    assert.equal(await pending, true);
  }],
  ['SYNC-OPERATION-04 cancelled handle immediately rejects progress while work drains', async () => {
    let operation;
    const lifecycle = new DataSyncLifecycleService(id => { operation = new ManagedOperation(id, id); return operation; });
    const vm = new MainDataSyncViewModel(null, lifecycle);
    const callbacks = { clearActivities() {}, stopProgressTimer() {}, startProgressTimer() {}, refreshActivities() {},
      setStartupRunning() {}, resetProgress() {}, setRunning() {} };
    const epoch = vm.begin('manual', 'sync', 'sync', callbacks);
    assert.equal(vm.acceptsProgress(epoch), true);
    const aborted = operation.abort('timeout');
    assert.equal(vm.acceptsProgress(epoch), false);
    assert.equal(lifecycle.begin('manual', 'sync', 'sync', callbacks), null);
    assert.equal(vm.end(epoch, callbacks), true);
    await aborted;
    assert.equal(operation.state, 'timed_out');
    assert.equal(await lifecycle.settlePrevious(), true);
  }],
  ['SYNC-OPERATION-01 invalidation cancels only the current managed token', async () => {
    const operations = [];
    const lifecycle = new DataSyncLifecycleService(id => { const op = new ManagedOperation(id, id); operations.push(op); return op; });
    const vm = new MainDataSyncViewModel(null, lifecycle);
    const callbacks = { clearActivities() {}, stopProgressTimer() {}, startProgressTimer() {}, refreshActivities() {},
      setStartupRunning() {}, resetProgress() {}, setRunning() {} };
    const first = vm.begin('mail', '', '', callbacks);
    const token = vm.cancellation(first);
    let notifications = 0;
    token.subscribe(() => { notifications++; });
    vm.invalidateCurrent();
    assert.equal(token.cancelled, true);
    assert.equal(notifications, 1);
    let terminal = false;
    operations[0].whenTerminal().then(() => { terminal = true; });
    await Promise.resolve(); await Promise.resolve();
    assert.equal(terminal, false);
    assert.equal(vm.begin('calendar', '', '', callbacks), null);
    assert.equal(vm.end(first, callbacks), true);
    await operations[0].whenTerminal();
    assert.equal(terminal, true);
    assert.equal(operations[0].state, 'cancelled');
    const second = vm.begin('calendar', '', '', callbacks);
    const nextToken = vm.cancellation(second);
    assert.notEqual(nextToken, token);
    assert.equal(vm.end(first, callbacks), false);
    assert.equal(nextToken.cancelled, false);
    assert.equal(vm.end(second, callbacks), true);
    await operations[1].whenTerminal();
    assert.equal(operations[1].state, 'succeeded');
    assert.equal(operations[1].resources.activeCount(), 0);
    const failed = vm.begin('manual', '', '', callbacks);
    assert.equal(vm.end(failed, callbacks, new Error('sync_failed')), true);
    await operations[2].whenTerminal();
    assert.equal(operations[2].state, 'failed');
    await assert.rejects(operations[2].result, /sync_failed/);
  }],
  ['SYNC-VM-07 invalidation during begin cannot revive the new operation', async () => {
    const lifecycle = new DataSyncLifecycleService();
    const vm = new MainDataSyncViewModel(null, lifecycle);
    const callbacks = { clearActivities() {}, stopProgressTimer() {}, startProgressTimer() {}, refreshActivities() {},
      setStartupRunning() {}, resetProgress() {}, setRunning(running) { if (running) vm.invalidateCurrent(); } };
    const epoch = vm.begin('manual', 'sync', '', callbacks);
    assert.equal(epoch, 1);
    assert.equal(vm.acceptsProgress(epoch), false);
    assert.equal(vm.end(epoch, callbacks), true);
    callbacks.setRunning = () => {};
    assert.equal(await vm.settlePrevious(), true);
    const next = vm.begin('manual', 'sync', '', callbacks);
    assert.equal(vm.acceptsProgress(next), true);
    assert.equal(vm.end(next, callbacks), true);
  }],
  ['SYNC-VM-02 lifecycle port controls epoch and busy state', async () => {
    let busy = false;
    let epoch = 0;
    const lifecycle = {
      begin() { if (busy) return null; busy = true; return ++epoch; },
      end(value) { if (!busy || value !== epoch) return false; busy = false; return true; },
      currentOperationId() { return busy ? `op-${epoch}` : ''; },
      isActive(value) { return busy && value === epoch; }
    };
    const viewModel = new MainDataSyncViewModel(null, lifecycle);
    assert.equal(viewModel.begin('manual', 'title', '', {}), 1);
    assert.equal(viewModel.kind, 'manual');
    assert.equal(viewModel.epoch, 1);
    assert.equal(viewModel.operationId(), 'op-1');
    assert.equal(viewModel.acceptsProgress(1), true);
    assert.equal(viewModel.begin('mail', 'title', '', {}), null);
    assert.equal(viewModel.kind, 'manual');
    assert.equal(viewModel.epoch, 1);
    viewModel.invalidateCurrent();
    assert.equal(viewModel.acceptsProgress(1), false);
    assert.equal(viewModel.begin('mail', 'title', '', {}), null);
    viewModel.end(1, {});
    assert.equal(viewModel.acceptsProgress(1), false);
    assert.equal(viewModel.begin('mail', 'title', '', {}), 2);
    assert.equal(viewModel.kind, 'mail');
    assert.equal(viewModel.epoch, 2);
    assert.equal(viewModel.end(1, {}), false);
    assert.equal(viewModel.operationId(), 'op-2');
    assert.equal(viewModel.acceptsProgress(1), false);
    assert.equal(viewModel.acceptsProgress(2), true);
    viewModel.dispose();
    assert.equal(viewModel.acceptsProgress(2), false);
    assert.equal(viewModel.begin('mail', 'title', '', {}), null);
    assert.equal(viewModel.end(2, {}), true);
  }],
  ['SYNC-VM-03 progress projection rejects stale operations', async () => {
    let active = true;
    let calls = 0;
    const lifecycle = { begin() { return 3; }, end() { active = false; return true; },
      currentOperationId() { return active ? 'op-3' : ''; }, isActive(epoch) { return active && epoch === 3; } };
    const projector = { project(progress, start, span, operationId) {
      calls++; return { ...progress, operationId, percent: start + progress.percent * span / 100 };
    } };
    const viewModel = new MainDataSyncViewModel(null, lifecycle, projector);
    viewModel.begin('manual', '', '', {});
    const progress = { stage: 'sync', message: '', percent: 50, current: 1, total: 2 };
    assert.equal(viewModel.projectProgress(2, progress), null);
    assert.equal(viewModel.projectProgress(3, progress, 25, 50).percent, 50);
    viewModel.end(3, {});
    assert.equal(viewModel.projectProgress(3, progress), null);
    assert.equal(calls, 1);
  }],
  ['SYNC-VM-04 startup progress is monotonic within a source', async () => {
    const lifecycle = { begin() { return 1; }, end() { return true; }, currentOperationId() { return 'op'; },
      isActive(epoch) { return epoch === 1; } };
    const projector = { project(progress, start, span, operationId) {
      return { ...progress, operationId, percent: start + progress.percent * span / 100 };
    } };
    const vm = new MainDataSyncViewModel(null, lifecycle, projector);
    vm.begin('startup', '', '', {});
    assert.equal(vm.updateStartupProgress(1, { completed: 1, total: 2, finished: false }, '邮件').percent, 50);
    const progress = { stage: '', message: '', percent: 80, current: 0, total: 0 };
    assert.equal(vm.updateStartupWork(1, progress, 0, 100).overallPercent, 90);
    assert.equal(vm.updateStartupProgress(1, { completed: 1, total: 2, finished: false }, '邮件').percent, 90);
    assert.equal(vm.updateStartupWork(1, { ...progress, percent: 20 }, 0, 100).overallPercent, 90);
    assert.equal(vm.updateStartupProgress(1, { completed: 0, total: 2, finished: false }, '邮件'), null);
    vm.updateStartupProgress(1, { completed: 2, total: 2, finished: true }, '邮件');
    assert.equal(vm.updateStartupWork(1, { ...progress, percent: 0 }, 0, 100).overallPercent, 100);
    assert.equal(vm.updateStartupWork(2, progress, 0, 100), null);
  }],
  ['SYNC-LIFECYCLE-01 start failure cleans up and unlocks', async () => {
    const service = new DataSyncLifecycleService();
    const events = [];
    const callbacks = {
      clearActivities() {}, stopProgressTimer() { events.push('stop'); }, startProgressTimer() { throw new Error('start failed'); },
      refreshActivities() {}, setRunning(value) { events.push(`running:${value}`); },
      setStartupRunning(value) { events.push(`startup:${value}`); }, resetProgress() {}
    };
    assert.throws(() => service.begin('manual', '', '', callbacks), /start failed/);
    assert.deepEqual(events.slice(-3), ['stop', 'startup:false', 'running:false']);
    callbacks.startProgressTimer = () => {};
    assert.equal(await service.settlePrevious(), true);
    const next = service.begin('manual', '', '', callbacks);
    assert.notEqual(next, null);
    service.end(next, callbacks);
  }],
  ['SYNC-LIFECYCLE-02 cleanup errors do not block other cleanup or unlock', async () => {
    const operations = [];
    const service = new DataSyncLifecycleService(id => { const op = new ManagedOperation(id, id); operations.push(op); return op; });
    const events = [];
    const callbacks = {
      clearActivities() {}, stopProgressTimer() { events.push('stop'); }, startProgressTimer() {},
      refreshActivities() { throw new Error('refresh failed'); }, setRunning(value) { events.push(`running:${value}`); },
      setStartupRunning(value) { events.push(`startup:${value}`); }, resetProgress() {}
    };
    const first = service.begin('manual', '', '', callbacks);
    assert.throws(() => service.end(first, callbacks), /refresh failed/);
    await operations[0].whenTerminal();
    assert.equal(operations[0].state, 'failed');
    await assert.rejects(operations[0].result, /refresh failed/);
    assert.deepEqual(events.slice(-3), ['stop', 'startup:false', 'running:false']);
    const second = service.begin('mail', '', '', callbacks);
    assert.notEqual(second, null);
    assert.equal(service.end(first, callbacks), false);
    callbacks.refreshActivities = () => {};
    service.end(second, callbacks);
  }],
  ['HOME-TIMER-01 start stop and late callbacks are isolated', async () => {
    const scheduled = [];
    const scheduler = { every(delay, callback) {
      const timer = { delay, callback, cancelled: false, cancel() { this.cancelled = true; } };
      scheduled.push(timer);
      return timer;
    } };
    const timer = new HomeDateRefreshTimer(scheduler);
    let ticks = 0;
    timer.start(() => { ticks++; });
    timer.start(() => { ticks++; });
    assert.equal(scheduled.length, 1);
    assert.equal(scheduled[0].delay, 60000);
    scheduled[0].callback();
    timer.stop();
    timer.stop();
    timer.start(() => { ticks++; });
    scheduled[0].callback();
    assert.equal(ticks, 1);
    scheduled[1].callback();
    assert.equal(ticks, 2);
    timer.stop();
    assert.equal(scheduled[0].cancelled, true);
    assert.equal(scheduled[1].cancelled, true);
  }],
  ['SYNC-TIMER-01 resume preserves start and rejects stale callbacks', async () => {
    let now = 10000;
    const timers = [];
    const scheduler = { every(delay, callback) {
      const timer = { delay, callback, cancelled: false, cancel() { this.cancelled = true; } };
      timers.push(timer);
      return timer;
    } };
    const timer = new SyncProgressTimer(scheduler, { nowMs: () => now });
    const ticks = [];
    timer.start(true, elapsed => ticks.push(elapsed));
    assert.equal(timers[0].delay, 1000);
    now = 12500;
    timers[0].callback();
    timer.stop();
    now = 15000;
    timer.start(false, elapsed => ticks.push(elapsed));
    timers[0].callback();
    timers[1].callback();
    assert.deepEqual(ticks, [2, 5]);
    assert.equal(timer.startedAt, 10000);
    timer.stop();
    assert.equal(timers[1].cancelled, true);
  }],
  ['HOME-VM-09 suggestion results commit before reentrant refresh', async () => {
    const pending = [], previousInputs = [], displayed = [];
    const ai = { ensureReady() {}, cancelAll() {}, suggest(_events, _domains, previous) {
      previousInputs.push(previous);
      return new Promise(resolve => pending.push(resolve));
    } };
    const vm = new MainHomeViewModel({ queryEvents: () => [] }, ai);
    let next;
    const start = listener => vm.runSuggestionRefresh([], '2026-01-01', () => 'id',
      items => displayed.push(items[0].id), listener);
    const first = start(state => { if (!state.loading) next = start(() => {}); });
    pending[0]([{ id: 'first' }]);
    await first;
    assert.equal(previousInputs[1][0].id, 'first');
    pending[1]([{ id: 'second' }]);
    await next;
    assert.deepEqual(displayed, ['first', 'second']);
  }],
  ['HOME-VM-08 suggestion refresh owns busy, error and cancellation state', async () => {
    const pending = [], states = [], observed = [];
    const ai = { ensureReady() {}, suggest(events, domains, previous) {
      observed.push({ events, domains, previous });
      return new Promise((resolve, reject) => pending.push({ resolve, reject }));
    }, cancelAll() {} };
    const vm = new MainHomeViewModel({ queryEvents: () => [{ id: 'event' }] }, ai);
    const run = () => vm.runSuggestionRefresh([], '2026-01-01', () => 'id', () => {}, s => states.push(s));
    const first = run();
    assert.equal(await run(), null);
    assert.equal(observed[0].events[0].id, 'event');
    assert.deepEqual(observed[0].previous, []);
    vm.invalidateAi();
    const second = run();
    pending[0].resolve([{ id: 'old' }]);
    assert.equal(await first, null);
    assert.equal(states.at(-1).loading, true);
    pending[1].reject(new Error('failed'));
    await assert.rejects(second, /failed/);
    assert.deepEqual(states.at(-1), { loading: false, error: 'failed' });
  }],
  ['HOME-VM-14 AI snapshot reflects refresh state and isolates its collections', async () => {
    let release;
    const vm = new MainHomeViewModel({ queryEvents: () => [{ id: 'event' }] },
      { ensureReady() {}, suggest: () => new Promise(resolve => { release = resolve; }), cancelAll() {} });
    const run = vm.runSuggestionRefresh([], '2026-01-01', () => 'id', () => {}, () => {});
    assert.equal(vm.aiSnapshot().suggestionsLoading, true);
    release([{ id: 'one', title: 'title', task: 'task', reason: 'reason', category: 'news',
      evidence: [{ ref: 'ref', kind: 'kind', title: 'evidence', summary: 'summary', meta: 'meta' }] }]);
    await run;
    const snapshot = vm.aiSnapshot();
    assert.equal(snapshot.suggestionsLoading, false);
    snapshot.suggestions[0].title = 'changed';
    snapshot.suggestions[0].evidence[0].title = 'changed';
    assert.equal(vm.aiSnapshot().suggestions[0].title, 'title');
    assert.equal(vm.aiSnapshot().suggestions[0].evidence[0].title, 'evidence');
    snapshot.suggestions.length = 0;
    assert.equal(vm.aiSnapshot().suggestions.length, 1);
  }],
  ['HOME-VM-18 home projection keeps collections and avatar versions across profile updates', () => {
    const initial = { home: { id: 'first' }, collections: [{ id: 'collection' }], avatarVersions: [{ id: 'avatar' }] };
    const vm = new MainHomeViewModel({ loadHomeProjection: () => initial,
      loadHomeProfile: () => ({ id: 'next' }), setRecommendationCompleted: () => ({ id: 'completed' }) });
    vm.load();
    vm.loadProfile();
    assert.equal(vm.homeProjection().home.id, 'next');
    vm.setRecommendationCompleted('r', true);
    const snapshot = vm.homeProjection();
    assert.equal(snapshot.home.id, 'completed');
    snapshot.collections.length = 0;
    assert.equal(vm.homeProjection().collections.length, 1);
    assert.equal(vm.homeProjection().avatarVersions.length, 1);
  }],
  ['HOME-VM-19 projection does not share nested data with its source or callers', () => {
    const input = { home: { domains: [{ claims: ['original'] }] },
      collections: [{ groups: [{ events: [{ galleryDetails: [{ tags: ['tag'] }] }] }] }],
      avatarVersions: [{ profileSnapshot: { domains: [{ claims: ['avatar'] }] } }] };
    const vm = new MainHomeViewModel({ loadHomeProjection: () => input });
    vm.load();
    input.home.domains[0].claims[0] = 'source';
    const view = vm.homeProjection();
    view.collections[0].groups[0].events[0].galleryDetails[0].tags[0] = 'caller';
    view.avatarVersions[0].profileSnapshot.domains[0].claims[0] = 'caller';
    const fresh = vm.homeProjection();
    assert.equal(fresh.home.domains[0].claims[0], 'original');
    assert.equal(fresh.collections[0].groups[0].events[0].galleryDetails[0].tags[0], 'tag');
    assert.equal(fresh.avatarVersions[0].profileSnapshot.domains[0].claims[0], 'avatar');
  }],
  ['HOME-VM-15 comfort snapshot isolates concerns and nested evidence', async () => {
    const concern = { id: 'one', title: 'title', summary: 'summary', opening: 'opening', category: 'life',
      evidence: [{ ref: 'ref', kind: 'kind', title: 'evidence', summary: 'summary', meta: 'meta' }] };
    const vm = new MainHomeViewModel({ queryEvents: () => [{ id: 'event' }] },
      { concerns: async () => [concern], cancelAll() {} }, () => ({ load: () => null, save() {} }));
    await vm.runComfortRefresh('/user', new Date(), 'today', false, () => 'id', () => {}, () => {}, () => {});
    const snapshot = vm.aiSnapshot();
    snapshot.concerns[0].title = 'changed';
    snapshot.concerns[0].evidence[0].title = 'changed';
    assert.equal(vm.aiSnapshot().concerns[0].title, 'title');
    assert.equal(vm.aiSnapshot().concerns[0].evidence[0].title, 'evidence');
  }],
  ['HOME-VM-16 refresh results cannot mutate committed suggestion state', async () => {
    const suggestion = { id: 'one', title: 'title', task: 'task', reason: 'reason', category: 'news',
      evidence: [{ ref: 'ref', kind: 'kind', title: 'evidence', summary: 'summary', meta: 'meta' }] };
    const vm = new MainHomeViewModel({ queryEvents: () => [{ id: 'event' }] },
      { ensureReady() {}, suggest: async () => [suggestion], cancelAll() {} });
    const result = await vm.runSuggestionRefresh([], 'today', () => 'id', items => {
      items[0].title = 'callback';
      items[0].evidence[0].title = 'callback';
    }, () => {});
    suggestion.title = 'provider';
    result[0].evidence[0].title = 'return';
    assert.equal(vm.aiSnapshot().suggestions[0].title, 'title');
    assert.equal(vm.aiSnapshot().suggestions[0].evidence[0].title, 'evidence');
  }],
  ['HOME-VM-17 comfort callbacks and results cannot mutate committed state', async () => {
    const concern = { id: 'one', title: 'title', summary: 'summary', opening: 'opening', category: 'life',
      evidence: [{ ref: 'ref', kind: 'kind', title: 'evidence', summary: 'summary', meta: 'meta' }] };
    const vm = new MainHomeViewModel({ queryEvents: () => [{ id: 'event' }] },
      { concerns: async () => [concern], cancelAll() {} }, () => ({ load: () => null, save() {} }));
    const result = await vm.runComfortRefresh('/user', new Date(), 'today', true, () => 'id', () => {},
      value => { value.concerns[0].title = 'callback'; }, () => {});
    concern.title = 'provider';
    result.concerns[0].evidence[0].title = 'return';
    assert.equal(vm.aiSnapshot().concerns[0].title, 'title');
    assert.equal(vm.aiSnapshot().concerns[0].evidence[0].title, 'evidence');
  }],
  ['HOME-VM-10 comfort results publish before reentrant refresh', async () => {
    const pending = [], displayed = [], lifecycle = [];
    const ai = { concerns: () => new Promise(resolve => pending.push(resolve)), cancelAll() {} };
    const vm = new MainHomeViewModel({ queryEvents: () => [{ id: 'one' }] }, ai,
      () => ({ load: () => null, save() {} }),
      { clear() { lifecycle.push('clear'); }, cancelPending() { lifecycle.push('cancel'); } });
    let second;
    const run = listener => vm.runComfortRefresh('/user', new Date('2026-01-01T00:00:00Z'), '2026-01-01', true,
      () => 'id', () => {}, result => displayed.push(result.concerns[0].id), listener);
    const first = run(state => { if (!state.loading) second = run(() => {}); });
    pending[0]([{ id: 'first' }]);
    await first;
    pending[1]([{ id: 'second' }]);
    await second;
    assert.deepEqual(displayed, ['first', 'second']);
    assert.deepEqual(lifecycle, ['clear', 'clear']);
    vm.invalidateAi();
    assert.deepEqual(lifecycle, ['clear', 'clear', 'cancel']);
  }],
  ['HOME-VM-13 invalidation during readiness or query prevents suggestion requests', async () => {
    let vm, phase = 'ready', queries = 0, requests = 0;
    const ai = { ensureReady() { if (phase === 'ready') vm.invalidateAi(); }, cancelAll() {},
      suggest: async () => { requests++; return []; } };
    vm = new MainHomeViewModel({ queryEvents: () => { queries++; if (phase === 'query') vm.invalidateAi(); return []; } }, ai);
    const run = () => vm.runSuggestionRefresh([], '2026-01-01', () => 'id', () => {}, () => {});
    assert.equal(await run(), null);
    assert.equal(queries, 0);
    phase = 'query';
    assert.equal(await run(), null);
    assert.equal(queries, 1);
    assert.equal(requests, 0);
  }],
  ['HOME-VM-12 conversation cannot start during invalidation or after disposal', async () => {
    let vm, nested, calls = 0;
    const ai = { ensureReady() { calls++; }, reply: async () => { calls++; return {}; },
      cancelAll() { nested = vm.replyToConcern({}, [], new Date(0), '1970-01-01'); } };
    vm = new MainHomeViewModel({ queryEvents: () => [] }, ai);
    vm.invalidateAi();
    await assert.rejects(nested, /取消/);
    assert.equal(calls, 0);
    vm.dispose();
    await assert.rejects(nested, /取消/);
    await assert.rejects(vm.replyToConcern({}, [], new Date(0), '1970-01-01'), /取消/);
    assert.equal(calls, 0);
  }],
  ['HOME-VM-11 cancellation cannot start new work before cleanup completes', async () => {
    let vm, nested, starts = 0;
    const ai = { ensureReady() {}, suggest: async () => { starts++; return []; },
      cancelAll() { nested = vm.runSuggestionRefresh([], '2026-01-01', () => 'id', () => {}, () => {}); } };
    vm = new MainHomeViewModel({ queryEvents: () => [] }, ai);
    vm.invalidateAi();
    assert.equal(await nested, null);
    assert.equal(starts, 0);
    assert.deepEqual(await vm.runSuggestionRefresh([], '2026-01-01', () => 'id', () => {}, () => {}), []);
    assert.equal(starts, 1);
  }],
  ['HOME-VM-07 invalidation cancels old work before notifying reentrant refresh', async () => {
    const pending = [], active = new Set(), states = [];
    const ai = { concerns: () => new Promise((resolve, reject) => {
      const work = { resolve, reject }; pending.push(work); active.add(work);
    }), cancelAll() { for (const work of active) work.reject(new Error('cancelled')); active.clear(); } };
    const vm = new MainHomeViewModel({ queryEvents: () => [{ id: 'one' }] }, ai,
      () => ({ load: () => null, save() {} }));
    let second;
    const run = listener => vm.runComfortRefresh('/user', new Date('2026-01-01T00:00:00Z'), '2026-01-01', true,
      () => 'id', () => {}, () => {}, listener);
    const first = run(state => { states.push(state); if (!state.loading) second = run(next => states.push(next)); });
    vm.invalidateAi();
    assert.equal(pending.length, 2);
    assert.equal(await first, null);
    pending[1].resolve([{ id: 'new' }]);
    assert.equal((await second).concerns[0].id, 'new');
    assert.equal(states.at(-1).loading, false);
  }],
  ['HOME-BOUNDARY-02 raw home AI operations remain private', async () => {
    const source = await fs.readFile(new URL('../entry/src/main/ets/services/home/MainHomeViewModel.ets', import.meta.url), 'utf8');
    for (const name of ['runCurrentSuggestionRefresh', 'runCurrentComfortRefresh', 'refreshComfortConcerns',
      'runSuggestionRefresh', 'runComfortRefresh', 'ensureAiReady', 'suggest', 'concerns', 'reply', 'replyToConcern',
      'currentAiGeneration', 'acceptsAiResult', 'nextSuggestionBatchId', 'nextComfortBatchId']) {
      assert.match(source, new RegExp('\\bprivate\\s+(?:async\\s+)?' + name + '\\s*\\('), name);
    }
  }],
  ['HOME-VM-25 injected authorization is consulted for home commands', async () => {
    const prompts = [];
    const access = { ensure: show => { prompts.push(show); return false; } };
    const vm = new MainHomeViewModel({}, null, null, null, { nowMs: () => 0 }, null, access);
    let starts = 0;
    vm.runCurrentSuggestionRefresh = async () => { starts++; return []; };
    vm.runCurrentComfortRefresh = async () => { starts++; return null; };
    const callbacks = { snapshot() {}, completed() {}, failed() {} };
    await vm.executeSuggestionRefresh([], callbacks, true);
    await vm.executeComfortRefresh('/user', false, callbacks, false);
    await assert.rejects(vm.replyToCurrentConcern({}, []), /login required/);
    assert.deepEqual(prompts, [true, false, true]);
    assert.equal(starts, 0);
  }],
  ['HOME-VM-24 missing authorization cannot start home AI commands', async () => {
    const vm = new MainHomeViewModel({}, null, null, null, { nowMs: () => 0 });
    let starts = 0;
    vm.runCurrentSuggestionRefresh = async () => { starts++; return []; };
    vm.runCurrentComfortRefresh = async () => { starts++; return null; };
    vm.replyToConcern = async () => { starts++; return {}; };
    const callbacks = { snapshot() {}, completed() {}, failed() {} };
    await vm.executeSuggestionRefresh([], callbacks, true);
    await vm.executeComfortRefresh('/user', false, callbacks, true);
    await assert.rejects(vm.replyToCurrentConcern({}, []), /login required/);
    assert.equal(starts, 0);
  }],
  ['HOME-VM-23 authorization refusal or invalidation never starts home AI commands', async () => {
    let vm;
    const access = { ensure: () => false };
    vm = new MainHomeViewModel({}, null, null, null, null, null, access);
    let starts = 0;
    vm.runCurrentSuggestionRefresh = async () => { starts++; return []; };
    vm.runCurrentComfortRefresh = async () => { starts++; return null; };
    const callbacks = { snapshot() {}, completed() {}, failed() {} };
    await vm.executeSuggestionRefresh([], callbacks, true);
    await vm.executeComfortRefresh('/user', false, callbacks, true);
    access.ensure = () => { vm.invalidateAi(); return true; };
    await vm.executeSuggestionRefresh([], callbacks, true);
    await vm.executeComfortRefresh('/user', false, callbacks, true);
    assert.equal(starts, 0);
  }],
  ['HOME-VM-21 suggestion command suppresses stale completion and failure', async () => {
    const vm = new MainHomeViewModel({}, null, null, null, null, null, { ensure: () => true });
    let resolve, reject;
    const events = [];
    const callbacks = { snapshot: () => {}, completed: items => events.push(items), failed: error => events.push(error.message) };
    vm.runCurrentSuggestionRefresh = () => new Promise((ok, fail) => { resolve = ok; reject = fail; });
    let work = vm.executeSuggestionRefresh([], callbacks, true);
    vm.invalidateAi(); resolve([{ id: 'old' }]);
    await work;
    work = vm.executeSuggestionRefresh([], callbacks, true);
    vm.invalidateAi(); reject(new Error('late'));
    await work;
    assert.deepEqual(events, []);
  }],
  ['HOME-VM-22 comfort command publishes current result and current error', async () => {
    const vm = new MainHomeViewModel({}, null, null, null, null, null, { ensure: () => true });
    const events = [];
    const callbacks = { snapshot: () => {}, completed: result => events.push(result.source), failed: error => events.push(error.message) };
    vm.runCurrentComfortRefresh = async () => ({ concerns: [], clearConversation: false, source: 'cache', eventCount: 0 });
    await vm.executeComfortRefresh('/user', false, callbacks, true);
    vm.runCurrentComfortRefresh = async () => { throw new Error('failed'); };
    await vm.executeComfortRefresh('/user', false, callbacks, true);
    assert.deepEqual(events, ['cache', 'failed']);
  }],
  ['HOME-VM-20 invalidation during conversation cleanup prevents stale publication', async () => {
    let vm, published = 0;
    const ai = { concerns: async () => [{ id: 'old' }], cancelAll() {} };
    vm = new MainHomeViewModel({ queryEvents: () => [{ id: 'one' }] }, ai,
      () => ({ load: () => null, save() {} }), { clear: () => vm.invalidateAi(), cancelPending() {} });
    const result = await vm.runComfortRefresh('/user', new Date('2026-01-01T00:00:00Z'), '2026-01-01', true,
      () => 'id', () => {}, () => { published++; }, () => {});
    assert.equal(result, null);
    assert.equal(published, 0);
    assert.deepEqual(vm.aiSnapshot().concerns, []);
  }],
  ['HOME-VM-06 comfort state rejects overlap and isolates cancelled refreshes', async () => {
    const pending = [], states = [], saved = [];
    const ai = { concerns: () => new Promise(resolve => pending.push(resolve)), cancelAll() {} };
    const vm = new MainHomeViewModel({ queryEvents: () => [{ id: 'one' }] }, ai,
      () => ({ load: () => null, save: (...args) => saved.push(args) }));
    const run = () => vm.runComfortRefresh('/user', new Date('2026-01-01T00:00:00Z'), '2026-01-01', true,
      () => 'id', () => {}, () => {}, state => states.push(state));
    const first = run();
    assert.equal(await run(), null);
    assert.equal(pending.length, 1);
    vm.invalidateAi();
    const second = run();
    pending[0]([{ id: 'old' }]);
    assert.equal(await first, null);
    assert.equal(states.at(-1).loading, true);
    pending[1]([{ id: 'new' }]);
    assert.equal((await second).concerns[0].id, 'new');
    assert.equal(states.at(-1).loading, false);
    assert.equal(saved.length, 1);
  }],
  ['HOME-VM-05 comfort refresh handles cache, empty input and cancellation', async () => {
    let events = [{ id: 'one' }], saved = [], resolve;
    let cached = { schema: 'home-comfort-v1', day: '2026-01-01', input: '2026-01-01:1', concerns: [{ id: 'cached' }] };
    const data = { queryEvents: () => events };
    const ai = { concerns: () => new Promise(r => { resolve = r; }), cancelAll() {} };
    const vm = new MainHomeViewModel(data, ai, () => ({ load: () => cached, save: (...args) => saved.push(args) }));
    const day = new Date('2026-01-01T00:00:00Z');
    const hit = await vm.refreshComfortConcerns('/user', day, '2026-01-01', false, () => 'id', () => {});
    assert.equal(hit.source, 'cache');
    assert.equal(hit.clearConversation, false);
    events = [];
    const empty = await vm.refreshComfortConcerns('/user', day, '2026-01-01', false, () => 'id', () => {});
    assert.equal(empty.source, 'empty');
    assert.equal(empty.clearConversation, true);
    assert.equal(saved.length, 1);
    events = [{ id: 'one' }]; cached = null;
    const pending = vm.refreshComfortConcerns('/user', day, '2026-01-01', true, () => 'id', () => {});
    vm.invalidateAi();
    resolve([{ id: 'late' }]);
    assert.equal(await pending, null);
    assert.equal(saved.length, 1);
  }],
  ['HOME-VM-04 comfort cache uses injected storage for the requested directory', async () => {
    const calls = [];
    const snapshot = { schema: 'home-comfort-v1', day: '2026-01-01', input: 'input', concerns: [] };
    const vm = new MainHomeViewModel({}, null, dir => ({
      load(day) { calls.push(['load', dir, day]); return snapshot; },
      save(day, input, concerns) { calls.push(['save', dir, day, input, concerns]); }
    }));
    assert.equal(vm.loadComfortCache('/user', '2026-01-01'), snapshot);
    vm.saveComfortCache('/user', '2026-01-01', 'input', []);
    assert.deepEqual(calls, [['load', '/user', '2026-01-01'], ['save', '/user', '2026-01-01', 'input', []]]);
  }],
  ['HOME-VM-01 profile and recommendation actions use the data port', async () => {
    const profile = { recommendations: [] };
    const calls = [];
    const vm = new MainHomeViewModel({
      loadHomeProjection() { return null; },
      loadHomeProfile() { calls.push('load'); return profile; },
      setRecommendationCompleted(id, completed) { calls.push(`${id}:${completed}`); return profile; }
    });
    assert.equal(vm.loadProfile(), profile);
    assert.equal(vm.setRecommendationCompleted('item', true), profile);
    assert.deepEqual(calls, ['load', 'item:true']);
  }],
  ['HOME-VM-02 event queries distinguish empty results and read failure', async () => {
    let options;
    let result = [];
    const vm = new MainHomeViewModel({ queryEvents(value) { options = value; return result; } });
    assert.deepEqual(vm.recentSuggestionEvents(), []);
    assert.equal(options.limit, 72);
    assert.deepEqual(vm.recentComfortEvents(new Date('2026-01-07T00:00:00Z')), []);
    assert.equal(options.startDate, '2026-01-01');
    assert.equal(options.endDate, '2026-01-07');
    assert.deepEqual(options.workflowSceneIds, [3]);
    result = null;
    assert.throws(() => vm.recentComfortEvents(new Date()));
    assert.deepEqual(vm.recentSuggestionEvents(), []);
  }],
  ['MCP-POLICY-01 mcp tools are denied by default and matched by glob', async () => {
    const { mcpToolAllowed } = globalThis.__mcpPolicy;
    assert.equal(mcpToolAllowed('web_search', undefined), false, 'undeclared agent gets nothing');
    assert.equal(mcpToolAllowed('web_search', []), false, 'empty pattern list denies all');
    assert.equal(mcpToolAllowed('web_search', ['*search*']), true);
    assert.equal(mcpToolAllowed('tavily_search_news', ['*search*']), true);
    assert.equal(mcpToolAllowed('SEARCH_x', ['*search*']), true, 'case-insensitive');
    assert.equal(mcpToolAllowed('save_meal', ['*search*']), false, 'non-matching tool denied');
    assert.equal(mcpToolAllowed('anything', ['*']), true, 'explicit wildcard allows all');
    assert.equal(mcpToolAllowed('', ['*']), false, 'empty tool name denied');
    assert.equal(mcpToolAllowed('a.c', ['a.c']), true, 'dot is literal');
    assert.equal(mcpToolAllowed('abc', ['a.c']), false, 'dot does not act as regex any');
    assert.equal(mcpToolAllowed('abc', ['a?c']), true); assert.equal(mcpToolAllowed('abc', ['a?']), false);
    assert.equal(mcpToolAllowed('web_search', ['query_*', '*search']), true); assert.equal(mcpToolAllowed('other', ['query_*', '*search']), false);
  }],
  ['MCP-POLICY-02 prepareSpec filters mcp tools by declaration and keeps other spec fields', async () => {
    const runtimeSource = await fs.readFile(new URL('../entry/src/main/ets/agent-core/runtime/AgentRuntime.ts', import.meta.url), 'utf8');
    const start = runtimeSource.indexOf('  private async prepareSpec(');
    const end = runtimeSource.indexOf('  private async disposeMcp(', start);
    assert.ok(start >= 0 && end > start);
    const typesSource = await fs.readFile(new URL('../entry/src/main/ets/agent-core/runtime/AgentRuntimeTypes.ts', import.meta.url), 'utf8');
    const cs = typesSource.indexOf('export function copyAgentRuntimeSpec('), ce = typesSource.indexOf('export interface AgentRunRequest');
    const copyFn = stripTypeScriptTypes(typesSource.slice(cs, ce).replace(/export /, '') + '\nexport { copyAgentRuntimeSpec };', { mode: 'strip' });
    const { copyAgentRuntimeSpec } = await import(`data:text/javascript;base64,${Buffer.from(copyFn).toString('base64')}`);
    const code = stripTypeScriptTypes(`const mcpToolAllowed = globalThis.__mcpPolicy.mcpToolAllowed; const copyAgentRuntimeSpec = globalThis.__copySpec;\n` +
      `class T { constructor(deps) { this.deps = deps; } ${runtimeSource.slice(start, end)} }\nexport { T };`, { mode: 'strip' });
    globalThis.__copySpec = copyAgentRuntimeSpec;
    const { T } = await import(`data:text/javascript;base64,${Buffer.from(code).toString('base64')}`);
    const catalog = { listTools: async () => ['web_search', 'tavily_search', 'save_note', 'search_images'].map(n => ({ definition: { name: n } })) };
    const base = { systemPrompt: 'p', model: 'm', maxTokens: 1, temperature: 0, maxIterations: 3, stream: true, tools: [{ definition: { name: 'save_meal' } }], plugins: [], toolTimeoutMs: 30000 };
    const undeclared = await new T({ mcpCatalog: catalog }).prepareSpec(base, {});
    assert.deepEqual(undeclared.tools.map(t => t.definition.name), ['save_meal'], 'undeclared agent: no mcp tools');
    assert.equal(undeclared.toolTimeoutMs, 30000);
    const declared = await new T({ mcpCatalog: catalog }).prepareSpec({ ...base, mcpTools: ['*search*'] }, {});
    assert.deepEqual(declared.tools.map(t => t.definition.name), ['save_meal', 'web_search', 'tavily_search', 'search_images'], 'only matching mcp tools appended');
    assert.equal(declared.toolTimeoutMs, 30000, 'other spec fields preserved');
    assert.deepEqual(declared.mcpTools, ['*search*'], 'mcpTools preserved');
    const noCatalog = await new T({}).prepareSpec({ ...base, mcpTools: ['*'] }, {});
    assert.deepEqual(noCatalog.tools.map(t => t.definition.name), ['save_meal'], 'no catalog: unchanged');
  }],


  ['IMG-BUDGET-01 applyCloudImageBudget is the single image-budget implementation at the single cloud exit', async () => {
    const root = new URL('../entry/src/main/ets/', import.meta.url);
    // 1) 纯函数行为：按实际送出张数计预算
    const policySrc = (await fs.readFile(new URL('domain/chat/ChatImagePolicy.ets', root), 'utf8')).replace(/^import .*$/mg, '');
    const policy = await import(`data:text/javascript;base64,${Buffer.from(stripTypeScriptTypes(policySrc, { mode: 'strip' })).toString('base64')}`);
    const img = (u) => ({ type: 'image_url', image_url: { url: u } });
    const txt = (t) => ({ type: 'text', text: t });
    const u = (t, urls) => ({ role: 'user', content: [txt(t), ...urls.map(img)] });
    const plain = (t) => ({ role: 'user', content: t });
    const imgs = (m) => Array.isArray(m.content) ? m.content.filter(p => p.type === 'image_url').length : 0;
    const total = (ms) => ms.reduce((s, m) => s + imgs(m), 0);
    const sent = (ms) => { const o = policy.applyCloudImageBudget(ms); return [o.map(imgs), total(o)]; };
    assert.deepEqual(sent([u('a', ['u1'])]), [[1], 1]);
    assert.deepEqual(sent([u('a', ['h1']), plain('b'), u('c', ['u1'])]), [[0, 0, 1], 1], 'history image dropped');
    assert.deepEqual(sent([u('c', ['u1', 'u2'])]), [[1], 1], 'multi-image turn keeps newest');
    // 回归：同一张图出现在多条消息里，按"不同 URL 数"计预算会只扣 1 次却送出多张 → 服务端 400
    assert.deepEqual(sent([u('a', ['x']), u('c', ['x'])]), [[0, 1], 1], 'same image twice must still send exactly 1');
    assert.deepEqual(sent([u('a', ['x']), plain('b'), u('c', ['x']), u('d', ['x'])]), [[0, 0, 0, 1], 1], 'same image 3x still 1');
    assert.deepEqual(sent([plain('a'), plain('b')]), [[0, 0], 0]);
    const toolMsg = { role: 'user', content: [txt('q'), img('h1')], tool_call_id: 'call_1', name: 'save_meal', tool_calls: [{ id: 'c', type: 'function', function: { name: 'save_meal', arguments: '{}' } }] };
    const dropped = policy.applyCloudImageBudget([toolMsg, u('c', ['u1'])])[0];
    assert.equal(dropped.tool_call_id, 'call_1'); assert.equal(dropped.name, 'save_meal'); assert.equal(dropped.tool_calls.length, 1);
    assert.ok(dropped.content[0].text.endsWith(policy.CHAT_HISTORY_IMAGE_PLACEHOLDER), 'placeholder appended');
    const imageOnly = policy.applyCloudImageBudget([{ role: 'user', content: [img('h1')] }, u('c', ['u1'])])[0];
    assert.deepEqual(imageOnly.content.map(p => p.type), ['text'], 'image-only message stays a valid text part');
    const untouched = [u('a', ['u1'])]; assert.equal(policy.applyCloudImageBudget(untouched)[0], untouched[0], 'no-op keeps identity');
    // 2) 单一底座：唯一调用点 = CloudModelClient.buildChatRequestBody；上层路径不得再各自裁剪
    const client = await fs.readFile(new URL('utils/CloudModelClient.ets', root), 'utf8');
    assert.ok(client.includes('import { applyCloudImageBudget }'), 'client imports the budget');
    assert.ok(/messages:\s*applyCloudImageBudget\(/.test(client), 'buildChatRequestBody applies budget to requestBody.messages');
    assert.equal((client.match(/applyCloudImageBudget\(/g) || []).length, 1, 'client calls budget exactly once');
    const toOptions = await fs.readFile(new URL('adapters/agent/AgentRuntimeAdapters.ets', root), 'utf8');
    assert.ok(!toOptions.includes('CHAT_CLOUD_IMAGE_MAX_COUNT') && !/applyCloudImageBudget\(/.test(toOptions), 'toOptions must not budget on its own');
    const ctx = await fs.readFile(new URL('usecases/chat/ChatImageContextUseCase.ets', root), 'utf8');
    assert.ok(!ctx.includes('CHAT_CLOUD_IMAGE_MAX_COUNT') && !/applyCloudImageBudget\(/.test(ctx), 'ChatImageContextUseCase must not budget on its own');
    const react = await fs.readFile(new URL('utils/ChatReactAgent.ets', root), 'utf8');
    assert.ok(!react.includes('CHAT_CLOUD_IMAGE_MAX_COUNT') && !/applyCloudImageBudget\(/.test(react), 'ChatReactAgent must not budget on its own');
  }],

  ['AGENT-FACTS-01 ask_sub_agent payload carries facts and meal_saved so the main agent cannot be fooled by a verbal "saved"', async () => {
    const makeTool = (runtimePrompt) => {
      const runtime = { setEventSink() {}, async retryResourceCleanup() {}, async prompt(request) { return runtimePrompt(request); } };
      const target = new TestRuntimeAgentTarget({ id: 'health', displayName: 'Health', description: '', sessionStore: {} },
        { model: 'm', tools: [] }, runtime, { create: input => input }, { now: () => 123 });
      const tool = createAskAgentTool({ list: () => [target], get: () => target });
      const adapter = new TestChatToolRuntimeAdapter(tool, { filesDir: '/files', sessionId: 's', userMessage: 'q' });
      adapter.setContext({ filesDir: '/files', sessionId: 's', userMessage: '记录这餐', imageDataUrls: [] });
      return (args) => adapter.execute('call', JSON.stringify(args), new LoopCancellationToken()).then(r => JSON.parse(r.content));
    };
    // 1) 子 Agent 口头宣称"已保存"，但没有任何真实工具事实 → meal_saved 必须为 false
    const verbalOnly = makeTool(async () => ({ content: '✅ 已成功保存这餐！', finishReason: 'stop', iterations: 1, toolCallCount: 0, toolFacts: [] }));
    const r1 = await verbalOnly({ agent_id: 'health', task: '记录这餐' });
    assert.equal(r1.ok, true); assert.equal(r1.meal_saved, false, 'verbal "saved" without facts must not count');
    assert.deepEqual(r1.facts, []);
    // 2) 调了 save_meal 但返回 ok:false（例如缺热量被退回） → 仍为 false
    const failedSave = makeTool(async () => ({ content: '已保存', finishReason: 'stop', iterations: 2, toolCallCount: 1,
      toolFacts: [{ toolName: 'save_meal', toolCallId: 'c1', success: true, content: JSON.stringify({ ok: false, message: '缺少热量估算' }) }] }));
    const r2 = await failedSave({ agent_id: 'health', task: '记录这餐' });
    assert.equal(r2.meal_saved, false, 'ok:false tool result is not a saved meal');
    // 3) 真实 save_meal ok + record.id → true，且 facts 原样透传（不经模型）
    const realSave = makeTool(async () => ({ content: '已保存', finishReason: 'stop', iterations: 2, toolCallCount: 1,
      toolFacts: [{ toolName: 'save_meal', toolCallId: 'c2', success: true, content: JSON.stringify({ ok: true, record: { id: 'meal-1' } }) }] }));
    const r3 = await realSave({ agent_id: 'health', task: '记录这餐' });
    assert.equal(r3.meal_saved, true);
    assert.equal(r3.facts.length, 1); assert.equal(r3.facts[0].toolName, 'save_meal'); assert.equal(r3.facts[0].toolCallId, 'c2');
    // 4) 旧 target 不返回 toolFacts（undefined） → 容错为空，不抛错
    const legacy = makeTool(async () => ({ content: 'ok', finishReason: 'stop', iterations: 1, toolCallCount: 0 }));
    const r4 = await legacy({ agent_id: 'health', task: 'q' });
    assert.equal(r4.ok, true); assert.deepEqual(r4.facts, []); assert.equal(r4.meal_saved, false);
    // 5) 工具 description 与主聊天路由指引块都必须告诉主 Agent 以 meal_saved 为准
    const desc = createAskAgentTool({ list: () => [], get: () => undefined }).description;
    assert.ok(desc.includes('meal_saved'), 'tool description mentions meal_saved');
    assert.ok(desc.includes('不要凭 answer 文本宣称已保存'), 'tool description: facts over answer text');
    const handle = { getDescriptor: () => ({ id: 'health', displayName: '健康助手', description: 'd' }) };
    const routingBlock = buildAgentRoutingPromptBlock({ list: () => [handle] });
    assert.ok(routingBlock.length > 0, 'routing prompt block is non-empty when an agent is registered');
    assert.ok(routingBlock.includes('meal_saved'), 'routing prompt block mentions meal_saved');
    assert.ok(routingBlock.includes('不以 answer 文本为准'), 'routing prompt block: facts over answer text');
    assert.equal(buildAgentRoutingPromptBlock({ list: () => [] }), '', 'no agents -> empty block (unchanged)');
  }],

  ['AGENT-FACTS-02 a meal record request that the sub-agent answers without any tool call is re-issued once, and the result states plainly whether a meal was saved', async () => {
    let prompts = [], answers = [];
    const runtime = { setEventSink() {}, async retryResourceCleanup() {}, async prompt(request) { prompts.push(request.text); return answers.shift(); } };
    const target = new TestRuntimeAgentTarget({ id: 'health', displayName: 'Health', description: '', sessionStore: {} },
      { model: 'm', tools: [] }, runtime, { create: input => input }, { now: () => 123 });
    const tool = createAskAgentTool({ list: () => [target], get: () => target });
    const adapter = new TestChatToolRuntimeAdapter(tool, { filesDir: '/files', sessionId: 's', userMessage: 'q' });
    adapter.setContext({ filesDir: '/files', sessionId: 's', userMessage: '确认记录这餐', imageDataUrls: [] });
    const run = (task) => adapter.execute('call', JSON.stringify({ agent_id: 'health', task }), new LoopCancellationToken()).then(r => JSON.parse(r.content));
    const verbal = { content: '[系统回执] 此前一次记录请求的保存结果：已保存 …\n✅ 记录成功！', finishReason: 'stop', iterations: 1, toolCallCount: 0, toolFacts: [] };
    const saved = { content: '已保存', finishReason: 'stop', iterations: 2, toolCallCount: 1,
      toolFacts: [{ toolName: 'save_meal', toolCallId: 'c9', success: true, content: JSON.stringify({ ok: true, record: { id: 'meal-9' } }) }] };
    // 1) 记录请求一次工具都没调用 → 补发一轮明确指令，完成事实按补发那一轮的真实工具返回判定
    answers = [verbal, saved];
    const retried = await run('确认记录这餐，食物：米饭');
    assert.equal(prompts.length, 2, 'the record request is re-issued once');
    assert.match(prompts[1], /save_meal/);
    assert.equal(retried.meal_saved, true); assert.equal(retried.facts[0].toolCallId, 'c9');
    assert.equal(retried.answer.includes('[系统回执]'), false, 'bookkeeping receipts never reach the main conversation');
    assert.match(retried.notice, /已真实返回保存成功/);
    // 2) 补发后仍未保存 → notice 直接写明没有保存，answer 里的回执字样被移除
    answers = [verbal, verbal];
    const stillNotSaved = await run('记录这一餐');
    assert.equal(stillNotSaved.meal_saved, false);
    assert.match(stillNotSaved.notice, /没有任何用餐记录被保存/);
    assert.equal(stillNotSaved.answer, '✅ 记录成功！');
    // 3) 非记录类请求不补发
    prompts = []; answers = [{ content: '报告如下', finishReason: 'stop', iterations: 1, toolCallCount: 0, toolFacts: [] }];
    const report = await run('查看本周健康报告');
    assert.equal(prompts.length, 1); assert.equal(report.notice, undefined);
  }],

  ['AGENT-FACTS-03 a fresh meal record request runs without conversation history, keeps its photo through the re-issue, and is not cut by the per-tool timeout', async () => {
    const requests = [];
    const verbal = { content: '✅ 记录成功！', finishReason: 'stop', iterations: 1, toolCallCount: 0, toolFacts: [] };
    const saved = { content: '已保存', finishReason: 'stop', iterations: 2, toolCallCount: 1,
      toolFacts: [{ toolName: 'save_meal', toolCallId: 'c3', success: true, content: JSON.stringify({ ok: true, record: { id: 'meal-3' } }) }] };
    const make = history => {
      const store = { async adoptImages(paths) { return paths.map(p => 'file:///health/assets/' + p.split('/').pop()); }, async loadHistory() { return history; } };
      const runtime = { setEventSink() {}, async retryResourceCleanup() {}, async prompt(request) { requests.push(request); return answers.shift(); } };
      const target = new TestRuntimeAgentTarget({ id: 'health', displayName: 'Health', description: '', sessionStore: store }, { model: 'm', tools: [] }, runtime, { create: input => input });
      const adapter = new TestChatToolRuntimeAdapter(createAskAgentTool({ list: () => [target], get: () => target }), { filesDir: '/files', sessionId: 's', userMessage: '' });
      adapter.setContext({ filesDir: '/files', sessionId: 's', userMessage: '帮我记录这一餐', imageDataUrls: ['data:image/jpeg;base64,AA'], imagePaths: ['file:///media/1.jpg'] });
      return async task => JSON.parse((await adapter.execute('call', JSON.stringify({ agent_id: 'health', task }), new LoopCancellationToken())).content);
    };
    const settled = [{ role: 'user', content: '帮我记录这一餐' }, { role: 'assistant', content: '[系统回执] 此前一次记录请求的保存结果：已保存 午餐（米饭）' },
      { role: 'assistant', content: '✅ 记录成功！' }];
    let answers = [verbal, saved];
    const outcome = await (await make(settled))('帮我记录这一餐');
    assert.equal(requests.length, 2, 'the request that produced no tool call is re-issued once');
    assert.deepEqual(requests.map(request => request.withoutHistory), [true, true], 'a self-contained record request never sees the old "saved" answers it would copy');
    assert.deepEqual(requests[0].imagePaths, ['file:///health/assets/1.jpg'], 'the photo of the request reaches the health agent');
    assert.deepEqual(requests[1].imagePaths, ['file:///health/assets/1.jpg'], 'the re-issued request carries the same photo');
    assert.match(requests[1].text, /刚才那条记录用餐的请求：帮我记录这一餐/, 'without history the re-issue repeats the original request');
    assert.equal(outcome.meal_saved, true);
    assert.equal(createAskAgentTool({ list: () => [], get: () => undefined }).timeoutMs, 0, 'a sub-agent run is bounded by the turn deadline, not by the per-tool timeout');
    const pending = [{ role: 'user', content: '记录用餐：中午吃了包子' },
      { role: 'assistant', content: '[系统待办] 上一条用餐记录请求还没有保存：无法确定用餐时间，已请用户补充。' },
      { role: 'assistant', content: '请问这餐是几点吃的？' }];
    answers = [saved];
    await (await make(pending))('记录用餐：用户答复这餐是中午 12:00 吃的，请记录');
    assert.equal(requests.length, 3);
    assert.equal(requests[2].withoutHistory, false, 'an answer to a pending question continues that conversation');
  }],

  ['CARD-FALLBACK-01 non-input card action must not leak the {input} template placeholder', async () => {
    // 模型漏写 input:true（或写了 {input} 却没标 input）→ 降级为普通按钮时必须剔除占位符
    const block = '```card\n' + JSON.stringify({ title: '记录午餐', text: 't', agent_id: 'health',
      actions: [ { label: '记录午餐', message: '记录午餐，食物：{input}，eaten_at=12:00' },
                 { label: '自己填写', input: true, placeholder: '食物', message: '记录午餐，食物：{input}' } ] }) + '\n```';
    const cards = globalThis.__actionCard.parseChatActionCards('x\n' + block + '\ny').cards;
    assert.equal(cards.length, 1);
    assert.equal(cards[0].actions[0].input, undefined, 'missing input:true degrades to plain button');
    assert.equal(cards[0].actions[0].message, '记录午餐，食物：，eaten_at=12:00', 'placeholder stripped from plain button');
    assert.equal(cards[0].actions[1].input, true, 'proper input action preserved');
    assert.equal(cards[0].actions[1].message, '记录午餐，食物：{input}', 'input action keeps its placeholder');
  }],
  ['ROUTING-QUERY-01 meal queries route to the health agent, not query_personal_memory', async () => {
    const root = new URL('../entry/src/main/ets/', import.meta.url);
    const handle = { getDescriptor: () => ({ id: 'health', displayName: '健康助手', description: 'd' }) };
    const block = buildAgentRoutingPromptBlock({ list: () => [handle] });
    assert.ok(/吃了什么/.test(block) && /查看餐食记录/.test(block), 'routing block covers meal QUERY intents, not only recording');
    assert.ok(/不在个人记忆里/.test(block), 'routing block states meals are not in personal memory');
    const memToolSrc = await fs.readFile(new URL('intelligence/IntelligenceDataAdapter.ets', root), 'utf8');
    assert.ok(/name: 'query_personal_memory'[\s\S]{0,400}ask_sub_agent/.test(memToolSrc), 'query_personal_memory description redirects meal queries to ask_sub_agent');
    // 反向指令不得把"查询餐食"排除在转交之外
    assert.ok(!/日程查询等常规任务不要转交[^。]*餐/.test(block), 'no rule excluding meal queries from handoff');
  }],
  ['TAB-CANCEL-01 chat appearance change must not run tab-change side effects (self-cancel)', async () => {
    const root = new URL('../entry/src/main/ets/', import.meta.url);
    const index = await fs.readFile(new URL('pages/Index.ets', root), 'utf8');
    const start = index.indexOf('private onChatAppearanceChanged(): void {');
    assert.ok(start >= 0);
    const end = index.indexOf('\n  }', start);
    const body = index.slice(start, end);
    assert.ok(!/onCurrentTabChanged\(\)/.test(body), 'appearance change must not invoke onCurrentTabChanged (it cancels the agent when tab !== Agents)');
    assert.ok(/updateCurrentWindow\(\)/.test(body), 'appearance change only refreshes the window');
    // tab 切换仍保留 cancelAgent（离开 Agents 页取消其任务是正确行为）
    const vm = await fs.readFile(new URL('services/home/MainPageViewModel.ets', root), 'utf8');
    assert.ok(/tab !== MainTabIndex\.Agents\) steps\.push\(actions\.cancelAgent\)/.test(vm), 'real tab change still cancels agent');
  }],

  ['NUTRITION-01 computeStats/templateAdvice are data-driven and honest about incomplete records', async () => {
    const root = new URL('../entry/src/main/ets/', import.meta.url);
    const src = (await fs.readFile(new URL('services/health/NutritionSummaryService.ets', root), 'utf8')).replace(/^import .*$/mg, '');
    const pick = (name) => { const a = src.indexOf('static ' + name + '('); let d = 0, st = src.indexOf('{', a), e = -1; for (let k = st; k < src.length; k++) { if (src[k] === '{') d++; else if (src[k] === '}') { d--; if (d === 0) { e = k + 1; break; } } } return src.slice(a, e); };
    const code = stripTypeScriptTypes(`const RECENT_MEAL_COUNT=6, PER_MEAL_REFERENCE_PROTEIN_G=25, PER_MEAL_REFERENCE_CALORIES=600, LOW_RATIO=0.7, MAX_ADVICE_LENGTH=80;
class NutritionSummaryService { ${pick('emptyStats')} ${pick('computeStats')} ${pick('templateAdvice')} } export { NutritionSummaryService };`, { mode: 'strip' });
    const { NutritionSummaryService: N } = await import(`data:text/javascript;base64,${Buffer.from(code).toString('base64')}`);
    const rec = (id, at, foods) => ({ id, eatenAt: at, createdAt: at, updatedAt: at, foods, category: 'lunch', attachments: [], source: 'chat', sourceKey: id });
    // 真机数据：最近 2 餐 protein 缺失 → 均值被拉低但"偏少"结论只在 ≥2 餐完整时才下
    let s = N.computeStats([rec('a', '2026-11-28T01:00:00.000Z', [{ calories: 100, protein: 2, fat: 1, carbs: 1 }]), rec('b', '2026-11-28T05:00:00.000Z', [{ calories: 100 }])]);
    assert.equal(s.mealCount, 2); assert.equal(s.incompleteCount, 1); assert.deepEqual(s.lowNutrients, [], '1 complete only -> no verdict');
    assert.ok(/营养信息不全/.test(N.templateAdvice(s)) && !/继续保持/.test(N.templateAdvice(s)), 'incomplete data must not claim "keep it up"');
    // 2 餐完整且低蛋白 → 判偏少，文案带真实均值
    let low = N.computeStats([rec('a', '2026-11-28T01:00:00.000Z', [{ calories: 300, protein: 8, fat: 10, carbs: 40 }]), rec('b', '2026-11-28T05:00:00.000Z', [{ calories: 280, protein: 10, fat: 9, carbs: 38 }])]);
    assert.deepEqual(low.lowNutrients, ['蛋白质', '热量']); assert.equal(low.avgProtein, 9);
    assert.ok(/蛋白质/.test(N.templateAdvice(low)) && /9g\/餐/.test(N.templateAdvice(low)), 'advice carries the real average, not a hardcoded food list');
    assert.ok(!/鸡蛋|鸡胸肉|豆制品/.test(N.templateAdvice(low)), 'no hardcoded food suggestions');
    // 充足 → 才说继续保持
    let ok = N.computeStats([1, 2, 3].map(i => rec('r' + i, '2026-11-28T0' + i + ':00:00.000Z', [{ calories: 650, protein: 35, fat: 22, carbs: 70 }])));
    assert.deepEqual(ok.lowNutrients, []); assert.ok(/继续保持/.test(N.templateAdvice(ok)));
    assert.equal(N.templateAdvice(N.emptyStats()).length > 0, true);
    // 只取最近 6 餐
    assert.equal(N.computeStats(Array.from({ length: 10 }, (_, i) => rec('m' + i, '2026-11-' + String(10 + i).padStart(2, '0') + 'T04:00:00.000Z', [{ calories: 100, protein: 5, fat: 1, carbs: 1 }]))).mealCount, 6);
    // MealScenario：写死的 add-protein 已删；规则 4 由 nutrition summary 驱动并声明按钮
    const scenario = await fs.readFile(new URL('recommend/meal/MealScenario.ets', root), 'utf8');
    assert.ok(!scenario.includes("'add-protein'") && !scenario.includes("'加点蛋白质？'") && !scenario.includes('鸡蛋、鸡胸肉、豆制品'), 'hardcoded add-protein rule removed (code, not comments)');
    assert.ok(/readNutritionSummary\(\)/.test(scenario), 'scenario reads the precomputed summary (no model call)');
    assert.ok(/kind: 'record_meal_photo'/.test(scenario) && /kind: 'record_meal_text'/.test(scenario), 'record-meal card declares its actions');
    // HomePage 按 actions.kind 渲染，不按 topic 写死新卡
    const home = await fs.readFile(new URL('pages/home/HomePage.ets', root), 'utf8');
    assert.ok(/item\.candidate\.actions/.test(home) && /action\.kind === 'record_meal_photo'/.test(home) && /action\.kind === 'record_meal_text'/.test(home), 'home renders by action kind');
    // hook 顺序：先 refresh 总结再刷推荐
    const index = await fs.readFile(new URL('pages/Index.ets', root), 'utf8');
    const hook = index.slice(index.indexOf('private onHealthMealsChanged(): void {'), index.indexOf('private creditMealLogFeedback'));
    assert.ok(hook.indexOf('refreshNutritionSummary') < hook.indexOf('refreshMomentRecommendations'), 'summary refreshed before recommendations');
  }],

  ['NUTRITION-UPDATE-01 health agent has an update tool so "backfill nutrition" is a real action, not a verbal claim', async () => {
    const root = new URL('../entry/src/main/ets/', import.meta.url);
    const toolsSrc = await fs.readFile(new URL('agents/health/HealthMealTools.ets', root), 'utf8');
    assert.ok(/name: 'update_meal_nutrition'/.test(toolsSrc), 'tool exists');
    assert.ok(/return \[save, query, update, saveWeight, report\]/.test(toolsSrc), 'save/query/update/weight/report tools are registered together');
    assert.ok(/gaps/.test(toolsSrc) && /const gaps: MealNutritionGap\[\]/.test(toolsSrc), 'query_meals reports which foods lack nutrition');
    // 补全走 save(updateId) 编辑路径：同 id 更新不做 sourceKey 重复检测、不触发疑似重复弹窗
    const store = await fs.readFile(new URL('services/health/MealRecordStore.ts', root), 'utf8');
    assert.ok(/beforeEdit === null[\s\S]{0,200}sourceKey/.test(store), 'edit path (beforeEdit) bypasses sourceKey dedupe');
    // prompt：补全流程与"以工具 ok 为准"
    const module = await fs.readFile(new URL('agents/health/HealthAgentModule.ets', root), 'utf8');
    assert.ok(/update_meal_nutrition/.test(module) && /不要没调用工具就宣称"已补全"/.test(module), 'prompt forbids verbal backfill');
    const host = await fs.readFile(new URL('agents/AgentHostTool.ets', root), 'utf8');
    assert.ok(/补全\/重新计算历史记录的营养/.test(host), 'main-agent routing hands backfill requests to health');
  }],

  ['HEALTH-ANALYSIS-01 the daily nutrition analysis reaches the diet tab through the agent workspace, with the model supplied at composition', async () => {
    const root = new URL('../entry/src/main/ets/', import.meta.url);
    const read = async rel => fs.readFile(new URL(rel, root), 'utf8');
    const service = await read('services/agent/AgentWorkspaceService.ets');
    assert.ok(/modelConfig\?: \(\) => CloudModelConfig/.test(service) && /gateway\?: MainCloudGateway/.test(service), 'the workspace config carries optional model access');
    assert.ok(/new DailyNutritionAnalysisService\(config\.gateway, config\.modelConfig\)/.test(service) &&
      /this\.dailyAnalysis\.analyse\(records, date\)/.test(service), 'the workspace service produces the analysis of the requested day');
    const composition = await read('composition/MainCompositionRoot.ets');
    assert.ok(/modelConfig: config, gateway: client/.test(composition), 'composition passes the configured gateway to the workspace');
    const index = await read('pages/Index.ets');
    assert.ok(/loadAnalysis: async \(date: string, canContinue\?: \(\) => boolean\)/.test(index) &&
      /this\.agentPageActions\.healthDailyAnalysis\(date\)/.test(index), 'Index loads the analysis of the selected day');
    const page = await read('pages/agents/AgentsPage.ets');
    assert.ok(/return this\.loadAnalysis\(date, \(\): boolean => this\.isActive && this\.detailVisible/.test(page), 'AgentsPage forwards the loader with its visibility guard');
    const panel = await read('components/health/HealthMealPanel.ets');
    assert.ok(/this\.analysis === null \? mealAdvice\(this\.today\.summary\) : this\.analysis\.summary/.test(panel),
      'the diet tab shows the analysis and keeps the rule-based text as the fallback');
    const asked = [];
    globalThis.HealthMealService = { forDirectory: () => ({ async list() { return [{ id: 'lunch' }]; } }) };
    globalThis.__dailyAnalysis = (records, date, owner) => { asked.push([records.map(record => record.id), date, owner.gateway, owner.config]); return { date: date, summary: 's', suggestions: [], generatedBy: 'model' }; };
    try {
      const gateway = {}, config = () => ({});
      const workspace = new AgentWorkspaceService({}, {}, { filesDir: '/data', cloudReady: () => true, gateway: gateway, modelConfig: config }, {});
      const analysis = await workspace.healthDailyAnalysis('2026-12-15');
      assert.equal(analysis.date, '2026-12-15');
      assert.deepEqual(asked, [[['lunch'], '2026-12-15', gateway, config]], 'the day\'s records and the configured model reach the analysis service');
    } finally { delete globalThis.HealthMealService; delete globalThis.__dailyAnalysis; }
  }],

  ['REC-ACTIONS-01 candidate actions survive the personal-intelligence pipeline (proposal -> RDB -> pool item)', async () => {
    // 第二次踩"逐字段手抄丢字段"：RecCandidate.actions 在 onTrigger 组 proposal 和 toPoolItem 重建 candidate 两处被丢
    const root = new URL('../entry/src/main/ets/', import.meta.url);
    const adapter = await fs.readFile(new URL('intelligence/IntelligenceRecommendationAdapter.ets', root), 'utf8');
    const mapping = await fs.readFile(new URL('intelligence/PiProposalMapping.ets', root), 'utf8');
    assert.ok(/actions: candidate\.actions/.test(mapping) && /piProposalOf\(inputs\[i\]\)/.test(adapter), 'the single proposal mapping copies candidate.actions into the proposal');
    assert.ok(/actions: card\.proposal\.actions/.test(adapter), 'toPoolItem copies proposal.actions back into the candidate');
    const recs = await fs.readFile(new URL('intelligence/IntelligenceRecommendations.ets', root), 'utf8');
    assert.ok(/interface IntelligenceProposal[\s\S]{0,300}actions\?: ProposalAction\[\]/.test(recs) && /PiCandidateAction as ProposalAction/.test(recs), 'IntelligenceProposal declares actions with the public PiCandidateAction contract');
    assert.ok(/JSON\.stringify\(proposal\)/.test(recs), 'proposal persisted whole (actions round-trips through RDB)');
    const types = await fs.readFile(new URL('recommend/RecTypes.ets', root), 'utf8');
    assert.ok(/interface RecCandidate[\s\S]{0,400}actions\?: RecCardAction\[\]/.test(types), 'RecCandidate declares actions');
    // actions 连丢三次后收敛：copyRecCandidate 是 RecCandidate 的唯一拷贝点，所有复制点必须用它
    assert.ok(/export function copyRecCandidate\(/.test(types) && /copy\.actions = c\.actions\.map\(/.test(types), 'copyRecCandidate copies actions');
    const vm = await fs.readFile(new URL('services/recommend/MainRecommendationViewModel.ets', root), 'utf8');
    assert.ok(/copyRecCandidate\(item\.candidate\)/.test(vm), 'copyItem uses the single copier (this is where actions died the 3rd time)');
    assert.ok(/= copyRecCandidate\(\{/.test(adapter), 'toPoolItem uses the single copier');
    // 身份不含文案：desc 参与 key 会让同一张卡每次记录都重复投递
    const keyFn = recs.slice(recs.indexOf('private proposalKey('), recs.indexOf('private async refreshDeliveredCardSnapshots'));
    assert.ok(!/proposal\.desc/.test(keyFn) && !/proposal\.reason/.test(keyFn), 'proposalKey excludes desc/reason');
    assert.ok(/refreshDeliveredCardSnapshots\(tx, now\)/.test(recs), 'delivered card snapshots are refreshed on evaluate');
    assert.ok(/DELETE FROM dongni_pi_cards/.test(recs), 'duplicate/expired un-fed-back cards are pruned');
  }],

  ['DESKTOP-CARD-01 HarmonyOS form card is registered, three rows 40/40/20, no send button, read-only snapshot', async () => {
    const root = new URL('../entry/src/main/', import.meta.url);
    const read = async (rel) => fs.readFile(new URL(rel, root), 'utf8');
    // 注册三件套：module.json5 form ability + form_config + 卡面页
    const module = await read('module.json5');
    assert.ok(/"name":\s*"DesktopCardFormAbility"[\s\S]{0,200}"type":\s*"form"/.test(module), 'form extension registered');
    assert.ok(module.includes('"resource": "$profile:form_config"'), 'form_config referenced');
    const config = JSON.parse(await read('resources/base/profile/form_config.json'));
    assert.equal(config.forms.length, 1);
    assert.equal(config.forms[0].defaultDimension, '4*4');
    assert.deepEqual(config.forms[0].supportDimensions, ['4*4'], 'only 4*4 is offered');
    assert.equal(config.forms[0].updateDuration, 0, 'no periodic refresh: card only reads what App precomputed');
    assert.ok(config.forms[0].src.endsWith('pages/card/DesktopCardPage.ets'));
    // 卡面：三行 40/40/20，无发送钮，输入栏点击 router 拉起 App（卡片进程无键盘）
    const page = await read('ets/pages/card/DesktopCardPage.ets');
    assert.equal((page.match(/\.layoutWeight\(40\)/g) || []).length, 2, 'two rows at 40%');
    assert.equal((page.match(/\.layoutWeight\(20\)/g) || []).length, 1, 'one row at 20%');
    assert.ok(!/'发送'/.test(page), 'no send button on the card');
    assert.ok(/openApp\('chat'\)/.test(page) && /openApp\('attach'\)/.test(page), 'input bar / + are router entry points');
    assert.ok(/'action':\s*'message'/.test(page), 'feedback uses message (does not wake the App)');
    // FormExtension：onAddForm 同步出卡、onFormEvent 只处理 feedback、不跑模型
    const ext = await read('ets/entryformability/EntryFormAbility.ets');
    assert.ok(/onAddForm\(want: Want\):\s*formBindingData\.FormBindingData/.test(ext), 'onAddForm returns BindingData synchronously');
    assert.ok(!/chatPlanner|chatCompletion|CloudModelClient/.test(ext), 'form process never calls a model');
    assert.ok(/msg\.method !== 'feedback'/.test(ext), 'only feedback is handled via message');
    // 快照只带展示字段（隐私：不带 evidence/原文/坐标）
    const publisher = await read('ets/adapters/card/DesktopCardPublisher.ets');
    assert.ok(/topic: item\.candidate\.topic, title: item\.candidate\.title, desc: item\.candidate\.desc/.test(publisher), 'snapshot carries id/topic/title/desc only');
    const publisherCode = publisher.split('\n').filter(l => !l.trim().startsWith('//') && !l.trim().startsWith('*') && !l.trim().startsWith('/*')).join('\n');
    assert.ok(!/\.evidence|imagePaths|latitude/.test(publisherCode), 'no evidence/coordinates/images leak to the card (code, not comments)');
    // 跨进程：preferences Sync 系 + 清缓存（SDK 没有 removePreferencesFromCacheSync）
    const store = await read('ets/services/card/DesktopCardStore.ets');
    assert.ok(/getPreferencesSync/.test(store) && /putSync/.test(store) && /flushSync/.test(store), 'sync prefs API (onAddForm cannot await)');
    assert.ok(/removePreferencesFromCache\(this\.context, PREFS_NAME\)/.test(store) && !/removePreferencesFromCacheSync/.test(store), 'cache evicted with the real SDK signature');
    // App 侧：推荐/猜你喜欢任一刷新都 publish；卡片意图经 Bridge 到 Index → ChatPage 聚焦
    const index = await read('ets/pages/Index.ets');
    assert.ok((index.match(/this\.publishDesktopCard\(\)/g) || []).length >= 2, 'published on both recommendation and guess updates');
    const chat = await read('ets/pages/chat/ChatPage.ets');
    assert.ok(/\.key\('chatComposer'\)/.test(chat) && /requestFocus\('chatComposer'\)/.test(chat), 'input bar focuses the chat composer');
    // 冷启动：onCreate 写的意图早于 Index/ChatPage 挂载，@Watch 不为初始值触发 → 两侧都要主动消费
    assert.ok(/desktopCard: \(\): void => this\.onDesktopCardIntentChanged\(\)/.test(index), 'Index consumes pending card intent on page show (cold start)');
    const vmSrc = await read('ets/services/home/MainPageViewModel.ets');
    assert.ok(/actions\.visible, actions\.share, actions\.desktopCard,/.test(vmSrc), 'desktopCard step runs right after visible/share in foreground');
    assert.ok(/onAppear\(\(\): void => \{ this\.focusComposerIfRequested\(\); \}\)/.test(chat), 'composer also focuses on appear (cold start: signal predates mount)');
    // 不阉割：快照带全部条目，卡面轮播 + desc 3 行
    assert.ok(!/fromPool\(moment, \d\)|fromSuggestions\(guess, \d\)/.test(publisher), 'snapshot carries all items (no count cap)');
    assert.ok(/momentIndex/.test(page) && /点击切换/.test(page), 'moment recommendations rotate on tap');
    assert.ok(/maxLines\(3\)/.test(page), 'desc is not truncated to 2 lines');
  }],
  ['PI-LOOP-01 personal intelligence loop is layered: pure contracts, pluggable domains, a public event publisher and an engine that never executes tools', async () => {
    // docs/PersonalIntelligenceLoopArchitecture.md §4 / §7 / §9 的结构约束（行为见 tools/test_personal_intelligence_loop.mjs）
    const ets = new URL('../entry/src/main/ets/', import.meta.url);
    const read = async rel => fs.readFile(new URL(rel, ets), 'utf8');
    const importsOf = source => [...source.matchAll(/from '([^']+)';/g)].map(match => match[1]);
    // 契约层零外部依赖：可被任何模块引用而不引入耦合
    assert.equal(importsOf(await read('intelligence/contracts/PiContractValues.ets')).length, 0, 'contract values import nothing');
    const typeImports = importsOf(await read('intelligence/contracts/PiContractTypes.ets'));
    assert.ok(typeImports.length > 0 && typeImports.every(target => target === './PiContractValues'), 'contract types import only contract values');
    // 领域只依赖公共契约与确定性评分，不反向依赖 Agent 或宿主业务模块
    for (const file of ['intelligence/domains/travel/PiTravelDomain.ets', 'intelligence/domains/health/PiHealthDomain.ets']) {
      const targets = importsOf(await read(file));
      assert.ok(targets.length > 0 && targets.every(target => /\/(contracts\/PiContract\w+|proactive\/PiScoring|PiDomainAdapter)$/.test(target)),
        file + ' depends only on contracts and deterministic scoring');
    }
    const catalog = await read('intelligence/domains/PiDomainCatalog.ets');
    assert.ok(/new PiTravelDomain\(\)/.test(catalog) && /new PiHealthDomain\(\)/.test(catalog), 'travel and health domains are registered once');
    // Agent 工具与业务存储只经公共入口发布规范事件，不直接接触 HAR
    const writer = await read('agents/travel/TripSignalWriter.ets');
    assert.ok(/PiDomainEventPublisher\.publishRecord\(/.test(writer) && !/@personal-intelligence\/core/.test(writer),
      'save_trip publishes life events through the public domain publisher');
    // 餐食存储只依赖观察者端口，由组合根接到闭环的公共发布入口
    const meals = await read('services/health/HealthMealService.ets');
    const bridge = await read('intelligence/PiHealthRecordObserver.ets');
    const composition = await read('composition/MainCompositionRoot.ets');
    assert.ok(/observer\.saved\(this\.filesDir, record, updateId !== undefined\)/.test(meals) && /observer\.removed\(this\.filesDir, id\)/.test(meals) &&
      !/@personal-intelligence\/core|PiDomainEventPublisher/.test(meals), 'meal storage depends only on the record observer port');
    assert.ok(/PiDomainEventPublisher\.publishRecord\(/.test(bridge) && /PiDomainEventPublisher\.retract\(/.test(bridge),
      'meal save and deletion are published through the public domain publisher');
    assert.ok(/HealthMealService\.observe\(new PiHealthRecordObserver\(\)\)/.test(composition), 'the composition root wires meal records to the loop');
    // HAR 网关与投递适配不再依赖界面层推荐类型；核心排序使用五阶段评估给出的评分
    for (const file of ['intelligence/IntelligenceMemory.ets', 'intelligence/IntelligenceRecommendations.ets']) {
      assert.ok(!/recommend\/RecTypes/.test(await read(file)), file + ' does not depend on UI recommendation types');
    }
    const recommendations = await read('intelligence/IntelligenceRecommendations.ets');
    assert.ok(/scorer: \{ score: async \(candidate: RecommendationCandidate\)/.test(recommendations), 'core ranking uses proactive evaluation scores');
    // 主动引擎只产出结构化候选，执行仍由 Agent Runtime 与用户确认负责
    const engine = await read('intelligence/proactive/ProactiveEngine.ets');
    assert.ok(!/agent-core|RuntimeTool|ChatTool/.test(engine), 'proactive engine never executes agent tools');
    // 推荐六阶段：变化触发、排序信号、依据展示、主题冷却与决策审计都已接线
    const recommendationAdapter = await read('intelligence/IntelligenceRecommendationAdapter.ets');
    const publisher = await read('intelligence/PiDomainEventPublisher.ets');
    assert.ok(/PiDomainEventPublisher\.addListener\(/.test(recommendationAdapter) && /static notify\(domain: string\): void/.test(publisher),
      'business record changes trigger a new decision without waiting for a page refresh');
    const scenarioBridge = await read('intelligence/proactive/PiScenarioStrategy.ets');
    const signals = await read('intelligence/proactive/PiScenarioSignals.ets');
    assert.ok(/piScenarioSignals\(signalInput, context\.now\)/.test(scenarioBridge) && !/RecTypes|services|datamanager/.test(signals),
      'scenario ranking signals are derived deterministically and stay free of host modules');
    assert.ok(/isCoolingDown: async \(topic: string\)/.test(recommendationAdapter) && /async coolingTopics\(now: string\)/.test(recommendations) &&
      /cooling\.indexOf\(proposal\.topic\) >= 0\) continue;/.test(recommendations), 'a dismissed topic stops delivering until its cooldown ends');
    const proposalMapping = await read('intelligence/PiProposalMapping.ets');
    assert.ok(/piProposalOf\(inputs\[i\]\)/.test(recommendationAdapter) &&
      /evidenceLabels: candidate\.evidenceLabels\.length === 0 \? undefined : candidate\.evidenceLabels/.test(proposalMapping),
      'human-readable evidence labels travel with the proposal');
    const homePage = await read('pages/home/HomePage.ets');
    assert.ok(/this\.momentReasonText\(item\)/.test(homePage) && !/intentScore|utilityFactors|\.scores/.test(homePage),
      'the home card shows the stated evidence and never shows internal scores');
    const intelligenceRuntime = await read('intelligence/HarmonyIntelligenceRuntime.ets');
    assert.ok(/PiDecisionLog\.open\(/.test(intelligenceRuntime) && /this\.audit\(inputs\[i\]\.result, true\)/.test(recommendationAdapter),
      'every proactive decision is audited without raw text');
    // agent-core 不依赖个人智能闭环
    const coreFiles = await fs.readdir(new URL('agent-core', ets), { recursive: true });
    for (const name of coreFiles.filter(item => /\.(ts|ets)$/.test(item))) {
      const source = await fs.readFile(new URL('agent-core/' + String(name).replaceAll('\\', '/'), ets), 'utf8');
      assert.ok(!/from '[^']*intelligence\//.test(source), 'agent-core stays independent of the intelligence loop: ' + name);
    }
  }],
  ['PI-MEMORY-UI-01 personal memories have one dedicated entry and page that reach the loop only through a port', async () => {
    // 架构文档 §8.5：用户可以查看记忆内容、依据、允许用途、有效期，并执行删除或确认。
    const main = new URL('../entry/src/main/', import.meta.url);
    const read = async rel => fs.readFile(new URL(rel, main), 'utf8');
    const pages = JSON.parse(await read('resources/base/profile/main_pages.json')).src;
    assert.ok(pages.includes('pages/settings/PersonalMemoryPage'), 'the personal memory page is registered');
    const settings = await read('ets/pages/settings/SettingsCenterPage.ets');
    assert.ok(/@Builder PersonalMemoryEntryCard\(\)/.test(settings) && /this\.PersonalMemoryEntryCard\(\)/.test(settings) &&
      /router\.pushUrl\(\{ url: 'pages\/settings\/PersonalMemoryPage' \}\)/.test(settings), 'the settings root lists one personal memory entry');
    const page = await read('ets/pages/settings/PersonalMemoryPage.ets');
    const viewModel = await read('ets/services/settings/PersonalMemoryViewModel.ets');
    const adapter = await read('ets/adapters/platform/PersonalMemoryAdapter.ets');
    assert.ok(/MainCompositionRoot\.createPersonalMemoryViewModel\(/.test(page) &&
      !/personal-intelligence\/core|HarmonyIntelligenceRuntime|intelligence\//.test(page), 'the page only talks to its ViewModel');
    assert.ok(!/personal-intelligence\/core|HarmonyIntelligenceRuntime|intelligence\/|@kit\./.test(viewModel),
      'the ViewModel is free of the intelligence runtime and platform APIs');
    assert.ok(/HarmonyIntelligenceRuntime\.open\(this\.context\(\)\)/.test(adapter) &&
      /service\.query\(query\)/.test(adapter), 'the platform adapter reads memories through the Memory Service');
    assert.ok(/PI_PURPOSE_MANAGE_MEMORY/.test(adapter) && !/PI_PURPOSE_SHARE_WITH_AGENT|PI_PURPOSE_PERSONALIZE_RECOMMENDATION/.test(adapter),
      'the management page reads with the management purpose only');
    assert.ok(/第二次点同一条才执行/.test(viewModel) && /confirm\(item\.candidateId\)/.test(page) &&
      /reject\(item\.candidateId\)/.test(page) && /toggleEvidence\(item\.memoryId\)/.test(page),
      'confirm, reject, forget (two taps) and evidence are available on the page');
    const composition = await read('ets/composition/MainCompositionRoot.ets');
    assert.ok(/static createPersonalMemoryViewModel\(context: \(\) => common\.Context\): PersonalMemoryViewModel/.test(composition),
      'the composition root wires the page');
  }],
  ['HOME-SECTION-01 the home page has one "此刻推荐" section: cards first, suggestions below, never hidden for lack of cards', async () => {
    const home = await fs.readFile(new URL('../entry/src/main/ets/pages/home/HomePage.ets', import.meta.url), 'utf8');
    assert.ok(!/Text\('猜你喜欢'\)/.test(home) && !/GuessYouLikeSection/.test(home), 'the separate 猜你喜欢 section is gone');
    const start = home.indexOf('@Builder MomentRecommendationSection() {');
    const end = home.indexOf('@Builder ', start + 10);
    assert.ok(start >= 0 && end > start);
    const section = home.slice(start, end);
    assert.ok(/Text\('此刻推荐'\)/.test(section), 'the section is titled 此刻推荐');
    assert.ok(!/^\s{4}if \(this\.momentRecommendations\.length/m.test(section), 'the section is not hidden when there are no cards');
    const cards = section.indexOf('this.MomentRecommendationCard(item)');
    const suggestions = section.indexOf('this.TaskSuggestionRow(item)');
    assert.ok(cards >= 0 && suggestions > cards, 'recommendation cards are placed above the suggestions');
  }],
  ['CHAT-HANDOFF-01 a verbal handoff is turned into a real ask_sub_agent call outside agent-core', async () => {
    // 真机记录：主助手回答"餐食记录任务已转交健康助手…等待健康助手返回结果"，却没有调用 ask_sub_agent，
    // 健康助手的运行记录为空。补救放在主聊天执行适配器，agent-core 不参与。
    const ets = new URL('../entry/src/main/ets/', import.meta.url);
    const read = async rel => fs.readFile(new URL(rel, ets), 'utf8');
    const adapter = await read('adapters/chat/MainChatExecutionAdapter.ets');
    assert.ok(/announcedHandoffAgent\(first\.content/.test(adapter) && /executeToolCall\(call,/.test(adapter) &&
      /CHAT_HANDOFF_TOOL_NAME/.test(adapter), 'the execution adapter completes an announced handoff with the real tool');
    assert.ok(/kind: 'message_reset'/.test(adapter), 'the misleading narration is removed from the reply');
    const stream = await read('services/chat/MainChatStreamViewModel.ets');
    assert.ok(/event\.kind === 'message_reset'/.test(stream) && /reset\(\): void/.test(stream),
      'the stream view model clears the narration and keeps the tool trace');
    const policy = await read('domain/chat/ChatHandoffPolicy.ts');
    assert.ok(!/^import/m.test(policy), 'the handoff policy has no dependencies');
    const coreDir = new URL('agent-core', ets);
    for (const name of (await fs.readdir(coreDir, { recursive: true })).filter(item => /\.(ts|ets)$/.test(item))) {
      const source = await fs.readFile(new URL('agent-core/' + String(name).replaceAll('\\', '/'), ets), 'utf8');
      assert.ok(!/HandoffPolicy|announcedHandoffAgent|message_reset/.test(source), 'agent-core stays out of the handoff recovery: ' + name);
    }
  }],

  ['QWEN-HANDOFF-01 Qwen collaboration keeps the upstream handoff: GUI agent opens Qwen, sends, and stays there', async () => {
    const root = new URL('../entry/src/main/', import.meta.url);
    const read = async (rel) => fs.readFile(new URL(rel, root), 'utf8');
    // 领域层：千问路由 = 打开千问新对话发送需求并停留；手机路由完成后回到本应用
    let domain = await read('ets/domain/home/HomeTaskSuggestion.ets');
    domain = domain.replace(/import\s*\{[^}]*\}\s*from\s*['"][^'"]+['"];\s*/g, '');
    const handoff = await import(`data:text/javascript;base64,${Buffer.from(stripTypeScriptTypes('const stringifyJsonCompat = JSON.stringify, parseJsonCompat = JSON.parse;\n' + domain, { mode: 'strip' })).toString('base64')}`);
    const item = { id: 'guess-1', title: '通勤背包', task: '在淘宝搜索300元以内的通勤背包', reason: '', category: 'shopping', evidence: [],
      qwenSupported: true, qwenTask: '帮我找300元以内的通勤背包' };
    const qwen = handoff.buildHomeTaskExecutionRequest(item, 'qwen', '帮我找300元以内的通勤背包');
    assert.equal(qwen.keepTargetAppAfterFinish, true, 'Qwen handoff keeps the target app on screen');
    assert.match(qwen.taskDescription, /在千问（com\.aliyun\.tongyi4ohos）新对话中发送消息/);
    assert.match(qwen.taskDescription, /确认发出后结束手机操作并停留千问/);
    const phone = handoff.buildHomeTaskExecutionRequest(item, 'phone', '在淘宝搜索300元以内的通勤背包');
    assert.equal(phone.keepTargetAppAfterFinish, false, 'phone tasks return to this app when finished');
    assert.throws(() => handoff.buildHomeTaskExecutionRequest(item, 'qwen', '点击淘宝首页的搜索框'), /去掉点击、滑动等手机操作步骤/);
    assert.throws(() => handoff.buildHomeTaskExecutionRequest(item, 'qwen', '在京东买一个保温杯'), /请选择操控手机完成/);
    // 首页：猜你喜欢「执行」→ 执行方式面板（操控手机 / 千问协同）→ onExecuteAgentTask
    const home = await read('ets/pages/home/HomePage.ets');
    assert.ok(/HomeTaskExecutionSheet\(\{ suggestion: this\.executionCandidate/.test(home), 'execution sheet is bound to the selected suggestion');
    assert.ok(/buildHomeTaskExecutionRequest\(this\.executionCandidate, method, draft\)/.test(home), 'sheet draft goes through the shared request builder');
    assert.match(home, /bindSheet\(\$\$this\.executionSheetOpen, this\.TaskExecutionSheetContent\(\)/);
    assert.ok(/this\.executeTaskSuggestion\(item\)/.test(home), 'suggestion cards open the execution sheet');
    assert.ok(/this\.buildQwenCollaborationTask\(this\.agentTaskDraft\), true, 'qwen'/.test(home), 'recommendation detail offers "与千问协同"');
    // Index → 手机能力统一入口（时限、取消、设备锁、审计都在 Harness 的 TaskManager）
    const index = await read('ets/pages/Index.ets');
    assert.ok(/onExecuteAgentTask: async \(taskDescription: string, keepTargetAppAfterFinish: boolean\) => \{\s*await this\.runHomeRecommendationAgentTask\(taskDescription, keepTargetAppAfterFinish\);/.test(index));
    assert.match(index, /this\.mobileCapability\.runHomeTask\(taskText, !keepTargetAppAfterFinish\)/);
    // 执行链：设置守卫 → 手机自控会话 → 云端 Agent 循环（原版 AgentLoopRunner + selfhdc）
    const capability = await read('ets/capabilities/mobile/MobileCapability.ets');
    assert.ok(/SelfHdcSetupGuard\.ensure\(/.test(capability) && /hdc_settings_required/.test(capability), 'missing phone HDC setup stops before connecting');
    const runner = await read('ets/capabilities/mobile/PhoneGuiEngine.ets');
    assert.ok(/new PhoneHdcRunSession\(/.test(runner) && /\.useDeviceBridgeForPhone\(bridge\)/.test(runner) && /\.runCloudTask\(task, returnOnSuccess\)/.test(runner));
    const composition = await read('ets/composition/MainCompositionRoot.ets');
    assert.match(composition, /new PhoneGuiEngine\(bindings, new CloudModelClient\(\), nativeApi\)/);
    // 入口与浮窗页面已注册；悬浮窗/后台长时任务由 EntryAbility 统一管理
    const pages = JSON.parse(await read('resources/base/profile/main_pages.json')).src;
    for (const page of ['pages/FloatWindow', 'pages/EdgeFlowWindow', 'pages/settings/SelfHdcTestPage', 'pages/settings/SelfHdcInputTestPage']) {
      assert.ok(pages.includes(page), page + ' is routable');
    }
    const ability = await read('ets/entryability/EntryAbility.ets');
    assert.match(ability, /AgentExecutionController\.setReturnToAppHandler\(/);
    assert.match(ability, /backgroundTaskManager\.startBackgroundRunning\(/);
    const settings = await read('ets/pages/settings/SettingsCenterPage.ets');
    assert.ok(/this\.SelfHdcTestEntry\(\)/.test(settings) && /pages\/settings\/SelfHdcTestPage/.test(settings), '"我的" exposes 手机 HDC settings');
  }],

  ['TOOL-TIMEOUT-01 a long-running tool can opt out of the default per-call timeout', async () => {
    // 真机复现过的问题：手机 GUI 任务被对话运行时的 30 秒工具级超时取消，模型据此回复"工具执行超时"。
    const pluginHost = { async beforeToolCall(call) { return call; }, async afterToolCall(_call, result) { return result; } };
    const slowTool = timeoutMs => ({ definition: { name: 'slow', description: 'slow', parameters: {} }, timeoutMs,
      async execute(_id, _args, token) { await new Promise(resolve => setTimeout(resolve, 80)); token.throwIfCancelled();
        return { content: 'slow-done', success: true, terminal: false }; } });
    const run = async tool => {
      const events = []; let calls = 0;
      const model = { async complete() { calls++; return calls === 1 ?
        { content: '', finishReason: 'tool_calls', toolCalls: [{ id: 'c1', name: 'slow', argumentsText: '{}' }] } :
        { content: 'answer', finishReason: 'stop', toolCalls: [] }; }, cancel() {} };
      const spec = { model: 'm', maxTokens: 10, temperature: 0, maxIterations: 3, stream: false, tools: [tool], toolTimeoutMs: 30 };
      const result = await new AgentLoop({ model, pluginHost, emit: event => events.push(event) })
        .run([{ role: 'user', content: 'q' }], spec, { runId: 'tool-timeout' }, new LoopCancellationToken(), {});
      return { result, end: events.find(event => event.kind === 'tool_end') };
    };
    const timedOut = await run(slowTool(undefined));
    assert.match(timedOut.end.content, /工具执行超时（30ms）/); assert.equal(timedOut.end.success, false);
    assert.equal(timedOut.result.content, 'answer', 'a timed-out tool is reported to the model without ending the turn');
    for (const override of [0, 500]) {
      const finished = await run(slowTool(override));
      assert.equal(finished.end.content, 'slow-done', 'timeoutMs=' + override + ' lets the tool finish');
      assert.equal(finished.end.success, true);
    }
    // 手机 GUI 工具声明不受工具级超时限制，并经运行时适配器透传
    const phoneTool = createPhoneGuiTaskTool({
      run: async () => { throw new Error('not executed'); }, cancel: () => {} });
    assert.equal(phoneTool.timeoutMs, 0);
    const runtimeAdapters = await fs.readFile(new URL('../entry/src/main/ets/adapters/agent/AgentRuntimeAdapters.ets', import.meta.url), 'utf8');
    assert.match(runtimeAdapters, /this\.timeoutMs = tool\.timeoutMs;/);
  }],

  ['PHONE-GUI-TOOL-01 chat drives the phone through run_mobile_gui_task; confirmation is owned by the Harness', async () => {
    // 参数规整：task 必填；max_steps 缺省 20、非正数回退 20、超过 50 截断（沿用上游规则）
    assert.deepEqual(normalizePhoneGuiTaskArguments('{"task":"  在淘宝搜索背包  "}').request, { task: '在淘宝搜索背包', maxSteps: 20 });
    assert.equal(normalizePhoneGuiTaskArguments('{"task":"a","max_steps":0}').request.maxSteps, 20);
    assert.equal(normalizePhoneGuiTaskArguments('{"task":"a","max_steps":999}').request.maxSteps, 50);
    assert.equal(normalizePhoneGuiTaskArguments('{"max_steps":3}').errorCode, 'invalid_arguments');
    assert.equal(normalizePhoneGuiTaskArguments('{"task":"a","extra":1}').errorCode, 'invalid_arguments');
    const parse = text => JSON.parse(text);
    const done = phoneGuiTaskRunResult(true, 'success', '', '', false, '在 淘宝 中依次执行：click 搜索框', true, '淘宝',
      'com.taobao.taobao4hmos', ['click 搜索框']);
    let calls = [];
    // 工具本身不再弹确认框：人工确认由 Harness 在任务启动前完成，工具只负责延长等待确认期间的对话时限并转交执行。
    const makePort = overrides => Object.assign({
      run: async request => { calls.push('run:' + request.maxSteps); return done; },
      cancel: () => calls.push('cancel'), extendDeadline: ms => { calls.push('extend:' + ms); return true; } }, overrides);
    // 执行 → 目标应用和实际动作作为事实返回给模型
    const ok = parse(await createPhoneGuiTaskTool(makePort()).execute('{"task":"在淘宝搜索背包","max_steps":12}', {}));
    assert.equal(ok.ok, true); assert.equal(ok.target_app, '淘宝'); assert.deepEqual(ok.actions, ['click 搜索框']);
    assert.equal(ok.returned_to_app, true); assert.equal(ok.error, undefined);
    assert.deepEqual(calls, ['extend:' + PHONE_GUI_TASK_CONFIRM_WAIT_MS, 'run:12']);
    // Harness 没有获得用户同意时任务不会启动：结果为“已拒绝”，并终止本轮，模型不能再发起同一任务
    const declined = parse(await createPhoneGuiTaskTool(makePort({
      run: async () => phoneGuiTaskRunResult(false, 'rejected', 'user_rejected', '用户没有同意执行这个任务。', false) }))
      .execute('{"task":"在淘宝下单"}', {}));
    assert.equal(declined.status, 'rejected'); assert.equal(declined.error_code, 'user_rejected');
    assert.match(phoneGuiTaskTerminalResultMessage(JSON.stringify(declined)), /拒绝执行手机 GUI 任务/);
    // 用户中途终止：按取消处理并终止本轮
    const cancelled = parse(await createPhoneGuiTaskTool(makePort({
      run: async () => phoneGuiTaskRunResult(false, 'cancelled', 'user_cancelled', '用户终止了手机操作，任务未完成。', false) }))
      .execute('{"task":"在淘宝下单"}', {}));
    assert.equal(cancelled.status, 'cancelled'); assert.equal(cancelled.error_code, 'user_cancelled');
    assert.match(phoneGuiTaskTerminalResultMessage(JSON.stringify(cancelled)), /已取消手机 GUI 任务/);
    // 执行失败：返回可恢复的技术错误交给模型答复，不属于终止态
    const failed = parse(await createPhoneGuiTaskTool(makePort({ run: async () => { throw new Error('PHONE_HDC_SETUP_REQUIRED: 请先配置手机 HDC'); } }))
      .execute('{"task":"在淘宝下单"}', {}));
    assert.equal(failed.ok, false); assert.equal(failed.recoverable, true); assert.match(failed.error, /PHONE_HDC_SETUP_REQUIRED/);
    assert.equal(phoneGuiTaskTerminalResultMessage(JSON.stringify(failed)), null);
    // 聊天被停止 → 同步取消手机操作
    let cancelListener = null; calls = [];
    const token = { isCancelled: false, throwIfCancelled() {}, onCancel: listener => { cancelListener = listener; return () => {}; } };
    let finishRun;
    const pending = createPhoneGuiTaskTool(makePort({ run: () => new Promise(resolve => { finishRun = resolve; }) }))
      .execute('{"task":"在淘宝下单"}', { cancellation: token });
    assert.equal(typeof cancelListener, 'function', 'cancellation is subscribed before waiting for confirmation');
    await new Promise(resolve => setTimeout(resolve, 0));
    cancelListener(); assert.equal(calls.includes('cancel'), true);
    finishRun(done); await pending;
    // 失败分类沿用上游规则，并识别手机自控链路的错误码
    assert.equal(classifyPhoneGuiTaskFailure('PHONE_HDC_SETUP_REQUIRED: x'), 'hdc_settings_required');
    assert.equal(classifyPhoneGuiTaskFailure('PHONE_AGENT_CLOUD_CONFIG: x'), 'cloud_config_missing');
    assert.equal(classifyPhoneGuiTaskFailure('PHONE_AGENT_MAX_STEPS: 未在 20 步内完成任务'), 'timeout');
    assert.equal(classifyPhoneGuiTaskFailure('Planner output missing app_name/package_name'), 'planner_unavailable');
    assert.equal(classifyPhoneGuiTaskFailure('boom'), 'workflow_failed');
    // 路由说明：何时调用、写明停止点、千问交接句
    const routing = buildPhoneGuiRoutingPromptBlock();
    assert.match(routing, /run_mobile_gui_task/); assert.match(routing, /com\.aliyun\.tongyi4ohos/); assert.match(routing, /不下单/);
    // 工具契约写在工具自己的描述里（模型挑选工具时最先看它）：何时必须用、每次都要重新调用、何时不用。
    const description = createPhoneGuiTaskTool(makePort()).description;
    assert.match(description, /唯一途径/);
    assert.match(description, /不能只用文字给出步骤、建议，也不能声称已经操作/);
    assert.match(description, /每次新的手机操作请求都要重新调用/);
    assert.match(description, /不适用[\s\S]*不要操作手机/);
    const root = new URL('../entry/src/main/', import.meta.url);
    const read = async (rel) => fs.readFile(new URL(rel, root), 'utf8');
    const index = await read('ets/pages/Index.ets');
    assert.match(index, /private registerPhoneGuiTaskTool\(\): void \{[\s\S]*?MainCompositionRoot\.registerPhoneGuiTaskTool\(this\.pageDependencies\.chatTools\(\), \{/);
    assert.match(index, /this\.registerPhoneGuiTaskTool\(\);/);
    // 人工确认由 Harness 统一完成：页面层不再自己弹确认框，组合根为 TaskManager 注入确认适配器
    assert.doesNotMatch(index, /confirmPhoneGuiTask/, 'the page layer must not confirm phone tasks itself');
    const confirmationAdapter = await read('ets/adapters/agent/TaskConfirmationAdapter.ets');
    // 模型生成的手机任务要逐次确认；首页、任务页上的开始按钮不重复确认。旅游规划任务已由需求确认卡确认，不弹手机确认框。
    assert.match(confirmationAdapter, /return request\.source === 'chat' && request\.kind !== 'travel_plan';/,
      'model-generated chat phone tasks are confirmed; explicit home/task-page starts and travel planning are not asked twice');
    assert.match(index, /cancel: \(\): void => \{ this\.mobileCapability\.cancelActive\('cancelled_by_user'\); \}/);
    // 真机复现过的问题：手机任务把目标应用切到前台 → 页面隐藏流程取消聊天 → 聊天取消又停掉手机任务。
    // 修复：聊天发起的手机任务执行期间，页面隐藏不再取消聊天；注销登录、页面销毁仍然取消。
    assert.match(index, /chatCancelAllowed: \(\): boolean => !this\.mobileCapability\.hasActiveChatTask\(\)/);
    // 聊天那一轮等待手机任务时跟随任务的剩余时限（取代引擎里的定时续期）
    assert.match(index, /this\.chatBundle\.runState\.extendDeadlineBy\(info\.deadlineInMs\)/);
    assert.doesNotMatch(index, /keepAlive|setInterval\(/, 'no keep-alive timer in the page layer');
    const composition = await read('ets/composition/MainCompositionRoot.ets');
    assert.match(composition, /registry\.registerTool\(createPhoneGuiTaskTool\(port\)\)/);
    assert.match(composition, /confirmation: new TaskConfirmationAdapter\(\)/, 'the Harness owns phone task confirmation');
    assert.match(composition, /chatHide: \(\): void => \{ if \(ui\.chatCancelAllowed\(\)\) cancelChat\(\); \}/);
    const seen = []; const noop = () => {};
    const hideActions = { report: noop, settleChat: async () => true, chatRevoke: noop,
      chatCancel: () => seen.push('cancel'), chatHide: () => seen.push('hide') };
    for (const name of ['shareHide', 'recommendationHide', 'readiness', 'syncInvalidate', 'mail', 'dataSync', 'avatar',
      'profileCancel', 'homeCancel', 'voice', 'syncTimer', 'agentCancel', 'statusBar', 'homeTimer']) hideActions[name] = noop;
    const hiding = new PageResourceCoordinator(hideActions);
    hiding.hide(); await hiding.waitForPendingCleanup();
    assert.deepEqual(seen, ['hide'], 'page hide uses the hide-phase chat action, not the cancel action');
    delete hideActions.chatHide; seen.length = 0;
    new PageResourceCoordinator(hideActions).hide();
    assert.deepEqual(seen, ['cancel'], 'without a hide-phase action the chat is cancelled as before');
    seen.length = 0;
    new PageResourceCoordinator(hideActions).accountChanged(false);
    assert.deepEqual(seen, ['cancel'], 'logout still cancels the chat regardless of the hide-phase action');
    assert.match(composition, /MainCompositionRoot\.mainAgentRoutingBlock\(\(\): string => this\.agent\.routingPromptBlock\(\)\)/);
    const capability = await read('ets/capabilities/mobile/MobileCapability.ets');
    assert.match(capability, /async runGuiTask\(request: PhoneGuiTaskRequest\): Promise<PhoneGuiTaskRunResult>/);
    const runner = await read('ets/capabilities/mobile/PhoneGuiEngine.ets');
    assert.match(runner, /phoneRunner\.useMaxSteps\(maxSteps\)/);
    // 第 4 步：两个引擎在截图、决策、动作处上报执行细节，由手机能力转成 Harness 的步骤事件
    assert.match(runner, /useStepListener\(\(step: AgentStepNotice\): void => \{ reportEngineStep\(context, step\); \}\)/);
    const workflowEngine = await read('ets/capabilities/mobile/PhoneWorkflowEngine.ets');
    assert.match(workflowEngine, /useStepListener\(\(step: AgentStepNotice\): void => \{ reportEngineStep\(context, step\); \}\)/);
    const agentLoop = await read('ets/utils/AgentLoopRunner.ets');
    assert.equal((agentLoop.match(/this\.reportStep\('screenshot'\)/g) || []).length, 2, 'both agent loops report each screenshot');
    assert.equal((agentLoop.match(/this\.reportStep\('decision', parsed\.action\)/g) || []).length, 2, 'both agent loops report each decision');
    assert.match(agentLoop, /this\.reportStep\('action', parsed\.action, detail\.substring\(0, 80\)\)/);
    // 第 6 步：浮窗的暂停与终止交给 Harness，不再直接操作参考工程的执行控制器
    const floatWindow = await read('ets/pages/FloatWindow.ets');
    assert.match(floatWindow, /MobileCapabilityBridge\.togglePauseActive\(\);/);
    assert.match(floatWindow, /MobileCapabilityBridge\.cancelActive\(\);/);
    assert.doesNotMatch(floatWindow, /AgentExecutionController\.(togglePause|requestCancellation)\(/);
    assert.match(capability, /taskManager\.onPauseChange\(\(paused: boolean\): void => \{\s*this\.guiEngine\.setHeld\(paused\);\s*this\.workflowEngine\.setHeld\(paused\);/);
    assert.match(capability, /event\.type === 'task_finished' && AgentExecutionController\.isExecutionActive\(\)/,
      'the floating window is closed from the Harness task state when the task has really finished');
    // 第 7 步：引擎不再另写一套执行审计，执行细节统一进入 Harness 的任务级审计
    assert.doesNotMatch(runner, /self_hdc\/audit|recordRun\(/, 'no parallel audit in the engine');
    // 手机上普通应用没有能盖在其他应用上方的悬浮窗（全局悬浮窗/闪控窗都是受限权限），
    // 因此用应用内的任务控制条（OverlayManager）提供暂停、继续、终止，回到应用时自动暂停。
    const bar = await read('ets/components/TaskControlBar.ets');
    assert.match(bar, /hitTestBehavior\(HitTestMode\.Transparent\)/, 'the control bar does not block touches on the page below');
    assert.match(bar, /this\.barState\.onPauseResume\(\)/); assert.match(bar, /this\.barState\.onStop\(\)/);
    assert.match(index, /this\.mobileCapability\.pauseForHostForeground\(\);/, 'returning to the app pauses the phone task');
    assert.match(index, /this\.taskControlOverlay\.sync\(info === null \? '' : info\.goal, info !== null && info\.paused\)/);
    // 真实暂停：闸门设在设备桥接层，暂停期间截图和所有设备动作都先等待；取消不受闸门影响。
    const bridge = await read('ets/utils/selfhdc/PhoneHdcWorkflowBridge.ets');
    const waitForAction = bridge.slice(bridge.indexOf('private async waitForAction(): Promise<void> {'),
      bridge.indexOf('private async guiAction('));
    assert.match(waitForAction, /await this\.waitIfHeld\(\);/, 'every device action waits at the pause gate');
    const screenshot = bridge.slice(bridge.indexOf('async screenshotWithFactor('),
      bridge.indexOf('private async waitForAction(): Promise<void> {'));
    assert.match(screenshot, /await this\.waitIfHeld\(\);/, 'screenshots also wait at the pause gate');
    assert.match(bridge, /while \(this\.held && !this\.cancelled && !this\.hasExpired\(\) &&/, 'cancel and expiry still pass through the gate');
    // 真实继续：先把目标应用切回前台、重新申请后台额度，再放开闸门；切回应用的操作本身不经过闸门。
    const relaunch = bridge.slice(bridge.indexOf('async relaunchTarget(): Promise<boolean> {'),
      bridge.indexOf('private check(): void {'));
    assert.doesNotMatch(relaunch, /waitIfHeld|waitForAction/, 'relaunching the target app must not wait at the pause gate');
    const resume = capability.slice(capability.indexOf('async resumeActive(): Promise<boolean> {'),
      capability.indexOf('isPaused(): boolean {'));
    assert.ok(resume.indexOf('prepareResume()') < resume.indexOf('this.taskManager.resumeActive()'),
      'the target app is back in front before the pause gate opens');
    assert.match(resume, /task stays paused/, 'a task that cannot leave the app stays paused');
    assert.match(bridge, /async prepareResume|renewBackgroundBudget\(\): void/, 'the background budget is renewed on resume');
    const dialog = await read('ets/utils/PageDialogService.ets');
    assert.match(dialog, /'拒绝', '执行', '#ff0000', '#00cc00', true\)/);
    const loop = await read('ets/utils/AgentLoopRunner.ets');
    assert.equal((loop.match(/for \(let i = 0; i < this\.maxSteps; i\+\+\)/g) || []).length, 2, 'both agent loops honour the requested step limit');
    assert.match(loop, /lastRunSummary\(\): AgentRunSummary/);
  }],

  ['CHAT-DEADLINE-01 a long-running device tool extends the chat deadline without changing other turns', async () => {
    let now = 0; const timers = [];
    const clock = { monotonicNow: () => now };
    const scheduler = { schedule: (delay, callback) => { const timer = { delay, callback, cancelled: false }; timers.push(timer);
      return { cancel: () => { timer.cancelled = true; } }; } };
    const operation = new ManagedOperation('chat-gui', 'trace', { clock, scheduler, deadlineMs: 120000 });
    assert.equal(operation.start(), true); assert.equal(timers[0].delay, 120000);
    // 默认时限不变；只有工具显式续期才后移
    now = 100000; assert.equal(operation.extendDeadline(90000), true);
    assert.equal(timers[0].cancelled, true); assert.equal(timers[1].delay, 90000); assert.equal(operation.deadlineAt, 190000);
    now = 125000; assert.equal(operation.cancellation.cancelled, false, 'original deadline no longer aborts an extended turn');
    now = 190000; timers[1].callback();
    assert.equal(operation.cancellation.cancelled, true); assert.equal(operation.cancellation.reason, 'timeout');
    await operation.whenTerminal();
    // 续期只会后移时限，不会提前
    now = 0;
    const later = new ManagedOperation('later', 'trace', { clock, scheduler, deadlineMs: 1000 }); later.start();
    assert.equal(later.extendDeadline(500), true); assert.equal(later.deadlineAt, 1000);
    await later.abort('cancelled'); await later.whenTerminal();
    // 未运行、无时限的操作不支持续期；非法时长报错
    assert.equal(new ManagedOperation('idle', 'trace', { clock, scheduler, deadlineMs: 1000 }).extendDeadline(1000), false);
    const unbounded = new ManagedOperation('unbounded', 'trace'); unbounded.start();
    assert.equal(unbounded.extendDeadline(1000), false);
    await unbounded.abort('cancelled'); await unbounded.whenTerminal();
    const invalid = new ManagedOperation('invalid', 'trace', { clock, scheduler, deadlineMs: 1000 }); invalid.start();
    assert.throws(() => invalid.extendDeadline(-1), /finite non-negative/);
    await invalid.abort('cancelled'); await invalid.whenTerminal();
  }],

  ['GUI-COLLECT-01 GUI collection tasks run on the phone only, without WeChat chat collection or PC control', async () => {
    const root = new URL('../entry/src/main/', import.meta.url);
    const read = async (rel) => fs.readFile(new URL(rel, root), 'utf8');
    // 执行链（参考上游）：WorkflowRunner 经手机自控桥接执行，结果写回任务最近运行状态
    const runner = await read('ets/utils/WorkflowRunner.ets');
    assert.match(runner, /export class WorkflowRunner/); assert.match(runner, /async runTask\(task: WorkflowTask\): Promise<WorkflowRunResult>/);
    const workflowEngine = await read('ets/capabilities/mobile/PhoneWorkflowEngine.ets');
    assert.match(workflowEngine, /runner\.useDeviceBridgeForPhone\(bridge\)/); assert.match(workflowEngine, /runner\.useCancellation\(cancellation\)/);
    assert.match(workflowEngine, /WorkflowStorage\.updateTaskRun\(filesDir, task\.id, outcome, message\)/);
    const capability = await read('ets/capabilities/mobile/MobileCapability.ets');
    assert.match(capability, /AgentExecutionController\.registerLocalCancelHandler\(/, 'floating window "终止" is forwarded to the Harness');
    // 任务页：只保留“手机自己控制”，没有电脑控制面板与微信采集入口
    const taskPage = await read('ets/pages/task/TaskPage.ets');
    assert.doesNotMatch(taskPage, /onEnsureDesktopCompanion|TaskDeviceControlPanel|onRunWorkflow\b/, 'PC control path is not migrated');
    assert.match(taskPage, /this\.taskControlMode = 'phone';/);
    assert.match(taskPage, /onRunPhoneWorkflow: \(task: WorkflowTask, cancellation: WorkflowCancellation\) => Promise<void> =/);
    // 微信聊天记录不采集：默认配置、内置工作流与提示词均不在工程内；旧版本已安装的微信任务加载时被移除
    const configs = await fs.readdir(new URL('resources/rawfile/workflows/configs/', root));
    assert.equal(configs.some(name => /weixin|wechat/i.test(name)), false, 'no WeChat collection config ships with the app');
    const storage = await read('ets/utils/WorkflowStorage.ets');
    assert.doesNotMatch(storage, /defaultWeixin(Workflow|TodayWorkflow)\(|default_weixin_chat\.json/);
    assert.match(storage, /isWeixinChatTask\(task\.id\)/);
    assert.equal(await fs.access(new URL('ets/utils/WechatSummaryPrompt.ets', root)).then(() => true, () => false), false);
    // 入口：「任务」Tab 承载任务页；采集提醒点击后进入任务页执行已开启的任务
    const tabIndex = await read('ets/domain/home/MainTabIndex.ets');
    assert.match(tabIndex, /Task = 5/);
    const tabs = await read('ets/pages/main/MainTabConfig.ets');
    assert.match(tabs, /\{ index: MainTabIndex\.Task, icon: 'tab_task', label: '任务' \}/);
    const index = await read('ets/pages/Index.ets');
    assert.match(index, /this\.TaskTabContent\(\);/);
    assert.match(index, /active: this\.pageLifecycleState\.visible && this\.currentTab === MainTabIndex\.Task/);
    assert.match(index, /await this\.mobileCapability\.runWorkflow\(task, cancellation\);/);
    assert.match(index, /await this\.syncCollectedWorkflowTasks\(\);/);
    assert.match(index, /onCancelActiveTask: \(\): void => \{ this\.mobileCapability\.cancelActive\('cancelled_by_user'\); \}/);
    assert.match(index, /this\.currentTab = this\.pageLifecycle\.setTab\(MainTabIndex\.Task\)\.tab;/);
    assert.match(index, /if \(await this\.refreshDataManager\(false, true\)\) \{ return; \}/, 'post-collection sync only re-reads collected results');
    assert.match(await read('resources/base/profile/main_pages.json'), /pages\/task\/WorkflowFileViewer/);
    // 采集任务、手机操作任务、连接测试共用同一部手机：互斥由 Harness 的设备锁统一负责，引擎只保留自身的重入保护
    assert.match(workflowEngine, /AgentExecutionController\.isExecutionActive\(\) \|\| hub\.snapshot\(\)\.running/);
    assert.match(capability, /kind: 'device_test', source: 'device_settings'/, 'the HDC connection test also goes through the device lock');
  }],

  ['TRAVEL-MAP-01 transit, driving, weather and city-scoped place lookups read what the Amap response provides', async () => {
    // 夹具：高德各类接口的固定响应，用例只引用这里的标识。
    const amapFixture = {
      transit: { status: '1', route: { transits: [{ duration: '2100', walking_distance: '600', cost: '6', segments: [
        { walking: { distance: '300' }, bus: { buslines: [{ distance: '4800' }, { distance: '9999' }] } },
        { walking: { distance: '300' }, bus: { buslines: [{ distance: '1200' }] } }] }] } },
      noTransit: { status: '1', route: { transits: [] } },
      driving: { status: '1', route: { taxi_cost: '23.5', paths: [{ distance: '8000', duration: '1500' }] } },
      district: { status: '1', districts: [{ name: '成都市', adcode: '510100' }] },
      weather: { status: '1', forecasts: [{ casts: [{ date: '2027-04-04', dayweather: '多云', nightweather: '晴', daytemp: '25', nighttemp: '15' }] }] },
      places: { status: '1', pois: [{ id: 'POI-1', adcode: '510100', name: '人民公园', type: '风景名胜;公园广场;公园', address: '祠堂街', pname: '四川省', cityname: '成都市',
        adname: '青羊区', location: '104.05,30.66' }] }
    };
    const originalCreate = AppRequests.createHttp, originalRequest = AppRequests.requestCancellable; const urls = []; let reply = amapFixture.transit;
    AppRequests.createHttp = () => ({ request: async () => ({ responseCode: 200, result: JSON.stringify(reply) }), destroy() {} });
    AppRequests.requestCancellable = (request, url, options) => { urls.push(url); return originalRequest(request, url, options); };
    try {
      // 公交：耗时与票价取自首个换乘方案，距离为步行距离加上每段首条线路的乘车距离
      const transit = await AmapPoiSearch.transitEstimate('104,30', '104.1,30.1', '成都', 'key');
      assert.deepEqual(transit, { distanceMeters: 6600, durationSeconds: 2100, costCny: 6 });
      assert.match(urls[0], /direction\/transit\/integrated\?/); assert.match(urls[0], /city=%E6%88%90%E9%83%BD/); assert.match(urls[0], /extensions=base/);
      reply = { status: '1', route: { transits: [
        { duration: '900', cost: '3', segments: [{ bus: { buslines: [{ type: '地铁线路', name: '1号线', distance: '2000',
          departure_stop: { name: '起点站' }, arrival_stop: { name: '终点站' } }] } }] },
        { duration: '1800', cost: '2', segments: [{ bus: { buslines: [{ type: '普通公交线路', name: '1路', distance: '3000' }] } }] }
      ] } };
      const comparisons = await AmapPoiSearch.transitOptions('104,30', '104.1,30.1', '成都', 'key');
      assert.deepEqual(comparisons.map(item => [item.mode, item.durationSeconds, item.costCny]), [['metro', 900, 3], ['bus', 1800, 2]]);
      assert.deepEqual(comparisons[0].instructions, ['1号线 · 起点站 → 终点站']);
      assert.deepEqual((await AmapPoiSearch.transitOptions('104,30', '104.1,30.1', '成都', 'key', undefined, 5))
        .map(item => item.mode), ['bus']);
      assert.match(urls.at(-1), /strategy=5/);
      reply = amapFixture.noTransit;
      await assert.rejects(AmapPoiSearch.transitEstimate('104,30', '104.1,30.1', '成都', 'key'), /公交路线/);
      // 驾车：附带地图给出的打车费用
      reply = amapFixture.driving;
      assert.deepEqual(await AmapPoiSearch.drivingEstimate('104,30', '104.1,30.1', 'key'), { distanceMeters: 8000, durationSeconds: 1500, costCny: 23.5 });
      // 天气：城市名先换成行政区划编码；直接给编码时不再查询行政区划
      reply = amapFixture.district;
      const byName = AmapPoiSearch.forecast('成都', 'key');
      await Promise.resolve(); await Promise.resolve();
      reply = amapFixture.weather;
      assert.deepEqual((await byName).map(item => [item.date, item.dayWeather, item.nightTemp]), [['2027-04-04', '多云', '15']]);
      assert.match(urls[urls.length - 2], /config\/district\?keywords=%E6%88%90%E9%83%BD/); assert.match(urls[urls.length - 1], /weatherInfo\?city=510100/);
      const before = urls.length;
      await AmapPoiSearch.forecast('510100', 'key');
      assert.equal(urls.length, before + 1, 'an adcode is used as is');
      // 指定城市的地点查询只在当地搜索，并带回地点编号与城市编码
      reply = amapFixture.places;
      const places = await AmapPoiSearch.search('公园', 'key', '成都');
      assert.deepEqual(places, [{ id: 'POI-1', cityCode: '510100', name: '人民公园', type: '风景名胜;公园广场;公园', address: '祠堂街',
        district: '四川省成都市青羊区', latitude: 30.66, longitude: 104.05, rating: 0, cost: '', openTime: '' }]);
      assert.match(urls[urls.length - 1], /city=%E6%88%90%E9%83%BD&citylimit=true/);
    } finally {
      AppRequests.createHttp = originalCreate; AppRequests.requestCancellable = originalRequest;
    }
  }],

  ['TASK-MANAGER-01 phone tasks share one lifecycle in the Harness: device lock, cancellation, deadline, audit', async () => {
    const tick = () => new Promise(resolve => setTimeout(resolve, 0));
    let now = 0, wall = 1000; const timers = []; const audit = [];
    const clock = { monotonicNow: () => now };
    const scheduler = { schedule: (delay, callback) => { const timer = { delay, callback, cancelled: false }; timers.push(timer);
      return { cancel: () => { timer.cancelled = true; } }; } };
    const manager = new TaskManager({ clock, scheduler, resources: new ManagedResourceScheduler(),
      audit: { record: entry => audit.push(entry) }, wallClock: () => { wall += 5; return wall; } });
    assert.equal(manager.isDeviceBusy(), false);
    // 时限的唯一来源是任务类型，不是发起入口
    assert.equal(taskDeadlineMs('gui_task', 4), 60000 + 30000 * 4);
    assert.equal(taskDeadlineMs('gui_task'), 60000 + 30000 * 15);
    assert.equal(taskDeadlineMs('workflow'), 20 * 60 * 1000);
    assert.equal(taskDeadlineMs('device_test'), 2 * 60 * 1000);
    // 1) 运行中的任务持有设备：其他入口的请求被立即拒绝，不排队
    let release = null; const contexts = [];
    const first = manager.run({ kind: 'gui_task', source: 'chat', sessionId: 'chat', goal: '在淘宝搜索', maxSteps: 4 },
      async context => { contexts.push(context); await new Promise(resolve => { release = resolve; }); return 'done'; });
    await tick();
    assert.equal(contexts.length, 1);
    assert.equal(contexts[0].source, 'chat'); assert.equal(contexts[0].deadlineAt, 60000 + 30000 * 4);
    assert.equal(manager.isDeviceBusy(), true); assert.equal(manager.activeTask().source, 'chat');
    let secondRan = false;
    const second = await manager.run({ kind: 'device_test', source: 'device_settings', sessionId: 'x', goal: 'test' },
      async () => { secondRan = true; });
    assert.equal(secondRan, false); assert.equal(second.termination, 'failed'); assert.equal(second.error, TASK_DEVICE_BUSY_MESSAGE);
    // 2) 取消只经同一个令牌向下传播；执行器停止之前设备锁不释放
    let cancelSeenAt = null; contexts[0].cancellation.subscribe(() => { cancelSeenAt = now; });
    now = 1000;
    assert.equal(manager.cancelActive('cancelled_by_user'), true);
    assert.equal(cancelSeenAt, 1000);
    assert.equal(manager.cancelActive('cancelled_by_user'), false, 'cancel is idempotent');
    assert.equal(manager.isDeviceBusy(), true, 'the lock is held while the engine is still stopping');
    release(); const firstResult = await first;
    assert.equal(firstResult.termination, 'cancelled_by_user');
    assert.equal(manager.isDeviceBusy(), false); assert.equal(manager.activeTask(), null);
    // 3) 超过截止时间：任务自己的时限到期，令牌取消，归类为 deadline_exceeded
    now = 5000; const deadlineTimers = timers.length;
    const slow = manager.run({ kind: 'gui_task', source: 'task_page', sessionId: 'p', goal: '慢任务', maxSteps: 2 },
      async context => { await new Promise((resolve, reject) => context.cancellation.subscribe(() => reject(new Error('engine stopped')))); });
    await tick();
    const deadlineTimer = timers[deadlineTimers];
    assert.equal(deadlineTimer.delay, 60000 + 30000 * 2);
    now += deadlineTimer.delay; deadlineTimer.callback();
    const slowResult = await slow;
    assert.equal(slowResult.termination, 'deadline_exceeded'); assert.equal(manager.isDeviceBusy(), false);
    // 4) 系统后台运行额度耗尽不是用户取消；普通失败与完成各自归类
    const expired = await manager.run({ kind: 'workflow', source: 'task_page', sessionId: 'p', goal: '采集' },
      async () => { throw new TaskAbortedError('background_execution_expired', 'PHONE_HDC_BACKGROUND_EXPIRED'); });
    assert.equal(expired.termination, 'background_execution_expired');
    const broken = await manager.run({ kind: 'workflow', source: 'task_page', sessionId: 'p', goal: '采集' },
      async () => { throw new Error('HDC 断开'); });
    assert.equal(broken.termination, 'failed'); assert.equal(broken.error, 'HDC 断开');
    const finished = await manager.run({ kind: 'device_test', source: 'device_settings', sessionId: 'd', goal: '测试' },
      async () => 'ok');
    assert.equal(finished.termination, 'completed'); assert.equal(finished.value, 'ok');
    // 5) 登录失效与应用销毁有各自的终止原因
    for (const reason of ['login_revoked', 'app_disposed']) {
      let unblock = null;
      const pending = manager.run({ kind: 'gui_task', source: 'home', sessionId: 'h', goal: 'g' },
        async context => { await new Promise((resolve, reject) => { unblock = resolve; context.cancellation.subscribe(reject); }); });
      await tick(); assert.equal(manager.cancelActive(reason), true); unblock();
      assert.equal((await pending).termination, reason);
    }
    // 6) 任务级审计由 Harness 统一记录：来源、目标、起止时间、终止原因
    assert.deepEqual(audit.map(entry => [entry.kind, entry.source, entry.termination]), [
      ['device_test', 'device_settings', 'failed'],
      ['gui_task', 'chat', 'cancelled_by_user'],
      ['gui_task', 'task_page', 'deadline_exceeded'],
      ['workflow', 'task_page', 'background_execution_expired'],
      ['workflow', 'task_page', 'failed'],
      ['device_test', 'device_settings', 'completed'],
      ['gui_task', 'home', 'login_revoked'],
      ['gui_task', 'home', 'app_disposed']]);
    assert.ok(audit.every(entry => entry.finishedAtWallMs > entry.startedAtWallMs && entry.taskId.length > 0));
    // 7) 具名资源：容量满即拒绝，租约显式释放后才可再申请
    const resources = new ManagedResourceScheduler();
    resources.configure(PHONE_DEVICE_RESOURCE, 1);
    const token = { cancelled: false, reason: null, subscribe: () => () => {} };
    const lease = resources.acquire(PHONE_DEVICE_RESOURCE, token, 'a');
    assert.throws(() => resources.acquire(PHONE_DEVICE_RESOURCE, token, 'b'), /resource_busy/);
    assert.deepEqual(resources.activeOwners(PHONE_DEVICE_RESOURCE), ['a']);
    lease.release(); lease.release();
    assert.equal(resources.isFree(PHONE_DEVICE_RESOURCE), true);
    // 8) 架构约束：Capability 不自建与 Harness 平行的生命周期、资源锁和任务级审计
    const root = new URL('../entry/src/main/', import.meta.url);
    for (const name of ['MobileCapability', 'PhoneGuiEngine', 'PhoneWorkflowEngine', 'MobileCapabilityBridge']) {
      const text = await fs.readFile(new URL('ets/capabilities/mobile/' + name + '.ets', root), 'utf8');
      assert.doesNotMatch(text, /new ManagedOperation\(|ManagedResourceScheduler|agent-core\/runtime\//, name + ' must not own task lifecycle or locks');
    }
  }],

  ['TASK-MANAGER-02 confirmation, step events and pause are owned by the Harness', async () => {
    const tick = () => new Promise(resolve => setTimeout(resolve, 0));
    let now = 0; const timers = []; const audit = []; const events = []; const pauses = [];
    const clock = { monotonicNow: () => now };
    const scheduler = { schedule: (delay, callback) => { const timer = { delay, callback, cancelled: false }; timers.push(timer);
      return { cancel: () => { timer.cancelled = true; } }; } };
    let decision = 'approved'; const asked = []; let confirmThrows = false;
    const manager = new TaskManager({ clock, scheduler, resources: new ManagedResourceScheduler(),
      audit: { record: entry => audit.push(entry) },
      confirmation: { needsConfirmation: request => request.source === 'chat',
        confirm: async request => { asked.push(request.goal); if (confirmThrows) throw new Error('dialog closed'); return decision; } } });
    manager.onTaskEvent(event => events.push(event.type + (event.step ? ':' + event.step.kind : '')));
    manager.onPauseChange(paused => pauses.push(paused));
    // 1) 未获用户同意的任务不会启动：执行器不运行、设备不被占用，结果归为用户取消并记入审计
    for (const outcome of ['rejected', 'dismissed', 'throws']) {
      decision = outcome === 'throws' ? 'approved' : outcome; confirmThrows = outcome === 'throws';
      let ran = false;
      const declined = await manager.run({ kind: 'gui_task', source: 'chat', sessionId: 'chat', goal: '打开淘宝' },
        async () => { ran = true; });
      assert.equal(ran, false, outcome + ': executor must not run without approval');
      assert.equal(declined.termination, 'cancelled_by_user'); assert.equal(declined.error, TASK_NOT_CONFIRMED_MESSAGE);
      assert.equal(manager.isDeviceBusy(), false);
    }
    assert.deepEqual(asked, ['打开淘宝', '打开淘宝', '打开淘宝']);
    // 不需要确认的入口（用户已在界面上明确点击开始）不会多问一次
    let ran = false; decision = 'approved'; confirmThrows = false;
    await manager.run({ kind: 'workflow', source: 'task_page', sessionId: 'task-page', goal: '采集账单' },
      async () => { ran = true; });
    assert.equal(ran, true); assert.equal(asked.length, 3, 'explicit task-page starts are not confirmed again');
    // 2) 执行器上报每一步，Harness 汇总为任务事件并写入任务级审计
    const stepped = await manager.run({ kind: 'gui_task', source: 'chat', sessionId: 'chat', goal: '搜索背包' },
      async context => {
        context.emitStep({ kind: 'screenshot' });
        context.emitStep({ kind: 'decision', action: 'click' });
        context.emitStep({ kind: 'action', action: 'click', detail: '搜索框' });
        context.emitStep({ kind: 'action', action: 'input', detail: '背包' });
        // 任务之外的上报无效：用另一个任务的上下文也不会计入
        return 'ok';
      });
    assert.equal(stepped.termination, 'completed');
    const last = audit[audit.length - 1];
    assert.deepEqual([last.screenshots, last.decisions, last.actions], [1, 1, 2]);
    assert.deepEqual(last.actionSummary, ['click 搜索框', 'input 背包']);
    assert.ok(events.includes('task_started') && events.includes('task_step:screenshot') &&
      events.includes('task_step:decision') && events.includes('task_step:action') && events.includes('task_finished'));
    assert.equal(events.filter(type => type.startsWith('task_step')).length, 4);
    // 3) 暂停与恢复由 Harness 决定，并通知执行器一方；取消暂停中的任务会先恢复再取消
    let unblock = null; let sawCancel = false;
    const pending = manager.run({ kind: 'gui_task', source: 'home', sessionId: 'home', goal: '长任务' },
      async context => { await new Promise((resolve, reject) => { unblock = resolve; context.cancellation.subscribe(() => { sawCancel = true; reject(new Error('stopped')); }); }); });
    await tick();
    assert.equal(manager.pauseActive(), true); assert.equal(manager.activeTask().paused, true);
    assert.equal(manager.pauseActive(), false, 'pause is idempotent');
    assert.equal(manager.cancelActive('cancelled_by_user'), true);
    assert.deepEqual(pauses, [true, false], 'the executor is resumed before the cancel signal reaches it');
    assert.equal(sawCancel, true);
    unblock();
    assert.equal((await pending).termination, 'cancelled_by_user');
    assert.ok(events.includes('task_paused') && events.includes('task_cancel_requested'));
    assert.ok(events.lastIndexOf('task_resumed') < events.lastIndexOf('task_cancel_requested'));
    assert.equal(manager.isPaused(), false);
    // 4) 暂停的时间不计入任务时限：恢复后截止时间顺延暂停的时长
    now = 90000; const timersBeforeResume = timers.length;
    let unblockResume = null;
    const longPause = manager.run({ kind: 'gui_task', source: 'home', sessionId: 'home', goal: '暂停很久的任务', maxSteps: 1 },
      async context => { await new Promise(resolve => { unblockResume = resolve; }); return 'ok'; });
    await tick();
    assert.equal(manager.pauseActive(), true);
    const beforePause = manager.activeTask().deadlineInMs;
    now += 50000;                                   // 暂停 50 秒，已超过该任务 90 秒的时限
    assert.equal(manager.activeTask().deadlineInMs, beforePause - 50000 > 0 ? beforePause - 50000 : 0);
    assert.equal(manager.resumeActive(), true);
    assert.equal(manager.activeTask().deadlineInMs, beforePause, 'the deadline moves forward by the paused duration');
    assert.equal(timers[timers.length - 1].delay, beforePause, 'the deadline timer is re-armed with the extended duration');
    assert.ok(timers.slice(0, timersBeforeResume).every(timer => timer.cancelled), 'the old deadline timer is replaced');
    unblockResume();
    assert.equal((await longPause).termination, 'completed', 'a long pause does not end in deadline_exceeded');
  }],

  ['AGENT-OUTCOME-01 runtime adapter derives success from the real tool outcome instead of assuming success', async () => {
    const run = async (execute, args = '{}') => {
      const tool = { name: 'record', description: '', parameters: {}, execute };
      const result = await new TestChatToolRuntimeAdapter(tool, { filesDir: '', sessionId: 's', userMessage: '' })
        .execute('call', args, new LoopCancellationToken());
      let payload;
      try { payload = JSON.parse(result.content); } catch { payload = result.content; }
      return { success: result.success, content: result.content, payload };
    };
    assert.equal((await run(async () => JSON.stringify({ ok: false, error: '缺少热量' }))).success, false, '{ok:false} string is a failure');
    assert.equal((await run(async () => JSON.stringify({ ok: true, id: 'meal-1' }))).success, true);
    assert.equal((await run(async () => 'plain text')).success, true, 'non-JSON text stays a success');
    assert.equal((await run(async () => ({ content: 'denied', isError: true }))).success, false, 'explicit ChatToolOutcome is honoured');
    assert.deepEqual(await run(async () => ({ content: 'fine', isError: false })), { success: true, content: 'fine', payload: 'fine' });
    await assert.rejects(run(async () => { throw new Error('boom'); }), /boom/);
    const registry = new testChatToolRegistry.ChatToolRegistry();
    registry.registerTool({ name: 'record', description: '', parameters: {}, async execute() { return JSON.stringify({ ok: false, error: 'x' }); } });
    const registered = await registry.executeToolCall({ id: 'c1', function: { name: 'record', arguments: '{}' } }, {});
    assert.equal(registered.success, false, 'registry path applies the same outcome rule');
  }],
  ['AGENT-OUTCOME-02 invalid arguments never reach the tool on the runtime path', async () => {
    const received = [];
    const tool = { name: 'record', description: '', parameters: {}, async execute(args) { received.push(args); return '{}'; } };
    const adapter = new TestChatToolRuntimeAdapter(tool, { filesDir: '', sessionId: 's', userMessage: '' });
    const invalid = await adapter.execute('call', '[1,2]', new LoopCancellationToken());
    assert.equal(invalid.success, false); assert.equal(JSON.parse(invalid.content).ok, false);
    const broken = await adapter.execute('call', '{bad json', new LoopCancellationToken());
    assert.equal(broken.success, false); assert.match(JSON.parse(broken.content).error, /parse failed/);
    assert.deepEqual(received, []);
    assert.equal((await adapter.execute('call', '', new LoopCancellationToken())).success, true);
    assert.deepEqual(received, ['{}']);
  }],
  ['AGENT-OUTCOME-03 ask_sub_agent reports an unfinished child as failure and keeps facts for a silent child', async () => {
    const makeTool = (runtimePrompt) => {
      const runtime = { setEventSink() {}, async retryResourceCleanup() {}, async prompt(request) { return runtimePrompt(request); } };
      const target = new TestRuntimeAgentTarget({ id: 'health', displayName: 'Health', description: '', sessionStore: {} },
        { model: 'm', tools: [] }, runtime, { create: input => input }, { now: () => 123 });
      const tool = createAskAgentTool({ list: () => [target], get: () => target });
      const adapter = new TestChatToolRuntimeAdapter(tool, { filesDir: '/files', sessionId: 's', userMessage: 'q' });
      adapter.setContext({ filesDir: '/files', sessionId: 's', userMessage: '记录这餐', imageDataUrls: [] });
      return (task) => adapter.execute('call', JSON.stringify({ agent_id: 'health', task }), new LoopCancellationToken()).then(r => JSON.parse(r.content));
    };
    const limited = await makeTool(async () => ({ content: '', finishReason: 'limit', reachedLimit: true, iterations: 10, toolCallCount: 10, toolFacts: [] }))('记录这餐');
    assert.equal(limited.ok, false, 'a child that exhausted its iterations is not a success'); assert.match(limited.error, /限定轮数/);
    const looped = await makeTool(async () => ({ content: '', finishReason: 'loop_detected', reachedLimit: false, iterations: 5, toolCallCount: 5 }))('记录这餐');
    assert.equal(looped.ok, false, 'a child stopped by the loop guard is not a success');
    const cancelledFact = { toolName: 'save_meal', toolCallId: 'c1', success: false, content: JSON.stringify({ ok: false, cancelled: true }) };
    const silent = await makeTool(async () => ({ content: '  ', finishReason: 'tool_terminal', iterations: 2, toolCallCount: 1, toolFacts: [cancelledFact] }))('记录这餐');
    assert.equal(silent.ok, true, 'a normally finished child stays a success');
    assert.deepEqual(silent.facts, [cancelledFact]); assert.equal(silent.meal_saved, false);
    assert.match(silent.answer, /没有返回文字内容/);
    const adapter = new TestChatToolRuntimeAdapter(createAskAgentTool({ list: () => [], get: () => null }), { filesDir: '', sessionId: 's', userMessage: '' });
    assert.equal(adapter.timeoutMs, 0, 'the nested agent run owns its own budget instead of the default tool timeout');
  }],
  ['AGENT-LOOP-01 repeated identical calls are blocked and a failing loop ends the run as loop_detected', async () => {
    let executions = 0, modelCalls = 0;
    const events = [], scope = { agentId: 'main', sessionNamespace: 'ns', runId: 'run' };
    const failing = { definition: { name: 'save_meal' }, async execute() { executions++; return { content: '{"ok":false}', success: false, terminal: false }; } };
    const loop = new AgentLoop({ model: { async complete() { modelCalls++;
      return { content: '', finishReason: 'tool_calls', toolCalls: [{ id: 'call-' + modelCalls, name: 'save_meal', argumentsText: '{"foods":[]}' }] }; } },
      pluginHost: { async beforeToolCall(call) { return call; }, async afterToolCall(_call, result) { return result; } },
      emit: event => events.push(event) });
    const result = await loop.run([], { maxIterations: 20, tools: [failing], stream: false }, { scope }, new LoopCancellationToken(), {});
    assert.equal(result.finishReason, 'loop_detected');
    assert.equal(result.iterations, 5, 'the run ends after five all-failed iterations instead of burning the cap');
    assert.equal(executions, 3, 'the fourth identical call is no longer executed');
    assert.equal(result.toolCallCount, 5);
    assert.deepEqual(result.toolFacts.map(fact => fact.success), [false, false, false, false, false]);
    assert.equal(result.toolFacts[3].content, LOOP_CALL_BLOCKED_MESSAGE);
    const blocked = events.filter(event => event.kind === 'tool_blocked');
    assert.equal(blocked.length, 2); assert.equal(blocked[0].toolName, 'save_meal'); assert.equal(blocked[0].iteration, 4);
    assert.equal(events.filter(event => event.kind === 'run_loop_detected').length, 1);
    assert.equal(events.filter(event => event.kind === 'tool_end').length, result.toolCallCount, 'every call still has a result for audit');
  }],
  ['AGENT-LOOP-02 distinct attempts and changed re-checks are never blocked and the iteration cap must be valid', async () => {
    const scope = { agentId: 'main', sessionNamespace: 'ns', runId: 'run' }, events = [], executed = [];
    const tools = [{ definition: { name: 'query' }, async execute(_id, args) { executed.push('query'); return { content: 'r' + executed.length, success: true, terminal: false }; } },
      { definition: { name: 'update' }, async execute(_id, args) { executed.push('update'); return { content: 'ok', success: true, terminal: false }; } }];
    const sequence = ['query', 'update', 'query', 'update', 'query', 'update', 'query', 'query', 'query'];
    const loop = new AgentLoop({ model: { async complete() { const name = sequence.shift();
      return name === undefined ? { content: 'done', finishReason: 'stop', toolCalls: [] } : { content: '', finishReason: 'tool_calls', toolCalls: [{ id: name + sequence.length, name, argumentsText: '{}' }] }; } },
      pluginHost: { async beforeToolCall(call) { return call; }, async afterToolCall(_call, result) { return result; } },
      emit: event => events.push(event) });
    const result = await loop.run([], { maxIterations: 30, tools, stream: false }, { scope }, new LoopCancellationToken(), {});
    assert.equal(result.finishReason, 'stop');
    assert.deepEqual(executed, ['query', 'update', 'query', 'update', 'query', 'update', 'query', 'query', 'query'], 'no call was skipped');
    assert.equal(events.some(event => event.kind === 'tool_blocked'), false);
    const guard = new TestLoopGuard();
    for (let attempt = 0; attempt < 6; attempt++) {
      assert.equal(guard.shouldBlock('query', '{"keywords":["k' + attempt + '"]}'), false, 'different arguments are different calls');
      guard.recordResult('query', '{"keywords":["k' + attempt + '"]}', false, 'no events');
      guard.endIteration();
    }
    assert.equal(guard.shouldBlock('query', '{"keywords":["k0"]}'), false);
    await assert.rejects(new AgentLoop({ model: {}, pluginHost: {}, emit() {} }).run([], { maxIterations: 0, tools: [] }, { scope }, { throwIfCancelled() {} }, {}), /maxIterations/);
    await assert.rejects(new AgentLoop({ model: {}, pluginHost: {}, emit() {} }).run([], { maxIterations: Infinity, tools: [] }, { scope }, { throwIfCancelled() {} }, {}), /maxIterations/);
  }],
  ['AGENT-LOOP-03 consecutive failed iterations end the run while a success resets the streak', () => {
    const guard = new TestLoopGuard();
    for (let round = 0; round < 4; round++) {
      guard.recordResult('ask_sub_agent', '{"task":"t' + round + '"}', false, 'error ' + round);
      assert.equal(guard.endIteration(), false);
    }
    guard.recordResult('query', '{}', true, 'ok');
    assert.equal(guard.endIteration(), false);
    for (let round = 0; round < 4; round++) {
      guard.recordResult('ask_sub_agent', '{"task":"r' + round + '"}', false, 'error ' + round);
      assert.equal(guard.endIteration(), false, 'the streak restarted after the successful iteration');
    }
    guard.recordResult('ask_sub_agent', '{"task":"r9"}', false, 'error 9');
    assert.equal(guard.endIteration(), true);
    assert.equal(guard.endIteration(), false, 'a turn without tool results never counts as failed');
  }],
  ['AGENT-LOOP-04 a tool can opt out of the default tool timeout', async () => {
    const scope = { agentId: 'main', sessionNamespace: 'ns', runId: 'run' };
    const slow = async () => { await new Promise(resolve => setTimeout(resolve, 30)); return { content: 'done', success: true, terminal: false }; };
    const tools = [{ definition: { name: 'default' }, execute: slow }, { definition: { name: 'patient' }, execute: slow, timeoutMs: 0 }];
    let modelCalls = 0;
    const loop = new AgentLoop({ model: { async complete() { modelCalls++; return modelCalls === 1 ?
      { content: '', finishReason: 'tool_calls', toolCalls: [{ id: 'c1', name: 'default', argumentsText: '{}' }, { id: 'c2', name: 'patient', argumentsText: '{}' }] } :
      { content: 'ok', finishReason: 'stop', toolCalls: [] }; } },
      pluginHost: { async beforeToolCall(call) { return call; }, async afterToolCall(_call, result) { return result; } }, emit() {} });
    const result = await loop.run([], { maxIterations: 3, tools, stream: false, toolTimeoutMs: 5 }, { scope }, new LoopCancellationToken(), {});
    assert.deepEqual(result.toolFacts.map(fact => [fact.toolName, fact.success]), [['default', false], ['patient', true]]);
    assert.match(result.toolFacts[0].content, /超时/);
    const mealToolsSource = await fs.readFile(new URL('../entry/src/main/ets/agents/health/HealthMealTools.ets', import.meta.url), 'utf8');
    assert.equal((mealToolsSource.match(/timeoutMs: 0,/g) || []).length, 1, 'save_meal waits for the user without a machine timeout');
  }],
  ['CHAT-UNFINISHED-01 iteration cap and loop detection produce an explicit notice with a retry card', async () => {
    const finished = [], state = { operationId: 'op', acceptsEvents: () => true, requireActive() {} };
    const persistence = { schedule() {}, finish: (_session, _message, content) => finished.push(content) };
    const limited = new MainChatStreamRun(new MainChatStreamViewModel(false), persistence, 's', 'm',
      { run: async request => { request.onEvent({ kind: 'message_update', content: '部分回答' }); return { content: '', finishReason: 'limit' }; } }, state, 1);
    await limited.execute([], 'ask', [], () => {});
    assert.match(finished[0], /^部分回答\n\n工具调用轮数已达到上限，本次回复未完成。/);
    assert.ok(finished[0].includes(globalThis.__actionCard.buildChatActionCardBlock('本次回复未完成，可重试', [{ label: '重试', message: '请重试刚才的请求。' }])));
    const looped = new MainChatStreamRun(new MainChatStreamViewModel(false), persistence, 's', 'm',
      { run: async () => ({ content: '', finishReason: 'loop_detected' }) }, state, 1);
    await looped.execute([], 'ask', [], () => {});
    assert.match(finished[1], /^检测到工具调用陷入重复，本次回复已提前停止。/); assert.match(finished[1], /换一种方法/);
    const normal = new MainChatStreamRun(new MainChatStreamViewModel(false), persistence, 's', 'm',
      { run: async () => ({ content: 'response', finishReason: 'stop' }) }, state, 1);
    await normal.execute([], 'ask', [], () => {});
    assert.equal(finished[2], 'response', 'a conclusive run is persisted unchanged');
    assert.match(unfinishedChatContent('<think>partial', true), /^<think>partial\n<\/think>\n\n检测到工具调用陷入重复/);
  }],

  ['TASK-MANAGER-03 travel planning uses its own seat beside phone tasks, with separate events and audit ownership', async () => {
    const tick = () => new Promise(resolve => setTimeout(resolve, 0));
    let now = 0; const timers = []; const audit = []; const phoneEvents = []; const travelEvents = [];
    const clock = { monotonicNow: () => now };
    const scheduler = { schedule: (delay, callback) => { const timer = { delay, callback, cancelled: false }; timers.push(timer);
      return { cancel: () => { timer.cancelled = true; } }; } };
    const manager = new TaskManager({ clock, scheduler, resources: new ManagedResourceScheduler(),
      audit: { record: entry => audit.push(entry) }, wallClock: () => 1000 });
    manager.onTaskEvent(event => phoneEvents.push(event.kind + ':' + event.type));
    manager.onTravelTaskEvent(event => travelEvents.push(event.kind + ':' + event.type));
    // 时限与执行席位按任务类型区分：手机操作共用设备锁，旅游规划用自己的席位
    assert.equal(taskDeadlineMs('travel_plan'), 10 * 60 * 1000);
    assert.equal(taskResource('gui_task'), PHONE_DEVICE_RESOURCE);
    assert.equal(taskResource('workflow'), PHONE_DEVICE_RESOURCE);
    assert.equal(taskResource('travel_plan'), TRAVEL_PLAN_RESOURCE);
    assert.equal(manager.isDeviceBusy(), false); assert.equal(manager.isTravelBusy(), false);
    // 1) 手机任务占用设备期间，旅游规划在自己的席位上并行运行，互不阻塞
    let releasePhone = null; const phoneContexts = [];
    const phone = manager.run({ kind: 'gui_task', source: 'home', sessionId: 'home', goal: '打开地图' },
      async context => { phoneContexts.push(context); await new Promise(resolve => { releasePhone = resolve; }); return 'done'; });
    await tick();
    let releaseTravel = null; let travelCancelSeen = false;
    const travel = manager.run({ kind: 'travel_plan', source: 'chat', sessionId: 'travel', goal: '规划攻略', accountKey: 'account-a' },
      async context => { context.cancellation.subscribe(() => { travelCancelSeen = true; });
        await new Promise(resolve => { releaseTravel = resolve; }); return 'draft'; });
    await tick();
    assert.equal(manager.isDeviceBusy(), true); assert.equal(manager.isTravelBusy(), true);
    assert.equal(manager.activeTask().kind, 'gui_task', 'the phone view is not disturbed by the travel task');
    assert.equal(manager.travelTask().kind, 'travel_plan');
    assert.notEqual(manager.travelTask().taskId, manager.activeTask().taskId);
    // 同类席位被占用时立即拒绝，提示语区分两类任务
    let secondTravelRan = false;
    const second = await manager.run({ kind: 'travel_plan', source: 'home', sessionId: 'travel-2', goal: '另一份攻略' },
      async () => { secondTravelRan = true; });
    assert.equal(secondTravelRan, false); assert.equal(second.termination, 'failed'); assert.equal(second.error, TASK_TRAVEL_BUSY_MESSAGE);
    // 2) 取消按任务编号精确到达：旅游任务被取消，手机任务不受影响
    assert.equal(manager.cancel(manager.travelTask().taskId), true);
    assert.equal(travelCancelSeen, true);
    assert.equal(phoneContexts[0].cancellation.cancelled, false);
    releaseTravel();
    assert.equal((await travel).termination, 'cancelled_by_user');
    assert.equal(manager.travelTask(), null); assert.equal(manager.isTravelBusy(), false);
    assert.equal(manager.activeTask().kind, 'gui_task');
    releasePhone(); const phoneResult = await phone;
    assert.equal(phoneResult.termination, 'completed'); assert.equal(phoneResult.value, 'done');
    // 3) 事件分流：手机能力的订阅者只收到手机任务的事件，不会把旅游任务的结束当成手机任务结束
    assert.ok(phoneEvents.length > 0 && phoneEvents.every(name => name.startsWith('gui_task:')));
    assert.deepEqual(travelEvents, ['travel_plan:task_started', 'travel_plan:task_cancel_requested', 'travel_plan:task_finished']);
    // 4) 审计记录任务归属的账号与会话
    const travelAudit = audit.filter(entry => entry.kind === 'travel_plan');
    assert.deepEqual(travelAudit.map(entry => [entry.accountKey, entry.sessionId, entry.termination]), [
      ['', 'travel-2', 'failed'], ['account-a', 'travel', 'cancelled_by_user']]);
  }],

  ['TRAVEL-AGENT-01 travel tools turn model arguments into validated commands and return service cards verbatim', async () => {
    // 夹具：模型给出的参数与工具返回的视图，用例只引用这里的标识。
    const toolFixture = {
      session: { sessionId: 'travel-session' },
      token: { isCancelled: false, throwIfCancelled() {}, onCancel() { return () => {}; } },
      briefArgs: { cities: [{ city: '成都', days: 2 }, { city: '重庆', days: 2 }], start_date: '2027-04-04', duration_days: 4,
        budget_cny: 3000, must_visit: [{ name: '武侯祠', city: '成都', day_index: 1, start_time: '09:30' }],
        day_windows: [{ day_index: 2, start_time: '10:00', end_time: '20:00' }] },
      expectedChanges: { cities: [{ city: '成都', days: 2 }, { city: '重庆', days: 2 }], startDate: '2027-04-04', durationDays: 4,
        budgetCny: 3000, mustVisit: [{ id: '', kind: 'visit', name: '武侯祠', city: '成都', dayIndex: 1, startTime: '09:30' }],
        dayWindows: [{ dayIndex: 2, startTime: '10:00', endTime: '20:00' }] },
      confirmCard: { title: '请确认旅行需求', text: '目的地：成都、重庆', actions: [{ label: '开始规划', message: '确认攻略需求 brief-1 版本 3，开始规划' }] }
    };
    const calls = [];
    const views = {
      update: { ok: true, action: 'confirm', message: '旅行需求已齐全', brief: { id: 'brief-1', version: 3 }, card: toolFixture.confirmCard },
      confirm: { ok: true, action: 'progress', message: '正在排程', task: { taskId: 'task-1', state: 'running', phase: 'schedule', attempt: 1, waitingFor: [] } },
      retry: { ok: false, action: 'error', message: '没有可以重试的攻略规划' }
    };
    const fakeService = {
      resolveTravelIntent: async (intent, session) => { calls.push(['intent', intent, session]); return views[intent.action] ?? views.update; },
      confirmBrief: async (briefId, version, session) => { calls.push(['confirm', briefId, version, session]); return views.confirm; },
      readTravelTask: async (taskId, after, session) => { calls.push(['read', taskId, after, session]); return views.confirm; },
      correctPreference: async (statement, memoryId, revision) => { calls.push(['correct', statement, memoryId, revision]); return { ok: true, action: 'result', message: '已更新' }; },
      rememberPreference: async statement => { calls.push(['remember', statement]); return { ok: true, action: 'result', message: '已记住' }; }
    };
    globalThis.__travelFakeService = fakeService;
    const source = (await fs.readFile(new URL('../entry/src/main/ets/agents/travel/TravelTools.ets', import.meta.url), 'utf8'))
      .replace(/import[^;]+;\s*/g, '');
    const { createTravelTools } = await import(`data:text/javascript;base64,${Buffer.from(stripTypeScriptTypes(
      'const parseJsonCompat = JSON.parse, stringifyJsonCompat = JSON.stringify;\n' +
      'const TravelPlanningBridge = { current: () => globalThis.__travelFakeService, ensureRecovered() {} };\n' + source,
      { mode: 'strip' })).toString('base64')}`);
    const tools = createTravelTools(fakeService);
    const tool = name => tools.find(item => item.definition.name === name);
    const run = (name, args) => tool(name).execute('call-1', JSON.stringify(args), toolFixture.token, { sessionId: toolFixture.session.sessionId });
    // 工具集合覆盖需求、确认、进度、取消、重试、打开、修订、生效、地点、天气与偏好
    assert.deepEqual(tools.map(item => item.definition.name), ['save_travel_brief', 'confirm_travel_brief', 'read_travel_task',
      'cancel_travel_task', 'retry_travel_task', 'open_travel_target', 'revise_trip_plan', 'publish_trip_plan', 'search_travel_places',
      'travel_weather', 'read_travel_preferences', 'remember_travel_preference', 'forget_travel_preference']);
    // 1) 模型给出的下划线参数转换成领域的字段变更，并定位到本会话
    const saved = JSON.parse((await run('save_travel_brief', toolFixture.briefArgs)).content);
    assert.deepEqual(calls[0], ['intent', { action: 'update', targetId: undefined, expectedVersion: undefined, changes: toolFixture.expectedChanges }, toolFixture.session]);
    assert.equal(saved.ok, true); assert.equal(saved.action, 'confirm');
    assert.equal(saved.brief_id, 'brief-1'); assert.equal(saved.version, 3);
    // 确认卡由服务生成，工具把它原样放进结果，模型只需照抄
    assert.ok(saved.card_block.startsWith('```card\n{') && saved.card_block.endsWith('\n```'));
    assert.deepEqual(JSON.parse(saved.card_block.slice('```card\n'.length, -'\n```'.length)), toolFixture.confirmCard);
    await run('save_travel_brief', { create_new: true, title: null, budget_cny: null, interests: null });
    assert.equal(calls[1][1].action, 'create', 'an explicit new request creates a new brief');
    assert.deepEqual(calls[1][1].changes, { title: null, budgetCny: null, interests: null }, 'null clears and omitted fields stay unchanged');
    // 2) 确认、进度与修订把卡片上的编号和版本带给服务
    await run('confirm_travel_brief', { brief_id: 'brief-1', expected_version: 3 });
    assert.deepEqual(calls[2], ['confirm', 'brief-1', 3, toolFixture.session]);
    const progress = JSON.parse((await run('read_travel_task', { task_id: 'task-1', after_sequence: 4 })).content);
    assert.deepEqual(calls[3], ['read', 'task-1', 4, toolFixture.session]);
    assert.equal(progress.task_id, 'task-1'); assert.equal(progress.task_state, 'running'); assert.equal(progress.task_phase, 'schedule');
    await run('read_travel_task', { referenced: true, mention: '成都' });
    assert.deepEqual(calls[4][1], { action: 'progress', targetId: undefined, referenced: true, mention: '成都' });
    await run('revise_trip_plan', { plan_id: 'plan-1', expected_version: 2, day_windows: [{ day_index: 2, start_time: '10:00', end_time: '20:00' }] });
    assert.equal(calls[5][1].action, 'revise'); assert.equal(calls[5][1].targetId, 'plan-1'); assert.equal(calls[5][1].expectedVersion, 2);
    // 3) 服务报告的失败如实返回给模型
    const failed = await run('retry_travel_task', {});
    assert.equal(failed.success, false);
    assert.equal(JSON.parse(failed.content).message, '没有可以重试的攻略规划');
    // 4) 纠正偏好携带期望版本；没有规划服务时工具明确报告不可用
    await run('remember_travel_preference', { key: 'activity_start', value: '09:00', text: '更正九点出门', corrected: true,
      expected_memory_id: 'm-early', expected_revision: 2 });
    assert.deepEqual(calls.find(call => call[0] === 'correct'),
      ['correct', { key: 'activity_start', value: '09:00', text: '更正九点出门', corrected: true }, 'm-early', 2]);
    globalThis.__travelFakeService = null;
    const orphan = await createTravelTools()[0].execute('call-2', '{}', toolFixture.token, {});
    assert.equal(orphan.success, false);
    assert.match(orphan.content, /尚未初始化/);
  }],
];

let failures = 0;
for (const [name, run] of tests) {
  try {
    await run();
    console.log(`PASS ${name}`);
  } catch (error) {
    failures++;
    console.error(`FAIL ${name}:`, error);
  }
}
console.log(`${tests.length - failures}/${tests.length} contract checks passed`);
if (failures) process.exitCode = 1;

