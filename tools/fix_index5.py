# -*- coding: utf-8 -*-
import io
P = r"D:\000agent\DongniLife\entry\src\main\ets\pages\Index.ets"
t = io.open(P, encoding="utf-8").read()
def rep(old,new,tag=""):
    global t
    if old not in t: raise SystemExit("NOT FOUND ["+tag+"]")
    t=t.replace(old,new,1)

rep("""        chatMode: $chatMode,
        cloudUserInput: $cloudUserInput,
        userInput: $userInput,
        chatDeepThinkingEnabled: $chatDeepThinkingEnabled,""",
"""        chatMode: $chatMode,
        cloudUserInput: $cloudUserInput,
        chatDeepThinkingEnabled: $chatDeepThinkingEnabled,""", "p1")
rep("""        cloudThinking: this.cloudThinking,
        localOutput: '',
        localDebugImagePath: '',
        chatHistory: '',
        localThinking: this.isThinking,
        localChatCancelable: false,
        modelLoaded: false,
        sessions: this.chatSessions,""",
"""        cloudThinking: this.cloudThinking,
        sessions: this.chatSessions,""", "p2")
rep("""        sessionDrawerOpen: this.chatSessionDrawerOpen,
        restoringLocalSession: this.restoringLocalSession,
        pcServerConnected: false,
        pcServerCloudEnabled: false,
        voiceStatus: this.voiceStatus,""",
"""        sessionDrawerOpen: this.chatSessionDrawerOpen,
        restoringLocalSession: this.restoringLocalSession,
        voiceStatus: this.voiceStatus,""", "p3")
rep("""        onCancelCloudChat: () => { this.cancelCurrentCloudChat(); },
        onCancelLocalChat: () => {},
        onSubmitCloudTask: async () => { await this.runCloudPlannerOnce(); },
        onSendLocalMessage: async () => {},
        onSubmitLocalTask: async () => {},
        onTakePhotoAttachment""",
"""        onCancelCloudChat: () => { this.cancelCurrentCloudChat(); },
        onSubmitCloudTask: async () => { await this.runCloudPlannerOnce(); },
        onTakePhotoAttachment""", "p4")
rep("""        onClearCloudDebugImage: () => { this.clearCloudDebugImage(); },
        onClearLocalDebugImage: () => {},
        onToggleVoiceInput""",
"""        onClearCloudDebugImage: () => { this.clearCloudDebugImage(); },
        onToggleVoiceInput""", "p5")
io.open(P,"w",encoding="utf-8",newline="\n").write(t)
print("ChatPage callsite cleaned")
