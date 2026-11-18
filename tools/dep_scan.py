# 分析 mobiinfra-oh entry/src/main/ets 的 import 依赖闭包，找出“保留集”引用“剔除集”的污染点
import os, re, sys, json

SRC = r"D:\000agent\mobiinfra-oh\entry\src\main\ets"

# 剔除规则（路径片段，相对 ets/）
EXCLUDE = [
    "pages/codex/", "utils/CodexTaskTool",
    "pages/task/", "utils/selfhdc/", "utils/WorkflowRunner", "utils/WorkflowStorage",
    "utils/WorkflowTypes", "utils/WorkflowSceneConfig", "utils/WorkflowCancellation",
    "utils/WorkflowDateContext", "utils/WorkflowJsonRepair", "utils/HdcWorkflowBridge",
    "utils/CancellableWorkflowHdcBridge", "utils/AgentActionParser", "utils/AgentActionParseRetry",
    "utils/AgentLoopRunner", "utils/AgentLoopTimingPolicy", "utils/AgentRouterServer",
    "utils/AgentRouterRequestBuffer", "utils/AgentPromptTemplates", "utils/AgentExecutionController",
    "utils/MobileGuiTask", "utils/CaptureOverlayPolicy", "utils/PcServerMonitor",
    "utils/wechat/", "utils/WechatSummaryPrompt",
    "pages/LogView", "pages/OpTest", "pages/ProfileTest",
    "pages/FloatWindow", "pages/EdgeFlowWindow",
    "autoagent/",
]

def excluded(rel):
    rel = rel.replace("\\", "/")
    return any(x in rel for x in EXCLUDE)

files = []
for root, _, fns in os.walk(SRC):
    for fn in fns:
        if fn.endswith((".ets", ".ts")):
            full = os.path.join(root, fn)
            rel = os.path.relpath(full, SRC).replace("\\", "/")
            files.append(rel)

imp_re = re.compile(r"""from\s+['"]([^'"]+)['"]""")

def resolve(importer, spec):
    if not spec.startswith("."):
        return None
    base = os.path.normpath(os.path.join(os.path.dirname(importer), spec)).replace("\\", "/")
    for cand in (base + ".ets", base + ".ts", base + "/Index.ets"):
        if cand in fileset:
            return cand
    return None

fileset = set(files)
deps = {}
for f in files:
    text = open(os.path.join(SRC, f), encoding="utf-8").read()
    ds = set()
    for m in imp_re.finditer(text):
        r = resolve(f, m.group(1))
        if r:
            ds.add(r)
    deps[f] = ds

keep = [f for f in files if not excluded(f)]
drop = [f for f in files if excluded(f)]

print(f"total={len(files)} keep={len(keep)} drop={len(drop)}")
print("\n== drop set ==")
for f in sorted(drop): print("  ", f)

print("\n== pollution: keep -> drop edges ==")
poll = {}
for f in sorted(keep):
    bad = [d for d in deps[f] if excluded(d)]
    if bad:
        poll[f] = bad
        print(f"  {f}")
        for b in bad: print(f"      -> {b}")

# 二级：drop 集之外，keep 内部依赖 drop 的传递闭包不需要（drop 就是叶子剔除）
print("\n== who imports polluted files (二级影响面) ==")
rev = {}
for f in keep:
    for d in deps[f]:
        rev.setdefault(d, []).append(f)
for f in sorted(poll):
    importers = rev.get(f, [])
    if importers:
        print(f"  {f} <- {importers}")

json.dump({"deps": {k: sorted(v) for k, v in deps.items()}, "pollution": poll},
          open(r"D:\000agent\DongniLife\tools\dep_report.json", "w", encoding="utf-8"), indent=1)
