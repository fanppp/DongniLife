import { JSON as ArkJSON } from '@kit.ArkTS';

type AgentTraceJsonValue = Object | string | number | boolean | null;
type AgentTraceJsonMap = Record<string, AgentTraceJsonValue>;

function traceString(map: AgentTraceJsonMap, key: string): string {
  let value = map[key];
  if (typeof value === 'string') return value;
  if (typeof value === 'number' || typeof value === 'boolean') return String(value);
  return '';
}

function compactAgentTrace(text: string, limit: number): string {
  let compact = text.trim().replace(/\s+/g, ' ');
  return compact.length <= limit ? compact : compact.substring(0, limit) + '...';
}

export function formatAgentTraceLog(message: string): string {
  if (message.indexOf('model response') < 0) return '';
  let start = message.indexOf('{');
  let end = message.lastIndexOf('}');
  if (start < 0 || end <= start) return '';
  try {
    let payload = ArkJSON.parse(message.substring(start, end + 1)) as AgentTraceJsonMap;
    let action = traceString(payload, 'action');
    if (action.length === 0) return '';
    let reasoning = traceString(payload, 'reasoning');
    if (reasoning.length === 0) reasoning = traceString(payload, 'reason');
    let target = '';
    let text = '';
    let value = payload['parameters'];
    if (value !== null && typeof value === 'object') {
      let params = value as AgentTraceJsonMap;
      target = traceString(params, 'target_element');
      if (target.length === 0) target = traceString(params, 'app_name');
      if (target.length === 0) target = traceString(params, 'package_name');
      if (target.length === 0) target = traceString(params, 'target');
      text = traceString(params, 'text');
    }
    if (target.length > 0 && text.length > 0) target += '，输入：' + text;
    else if (target.length === 0) target = text;
    let lines: string[] = [];
    if (reasoning.length > 0) lines.push('Reasoning：' + compactAgentTrace(reasoning, 180));
    lines.push('动作：' + action);
    if (target.length > 0) lines.push('目标：' + compactAgentTrace(target, 120));
    return lines.join('\n');
  } catch (_error) { return ''; }
}
