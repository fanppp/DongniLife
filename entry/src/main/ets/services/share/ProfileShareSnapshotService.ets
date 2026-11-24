import { ChatMessage, ChatSessionSummary } from '../../domain/chat/ChatSessionTypes';
import { HomeDomainViewModel, HomeProfileViewModel } from '../../datamanager/DataManagerTypes';
import { ProfileShareEnvelope, PROFILE_KNOCK_SHARE_UTD } from '../../utils/ProfileKnockShareService';
import { createAiGeneratedContentMetadata, ensureAiGeneratedTextNotice } from '../../utils/AiGeneratedContent';
import { getAppBundleName } from '../../utils/AppIdentity';
import { ProfileShareContextService } from './ProfileShareContextService';
import { ProfileShareTextService } from './ProfileShareTextService';
import { WallClockPort } from '../../ports/platform/WallClockPort';
import { ProfileShareSnapshotInput, ProfileShareSnapshotPort } from '../../ports/share/ProfileShareSnapshotPort';
export { ProfileShareSnapshotInput } from '../../ports/share/ProfileShareSnapshotPort';

export interface ProfileShareDomainSnapshot { domain: string; title: string; desc: string; fullDesc: string; claims: string[]; eventCount: number; }
export interface ProfileShareRecommendationSnapshot { domain: string; tag: string; title: string; desc: string; meta: string; completed: boolean; }
export interface ProfileShareSnapshot {
  updatedLabel: string;
  completeness: number;
  totalEvents: number;
  empty: boolean;
  domains: ProfileShareDomainSnapshot[];
  recommendations: ProfileShareRecommendationSnapshot[];
  activeChatTitle: string;
  recentChatMessages: string[];
}

export class ProfileShareSnapshotService extends ProfileShareSnapshotPort {
  private readonly text: ProfileShareTextService;
  private readonly context: ProfileShareContextService;
  private readonly clock: WallClockPort;

  constructor(text: ProfileShareTextService, context: ProfileShareContextService, clock: WallClockPort) {
    super();
    this.text = text;
    this.context = context;
    this.clock = clock;
  }

  limitText(value: string, maxLength: number): string { return this.text.limit(value, maxLength); }

  buildSnapshot(input: ProfileShareSnapshotInput): ProfileShareSnapshot {
    let domains: ProfileShareDomainSnapshot[] = input.homeProfile.domains.slice(0, 12)
      .map((item: HomeDomainViewModel): ProfileShareDomainSnapshot => ({
        domain: item.domain, title: item.title, desc: item.desc, fullDesc: item.fullDesc,
        claims: item.claims.slice(0, 6), eventCount: item.eventCount
      }));
    let recommendations: ProfileShareRecommendationSnapshot[] = input.homeProfile.recommendations.slice(0, 8)
      .map((item): ProfileShareRecommendationSnapshot => ({
        domain: item.domain, tag: item.tag, title: item.title, desc: item.desc,
        meta: item.meta, completed: item.completed
      }));
    return {
      updatedLabel: input.homeProfile.updatedLabel, completeness: input.homeProfile.completeness,
      totalEvents: input.homeProfile.totalEvents, empty: input.homeProfile.empty, domains, recommendations,
      activeChatTitle: this.context.activeTitle(input.sessions, input.activeSessionId),
      recentChatMessages: this.context.recentLines(input.activeMessages,
        (value: string, max: number): string => this.text.compact(value, max))
    };
  }

  buildText(snapshot: ProfileShareSnapshot, generatedAt: Date = new Date(this.clock.nowMs())): string {
    let lines: string[] = [];
    lines.push('应用：MobiInfer LLM Chat');
    lines.push('生成时间：' + generatedAt.toLocaleString());
    lines.push('画像更新时间：' + (snapshot.updatedLabel.length > 0 ? snapshot.updatedLabel : '未知'));
    lines.push('画像完整度：' + String(snapshot.completeness) + '%');
    lines.push('累计事件数：' + String(snapshot.totalEvents));
    if (snapshot.empty) lines.push('画像状态：当前画像为空或尚未完成整理。');
    lines.push('', '画像领域：');
    if (snapshot.domains.length === 0) lines.push('- 暂无领域摘要');
    for (let domain of snapshot.domains) {
      lines.push('- ' + domain.title + '(' + domain.domain + ')：' +
        this.text.limit(domain.fullDesc.length > 0 ? domain.fullDesc : domain.desc, 360) +
        '；事件数=' + String(domain.eventCount));
      if (domain.claims.length > 0) lines.push('  证据要点：' + domain.claims.map((claim: string): string =>
        this.text.compact(claim, 90)).join('；'));
    }
    lines.push('', '近期关注/建议：');
    if (snapshot.recommendations.length === 0) lines.push('- 暂无建议');
    for (let item of snapshot.recommendations) {
      lines.push('- [' + item.tag + '] ' + item.title + '：' + this.text.limit(item.desc, 260) +
        (item.meta.length > 0 ? '（' + item.meta + '）' : ''));
    }
    if (snapshot.recentChatMessages.length > 0) {
      lines.push('', '当前聊天上下文摘要：' + snapshot.activeChatTitle);
      for (let line of snapshot.recentChatMessages) lines.push('- ' + line);
    }
    return this.text.limit(lines.join('\n'), 12000);
  }

  buildEnvelope(input: ProfileShareSnapshotInput): ProfileShareEnvelope {
    let snapshot = this.buildSnapshot(input);
    let generatedDate = new Date(this.clock.nowMs());
    let generatedAt = generatedDate.toISOString();
    let contentId = 'profile-' + String(generatedDate.getTime());
    return {
      schemaVersion: 1, typeId: PROFILE_KNOCK_SHARE_UTD, appId: getAppBundleName(),
      appName: 'MobiInfer LLM Chat', generatedAt,
      profileText: ensureAiGeneratedTextNotice(this.buildText(snapshot, generatedDate)), profile: snapshot,
      aiGenerated: true, aiContentMetadata: createAiGeneratedContentMetadata(contentId, generatedAt)
    };
  }
}
