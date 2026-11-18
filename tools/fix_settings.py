# -*- coding: utf-8 -*-
# SettingsCenterPage.ets：切除 微信/本地模型/NPU/HDC/桌面伴侣/任务自动化/模型下载
import io, re

P = r"D:\000agent\DongniLife\entry\src\main\ets\pages\settings\SettingsCenterPage.ets"
t = io.open(P, encoding="utf-8").read()
lines = t.split("\n")

def replace_method_ls(name, newbody=None):
    """删除(或替换)一个 2 缩进方法/@Builder；按花括号配对。"""
    global lines
    sig = re.compile(r"^  (?:private |public |static |async )*(@\w+ )*" + re.escape(name) + r"\s*[(<]")
    start=None
    for i,l in enumerate(lines):
        if sig.match(l): start=i; break
    if start is None:
        raise SystemExit("method not found: "+name)
    depth=0; started=False; end=start
    for i in range(start, len(lines)):
        for ch in lines[i]:
            if ch=='{': depth+=1; started=True
            elif ch=='}':
                depth-=1
                if started and depth==0: end=i; break
        if started and depth==0: break
    if end+1 < len(lines) and lines[end+1].strip()=="": end+=1
    if newbody is None:
        del lines[start:end+1]
    else:
        lines[start:end+1] = newbody.rstrip("\n").split("\n")

DROP_METHODS = [
 "hdcInputEditable","hdcInputBackgroundColor","hdcInputTextColor","hdcStatusColor",
 "selectLocalNpuExecutionMode","confirmClearScreenshots","confirmDeleteDebugOutputs",
 "confirmDeleteModelConfigJson","confirmDeleteChunkVisionOmFiles","confirmDeleteDownloadedModel",
 "DownloadedModelList","WechatAutoSummarySettings","ModelDownloadProgressPanel",
 "DesktopCompanionEntry","SelfHdcTestEntry","LocalModelGroup","NpuExecutionModeButton",
 "ChunkOmCacheActionRow","HdcConnectionGroup","HdcPairActionRow","ModelDownloadGroup",
 "ModelScopeActionRow","TaskAutomationSection","WorkflowLogGroup","WorkflowLogActionRow",
 "PcBackendGroup","PcBackendActionRow","ConfigOutputGroup","FileViewerGroup","FileViewerActionRow",
 "CleanupActionGroup","CleanupPrimaryActionRow","CleanupModelActionRow","DebugToolsGroup",
 "DebugToolsActionRow","isWechatAutoSummaryEnabled","setWechatAutoSummaryEnabled",
]
for m in DROP_METHODS:
    replace_method_ls(m)

# WechatAutoSummaryInput 被 ContextCompressionGroup 复用 -> 改名保留
for i,l in enumerate(lines):
    lines[i] = l.replace("WechatAutoSummaryInput(", "SettingsTextInput(")
t = "\n".join(lines)

def rep(old, new, tag=""):
    global t
    if old not in t: raise SystemExit("NOT FOUND ["+tag+"]: "+old[:90])
    t = t.replace(old, new)

# imports
rep("import { DEFAULT_MODELSCOPE_MNN_REPO } from '../../config/ModelDownloadConfig';\n", "", "imp1")
i = t.find("import {\n  DEFAULT_WECHAT_AUTO_SUMMARY_DAYS,")
j = t.find("} from '../../utils/wechat/WechatAutoSummaryTypes';\n")
assert i>=0 and j>=0
t = t[:i] + t[j+len("} from '../../utils/wechat/WechatAutoSummaryTypes';\n"):]
rep("""import {
  DownloadedModelItem,
  isSettingsSectionSelected,""", """import {
  isSettingsSectionSelected,""", "imp2")

