# -*- coding: utf-8 -*-
import io, re
P = r"D:\000agent\DongniLife\entry\src\main\ets\pages\Index.ets"
t = io.open(P, encoding="utf-8").read()

def rep(old, new, tag=""):
    global t
    if old not in t: raise SystemExit("NOT FOUND ["+tag+"]: "+old[:80])
    t = t.replace(old, new, 1)

# 1) 删除引用未定义常量的 persist 行
DROP_PERSIST_KEYS = ["PROFILE_MODEL_CONFIG_PATH_KEY","SELECTED_MODEL_ID_KEY",
 "DESKTOP_COMPANION_REMINDER_SUPPRESSED_KEY","WECHAT_AUTO_SUMMARY_ENABLED_KEY",
 "WECHAT_AUTO_SUMMARY_DEFAULT_DAYS_KEY","WECHAT_AUTO_SUMMARY_DEFAULT_MAX_CONTACTS_KEY",
 "WECHAT_AUTO_SUMMARY_SWIPE_SPEED_KEY","WECHAT_AUTO_SUMMARY_HISTORY_SWIPE_RATIO_KEY",
 "WECHAT_AUTO_SUMMARY_STABLE_SWIPES_KEY","WECHAT_AUTO_SUMMARY_MAX_HISTORY_SWIPES_KEY",
 "WECHAT_AUTO_SUMMARY_WAIT_KEY","WECHAT_AUTO_SUMMARY_COLLECTION_MODE_KEY",
 "WECHAT_AUTO_SUMMARY_COLLECTION_DAYS_INPUT_KEY","WECHAT_AUTO_SUMMARY_COLLECTION_MAX_CONTACTS_INPUT_KEY",
 "WECHAT_AUTO_SUMMARY_COLLECTION_TARGET_CONTACT_INPUT_KEY",
 "WECHAT_AUTO_SUMMARY_DEFAULT_SWIPE_SPEED_SNAPSHOT_KEY","WECHAT_AUTO_SUMMARY_DEFAULT_HISTORY_RATIO_SNAPSHOT_KEY"]
out=[]
for l in t.split("\n"):
    if l.startswith("PersistentStorage.persistProp(") and any(k in l for k in DROP_PERSIST_KEYS):
        continue
    out.append(l)
t="\n".join(out)
# 删注释残骸
t = t.replace("// Keep offline_npu2 as the wire ID for the primary 离线NPU mode.\n", "")

# 2) voiceOrchestrator isBusy + draft target 去本地
rep("      isBusy: () => this.cloudThinking || this.isLocalNativeBusy(),",
    "      isBusy: () => this.cloudThinking,", "isBusy")
rep("""      activeInputDraftTarget: () => {
        if (this.chatMode === CHAT_MODE_LOCAL_INFERENCE) {
          return {
            id: CHAT_MODE_LOCAL_INFERENCE,
            text: this.userInput
          };
        }
        return {
          id: CHAT_MODE_CLOUD_AGENT,
          text: this.cloudUserInput
        };
      },
      setInputDraftForTarget: (targetId: string, text: string) => {
        if (targetId === CHAT_MODE_LOCAL_INFERENCE) {
          this.userInput = text;
          return;
        }
        if (targetId === CHAT_MODE_CLOUD_AGENT) {
          this.cloudUserInput = text;
        }
      },""", """      activeInputDraftTarget: () => {
        return {
          id: CHAT_MODE_CLOUD_AGENT,
          text: this.cloudUserInput
        };
      },
      setInputDraftForTarget: (targetId: string, text: string) => {
        if (targetId === CHAT_MODE_CLOUD_AGENT) {
          this.cloudUserInput = text;
        }
      },""", "draftTarget")

# 3) deleteChatSession 去本地恢复分支
rep("""    if (state.activeSession !== null && state.activeSession.mode === CHAT_MODE_LOCAL_INFERENCE) {
      await this.restoreLocalChatContext(state.activeSession);
    }
    showToastSafely('会话已删除', 1500);""",
    "    showToastSafely('会话已删除', 1500);", "deleteSession")

# 4) 图片附件：去本地分支
rep("""    let source = this.chatMode === CHAT_MODE_LOCAL_INFERENCE ? this.localPendingChatImageUris :
      this.cloudPendingChatImageUris;
    return normalizeChatImageAttachments(source);""",
    "    return normalizeChatImageAttachments(this.cloudPendingChatImageUris);", "activePending")
rep("""    let normalized = normalizeChatImageAttachments(uris);
    if (this.chatMode === CHAT_MODE_LOCAL_INFERENCE) {
      this.localPendingChatImageUris = normalized.slice(0, LOCAL_CHAT_IMAGE_MAX_COUNT);
      return;
    }
    this.cloudPendingChatImageUris = normalized;""",
    """    let normalized = normalizeChatImageAttachments(uris);
    this.cloudPendingChatImageUris = normalized;""", "setActivePending")
rep("""    return this.chatMode === CHAT_MODE_LOCAL_INFERENCE ? LOCAL_CHAT_IMAGE_MAX_COUNT :
      CHAT_IMAGE_ATTACHMENT_MAX_COUNT;""",
    "    return CHAT_IMAGE_ATTACHMENT_MAX_COUNT;", "attachLimit")

io.open(P,"w",encoding="utf-8",newline="\n").write(t)
print("index residual fixed, lines:", t.count("\n")+1)
