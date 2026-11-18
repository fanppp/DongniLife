import { stableUnique } from '../datamanager/DataManagerUtils';

// 标签抽取协议（设计稿 §6.1）。纯端侧、确定性、可测试。
// 把原文（餐食/画像）转成白名单标签，是脱敏边界的第一道：原文不进外发请求，只产出标签。
// 铁律：未命中白名单即丢弃；否定词产出 avoid:<标签>，绝不产出正向标签；正负冲突双丢弃。

// 营养/品类标签白名单（随代码版本化，扩充走 PR）
export const NUTRITION_TAGS: string[] = [
  '高蛋白', '蔬菜', '水果', '碳水', '外卖', '堂食', '自制',
  '辛辣', '油炸', '清淡', '甜食', '咖啡因', '酒精'
];

// 偏好标签白名单（只允许来自画像字段白名单）
export const PREFERENCE_TAGS: string[] = [
  '不吃辣', '素食', '清淡口味', '重口味', '不吃香菜', '乳糖不耐', '减脂期'
];

// 同义词映射表（版本化）。key = 原文词，value = 命中的白名单标签。
const SYNONYM_NUTRITION: string[][] = [
  ['麻辣烫', '辛辣'], ['火锅', '辛辣'], ['川菜', '辛辣'], ['辣', '辛辣'], ['麻辣', '辛辣'],
  ['沙拉', '蔬菜'], ['沙拉', '清淡'], ['青菜', '蔬菜'], ['蔬菜', '蔬菜'],
  ['鸡胸肉', '高蛋白'], ['牛肉', '高蛋白'], ['鸡蛋', '高蛋白'], ['鸡胸', '高蛋白'], ['蛋白', '高蛋白'],
  ['外卖', '外卖'], ['美团', '外卖'], ['饿了么', '外卖'],
  ['炸鸡', '油炸'], ['薯条', '油炸'], ['油炸', '油炸'],
  ['奶茶', '咖啡因'], ['咖啡', '咖啡因'],
  ['啤酒', '酒精'], ['红酒', '酒精'], ['白酒', '酒精'], ['酒', '酒精'],
  ['蛋糕', '甜食'], ['甜点', '甜食'], ['甜品', '甜食'],
  ['米饭', '碳水'], ['面条', '碳水'], ['面包', '碳水'], ['馒头', '碳水'],
  ['水果', '水果'], ['苹果', '水果'], ['香蕉', '水果'],
  ['堂食', '堂食'], ['自己做', '自制'], ['自制', '自制'], ['煮', '自制'], ['炒', '自制'],
  ['清淡', '清淡']
];

// 偏好词直接映射（画像里出现的偏好表述 → 白名单偏好标签）
const SYNONYM_PREFERENCE: string[][] = [
  ['不吃辣', '不吃辣'], ['忌辣', '不吃辣'], ['不能吃辣', '不吃辣'],
  ['素食', '素食'], ['吃素', '素食'],
  ['口味清淡', '清淡口味'], ['喜欢清淡', '清淡口味'],
  ['重口味', '重口味'], ['口重', '重口味'],
  ['不吃香菜', '不吃香菜'], ['忌香菜', '不吃香菜'],
  ['乳糖不耐', '乳糖不耐'], ['不能喝牛奶', '乳糖不耐'],
  ['减脂', '减脂期'], ['减肥', '减脂期'], ['健身餐', '减脂期']
];

// 否定前缀窗（紧邻标签词左侧 N 字符内出现即视为否定）
const NEGATION_PREFIXES: string[] = ['不', '别', '少', '忌', '讨厌', '不吃', '不爱', '不想'];
const NEGATION_WINDOW: number = 3;

