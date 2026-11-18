import { DataManagerStorage } from '../datamanager/DataManagerStorage';
import { parseNumberedEntries } from '../datamanager/DataManagerUtils';
import { NumberedEntry } from '../datamanager/DataManagerTypes';
import { ShareInsight } from './ShareInsightService';
import { GalleryAnalysisResult } from './gallery/GalleryTypes';
import { RecSignals } from '../recommend/RecSignals';
import { RecSignal } from '../recommend/RecTypes';

// 分享确认内容写入个人记忆（PRD 8.5 步骤 8）：
// 以编号条目追加到 daily-log 的分享命名空间文件，标记 daily 变更，
// 下次采集同步时由索引管线提取事实/待办信号并进入推荐。
export class ShareMemoryWriter {
  private static readonly RELATIVE_PREFIX: string = 'app-share__manual__';

  static save(filesDir: string, result: GalleryAnalysisResult, insight: ShareInsight,
    asTodo: boolean): string {
    let storage = new DataManagerStorage();
    let date = ShareMemoryWriter.todayKey();
    let fileName = ShareMemoryWriter.RELATIVE_PREFIX + (asTodo ? 'todo' : 'fact') + '.md';
    let relativePath = date + '/' + fileName;
    let path = storage.join(filesDir, 'workflows', 'daily-log', relativePath);
    let existing = storage.readText(path, '');
    let entries = parseNumberedEntries(ShareMemoryWriter.stripMetadata(existing));
    let lines: string[] = [];
    entries.forEach((entry: NumberedEntry) => {
      lines.push(entry.text);
    });
    lines.push(ShareMemoryWriter.buildEntryText(result, insight, asTodo));
    let metadata = '{"workflow_metadata":{"source_kind":"app_share"},"latest_entry_index":' +
      lines.length.toString() + '}';
    let content = '<!-- DAILY_LOG_METADATA\n' + metadata + '\n-->\n\n' +
      '# 分享' + (asTodo ? '待办' : '记录') + ' / ' + date + '\n\n' +
      lines.map((text: string, index: number): string =>
        (index + 1).toString() + '. ' + text.replace(/\n+/g, ' ') + '\n').join('\n');
    storage.writeTextAtomic(path, content);
    // P2 快递取件：识别到 pickup 信号则落一条 express 信号，供推荐管线触发（设计稿 §7.2）。
    ShareMemoryWriter.maybeWriteExpressSignal(filesDir, result, insight, storage);
    return relativePath;
  }

  // 快递取件信号：todo.type==='pickup' 或 structured.order 存在时写入 RecSignals。
  // place/order/time 是端侧原文，只进信号文件与推荐池（UI 展示），绝不外发模型。
  private static maybeWriteExpressSignal(filesDir: string, result: GalleryAnalysisResult,
    insight: ShareInsight, storage: DataManagerStorage): void {
    let isPickup = insight.todo !== null && insight.todo.type === 'pickup';
    let hasOrder = insight.structured.order.length > 0;
    if (!isPickup && !hasOrder) { return; }
    try {
      let signal: RecSignal = {
        id: result.id.length > 0 ? result.id : ('express-' + Date.now().toString()),
        kind: 'express',
        place: insight.structured.place,
        order: insight.structured.order,
        time: insight.structured.time,
        detectedAt: new Date().toISOString()
      };
      new RecSignals(filesDir, storage).add(signal);
    } catch (e) {
      // 信号写入失败不影响记忆保存主流程。
    }
  }

  private static buildEntryText(result: GalleryAnalysisResult, insight: ShareInsight, asTodo: boolean): string {
    let parts: string[] = [];
    if (asTodo && insight.todo !== null) {
      parts.push('【待办】' + insight.todo.text);
      if (insight.todo.deadline.length > 0) { parts.push('截止 ' + insight.todo.deadline); }
    } else {
      parts.push('【截图记录】' + (result.title.length > 0 ? result.title : result.summary));
    }
    insight.facts.forEach((fact: string) => { parts.push('事实：' + fact); });
    let structured = insight.structured;
    if (structured.time.length > 0) { parts.push('时间：' + structured.time); }
    if (structured.place.length > 0) { parts.push('地点：' + structured.place); }
    if (structured.persons.length > 0) { parts.push('人物：' + structured.persons); }
    if (structured.amount.length > 0) { parts.push('金额：' + structured.amount); }
    if (structured.order.length > 0) { parts.push('订单：' + structured.order); }
    if (structured.travel.length > 0) { parts.push('行程：' + structured.travel); }
    parts.push('来源：系统分享截图分析（' + result.category + '，' + result.date + '，' + result.id + '）');
    return parts.join('；');
  }

  private static stripMetadata(content: string): string {
    let end = content.indexOf('-->');
    if (content.startsWith('<!-- DAILY_LOG_METADATA') && end >= 0) {
      return content.substring(end + 3);
    }
    return content;
  }

  private static todayKey(): string {
    let now = new Date();
    let month = (now.getMonth() + 1).toString().padStart(2, '0');
    let day = now.getDate().toString().padStart(2, '0');
    return now.getFullYear().toString() + '-' + month + '-' + day;
  }
}