# 字段删除
FIELD_DROPS = [
"  @Link threadNumInput: string;\n",
"  @Prop localNpuExecutionMode: string = 'cpu';\n",
"  @Link output: string;\n",
"  @Link chunkOmCacheOutput: string;\n",
"  @Link modelDownloadProgressVisible: boolean;\n",
"  @Link modelDownloadProgressPercent: number;\n",
"  @Link modelDownloadProgressText: string;\n",
"  @Link modelDownloadProgressTitle: string;\n",
"  @Link downloading: boolean;\n",
"  @Link modelScopeDownloading: boolean;\n",
"  @Link modelScopePauseRequested: boolean;\n",
"  @Prop hdcAutoStatus: string = '';\n",
"  @Prop hdcAutoConnected: boolean = false;\n",
"  @Prop hdcAutoConnecting: boolean = false;\n",
"  @Prop hdcManualPairing: boolean = false;\n",
"  @Prop downloadedModels: DownloadedModelItem[] = [];\n",
"  @Prop selectedModelId: string = '';\n",
"  @StorageLink('modelScopeMnnRepo') modelScopeMnnRepo: string = DEFAULT_MODELSCOPE_MNN_REPO;\n",
"  @StorageLink('hdcServerIp') hdcServerIp: string = DEFAULT_ENDPOINT_CONFIG.hdcServerUrl;\n",
"  @StorageLink('manualHdcServerIp') manualHdcServerIp: string = '';\n",
"  @StorageLink('wirelessIp') wirelessIp: string = DEFAULT_ENDPOINT_CONFIG.wirelessHdcTarget;\n",
]
for k,f in enumerate(FIELD_DROPS): rep(f, "", "fld"+str(k))

# wechat 字段块
i = t.find("  @StorageLink('wechatAutoSummaryEnabled')")
j = t.find("  @State private activeSensitiveInputId: string = '';")
assert i>=0 and j>i
t = t[:i] + t[j:]

# 回调删除
CB_DROPS = [
"  onDownloadModelScopeModel: () => Promise<void> = async () => {};\n",
"  onPauseModelScopeDownload: () => void = () => {};\n",
"  onUpdateConfigThreadNum: () => void = () => {};\n",
"  onShowConfigJson: () => void = () => {};\n",
"  onDiscoverHdc: () => Promise<void> = async () => {};\n",
"  onSetHdcManualPairing: () => void = () => {};\n",
"  onMarkHdcManualEditing: () => void = () => {};\n",
"  onTestAndConnectHdc: () => Promise<void> = async () => {};\n",
"  onStartCloudBackend: () => Promise<void> = async () => {};\n",
"  onClearScreenshots: () => void = () => {};\n",
"  onDeleteDebugOutputs: () => void = () => {};\n",
"  onSwitchDownloadedModel: (modelId: string) => void = (modelId: string) => {};\n",
"  onDeleteDownloadedModel: (modelId: string) => void = (modelId: string) => {};\n",
"  onRefreshDownloadedModels: () => void = () => {};\n",
"  onListScreenshots: () => void = () => {};\n",
"  onDeleteModelConfigJson: () => void = () => {};\n",
"  onListModelFilesTree: () => void = () => {};\n",
"  onListChunkVisionOmFiles: () => void = () => {};\n",
"  onDeleteChunkVisionOmFiles: () => void = () => {};\n",
"  onLocalNpuExecutionModeChange: (mode: string) => void = (mode: string) => {};\n",
]
for k,f in enumerate(CB_DROPS): rep(f, "", "cb"+str(k))

# resetDetailScroll 简化
rep("""    try {
      let localDownload = this.selectedSectionId === SettingsSectionId.ModelAgents &&
        this.scrollTarget === SettingsScrollTarget.LocalModelDownload;
      this.detailScroller.scrollEdge(localDownload ? Edge.Bottom : Edge.Top);
      if (localDownload) { this.scrollTarget = SettingsScrollTarget.None; }
    } catch (e) {}""", """    try {
      this.detailScroller.scrollEdge(Edge.Top);
      this.scrollTarget = SettingsScrollTarget.None;
    } catch (e) {}""", "resetScroll")

