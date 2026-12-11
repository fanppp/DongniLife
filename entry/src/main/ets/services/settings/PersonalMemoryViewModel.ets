// 个人记忆页的 ViewModel：把记忆整理成可读的标签、分类统计和筛选结果，并处理确认、忽略与不再记住。
// 只依赖端口，不接触 PersonalIntelligence HAR 或平台 API，可以在没有设备的环境里验证。

import type { PersonalMemoryEvidenceItem, PersonalMemoryGoalItem, PersonalMemoryItem, PersonalMemoryPendingItem,
  PersonalMemoryPort, PersonalMemorySnapshot } from '../../ports/settings/PersonalMemoryPort';

export interface PersonalMemoryTypeDef {
  type: string;
  label: string;
  color: string;
}

/** 六类记忆的固定顺序与配色；页面上的分类统计、筛选和标签都从这里取。 */
export const PERSONAL_MEMORY_TYPES: PersonalMemoryTypeDef[] = [
  { type: 'identity', label: '身份', color: '#5B5CE2' },
  { type: 'preference', label: '偏好', color: '#0F9D58' },
  { type: 'goal', label: '目标', color: '#E8912D' },
  { type: 'state', label: '状态', color: '#2F8FE8' },
  { type: 'pattern', label: '规律', color: '#B055C8' },
  { type: 'episodic', label: '情景', color: '#6B7688' }
];

export const PERSONAL_MEMORY_FILTER_ALL: string = 'all';

export interface PersonalMemoryTypeStat {
  type: string;
  label: string;
  color: string;
  count: number;
}

export interface PersonalMemoryFilterOption {
  id: string;
  label: string;
  count: number;
}

export interface PersonalMemoryView extends PersonalMemoryItem {
  typeLabel: string;
  typeColor: string;
  domainLabel: string;
  confirmationLabel: string;
  sensitivityLabel: string;
  purposeLabel: string;
  validityLabel: string;
}

export interface PersonalMemoryPendingView extends PersonalMemoryPendingItem {
  typeLabel: string;
  domainLabel: string;
}

export interface PersonalMemoryGoalView extends PersonalMemoryGoalItem {
  statusLabel: string;
  domainLabel: string;
  dateLabel: string;
}

export interface PersonalMemoryViewState {
  loaded: boolean;
  busy: boolean;
  available: boolean;
  message: string;
  filter: string;
  total: number;
  stats: PersonalMemoryTypeStat[];
  filters: PersonalMemoryFilterOption[];
  items: PersonalMemoryView[];
  pending: PersonalMemoryPendingView[];
  goals: PersonalMemoryGoalView[];
  evidenceMemoryId: string;
  evidence: PersonalMemoryEvidenceItem[];
  /** 第一次点"不再记住"只记下目标，第二次点同一条才执行，避免误删。 */
  armedForgetId: string;
}

interface PersonalMemoryStatePatch {
  loaded?: boolean;
  busy?: boolean;
  available?: boolean;
  message?: string;
  filter?: string;
  total?: number;
  stats?: PersonalMemoryTypeStat[];
  filters?: PersonalMemoryFilterOption[];
  items?: PersonalMemoryView[];
  pending?: PersonalMemoryPendingView[];
  goals?: PersonalMemoryGoalView[];
  evidenceMemoryId?: string;
  evidence?: PersonalMemoryEvidenceItem[];
  armedForgetId?: string;
}

export function emptyPersonalMemoryState(): PersonalMemoryViewState {
  const stats: PersonalMemoryTypeStat[] = [];
  for (let i = 0; i < PERSONAL_MEMORY_TYPES.length; i++) {
    stats.push({ type: PERSONAL_MEMORY_TYPES[i].type, label: PERSONAL_MEMORY_TYPES[i].label,
      color: PERSONAL_MEMORY_TYPES[i].color, count: 0 });
  }
  const state: PersonalMemoryViewState = { loaded: false, busy: false, available: false, message: '',
    filter: PERSONAL_MEMORY_FILTER_ALL, total: 0, stats: stats, filters: [], items: [], pending: [], goals: [],
    evidenceMemoryId: '', evidence: [], armedForgetId: '' };
  return state;
}

function typeDefOf(type: string): PersonalMemoryTypeDef {
  for (let i = 0; i < PERSONAL_MEMORY_TYPES.length; i++) {
    if (PERSONAL_MEMORY_TYPES[i].type === type) return PERSONAL_MEMORY_TYPES[i];
  }
  return PERSONAL_MEMORY_TYPES[PERSONAL_MEMORY_TYPES.length - 1];
}

function typeOrder(type: string): number {
  for (let i = 0; i < PERSONAL_MEMORY_TYPES.length; i++) {
    if (PERSONAL_MEMORY_TYPES[i].type === type) return i;
  }
  return PERSONAL_MEMORY_TYPES.length;
}

/** 待确认候选的类型仍是底层存储的取值，这里换算成六类记忆的名称。 */
function pendingTypeLabel(coreType: string): string {
  if (coreType === 'profile') return typeDefOf('identity').label;
  if (coreType === 'preference') return typeDefOf('preference').label;
  if (coreType === 'goal') return typeDefOf('goal').label;
  if (coreType === 'behavior_pattern' || coreType === 'habit') return typeDefOf('pattern').label;
  return typeDefOf('episodic').label;
}

