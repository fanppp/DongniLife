# -*- coding: utf-8 -*-
import io, sys
def rd(p):
    return io.open(p, encoding="utf-8").read()
def wr(p, t):
    io.open(p, "w", encoding="utf-8", newline="\n").write(t)

def cut_span(t, start, end, keep_end=False):
    i = t.find(start)
    if i < 0: raise SystemExit("START NOT FOUND: " + start[:70])
    j = t.find(end, i)
    if j < 0: raise SystemExit("END NOT FOUND: " + end[:70])
    return t[:i] + (t[j:] if keep_end else t[j+len(end):])

base = r"D:\000agent\DongniLife\entry\src\main\ets"

# ---------- CollectionPage ----------
p = base + r"\pages\collection\CollectionPage.ets"
t = rd(p)
# import 行
t = t.replace("import { WechatAutoSummarySettings, WechatCollectionForm } from '../../utils/wechat/WechatAutoSummarySettings';\n", "")
# wechat types 多行 import
t = cut_span(t, "import {\n  DEFAULT_WECHAT_AUTO_SUMMARY_DAYS,", "} from '../../utils/wechat/WechatAutoSummaryTypes';\n")
# common import 只被 wechat 用 -> 删
t = t.replace("import { common } from '@kit.AbilityKit';\n", "")
# state 区：从第一个 wechat StorageLink 到 groupPageIndex 之前
t = cut_span(t, "  @StorageLink('wechatAutoSummaryEnabled') wechatAutoSummaryEnabled:",
                "  @State private groupPageIndex: number = 0;", keep_end=True)
# wechatMode..wechatFormError 块（groupPageIndex 之后到 onRefresh 之前）
t = cut_span(t, "  @StorageLink('wechatAutoSummaryCollectionMode') wechatMode:",
                "  onRefresh: () => void = () => {};", keep_end=True)
# onRun/onStop wechat 回调（onRefresh 段之后到 aboutToAppear 之前）
t = cut_span(t, "  onRunWechatAutoSummary:", "  aboutToAppear(): void {", keep_end=True)
# aboutToAppear 整个方法（仅加载 wechat）
t = cut_span(t, "  aboutToAppear(): void {", "  private saveWechatForm(): boolean {", keep_end=True)
# saveWechatForm 方法
t = cut_span(t, "  private saveWechatForm(): boolean {", "  private currentView(): CollectionViewModel {", keep_end=True)
# wechatInputOrDefault..beginWechatCollection 一组私有方法（到 WechatModeButton builder 之前）
t = cut_span(t, "  private wechatInputOrDefault(input: string, fallback: string): string {",
                "  @Builder WechatModeButton(label: string, mode: string) {", keep_end=True)
# 四个 wechat @Builder（到 CollectTab 之前）
t = cut_span(t, "  @Builder WechatModeButton(label: string, mode: string) {",
                "  @Builder CollectTab(scene: WorkflowSceneConfig) {", keep_end=True)
# build 内调用
t = t.replace("        this.WechatAutoSummaryCard()\n\n", "").replace("        this.WechatAutoSummaryCard()\n", "")
wr(p, t)
import re
left = [l for l in t.splitlines() if re.search(r"wechat|Wechat|WECHAT", l)]
print("CollectionPage wechat 残留:", len(left), left[:5])
