# -*- coding: utf-8 -*-
# Index.ets 第一刀：删 drop imports、纯剔除功能方法、相关接口/常量/persist 行
import io, re

P = r"D:\000agent\DongniLife\entry\src\main\ets\pages\Index.ets"
lines = io.open(P, encoding="utf-8").read().split("\n")
n0 = len(lines)

DROP_MOD = re.compile(r"\./codex/|/task/TaskPage|selfhdc/|wechat/|AgentRouterServer|AgentExecutionController|AgentLoopRunner|CodexTaskTool|MobileGuiTask|PcServerMonitor|CancellableWorkflowHdcBridge|WorkflowRunner|WorkflowCancellation|WorkflowTypes|ModelDownloadConfig|DesktopCompanionConfig|libentry\.so")

def brace_end(i):
    depth=0; started=False
    while i < len(lines):
        for ch in lines[i]:
            if ch=='{': depth+=1; started=True
            elif ch=='}':
                depth-=1
                if started and depth==0: return i
        i+=1
    return len(lines)-1

# ---- 1) 删除 drop imports（含多行 import）----
out=[]; i=0; removed_imports=0
while i < len(lines):
    l=lines[i]
    if l.startswith("import "):
        j=i; block=l
        while " from " not in block and j+1<len(lines):
            j+=1; block+="\n"+lines[j]
        if DROP_MOD.search(block):
            removed_imports+=1; i=j+1; continue
        out.extend(lines[i:j+1]); i=j+1; continue
    out.append(l); i+=1
lines=out
print("removed import blocks:", removed_imports)

# WorkflowStorage 的 import 保留（SystemResourceManagerReader 仍被用），但上面没删它，ok
# HdcWorkflowBridge 没在 import 中（已在复制时排除）

# ---- 2) 纯剔除方法整块删除 ----
PURE_METHODS = """nativeLocalChatRequestRunning isLocalNativeBusy unloadLocalModelForFileMutation
normalizedLocalNpuExecutionMode migrateLegacyOfflineNpuExecutionMode migrateLocalInferenceCpuDefault
switchLocalNpuExecutionMode reportLocalAgentStartupStatus reportLocalAgentCleanupStatus
abortLocalAgentStartupIfCancelled restoreLocalChatContext confirmMobileGuiTask
isMobileGuiTaskCloudConfigReady runMobileGuiTaskForChatSession runPhoneMobileGuiTaskForChatSession
pcServerCloudChatSystemMessage buildPcServerCloudChatContext syncCollectedWorkflowTasks
runWechatAutoSummary saveWechatAutoSummaryResponse stopWechatAutoSummary startOnlineCompileNotices
ensureDesktopCompanionReminder finishDesktopCompanionReminder toggleDesktopCompanionReminderSuppressed
openDesktopCompanionDownloadPage startPcServerMonitor stopPcServerMonitor applyPcServerState
showPcServerConnectedPrompt isPcServerCloudEndpointEnabled enablePcServerCloudEndpoint
disablePcServerCloudEndpoint togglePcServerCloudEndpoint migrateWechatAutoSummaryDefaultValues
prepareCustomOpp modelScopeModelId encodeModelScopeRepoDir decodeModelScopeRepoDir modelScopeRepoDir
syncModelDir switchDownloadedModel refreshDownloadedModels buildDownloadedModelItem
modelManifestLoadableStatus readModelDownloadManifest formatDownloadSpeed formatRemainingTime
beginModelDownloadProgress updateModelDownloadProgress updateModelDownloadMessage
showModelScopeVerifyingFile deleteModelFiles deleteDownloadedModel deleteModelConfigJson
collectChunkOmCacheFiles scanChunkOmCacheFiles listChunkVisionOmFiles deleteChunkVisionOmFiles
downloadOneFile downloadAll modelScopeRepoParts fetchModelScopeFileList extractModelScopeFileArray
sha256File removeModelDownloadMarkers writeModelDownloadMarkers safeModelScopeTargetPath
encodeModelScopePath downloadModelScopeFile pauseModelScopeDownload downloadModelScopeModel
pcServerLlmHealthUrl ensurePcServerLlmHealthy runCodexTaskForChatSession refreshCodexChatResults
connectManualHdcTarget discoverHdcServer ensureHdcServerReadyForTask logAgentLoopReady
ensurePcAgentLoopReady startCloudBackend ensureLocalModelLoaded ensureLocalAgentReady
startLocalAgentTask createAgentLoopRunner selectedAgentDeviceMode requirePhoneCloudAgentConfig
runPhoneChatAgent submitDirectCloudAgentTask bindTaskWorkflowCancellation cancelActiveTaskWorkflow
clearTaskWorkflowCancellation runPhoneWorkflowTask runWorkflowTask cancelCurrentLocalChatInference
sendLocalChatMessage ensureLocalChatModelIsAvailable confirmModelScopeDownloadForLocalChat
submitLocalAgentTask migrateDefaultEndpointValues testAndConnectHdc setHdcManualPairing
markHdcManualEditing clearScreenshots listScreenshots listModelFilesTree showConfigJson
updateConfigThreadNum deleteDebugOutputs DesktopCompanionReminderOverlay""".split()

