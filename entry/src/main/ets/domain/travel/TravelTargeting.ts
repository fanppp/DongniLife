// 旅游目标定位（docs/superpowers/specs/2026-12-14-travel-planning-design.md §2「定位」）。
// 先按明确线索过滤并核对引用。只有连续补充时才沿用当前会话绑定。
// 多份匹配时列出城市、日期和状态等待用户选择。模型给出的引用只能作为定位线索。

export type TravelTargetKind = 'brief' | 'task' | 'plan';
export type TravelTargetWant = 'any' | 'task' | 'plan' | 'brief';

export interface TravelTargetCandidate {
  kind: TravelTargetKind;
  id: string;
  briefId: string;
  planId: string;
  taskId: string;
  companions?: string;
  version?: number;
  title: string;
  cities: string[];
  startDate: string;
  endDate: string;
  status: string;
  updatedAt: string;
  sessionId: string;
}

export interface TravelTargetHint {
  sessionId: string;
  now: string;
  /** 用户明确提到的编号或宿主卡片引用；只作为线索，仍需在当前账号的对象里匹配。 */
  explicitId?: string;
  /** 用户是否做出了明确指代（如“刚才那份”“我的成都攻略”）。 */
  referenced?: boolean;
  /** 指代中提到的城市或名称片段。 */
  mention?: string;
  travelDate?: string;
  companion?: string;
  want?: TravelTargetWant;
}

export type TravelTargetResolution = { kind: 'found'; target: TravelTargetCandidate; via: string } |
  { kind: 'selection'; candidates: TravelTargetCandidate[]; message: string } |
  { kind: 'none'; message: string };

const DAY_MS: number = 24 * 60 * 60 * 1000;
const RECENT_WINDOW_DAYS: number = 30;

function wanted(candidate: TravelTargetCandidate, want: TravelTargetWant): boolean {
  if (want === 'task') return candidate.kind === 'task';
  if (want === 'plan') return candidate.kind === 'plan';
  if (want === 'brief') return candidate.kind === 'brief';
  return true;
}

function byNewest(a: TravelTargetCandidate, b: TravelTargetCandidate): number {
  return b.updatedAt.localeCompare(a.updatedAt) || a.id.localeCompare(b.id);
}

function describe(candidate: TravelTargetCandidate): string {
  return candidate.title + '（' + candidate.cities.join('、') + '，' + candidate.startDate + ' 至 ' + candidate.endDate +
    '，' + candidate.status + '）';
}

export function resolveTravelTarget(hint: TravelTargetHint, candidates: TravelTargetCandidate[]): TravelTargetResolution {
  const want = hint.want ?? 'any';
  const explicit = (hint.explicitId ?? '').trim();
  const date = (hint.travelDate ?? '').trim();
  const companion = (hint.companion ?? '').trim();
  const mention = (hint.mention ?? '').trim();
  const words = mention.split(/[\s,，、/]+/).filter((word: string): boolean => word.length > 0);
  const named = date.length > 0 || companion.length > 0 || words.length > 0;
  const scoped = candidates.filter((item: TravelTargetCandidate): boolean => {
    if (!wanted(item, want)) return false;
    if (date && !(item.startDate && item.startDate <= date && date <= item.endDate)) return false;
    if (companion && !item.companions?.includes(companion)) return false;
    return words.every((word: string): boolean => item.title.includes(word) ||
      item.cities.some((city: string): boolean => city.length > 0 && (city.includes(word) || word === city + '市')));
  }).sort(byNewest);
  if (explicit.length > 0) {
    const direct = scoped.filter((item: TravelTargetCandidate): boolean => item.id === explicit);
    const matched = direct.length > 0 ? direct : scoped.filter((item: TravelTargetCandidate): boolean =>
      explicit === item.briefId || explicit === item.planId || explicit === item.taskId);
    if (matched.length === 1) return { kind: 'found', target: matched[0], via: 'explicit' };
    if (matched.length > 1) return { kind: 'selection', candidates: matched, message: '请确认要操作的旅行' };
    return { kind: 'none', message: '引用与现有旅行不匹配，请重新选择' };
  }
  const bound = scoped.filter((item: TravelTargetCandidate): boolean =>
    hint.sessionId.length > 0 && item.sessionId === hint.sessionId);
  if (!named && hint.referenced !== true) {
    if (bound.length === 1) return { kind: 'found', target: bound[0], via: 'session' };
    if (bound.length > 1) return { kind: 'selection', candidates: bound, message: '请确认要继续的旅行' };
    return { kind: 'none', message: '还没有可继续的攻略，请说明想去哪里' };
  }
  const since = Date.parse(hint.now) - RECENT_WINDOW_DAYS * DAY_MS;
  const recent = named ? scoped : scoped.filter((item: TravelTargetCandidate): boolean =>
    Date.parse(item.updatedAt) >= since || item.endDate >= hint.now.slice(0, 10) || bound.includes(item));
  if (recent.length === 1) return { kind: 'found', target: recent[0], via: 'recent' };
  if (recent.length > 1) {
    return { kind: 'selection', candidates: recent,
      message: '有多份对象符合，请选择：' + recent.map(describe).join('；') };
  }
  return { kind: 'none', message: '没有找到对应的攻略或规划任务' };
}
