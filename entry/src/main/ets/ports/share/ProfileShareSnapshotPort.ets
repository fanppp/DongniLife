import { ChatMessage, ChatSessionSummary } from '../../domain/chat/ChatSessionTypes';
import { HomeProfileViewModel } from '../../domain/home/HomeModels';
import { ProfileShareEnvelope } from '../../domain/share/ProfileShareTypes';

export interface ProfileShareSnapshotInput {
  homeProfile: HomeProfileViewModel;
  sessions: ChatSessionSummary[];
  activeSessionId: string;
  activeMessages: ChatMessage[];
}

export abstract class ProfileShareSnapshotPort {
  abstract buildEnvelope(input: ProfileShareSnapshotInput): ProfileShareEnvelope;
}
