import { pathToFileURL, fileURLToPath } from 'node:url';
import { existsSync, readFileSync } from 'node:fs';
import { stripTypeScriptTypes } from 'node:module';
import { coreSourceRoot, verifyPersonalIntelligenceArtifact } from './verify_pi_artifact.mjs';
const core = pathToFileURL(coreSourceRoot + '/src/main/ets/');
let verified;
const exports = {
  'shared/application/CoreSchema.ts': ['CORE_SCHEMA_VERSION'],
  'shared/application/UserIdentity.ts': ['TrustedUserContext'],
  'bootstrap/SqlSourceProcessingBootstrap.ts': ['createSqlSourceProcessingService'],
  'bootstrap/SqlMemoryBootstrap.ts': ['createSqlTransactionalSourceIngestion'],
  'bootstrap/SqlMemoryReadBootstrap.ts': ['createSqlMemoryReadService'],
  'bootstrap/SqlSourceDeletionBootstrap.ts': ['createSqlSourceDeletionService'],
  'bootstrap/SqlRecommendationBootstrap.ts': ['createSqlRecommendationRuntime'],
  'bootstrap/SqlRecommendationEventsBootstrap.ts': ['createSqlRecommendationEventRuntime'],
  'bootstrap/SqlOutboxBootstrap.ts': ['createSqlOutboxDispatcher'],
  'bootstrap/SqlLifePlanBootstrap.ts': ['createSqlLifePlanService'],
  'bootstrap/SqlPendingMemoryBootstrap.ts': ['createSqlPendingMemoryService'],
  'memory/application/IngestSource.ts': ['SourceType', 'SourceStatus'],
  'memory/domain/MemoryEvent.ts': ['MemoryEventType'],
  'memory/domain/Memory.ts': ['MemoryType', 'MemoryConfirmation', 'MemoryStatus', 'EvidenceAssertion'],
  'feedback/application/SubmitFeedback.ts': ['FeedbackType'],
  'recommendation/infrastructure/SqlRecommendationEvidenceReader.ts': ['SqlRecommendationEvidenceReader'],
  'memory/infrastructure/SqlRejectMemory.ts': ['SqlRejectMemory'],
  'shared/infrastructure/SqlOutbox.ts': ['SqlOutbox'],
};
export async function resolve(specifier, context, next) {
  if (specifier === '@personal-intelligence/core') {
    verified ??= verifyPersonalIntelligenceArtifact();
    await verified;
    return { url: 'pi:core', shortCircuit: true };
  }
  if (specifier.startsWith('.') && context.parentURL?.startsWith('file:') && !/\.[a-z]+$/i.test(specifier)) {
    for (const extension of ['.ts', '.ets']) {
      const url = new URL(specifier + extension, context.parentURL);
      if (existsSync(fileURLToPath(url))) return { url: url.href, shortCircuit: true };
    }
  }
  return next(specifier, context);
}
export async function load(url, context, next) {
  if (url === 'pi:core') return { format: 'module', shortCircuit: true, source: Object.entries(exports)
    .map(([path, names]) => `export { ${names.join(', ')} } from ${JSON.stringify(new URL(path, core).href)};`).join('\n') };
  if (url.endsWith('.ets')) return { format: 'module', shortCircuit: true,
    source: stripTypeScriptTypes(readFileSync(fileURLToPath(url), 'utf8'), { mode: 'transform' }) };
  return next(url, context);
}
