import { ChatSessionViewState } from '../../domain/chat/ChatSessionViewState';
import { ChatVoiceMetadata, VoiceSessionSnapshot } from '../../domain/chat/VoiceInteractionTypes';
import { MicrophonePermissionPort } from './MicrophonePermissionPort';

export interface ChatVoiceTtsConfig {
  baseUrl: string;
  apiKey: string;
  model: string;
  voice: string;
  stylePrompt: string;
  streamingEnabled: boolean;
}

export interface ChatVoiceInputDraftTarget { id: string; text: string; }

export interface ChatVoiceOrchestratorHost {
  filesDir: () => string;
  activeSessionId: () => string;
  isBusy: () => boolean;
  activeInputDraftTarget: () => ChatVoiceInputDraftTarget;
  setInputDraftForTarget: (targetId: string, text: string) => void;
  currentChatSessionViewState: () => ChatSessionViewState;
  updateMessageVoiceMetadata: (sessionId: string, messageId: string, voice?: ChatVoiceMetadata) => void;
  ttsConfig: () => ChatVoiceTtsConfig;
  onSnapshot: (snapshot: VoiceSessionSnapshot) => void;
  showMessage: (message: string, duration: number) => void;
  onOperationEvent?: (operationId: string, status: string) => void;
}

export class VoiceRuntimePort {
  readonly filesDir: () => string;
  readonly activeSessionId: () => string;
  readonly isBusy: () => boolean;
  readonly ttsConfig: () => ChatVoiceTtsConfig;
  constructor(filesDir: () => string, activeSessionId: () => string, isBusy: () => boolean,
    ttsConfig: () => ChatVoiceTtsConfig) {
    this.filesDir = filesDir; this.activeSessionId = activeSessionId;
    this.isBusy = isBusy; this.ttsConfig = ttsConfig;
  }
}

export class VoiceConversationPort {
  readonly activeInputDraftTarget: () => ChatVoiceInputDraftTarget;
  readonly setInputDraftForTarget: (targetId: string, text: string) => void;
  readonly currentChatSessionViewState: () => ChatSessionViewState;
  readonly updateMessageVoiceMetadata: (sessionId: string, messageId: string, voice?: ChatVoiceMetadata) => void;
  constructor(activeInputDraftTarget: () => ChatVoiceInputDraftTarget,
    setInputDraftForTarget: (targetId: string, text: string) => void,
    currentChatSessionViewState: () => ChatSessionViewState,
    updateMessageVoiceMetadata: (sessionId: string, messageId: string, voice?: ChatVoiceMetadata) => void) {
    this.activeInputDraftTarget = activeInputDraftTarget; this.setInputDraftForTarget = setInputDraftForTarget;
    this.currentChatSessionViewState = currentChatSessionViewState;
    this.updateMessageVoiceMetadata = updateMessageVoiceMetadata;
  }
}

export class VoiceEventPort {
  readonly onSnapshot: (snapshot: VoiceSessionSnapshot) => void;
  readonly showMessage: (message: string, duration: number) => void;
  readonly onOperationEvent: (operationId: string, status: string) => void;
  constructor(onSnapshot: (snapshot: VoiceSessionSnapshot) => void, showMessage: (message: string, duration: number) => void,
    onOperationEvent: (operationId: string, status: string) => void = () => {}) {
    this.onSnapshot = onSnapshot; this.showMessage = showMessage; this.onOperationEvent = onOperationEvent;
  }
}

export class VoiceConfigPort {
  readonly readTtsConfig: () => ChatVoiceTtsConfig;
  constructor(readTtsConfig: () => ChatVoiceTtsConfig) { this.readTtsConfig = readTtsConfig; }
}

export class VoiceHostPort {
  readonly contract: ChatVoiceOrchestratorHost;
  readonly config: VoiceConfigPort;
  readonly microphonePermission: MicrophonePermissionPort;
  constructor(runtime: VoiceRuntimePort, conversation: VoiceConversationPort, events: VoiceEventPort,
    config: VoiceConfigPort, microphonePermission: MicrophonePermissionPort) {
    this.contract = {
      filesDir: runtime.filesDir,
      activeSessionId: runtime.activeSessionId, isBusy: runtime.isBusy,
      activeInputDraftTarget: conversation.activeInputDraftTarget,
      setInputDraftForTarget: conversation.setInputDraftForTarget,
      currentChatSessionViewState: conversation.currentChatSessionViewState,
      updateMessageVoiceMetadata: conversation.updateMessageVoiceMetadata,
      ttsConfig: runtime.ttsConfig, onSnapshot: events.onSnapshot, showMessage: events.showMessage,
      onOperationEvent: events.onOperationEvent
    };
    this.config = config;
    this.microphonePermission = microphonePermission;
  }
}
