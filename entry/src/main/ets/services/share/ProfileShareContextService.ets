import { ChatMessage } from '../../domain/chat/ChatSessionTypes';

export interface ProfileShareSessionTitleSource { id: string; title: string; }

export class ProfileShareContextService {
  activeTitle(sessions: ProfileShareSessionTitleSource[], activeSessionId: string): string {
    for (let i = 0; i < sessions.length; i++) {
      if (sessions[i].id === activeSessionId) return sessions[i].title;
    }
    return '当前聊天';
  }

  recentLines(messages: ChatMessage[], compact: (text: string, maxLength: number) => string): string[] {
    let lines: string[] = [];
    let start = Math.max(0, messages.length - 8);
    for (let i = start; i < messages.length; i++) {
      let message = messages[i];
      if (message.kind !== 'chat' || message.content.trim().length === 0) continue;
      lines.push(message.role + '：' + compact(message.content, 180));
    }
    return lines;
  }
}
