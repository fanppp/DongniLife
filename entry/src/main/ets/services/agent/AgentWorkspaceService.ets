import { AgentDirectory } from './AgentDirectory';
import { AgentAuditRecord, AgentAuditSummary, AgentChatTurn, AgentDetail, AgentOverview } from './AgentTypes';
import { AgentMemoryEntry } from './AgentMemory';
import { AgentTargetRegistry } from '../../adapters/agent/AgentTargetRegistry';
import { AgentImageAttachments } from '../../adapters/agent/AgentAdapterTypes';
import { ChatToolRegistry } from '../../utils/ChatToolRegistry';
import { buildAgentRoutingPromptBlock, createAskAgentTool } from '../../agents/AgentHostTool';
import { CHAT_MESSAGE_KIND_CHAT } from '../../pages/chat/ChatSessionTypes';
import { GalleryPhotoPicker } from '../../utils/gallery/GalleryPhotoPicker';
import { AppLogger } from '../../utils/AppLogger';

export interface AgentWorkspaceConfig {
  filesDir: string;
  cloudReady: () => boolean;
}

/** Application service for extensible Agent pages. ArkUI pages only bind its DTOs and commands. */
export class AgentWorkspaceService {
  private directory: AgentDirectory;
  private targets: AgentTargetRegistry;
  private config: AgentWorkspaceConfig;

  constructor(directory: AgentDirectory, targets: AgentTargetRegistry, config: AgentWorkspaceConfig) {
    this.directory = directory;
    this.targets = targets;
    this.config = config;
  }

  overviews(): AgentOverview[] { return this.directory.overviews(this.config.filesDir); }

  memoryEntries(agentId: string): AgentMemoryEntry[] {
    return this.directory.readMemory(agentId, this.config.filesDir);
  }

  routingPromptBlock(): string { return buildAgentRoutingPromptBlock(this.targets); }
  targetCount(): number { return this.targets.list().length; }

  registerRoutingTool(registry: ChatToolRegistry): void {
    registry.registerTool(createAskAgentTool(this.targets));
  }

  detail(agentId: string): AgentDetail {
    let manifest = this.directory.get(agentId);
    if (manifest === null) return { id: agentId, displayName: '', description: '', memoryEntries: [], audits: [] };
    let audits: AgentAuditSummary[] = [];
    let files = this.directory.listAuditFiles(agentId, this.config.filesDir)
      .filter((name: string): boolean => name.endsWith('.json') && !name.startsWith('eval-')).sort().reverse();
    for (let i = 0; i < files.length && audits.length < 50; i++) {
      let runId = files[i].substring(0, files[i].length - 5);
      let record: AgentAuditRecord | null = this.directory.readAuditRecord(agentId, this.config.filesDir, runId);
      if (record === null || record.finishReason === 'running') continue;
      audits.push({ runId: record.runId, startedAt: record.startedAt, finishReason: record.finishReason,
        userMessage: record.userMessage, content: record.content, toolCalls: record.toolCalls });
    }
    return { id: manifest.id, displayName: manifest.displayName, description: manifest.description,
      memoryEntries: this.directory.readMemory(agentId, this.config.filesDir), audits: audits };
  }

  history(agentId: string): AgentChatTurn[] {
    let target = this.targets.get(agentId);
    if (target === null) return [];
    let result: AgentChatTurn[] = [];
    let messages = target.getSessionStore().loadHistory();
    for (let i = 0; i < messages.length; i++) {
      let message = messages[i];
      if (message.kind !== CHAT_MESSAGE_KIND_CHAT || message.content.trim().length === 0) continue;
      if (message.role !== 'user' && message.role !== 'assistant') continue;
      let turn: AgentChatTurn = { role: message.role, text: message.content };
      if (message.role === 'user' && message.imagePaths !== undefined && message.imagePaths.length > 0) {
        turn.imagePaths = message.imagePaths.slice();
      }
      result.push(turn);
    }
    return result;
  }

  clear(agentId: string): void {
    let target = this.targets.get(agentId);
    if (target !== null && target.getSessionStore().clear !== undefined) target.getSessionStore().clear!();
  }

  async send(agentId: string, text: string, imageUris: string[]): Promise<string> {
    let target = this.targets.get(agentId);
    if (target === null) throw new Error('智能体未注册：' + agentId);
    if (this.config.filesDir.length === 0) throw new Error('存储目录未就绪。');
    if (!this.config.cloudReady()) throw new Error('请先在设置中配置模型服务。');
    let images: AgentImageAttachments | undefined = imageUris.length === 0 ? undefined : { uris: imageUris };
    let result = images === undefined ? await target.prompt(text) : await target.prompt(text, images);
    return result.content;
  }

  async pickImages(maxCount: number): Promise<string[]> {
    try { return await new GalleryPhotoPicker().selectImageUris(maxCount); }
    catch (error) {
      AppLogger.warnCause('Agent.Attachment', 'pick image failed', error as Error);
      return [];
    }
  }
}