export function personalMemoryDomainLabel(domain: string): string {
  if (domain === 'travel') return '旅游';
  if (domain === 'health') return '健康';
  if (domain === 'eat') return '饮食';
  if (domain === 'wear') return '穿着';
  if (domain === 'live') return '生活';
  if (domain === 'work') return '工作';
  if (domain === 'other' || domain.length === 0) return '其它';
  return domain;
}

function confirmationLabel(confirmation: string): string {
  if (confirmation === 'user_confirmed') return '你确认的';
  if (confirmation === 'user_corrected') return '你纠正过';
  if (confirmation === 'policy_confirmed') return '系统归纳';
  return '待确认';
}

function sensitivityLabel(sensitivity: string): string {
  if (sensitivity === 'sensitive') return '敏感';
  if (sensitivity === 'personal') return '个人';
  return '';
}

function purposeLabel(purposes: string[]): string {
  // 既有索引事实对全部用途开放，逐项列出既长又没有信息量。
  if (purposes.indexOf('share_with_agent') >= 0 && purposes.indexOf('personalize_recommendation') >= 0 &&
    purposes.indexOf('manage_memory') >= 0) return '全部用途';
  const labels: string[] = [];
  for (let i = 0; i < purposes.length; i++) {
    const purpose = purposes[i];
    if (purpose === 'store_evidence') labels.push('保存依据');
    else if (purpose === 'create_event') labels.push('生成事件');
    else if (purpose === 'derive_memory') labels.push('形成记忆');
    else if (purpose === 'personalize_recommendation') labels.push('用于推荐');
    else if (purpose === 'share_with_agent') labels.push('供智能体使用');
    else if (purpose === 'manage_memory') labels.push('管理');
  }
  return labels.join('、');
}

export function personalMemoryDateLabel(iso: string): string {
  const date = new Date(iso);
  if (iso.length === 0 || !Number.isFinite(date.getTime())) return '';
  return date.getFullYear().toString() + '-' + (date.getMonth() + 1).toString().padStart(2, '0') + '-' +
    date.getDate().toString().padStart(2, '0');
}

function goalStatusLabel(status: string): string {
  if (status === 'candidate') return '待确认';
  if (status === 'confirmed') return '已确认';
  if (status === 'planning') return '规划中';
  if (status === 'active') return '进行中';
  if (status === 'paused') return '已暂停';
  if (status === 'completed') return '已完成';
  if (status === 'abandoned') return '已放弃';
  if (status === 'expired') return '已过期';
  return status;
}

export class PersonalMemoryViewModel {
  private readonly port: PersonalMemoryPort;
  private current: PersonalMemoryViewState = emptyPersonalMemoryState();
  private allItems: PersonalMemoryView[] = [];

  constructor(port: PersonalMemoryPort) {
    this.port = port;
  }

  state(): PersonalMemoryViewState {
    return this.current;
  }

  async load(): Promise<void> {
    this.update({ busy: true });
    try {
      this.apply(await this.port.load());
    } catch (error) {
      this.update({ loaded: true, available: false, message: (error as Error).message });
    } finally {
      this.update({ busy: false });
    }
  }

  setFilter(filter: string): void {
    this.update({ filter: filter, items: this.filtered(this.allItems, filter), evidenceMemoryId: '', evidence: [],
      armedForgetId: '' });
  }

  async confirm(candidateId: string): Promise<void> {
    await this.runAction((): Promise<void> => this.port.confirm(candidateId));
  }

  async reject(candidateId: string): Promise<void> {
    await this.runAction((): Promise<void> => this.port.reject(candidateId));
  }

  async forget(memoryId: string): Promise<void> {
    await this.runAction((): Promise<void> => this.port.forget(memoryId));
  }

  /** 返回 true 表示这是第二次点击、调用方应随即执行删除。 */
  armForget(memoryId: string): boolean {
    if (this.current.armedForgetId === memoryId) {
      this.update({ armedForgetId: '' });
      return true;
    }
    this.update({ armedForgetId: memoryId });
    return false;
  }

  async toggleEvidence(memoryId: string): Promise<void> {
    if (this.current.evidenceMemoryId === memoryId) {
      this.update({ evidenceMemoryId: '', evidence: [] });
      return;
    }
    this.update({ evidenceMemoryId: memoryId, evidence: [] });
    const evidence = await this.port.evidence(memoryId);
    if (this.current.evidenceMemoryId === memoryId) this.update({ evidence: evidence });
  }

  private async runAction(action: () => Promise<void>): Promise<void> {
    this.update({ busy: true });
    try {
      await action();
      this.apply(await this.port.load());
    } finally {
      this.update({ busy: false });
    }
  }

