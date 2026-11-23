import { ChatVoiceInputDraftTarget, ChatVoiceOrchestratorHost, ChatVoiceTtsConfig } from '../../pages/chat/ChatVoiceOrchestrator';
import { ChatSessionViewState } from '../../pages/chat/ChatSessionController';
import { VoiceSessionSnapshot } from '../../pages/chat/VoiceInteractionTypes';
import { common } from '@kit.AbilityKit';

export class VoiceRuntimePort {
  readonly filesDir: () => string;
  readonly abilityContext: () => common.UIAbilityContext;
  readonly activeSessionId: () => string;
  readonly isBusy: () => boolean;
  readonly ttsConfig: () => ChatVoiceTtsConfig;
  constructor(filesDir: () => string, abilityContext: () => common.UIAbilityContext,
    activeSessionId: () => string, isBusy: () => boolean, ttsConfig: () => ChatVoiceTtsConfig) {
    this.filesDir = filesDir; this.abilityContext = abilityContext; this.activeSessionId = activeSessionId;
    this.isBusy = isBusy; this.ttsConfig = ttsConfig;
  }
}

export class VoiceConversationPort {
  readonly activeInputDraftTarget: () => ChatVoiceInputDraftTarget;
  readonly setInputDraftForTarget: (targetId: string, text: string) => void;
  readonly currentChatSessionViewState: () => ChatSessionViewState;
  readonly applyChatSessionViewState: (state: ChatSessionViewState) => void;
  constructor(activeInputDraftTarget: () => ChatVoiceInputDraftTarget,
    setInputDraftForTarget: (targetId: string, text: string) => void,
    currentChatSessionViewState: () => ChatSessionViewState,
    applyChatSessionViewState: (state: ChatSessionViewState) => void) {
    this.activeInputDraftTarget = activeInputDraftTarget; this.setInputDraftForTarget = setInputDraftForTarget;
    this.currentChatSessionViewState = currentChatSessionViewState;
    this.applyChatSessionViewState = applyChatSessionViewState;
  }
}

export class VoiceEventPort {
  readonly onSnapshot: (snapshot: VoiceSessionSnapshot) => void;
  readonly onOperationEvent: (operationId: string, status: string) => void;
  constructor(onSnapshot: (snapshot: VoiceSessionSnapshot) => void,
    onOperationEvent: (operationId: string, status: string) => void = () => {}) {
    this.onSnapshot = onSnapshot; this.onOperationEvent = onOperationEvent;
  }
}

export class VoiceConfigPort {
  readonly readTtsConfig: () => ChatVoiceTtsConfig;
  constructor(readTtsConfig: () => ChatVoiceTtsConfig) { this.readTtsConfig = readTtsConfig; }
}

export class VoiceHostPort {
  readonly contract: ChatVoiceOrchestratorHost;
  readonly config: VoiceConfigPort;
  constructor(runtime: VoiceRuntimePort, conversation: VoiceConversationPort, events: VoiceEventPort,
    config: VoiceConfigPort) {
    this.contract = {
      filesDir: runtime.filesDir, abilityContext: runtime.abilityContext,
      activeSessionId: runtime.activeSessionId, isBusy: runtime.isBusy,
      activeInputDraftTarget: conversation.activeInputDraftTarget,
      setInputDraftForTarget: conversation.setInputDraftForTarget,
      currentChatSessionViewState: conversation.currentChatSessionViewState,
      applyChatSessionViewState: conversation.applyChatSessionViewState,
      ttsConfig: runtime.ttsConfig, onSnapshot: events.onSnapshot, onOperationEvent: events.onOperationEvent
    };
    this.config = config;
  }
}
