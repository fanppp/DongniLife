import { DEFAULT_ENDPOINT_CONFIG, configuredEndpointSecretOrDefault,
  configuredEndpointValueOrDefault } from '../../config/DefaultEndpointConfig';
import { AvatarProviderConfig } from '../../domain/avatar/AvatarTypes';
import { ChatVoiceTtsConfig } from '../../ports/voice/VoiceHostPort';
import { MainSettingsPort } from '../../ports/data/MainSettingsPort';
import { normalizeVoiceTtsPreset } from '../../utils/voice/VoiceTtsPresets';
import { ChatContextBudgetSettings, buildChatContextBudgetSettings, CHAT_CONTEXT_COMPRESSION_THRESHOLD_PERCENT_DEFAULT,
  CHAT_CONTEXT_RECENT_ROUNDS_DEFAULT } from '../../domain/chat/ChatContextBudget';

export class MainSettingsAdapter implements MainSettingsPort {
  private text(key: string, fallback: string): string { return AppStorage.get<string>(key) ?? fallback; }
  chatContextBudget(): ChatContextBudgetSettings {
    return buildChatContextBudgetSettings(
      this.text('chatContextCompressionThresholdPercent', String(CHAT_CONTEXT_COMPRESSION_THRESHOLD_PERCENT_DEFAULT)),
      this.text('chatContextRecentRounds', String(CHAT_CONTEXT_RECENT_ROUNDS_DEFAULT)));
  }
  voiceTts(): ChatVoiceTtsConfig {
    return {
      baseUrl: configuredEndpointValueOrDefault(this.text('voiceTtsBaseUrl', DEFAULT_ENDPOINT_CONFIG.voiceTtsBaseUrl), DEFAULT_ENDPOINT_CONFIG.voiceTtsBaseUrl),
      apiKey: configuredEndpointSecretOrDefault(this.text('voiceTtsApiKey', DEFAULT_ENDPOINT_CONFIG.voiceTtsApiKey), DEFAULT_ENDPOINT_CONFIG.voiceTtsApiKey),
      model: configuredEndpointValueOrDefault(this.text('voiceTtsModel', DEFAULT_ENDPOINT_CONFIG.voiceTtsModel), DEFAULT_ENDPOINT_CONFIG.voiceTtsModel),
      voice: normalizeVoiceTtsPreset(configuredEndpointValueOrDefault(this.text('voiceTtsVoice', DEFAULT_ENDPOINT_CONFIG.voiceTtsVoice), DEFAULT_ENDPOINT_CONFIG.voiceTtsVoice)),
      stylePrompt: configuredEndpointValueOrDefault(this.text('voiceTtsStylePrompt', DEFAULT_ENDPOINT_CONFIG.voiceTtsStylePrompt), DEFAULT_ENDPOINT_CONFIG.voiceTtsStylePrompt),
      streamingEnabled: AppStorage.get<boolean>('voiceTtsStreamingEnabled') ?? DEFAULT_ENDPOINT_CONFIG.voiceTtsStreamingEnabled
    };
  }
  avatar(): AvatarProviderConfig {
    let textModel = configuredEndpointValueOrDefault(this.text('avatarTextToImageModel', DEFAULT_ENDPOINT_CONFIG.avatarImageModel), DEFAULT_ENDPOINT_CONFIG.avatarImageModel);
    let imageModel = configuredEndpointValueOrDefault(this.text('avatarImageToImageModel', DEFAULT_ENDPOINT_CONFIG.avatarImageModel), textModel);
    let timeout = AppStorage.get<number>('avatarImageTimeoutMs') ?? 60000;
    return {
      imageBaseUrl: configuredEndpointValueOrDefault(this.text('avatarImageBaseUrl', DEFAULT_ENDPOINT_CONFIG.avatarImageBaseUrl), DEFAULT_ENDPOINT_CONFIG.avatarImageBaseUrl),
      apiKey: configuredEndpointSecretOrDefault(this.text('avatarImageApiKey', DEFAULT_ENDPOINT_CONFIG.avatarImageApiKey), DEFAULT_ENDPOINT_CONFIG.avatarImageApiKey),
      textToImageModel: textModel, imageToImageModel: imageModel,
      size: configuredEndpointValueOrDefault(this.text('avatarImageSize', DEFAULT_ENDPOINT_CONFIG.avatarImageSize), DEFAULT_ENDPOINT_CONFIG.avatarImageSize),
      responseFormat: configuredEndpointValueOrDefault(this.text('avatarImageResponseFormat', DEFAULT_ENDPOINT_CONFIG.avatarImageResponseFormat), DEFAULT_ENDPOINT_CONFIG.avatarImageResponseFormat),
      outputFormat: configuredEndpointValueOrDefault(this.text('avatarImageOutputFormat', DEFAULT_ENDPOINT_CONFIG.avatarImageOutputFormat), DEFAULT_ENDPOINT_CONFIG.avatarImageOutputFormat),
      sequentialImageGeneration: configuredEndpointValueOrDefault(this.text('avatarSequentialImageGeneration', 'disabled'), 'disabled'),
      stream: AppStorage.get<boolean>('avatarImageStream') ?? false,
      watermark: AppStorage.get<boolean>('avatarImageWatermark') ?? DEFAULT_ENDPOINT_CONFIG.avatarImageWatermark,
      timeoutMs: timeout > 0 ? timeout : 60000
    };
  }
}
