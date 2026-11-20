import { common } from '@kit.AbilityKit';
import { ChatVoiceTtsConfig, ChatVoiceInputDraftTarget } from '../../pages/chat/ChatVoiceOrchestrator';
import { ChatSessionViewState } from '../../pages/chat/ChatSessionController';
import { VoiceSessionSnapshot } from '../../pages/chat/VoiceInteractionTypes';

export interface VoiceHostPort {
  filesDir: () => string;
  abilityContext: () => common.UIAbilityContext;
  activeSessionId: () => string;
  isBusy: () => boolean;
  activeInputDraftTarget: () => ChatVoiceInputDraftTarget;
  setInputDraftForTarget: (targetId: string, text: string) => void;
  currentChatSessionViewState: () => ChatSessionViewState;
  applyChatSessionViewState: (state: ChatSessionViewState) => void;
  ttsConfig: () => ChatVoiceTtsConfig;
  onSnapshot: (snapshot: VoiceSessionSnapshot) => void;
}
