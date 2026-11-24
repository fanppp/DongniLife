import { IndexedEvent } from '../../domain/data/IndexedEvent';
import { HomeDomainViewModel } from '../../domain/home/HomeModels';
import { HomeTaskSuggestion } from '../../domain/home/HomeTaskSuggestion';
import { HomeComfortChatMessage, HomeComfortConcern } from '../../usecases/home/HomeEmotionalSupport';
import { HomeComfortChatResult } from '../../usecases/home/HomeComfortChatUseCase';

export interface HomeAiPort {
  ensureReady(): void;
  cancelAll(): void;
  settleCleanup(): Promise<boolean>;
  suggest(events: IndexedEvent[], domains: HomeDomainViewModel[], previous: HomeTaskSuggestion[],
    dateKey: string, nextBatchId: () => string): Promise<HomeTaskSuggestion[]>;
  concerns(events: IndexedEvent[], dateKey: string, nextBatchId: () => string): Promise<HomeComfortConcern[]>;
  reply(concern: HomeComfortConcern, history: HomeComfortChatMessage[], events: IndexedEvent[],
    dateKey: string): Promise<HomeComfortChatResult>;
}