sig_re = re.compile(r"^  (?:private |public |static |async |@[A-Za-z]+ )*(@Builder )?(?:" +
                    "|".join(re.escape(m) for m in PURE_METHODS) + r")\s*[(<:{]")
removed_methods=[]
out=[]; i=0
while i < len(lines):
    l=lines[i]
    m=None
    for name in PURE_METHODS:
        if re.match(r"^  (?:private |public |static |async )*(?:@\w+ )*" + re.escape(name) + r"\s*\(", l):
            m=name; break
    if m:
        e=brace_end(i)
        removed_methods.append((i+1,e+1,m))
        i=e+1
        # 连带删除紧随其后的空行
        if i<len(lines) and lines[i].strip()=="": i+=1
        continue
    out.append(l); i+=1
lines=out
print("removed methods:", len(removed_methods))

# ---- 3) 纯剔除 interfaces / consts / persist 行 ----
DROP_IFACE = ["ServerFile","ModelScopeFileTask","ModelDownloadManifestFile","ModelDownloadManifest",
              "HdcConnectRequest","DownloadedModelItem","ChunkOmCacheFile"]
out=[]; i=0; ri=0
while i < len(lines):
    l=lines[i]
    hit=None
    for name in DROP_IFACE:
        if l.startswith(f"interface {name} "): hit=name; break
    if hit:
        e=brace_end(i); ri+=1; i=e+1
        if i<len(lines) and lines[i].strip()=="": i+=1
        continue
    out.append(l); i+=1
lines=out
print("removed interfaces:", ri)

# const 行（单行）
DROP_CONST_LINES = re.compile(r"^const (AUTO_HDC_|HDC_HEALTH|HDC_REVERSE|HDC_SERVER_|LOCAL_CHAT_COMPLETION_PROBE|MODEL_SCOPE_ROOT_DIR_NAME|MODEL_DOWNLOAD_MANIFEST_FILE|MODEL_DOWNLOAD_COMPLETE_FILE|PROFILE_MODEL_CONFIG_PATH_KEY|SELECTED_MODEL_ID_KEY|LEGACY_MODEL_DIRS|PC_SERVER_LLM_BASE_URL|PC_SERVER_DEFAULT_URL|WECHAT_AUTO_SUMMARY_DEFAULT_SWIPE_SPEED_SNAPSHOT_KEY|WECHAT_AUTO_SUMMARY_DEFAULT_HISTORY_RATIO_SNAPSHOT_KEY)")
lines=[l for l in lines if not DROP_CONST_LINES.match(l)]

# persist 行（单行或多行）——wechat/modelscope/npu/pcServer/hdc/serverIp/selectedModel
DROP_PERSIST = re.compile(r"PersistentStorage\.persistProp\('(wirelessIp|serverIp|modelScopeMnnRepo|localNpuExecutionMode|localInferenceModeCpuDefaultMigrated|modelScopeDefault\.mnnRepo|profileModelConfigPath|selectedModelId|desktopCompanionReminderSuppressed|hdcServerIp|manualHdcServerIp|pcServerUrl|pcServerConnected|endpointDefault\.(serverIp|hdcServerIp|wirelessIp)|wechatAutoSummary)")
out=[]; i=0; rp=0
while i < len(lines):
    l=lines[i]
    if DROP_PERSIST.search(l):
        rp+=1
        # 多行 persist（以逗号未闭合）
        while l.rstrip().endswith(",") or (not l.rstrip().endswith(";") and i+1<len(lines) and "persistProp" not in l and not l.rstrip().endswith(");")):
            i+=1
            if i>=len(lines): break
            l=lines[i]
            if l.rstrip().endswith(");") or l.rstrip().endswith(";"): break
        i+=1; continue
    out.append(l); i+=1
lines=out
print("removed persist lines:", rp)

# type LocalNpuExecutionMode
lines=[l for l in lines if not l.startswith("type LocalNpuExecutionMode")]
# JsonValue/JsonMap 若只被下载逻辑用，先保留（编译报错再删）

io.open(P,"w",encoding="utf-8",newline="\n").write("\n".join(lines))
print(f"lines: {n0} -> {len(lines)}")
