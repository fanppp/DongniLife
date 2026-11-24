import { ChatSummaryPort, ChatSummarySourceMessage } from '../../ports/model/ChatSummaryPort';
import { ChatContextSummaryPort } from '../../ports/model/ChatContextSummaryPort';

export class ChatContextSummaryUseCase implements ChatContextSummaryPort {
  private readonly model: ChatSummaryPort;
  constructor(model: ChatSummaryPort) { this.model = model; }

  async summarize(previousSummary: string, messages: ChatSummarySourceMessage[]): Promise<string> {
    if (previousSummary.trim().length === 0 && messages.length === 0) return '';
    let lines: string[] = [];
    for (let i = 0; i < messages.length; i++) {
      let role = messages[i].role === 'user' ? '用户' : messages[i].role === 'assistant' ? '助手' :
        messages[i].role === 'system' ? '系统' : '工具结果';
      let text = messages[i].content.trim().replace(/\s+/g, ' ');
      if (text.length > 1600) {
        let headLength = Math.floor(1600 * 0.62);
        let tailLength = 1600 - headLength - 8;
        text = text.substring(0, headLength) + ' ... ' + text.substring(text.length - tailLength);
      }
      lines.push('[' + role + '] ' + text);
    }
    let history = lines.join('\n\n');
    if (history.length > 120000) history = history.substring(history.length - 120000);
    let userPrompt = '请压缩下面的聊天历史，输出中文摘要。要求：保留用户目标、已经确认的事实、重要结论、工具结果和待办状态；不要加入新事实；不要输出思考过程。\n\n' +
      '【已有摘要】\n' + (previousSummary.trim().length > 0 ? previousSummary.trim() : '无') +
      '\n\n【新增较早历史】\n' + history;
    let summary = await this.model.summarize('你是会话历史压缩器，只输出可用于后续对话续接的简洁摘要。', userPrompt);
    return summary.trim();
  }
}
