// MCP 工具访问策略：按 Agent 声明的工具名模式过滤（默认拒绝）。
// 可扩展：新 Agent 想用 MCP 只在自己的 runtimeSpec 里声明 mcpTools；稳定：未声明 = 一个都拿不到，
// 不存在"配了 MCP 所有 Agent 自动全拿到"的隐式放大。

/**
 * 工具名是否允许。patterns 为空/undefined → 拒绝（默认关闭）。
 * 模式仅支持 glob 的 `*`（任意长度）与 `?`（单字符），大小写不敏感；其它字符按字面匹配。
 * 例：['*search*'] 匹配 web_search / tavily_search / search_food；['*'] 匹配全部。
 */
export function mcpToolAllowed(toolName: string, patterns: string[] | undefined): boolean {
  if (patterns === undefined || patterns.length === 0) return false;
  const name = toolName.trim().toLowerCase();
  if (name.length === 0) return false;
  for (let i = 0; i < patterns.length; i++) {
    if (globMatch(name, patterns[i].trim().toLowerCase())) return true;
  }
  return false;
}

/** 极简 glob：只认 `*` 和 `?`，其余字面。避免引入正则元字符注入。 */
function globMatch(text: string, pattern: string): boolean {
  if (pattern.length === 0) return false;
  // 动态规划：dp[j] = text 前 j 个字符能否被 pattern 前 i 个字符匹配
  let previous: boolean[] = new Array<boolean>(text.length + 1).fill(false);
  previous[0] = true;
  for (let i = 0; i < pattern.length; i++) {
    const ch = pattern.charAt(i);
    let current: boolean[] = new Array<boolean>(text.length + 1).fill(false);
    if (ch === '*') {
      // '*' 可匹配空串，所以 current[0] 继承 previous[0]；其余继承"上一位已匹配或本位已匹配"
      current[0] = previous[0];
      for (let j = 1; j <= text.length; j++) current[j] = previous[j] || current[j - 1];
    } else if (ch === '?') {
      for (let j = 1; j <= text.length; j++) current[j] = previous[j - 1];
    } else {
      for (let j = 1; j <= text.length; j++) current[j] = previous[j - 1] && text.charAt(j - 1) === ch;
    }
    previous = current;
  }
  return previous[text.length];
}
