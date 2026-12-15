// 旅游目标定位（docs/superpowers/specs/2026-12-14-travel-planning-design.md §2「定位」）。
// 依次采用用户明确提到的攻略、宿主卡片引用、会话已绑定对象、明确指代下唯一匹配的近期对象；
// 多份匹配时列出城市、日期和状态等待用户选择。模型给出的引用只能作为定位线索。

export type TravelTargetKind = 'brief' | 'task' | 'plan';
export type TravelTargetWant = 'any' | 'task' | 'plan' | 'brief';

export interface TravelTargetCandidate {
  kind: TravelTargetKind;
  id: string;
  briefId: string;
  planId: string;
  taskId: string;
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
  const scoped = candidates.filter((candidate: TravelTargetCandidate): boolean => wanted(candidate, want));
  const explicit = (hint.explicitId ?? '').trim();
  if (explicit.length > 0) {
    const matched = scoped.filter((candidate: TravelTargetCandidate): boolean => explicit === candidate.id ||
      explicit === candidate.briefId || explicit === candidate.planId || explicit === candidate.taskId);
    if (matched.length === 1) return { kind: 'found', target: matched[0], via: 'explicit' };
    if (matched.length > 1) {
      return { kind: 'selection', candidates: matched.slice().sort(byNewest), message: '有多份对象符合这个引用，请选择要打开的一份' };
    }
    return { kind: 'none', message: '这份旅行计划已无法定位，请打开要继续的行程' };
  }
  const bound = scoped.filter((candidate: TravelTargetCandidate): boolean => candidate.sessionId === hint.sessionId)
    .sort(byNewest);
  if (bound.length > 0) return { kind: 'found', target: bound[0], via: 'session' };
  if (hint.referenced !== true) {
    return { kind: 'none', message: explicit.length > 0 ? '没有找到引用的攻略或规划任务' : '还没有可继续的攻略，请说明想去哪里' };
  }
  const since = Date.parse(hint.now) - RECENT_WINDOW_DAYS * DAY_MS;
  let recent = scoped.filter((candidate: TravelTargetCandidate): boolean => Date.parse(candidate.updatedAt) >= since)
    .sort(byNewest);
  const mention = (hint.mention ?? '').trim();
  if (mention.length > 0) {
    const words = mention.split(/[\s,，、/]+/).filter((word: string): boolean => word.length > 0);
    // 提到的城市或名称在近期对象里没有匹配时，不拿其它对象来凑数。
    recent = recent.filter((candidate: TravelTargetCandidate): boolean => words.some((word: string): boolean =>
      candidate.title.indexOf(word) >= 0 || candidate.cities.some((city: string): boolean =>
        city.indexOf(word) >= 0 || word.indexOf(city) >= 0)));
  }
  if (recent.length === 1) return { kind: 'found', target: recent[0], via: 'recent' };
  if (recent.length > 1) {
    return { kind: 'selection', candidates: recent,
      message: '有多份对象符合，请选择：' + recent.map(describe).join('；') };
  }
  return { kind: 'none', message: '没有找到对应的攻略或规划任务' };
}
