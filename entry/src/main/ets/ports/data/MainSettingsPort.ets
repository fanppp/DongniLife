import { AvatarProviderConfig } from '../../domain/avatar/AvatarTypes';
import { ChatVoiceTtsConfig } from '../voice/VoiceHostPort';
import { ChatContextBudgetSettings } from '../../domain/chat/ChatContextBudget';

export interface MainSettingsPort {
  voiceTts(): ChatVoiceTtsConfig;
  avatar(): AvatarProviderConfig;
  chatContextBudget(): ChatContextBudgetSettings;
}
