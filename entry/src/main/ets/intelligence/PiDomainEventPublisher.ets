// 领域事件发布入口（平台层）：业务记录保存成功后，经公共适配器把规范事件交给 Data Core。
// Agent 工具与分享链路只依赖本入口，不直接接触 PersonalIntelligence HAR。
// 它不要求运行时已打开：未打开时先把事件登记到按身份分区的事件日志，下次刷新时由 Data Core 重放。
// 发布失败只记录告警，绝不反向影响餐食、行程等业务记录本身的保存。

import { DataManagerStorage } from '../datamanager/DataManagerStorage';
import { AppLogger } from '../utils/AppLogger';
import { personalIntelligenceSession } from './IntelligenceSession';
import { HarmonyIntelligenceRuntime } from './HarmonyIntelligenceRuntime';
import { piCreateDomainRegistry } from './domains/PiDomainCatalog';
import type { PiDomainBusinessRecord } from './domains/PiDomainAdapter';
import { PI_DOMAIN_HEALTH, PI_DOMAIN_TRAVEL, PI_NAMESPACE_HEALTH_AGENT, PI_NAMESPACE_TRAVEL_AGENT } from './contracts/PiContractValues';
import { DataCoreEventJournal } from './datacore/PiEventJournal';
import { PiFileJournalStore, piEventJournalPath } from './PiFileJournalStore';
import { PiDataCoreService } from './datacore/PiDataCoreService';
import { recordOwnerKey } from '../domain/records/RecordOwnerKey';

const MODULE: string = 'PersonalIntelligence';

// 业务记录变化的监听者：主动引擎据此在界面刷新之外重新决策。监听者不得抛出异常，也不被等待。
const dataChangeListeners: ((domain: string) => void)[] = [];

function piDomainOfNamespace(namespace: string): string {
  if (namespace === PI_NAMESPACE_HEALTH_AGENT) return PI_DOMAIN_HEALTH;
  if (namespace === PI_NAMESPACE_TRAVEL_AGENT) return PI_DOMAIN_TRAVEL;
  return '';
}

export interface PiRetraction {
  namespace: string;
  key: string;
}

export class PiDomainEventPublisher {
  /** 发布一条业务记录；`retractAfter` 指定在事件处理完成后要撤回的来源，例如被新行程覆盖的旧行程。 */
  static publishRecord(filesDir: string, record: PiDomainBusinessRecord, retractAfter?: PiRetraction): Promise<void> {
    return PiDomainEventPublisher.run((): Promise<void> => PiDomainEventPublisher.publishWork(filesDir, record, retractAfter));
  }

  static retract(filesDir: string, namespace: string, key: string): Promise<void> {
    return PiDomainEventPublisher.run((): Promise<void> => PiDomainEventPublisher.retractWork(filesDir, namespace, key));
  }

  /** 登记业务记录变化的监听者，返回取消登记的函数。运行时未打开时事件只被登记，监听者在下次刷新的重放之后才会被间接触发。 */
  static addListener(listener: (domain: string) => void): () => void {
    dataChangeListeners.push(listener);
    return (): void => {
      const index = dataChangeListeners.indexOf(listener);
      if (index >= 0) dataChangeListeners.splice(index, 1);
    };
  }

  private static notify(domain: string): void {
    if (domain.length === 0) return;
    for (const listener of dataChangeListeners.slice()) {
      try { listener(domain); } catch (error) {
        AppLogger.warnCause(MODULE, 'Data-change listener failed; the next refresh re-evaluates', error as Error);
      }
    }
  }

  private static async publishWork(filesDir: string, record: PiDomainBusinessRecord,
    retractAfter?: PiRetraction): Promise<void> {
    const runtime = HarmonyIntelligenceRuntime.currentIfOpen();
    if (runtime !== undefined) {
      await runtime.data.publishRecord(record);
      if (retractAfter !== undefined) await runtime.data.retract(retractAfter.namespace, retractAfter.key);
      PiDomainEventPublisher.notify(record.domain);
      return;
    }
    const now = new Date().toISOString();
    const journal = PiDomainEventPublisher.journal(filesDir);
    PiDataCoreService.journalRecord(journal, record, piCreateDomainRegistry(), now);
    if (retractAfter !== undefined) PiDataCoreService.journalRetract(journal, retractAfter.namespace, retractAfter.key, now);
  }

  private static async retractWork(filesDir: string, namespace: string, key: string): Promise<void> {
    const runtime = HarmonyIntelligenceRuntime.currentIfOpen();
    if (runtime !== undefined) {
      await runtime.data.retract(namespace, key);
      PiDomainEventPublisher.notify(piDomainOfNamespace(namespace));
      return;
    }
    PiDataCoreService.journalRetract(PiDomainEventPublisher.journal(filesDir), namespace, key, new Date().toISOString());
  }

  private static async run(work: () => Promise<void>): Promise<void> {
    try { await work(); } catch (error) {
      AppLogger.warnCause(MODULE, 'Life event publication will retry on next refresh', error as Error);
    }
  }

  private static journal(filesDir: string): DataCoreEventJournal {
    const storage = new DataManagerStorage();
    const ownerScope = recordOwnerKey(personalIntelligenceSession.require());
    return new DataCoreEventJournal(new PiFileJournalStore(storage, piEventJournalPath(storage, filesDir, ownerScope)));
  }
}
