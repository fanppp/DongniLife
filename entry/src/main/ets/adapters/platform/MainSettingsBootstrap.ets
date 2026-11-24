import { DEFAULT_ENDPOINT_CONFIG } from '../../config/DefaultEndpointConfig';
import { CHAT_CONTEXT_COMPRESSION_THRESHOLD_PERCENT_DEFAULT, CHAT_CONTEXT_RECENT_ROUNDS_DEFAULT } from '../../domain/chat/ChatContextBudget';
import { initializeChatCloudConfigStorage } from '../../utils/ChatCloudConfig';
import { FIRST_LAUNCH_ONBOARDING_STORAGE_KEY, SYNC_REMINDER_SUPPRESSED_KEY,
  SYNC_REMINDER_FIRST_OPENED_AT_KEY } from '../../ports/platform/MainPageStorageKeys';

export function initializeMainSettingsStorage(): void {
  PersistentStorage.persistProp(FIRST_LAUNCH_ONBOARDING_STORAGE_KEY, '');
  PersistentStorage.persistProp(SYNC_REMINDER_SUPPRESSED_KEY, false);
  PersistentStorage.persistProp(SYNC_REMINDER_FIRST_OPENED_AT_KEY, '');
  initializeChatCloudConfigStorage();
  PersistentStorage.persistProp('voiceTtsBaseUrl', DEFAULT_ENDPOINT_CONFIG.voiceTtsBaseUrl);
  PersistentStorage.persistProp('voiceTtsApiKey', DEFAULT_ENDPOINT_CONFIG.voiceTtsApiKey);
  PersistentStorage.persistProp('voiceTtsModel', DEFAULT_ENDPOINT_CONFIG.voiceTtsModel);
  PersistentStorage.persistProp('voiceTtsVoice', DEFAULT_ENDPOINT_CONFIG.voiceTtsVoice);
  PersistentStorage.persistProp('voiceTtsStylePrompt', DEFAULT_ENDPOINT_CONFIG.voiceTtsStylePrompt);
  PersistentStorage.persistProp('voiceTtsRolePreset', DEFAULT_ENDPOINT_CONFIG.voiceTtsRolePreset);
  PersistentStorage.persistProp('voiceTtsStreamingEnabled', DEFAULT_ENDPOINT_CONFIG.voiceTtsStreamingEnabled);
  PersistentStorage.persistProp('chatContextCompressionThresholdPercent', String(CHAT_CONTEXT_COMPRESSION_THRESHOLD_PERCENT_DEFAULT));
  PersistentStorage.persistProp('chatContextRecentRounds', String(CHAT_CONTEXT_RECENT_ROUNDS_DEFAULT));
  PersistentStorage.persistProp('avatarImageBaseUrl', DEFAULT_ENDPOINT_CONFIG.avatarImageBaseUrl);
  PersistentStorage.persistProp('avatarImageApiKey', DEFAULT_ENDPOINT_CONFIG.avatarImageApiKey);
  PersistentStorage.persistProp('avatarTextToImageModel', DEFAULT_ENDPOINT_CONFIG.avatarImageModel);
  PersistentStorage.persistProp('avatarImageToImageModel', DEFAULT_ENDPOINT_CONFIG.avatarImageModel);
  PersistentStorage.persistProp('avatarImageSize', DEFAULT_ENDPOINT_CONFIG.avatarImageSize);
  PersistentStorage.persistProp('avatarImageResponseFormat', DEFAULT_ENDPOINT_CONFIG.avatarImageResponseFormat);
  PersistentStorage.persistProp('avatarImageOutputFormat', DEFAULT_ENDPOINT_CONFIG.avatarImageOutputFormat);
  PersistentStorage.persistProp('avatarSequentialImageGeneration', 'disabled');
  PersistentStorage.persistProp('avatarImageStream', false);
  PersistentStorage.persistProp('avatarImageWatermark', DEFAULT_ENDPOINT_CONFIG.avatarImageWatermark);
  PersistentStorage.persistProp('chatDeepThinkingEnabled', false);
  PersistentStorage.persistProp('avatarImageTimeoutMs', 60000);
  let legacyKeys: string[] = [
    'cloudPlannerBaseUrl', 'cloudPlannerModel', 'cloudPlannerApiKey', 'cloudDeciderBaseUrl', 'cloudDeciderApiKey',
    'cloudApiKey', 'cloudDeciderModel', 'voiceTtsBaseUrl', 'voiceTtsApiKey', 'voiceTtsModel', 'voiceTtsVoice',
    'voiceTtsStylePrompt', 'avatarImageBaseUrl', 'avatarImageApiKey', 'avatarTextToImageModel',
    'avatarImageToImageModel', 'avatarImageSize', 'avatarImageResponseFormat', 'avatarImageOutputFormat'
  ];
  for (let key of legacyKeys) PersistentStorage.persistProp('endpointDefault.' + key, '');
}
