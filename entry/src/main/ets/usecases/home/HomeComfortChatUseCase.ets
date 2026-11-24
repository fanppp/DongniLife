import { IndexedEvent } from '../../datamanager/DataManagerTypes';
import { HomePlannerPort } from '../../ports/model/HomePlannerPort';
import { HomeComfortChatMessage, HomeComfortConcern, buildHomeComfortChatMessages,
  parseHomeComfortReply } from './HomeEmotionalSupport';

export interface HomeComfortChatResult {
  reply: string;
  contextMessageCount: number;
}

export class HomeComfortChatUseCase {
  private readonly planner: HomePlannerPort;
  constructor(planner: HomePlannerPort) { this.planner = planner; }

  async send(concern: HomeComfortConcern, history: HomeComfortChatMessage[], events: IndexedEvent[],
    dateKey: string): Promise<HomeComfortChatResult> {
    let messages = buildHomeComfortChatMessages(concern, history, events, dateKey);
    if (messages.length <= 1) throw new Error('请先输入想聊的内容');
    let response = await this.planner.completeMessages(messages);
    return { reply: parseHomeComfortReply(response), contextMessageCount: messages.length };
  }
}
