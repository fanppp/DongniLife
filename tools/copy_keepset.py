# 把 mobiinfra-oh 保留集复制进 DongniLife（剔除 codex/task/gui/selfhdc/wechat/native-MNN 等）
import os, shutil, re

SRC = r"D:\000agent\mobiinfra-oh"
DST = r"D:\000agent\DongniLife"

ETS = os.path.join(SRC, "entry/src/main/ets")

EXCLUDE_FILES = {
    "pages/codex", "pages/task",
    "pages/LogView.ets", "pages/OpTest.ets", "pages/ProfileTest.ets",
    "pages/FloatWindow.ets", "pages/EdgeFlowWindow.ets",
    "pages/settings/SelfHdcTestPage.ets", "pages/settings/SelfHdcInputTestPage.ets",
    "pages/settings/DesktopCompanionPage.ets",
    "utils/selfhdc", "utils/wechat",
    "utils/AgentActionParser.ets", "utils/AgentActionParseRetry.ets",
    "utils/AgentLoopRunner.ets", "utils/AgentLoopTimingPolicy.ets",
    "utils/AgentPromptTemplates.ets", "utils/AgentRouterRequestBuffer.ets",
    "utils/AgentRouterServer.ets", "utils/AgentExecutionController.ets",
    "utils/MobileGuiTaskTool.ets", "utils/MobileGuiTaskTypes.ets",
    "utils/MobileGuiTaskWorkflowAdapter.ets",
    "utils/CaptureOverlayPolicy.ets", "utils/PcServerMonitor.ets",
    "utils/CodexTaskTool.ets", "utils/CancellableWorkflowHdcBridge.ets",
    "utils/HdcWorkflowBridge.ets", "utils/WorkflowRunner.ets",
    "utils/WorkflowCancellation.ets", "utils/WorkflowDateContext.ets",
    "utils/gallery/GalleryHdcReader.ets",
    "components/TaskDeviceControlPanel.ets", "components/SelfHdcSetupDialog.ets",
    "components/SelfHdcSetupGuide.ets", "components/GalleryHdcBatchOptions.ets",
    "autoagent",
}

def excluded(rel):
    rel = rel.replace("\\", "/")
    for x in EXCLUDE_FILES:
        if rel == x or rel.startswith(x + "/"):
            return True
    return False

copied, skipped = 0, 0
for root, _, fns in os.walk(ETS):
    for fn in fns:
        full = os.path.join(root, fn)
        rel = os.path.relpath(full, ETS).replace("\\", "/")
        if excluded(rel):
            skipped += 1
            continue
        dst = os.path.join(DST, "entry/src/main/ets", rel.replace("/", os.sep))
        os.makedirs(os.path.dirname(dst), exist_ok=True)
        shutil.copy2(full, dst)
        copied += 1
print(f"ets copied={copied} skipped={skipped}")

# resources: base / dark / rawfile 全量
res_src = os.path.join(SRC, "entry/src/main/resources")
res_dst = os.path.join(DST, "entry/src/main/resources")
rc = 0
for root, _, fns in os.walk(res_src):
    for fn in fns:
        full = os.path.join(root, fn)
        rel = os.path.relpath(full, res_src)
        dst = os.path.join(res_dst, rel)
        os.makedirs(os.path.dirname(dst), exist_ok=True)
        shutil.copy2(full, dst)
        rc += 1
print(f"resources copied={rc}")

# module.json5
shutil.copy2(os.path.join(SRC, "entry/src/main/module.json5"),
             os.path.join(DST, "entry/src/main/module.json5"))

# cpp stub: napi_stub + types/libentry + 新 CMakeLists（全 ABI 用 stub）
cpp_dst = os.path.join(DST, "entry/src/main/cpp")
os.makedirs(cpp_dst, exist_ok=True)
shutil.copy2(os.path.join(SRC, "entry/src/main/cpp/napi_stub.cpp"), cpp_dst)
for f in ("Index.d.ts", "oh-package.json5"):
    s = os.path.join(SRC, "entry/src/main/cpp/types/libentry", f)
    d = os.path.join(cpp_dst, "types", "libentry", f)
    os.makedirs(os.path.dirname(d), exist_ok=True)
    shutil.copy2(s, d)
open(os.path.join(cpp_dst, "CMakeLists.txt"), "w", encoding="utf-8").write(
"""cmake_minimum_required(VERSION 3.5.0)
project(mnnllm)

# 懂你 Life 第一版：不含本地 MNN/HiAI/NPU 推理，libentry.so 仅为兼容旧调用点的空实现。
add_library(entry SHARED napi_stub.cpp)

target_link_libraries(entry PUBLIC
    libace_napi.z.so
    libhilog_ndk.z.so
)
""")
print("cpp stub done")

# entry/oh-package.json5 加 libentry.so 依赖；entry/build-profile.json5 用源工程的（含 externalNativeOptions）
shutil.copy2(os.path.join(SRC, "entry/oh-package.json5"), os.path.join(DST, "entry/oh-package.json5"))
shutil.copy2(os.path.join(SRC, "entry/build-profile.json5"), os.path.join(DST, "entry/build-profile.json5"))
print("entry pkg/build-profile done")

# main_pages.json 重写：去掉 task/codex/selfhdc/native 测试页/浮窗
mp = os.path.join(res_dst, "base/profile/main_pages.json")
import json
pages = {"src": [
    "pages/Index",
    "pages/collection/CollectionGroupDetailPage",
    "pages/gallery/GalleryPage",
]}
open(mp, "w", encoding="utf-8").write(json.dumps(pages, indent=2, ensure_ascii=False))
print("main_pages rewritten")