# sectionInitial: TaskAutomation 分支保留也无害，但枚举还在，保留。

# SettingsSectionList：删两个入口
rep("""      this.DebugSwitch()
      this.DesktopCompanionEntry()
      this.SelfHdcTestEntry()
""", """      this.DebugSwitch()
""", "sectionList")

# SelectedSectionContent：删 TaskAutomation 分支
rep("""      } else if (this.selectedSectionId === SettingsSectionId.TaskAutomation) {
        this.TaskAutomationSection()
      } else if""", """      } else if""", "selContent")

# ModelAgentsSection：只留云端
rep("""      SettingsGroupCard({
        title: '本地模型',
        subtitle: '已下载模型管理与加载路径切换',
        purpose: '在手机上加载和运行端侧大模型，可选择 CPU 或 NPU 推理。',
        onHeaderClick: () => { this.closeSensitiveInputs(); },
        contentBuilder: () => { this.LocalModelGroup() }
      })
      SettingsGroupCard({
        title: '本地模型下载',
        subtitle: '从 ModelScope 仓库下载本地模型',
        purpose: '下载端侧推理所需的模型文件，供本地模型加载。',
        onHeaderClick: () => { this.closeSensitiveInputs(); },
        contentBuilder: () => { this.ModelDownloadGroup() }
      })
""", "", "modelAgents")

# CollectionSourceEntries：删微信行
rep("""    CollectionFormDivider()
    CollectionSourceRow({ title: '微信采集', detail: '默认范围与高级参数', icon: $r('app.media.source_wechat'),
      tint: '#34C759', onOpen: (): void => { this.openSection(SettingsSectionId.WechatCollection); } })
""", "", "collEntries")

# CollectionSourceSection：删 Wechat 分支
rep("""      } else if (this.selectedSectionId === SettingsSectionId.WechatCollection) {
        CollectionFormGroup({ title: '默认采集', footer: '设置自动保存。汇总页可以为本次采集调整联系人与时间范围。',
          contentBuilder: (): void => { this.WechatAutoSummarySettings(); } })
      } else if""", "      } else if", "collSection")

# StorageAboutSection：只留关于
rep("""      SettingsGroupCard({
        title: '文件查看',
        subtitle: this.debugEnabled ? '查看截图、模型文件树和运行日志' : '查看截图和模型文件树',
        onHeaderClick: () => { this.closeSensitiveInputs(); },
        contentBuilder: () => { this.FileViewerGroup() }
      })
      SettingsGroupCard({
        title: '清理操作',
        subtitle: '删除类操作会先弹窗确认',
        onHeaderClick: () => { this.closeSensitiveInputs(); },
        contentBuilder: () => { this.CleanupActionGroup() }
      })
      SettingsGroupCard({
        title: '调试工具',
        subtitle: '进入算子精度测试和 LLM Profile 页面',
        onHeaderClick: () => { this.closeSensitiveInputs(); },
        contentBuilder: () => { this.DebugToolsGroup() }
      })
""", "", "storageAbout")

# DebugSwitch 文案
rep("        Text('开启后显示并记录聊天和手机 HDC 日志')", "        Text('开启后显示并记录聊天调试日志')", "debugText")

# About 文案
rep("    Text('ClawMate')", "    Text('懂你 Life')", "about")

io.open(P,"w",encoding="utf-8",newline="\n").write(t)
left = [l for l in t.split("\n") if re.search(r"[Ww]echat|SelfHdc|selfhdc|Hdc|hdc|ModelScope|modelScope|DownloadedModel|downloadedModels|modelDownload|ModelDownload|NpuExecution|DesktopCompanion|desktopCompanion|PcBackend|WorkflowLog|TaskAutomation|ConfigOutput|threadNum|chunkOmCache|LogView|OpTest|ProfileTest", l)]
print("lines:", t.count("\n")+1, "可疑残留:", len(left))
for l in left[:40]: print("  ", l.strip()[:100])