// 归一化：小写 + 全角转半角 + 去空白
export function recNormalizeText(value: string): string {
  let result = '';
  for (let i = 0; i < value.length; i++) {
    let code = value.charCodeAt(i);
    if (code === 0x3000) { code = 0x20; }              // 全角空格
    else if (code >= 0xFF01 && code <= 0xFF5E) { code -= 0xFEE0; } // 全角 ASCII
    result += String.fromCharCode(code);
  }
  return result.toLowerCase().replace(/\s+/g, '');
}

// 检测某命中位置左侧否定窗内是否有否定前缀
function hasNegationBefore(normalized: string, matchIndex: number): boolean {
  let start = Math.max(0, matchIndex - NEGATION_WINDOW);
  let window = normalized.substring(start, matchIndex);
  for (let i = 0; i < NEGATION_PREFIXES.length; i++) {
    if (window.indexOf(NEGATION_PREFIXES[i]) >= 0) {
      return true;
    }
  }
  return false;
}

interface TagMatch {
  tag: string;
  negated: boolean;
}

// 对一段文本按同义词表抽取营养标签，处理否定
function extractNutritionTags(normalized: string): TagMatch[] {
  let matches: TagMatch[] = [];
  for (let i = 0; i < SYNONYM_NUTRITION.length; i++) {
    let keyword = recNormalizeText(SYNONYM_NUTRITION[i][0]);
    let tag = SYNONYM_NUTRITION[i][1];
    if (NUTRITION_TAGS.indexOf(tag) < 0) { continue; } // 防御：映射到非白名单标签则跳过
    let fromIndex = 0;
    while (fromIndex < normalized.length) {
      let idx = normalized.indexOf(keyword, fromIndex);
      if (idx < 0) { break; }
      matches.push({ tag: tag, negated: hasNegationBefore(normalized, idx) });
      fromIndex = idx + keyword.length;
    }
  }
  return matches;
}

/**
 * 从餐食原文抽取营养标签（§6.1 协议）。
 * 否定词 → avoid:<标签>；正负冲突 → 双丢弃；未命中白名单 → 丢弃。
 */
export function recExtractNutritionTags(texts: string[]): string[] {
  let positive: string[] = [];
  let negative: string[] = [];
  for (let t = 0; t < texts.length; t++) {
    let normalized = recNormalizeText(texts[t]);
    if (normalized.length === 0) { continue; }
    let matches = extractNutritionTags(normalized);
    for (let m = 0; m < matches.length; m++) {
      let match = matches[m];
      if (match.negated) { negative.push(match.tag); } else { positive.push(match.tag); }
    }
  }
  // 正负冲突双丢弃
  let result: string[] = [];
  let uniquePositive = stableUnique(positive);
  let uniqueNegative = stableUnique(negative);
  for (let i = 0; i < uniquePositive.length; i++) {
    if (uniqueNegative.indexOf(uniquePositive[i]) < 0) {
      result.push(uniquePositive[i]);
    }
  }
  for (let i = 0; i < uniqueNegative.length; i++) {
    if (uniquePositive.indexOf(uniqueNegative[i]) < 0) {
      result.push('avoid:' + uniqueNegative[i]);
    }
  }
  return stableUnique(result);
}

/**
 * 从画像行抽取偏好标签（只允许来自画像字段白名单，即传入的 profileLines 已是白名单字段内容）。
 */
export function recExtractPreferenceTags(profileLines: string[]): string[] {
  let result: string[] = [];
  for (let i = 0; i < profileLines.length; i++) {
    let normalized = recNormalizeText(profileLines[i]);
    if (normalized.length === 0) { continue; }
    for (let j = 0; j < SYNONYM_PREFERENCE.length; j++) {
      let keyword = recNormalizeText(SYNONYM_PREFERENCE[j][0]);
      let tag = SYNONYM_PREFERENCE[j][1];
      if (PREFERENCE_TAGS.indexOf(tag) < 0) { continue; }
      if (normalized.indexOf(keyword) >= 0 && result.indexOf(tag) < 0) {
        result.push(tag);
      }
    }
  }
  return result;
}