  private apply(snapshot: PersonalMemorySnapshot): void {
    const views = this.viewsOf(snapshot.memories);
    this.allItems = views;
    const stats = this.statsOf(views);
    const pending: PersonalMemoryPendingView[] = [];
    for (let i = 0; i < snapshot.pending.length; i++) {
      const item = snapshot.pending[i];
      pending.push({ candidateId: item.candidateId, memoryType: item.memoryType, domain: item.domain,
        content: item.content, evidenceCount: item.evidenceCount, typeLabel: pendingTypeLabel(item.memoryType),
        domainLabel: personalMemoryDomainLabel(item.domain) });
    }
    const goals: PersonalMemoryGoalView[] = [];
    for (let i = 0; i < snapshot.goals.length; i++) {
      const goal = snapshot.goals[i];
      const start = personalMemoryDateLabel(goal.startAt);
      const target = personalMemoryDateLabel(goal.targetAt);
      goals.push({ goalId: goal.goalId, domain: goal.domain, title: goal.title, status: goal.status,
        startAt: goal.startAt, targetAt: goal.targetAt, evidenceCount: goal.evidenceCount,
        statusLabel: goalStatusLabel(goal.status), domainLabel: personalMemoryDomainLabel(goal.domain),
        dateLabel: start.length > 0 && target.length > 0 ? start + ' 至 ' + target : start + target });
    }
    this.update({ loaded: true, available: snapshot.available, message: snapshot.message, total: views.length,
      stats: stats, filters: this.filtersOf(stats, views.length), items: this.filtered(views, this.current.filter),
      pending: pending, goals: goals, evidenceMemoryId: '', evidence: [], armedForgetId: '' });
  }

  private viewsOf(items: PersonalMemoryItem[]): PersonalMemoryView[] {
    const views: PersonalMemoryView[] = [];
    for (let i = 0; i < items.length; i++) {
      const item = items[i];
      const definition = typeDefOf(item.memoryType);
      views.push({ memoryId: item.memoryId, memoryType: item.memoryType, domain: item.domain, content: item.content,
        confirmation: item.confirmation, sensitivity: item.sensitivity, allowedPurposes: item.allowedPurposes.slice(),
        validFrom: item.validFrom, validUntil: item.validUntil, evidenceCount: item.evidenceCount,
        typeLabel: definition.label, typeColor: definition.color, domainLabel: personalMemoryDomainLabel(item.domain),
        confirmationLabel: confirmationLabel(item.confirmation), sensitivityLabel: sensitivityLabel(item.sensitivity),
        purposeLabel: purposeLabel(item.allowedPurposes),
        validityLabel: item.validUntil.length === 0 ? '长期有效' : '有效至 ' + personalMemoryDateLabel(item.validUntil) });
    }
    views.sort((first: PersonalMemoryView, second: PersonalMemoryView): number => {
      const order = typeOrder(first.memoryType) - typeOrder(second.memoryType);
      return order !== 0 ? order : second.validFrom.localeCompare(first.validFrom);
    });
    return views;
  }

  private statsOf(views: PersonalMemoryView[]): PersonalMemoryTypeStat[] {
    const stats: PersonalMemoryTypeStat[] = [];
    for (let i = 0; i < PERSONAL_MEMORY_TYPES.length; i++) {
      let count = 0;
      for (let j = 0; j < views.length; j++) {
        if (views[j].memoryType === PERSONAL_MEMORY_TYPES[i].type) count += 1;
      }
      stats.push({ type: PERSONAL_MEMORY_TYPES[i].type, label: PERSONAL_MEMORY_TYPES[i].label,
        color: PERSONAL_MEMORY_TYPES[i].color, count: count });
    }
    return stats;
  }

  private filtersOf(stats: PersonalMemoryTypeStat[], total: number): PersonalMemoryFilterOption[] {
    const filters: PersonalMemoryFilterOption[] = [{ id: PERSONAL_MEMORY_FILTER_ALL, label: '全部', count: total }];
    for (let i = 0; i < stats.length; i++) {
      if (stats[i].count > 0) filters.push({ id: stats[i].type, label: stats[i].label, count: stats[i].count });
    }
    return filters;
  }

  private filtered(views: PersonalMemoryView[], filter: string): PersonalMemoryView[] {
    const items: PersonalMemoryView[] = [];
    for (let i = 0; i < views.length; i++) {
      if (filter === PERSONAL_MEMORY_FILTER_ALL || views[i].memoryType === filter) items.push(views[i]);
    }
    return items;
  }

  private update(patch: PersonalMemoryStatePatch): void {
    const previous = this.current;
    this.current = { loaded: patch.loaded ?? previous.loaded, busy: patch.busy ?? previous.busy,
      available: patch.available ?? previous.available, message: patch.message ?? previous.message,
      filter: patch.filter ?? previous.filter, total: patch.total ?? previous.total, stats: patch.stats ?? previous.stats,
      filters: patch.filters ?? previous.filters, items: patch.items ?? previous.items,
      pending: patch.pending ?? previous.pending, goals: patch.goals ?? previous.goals,
      evidenceMemoryId: patch.evidenceMemoryId ?? previous.evidenceMemoryId,
      evidence: patch.evidence ?? previous.evidence, armedForgetId: patch.armedForgetId ?? previous.armedForgetId };
  }
}
