import { ProfileShareViewModel, ProfileShareReceiveActions } from './ProfileShareViewModel';
import { ProfileShareEnvelope } from '../../domain/share/ProfileShareTypes';
import { ProfileShareReceivedEvent } from '../../ports/share/ProfileKnockSharePort';
import { ProfileShareSnapshotInput } from '../../ports/share/ProfileShareSnapshotPort';
import { ChatMessage } from '../../domain/chat/ChatSessionTypes';

export interface ProfileShareActionBindings {
  snapshot: () => ProfileShareSnapshotInput;
  openChat: () => void;
  createSession: (title: string) => string;
  append: (sessionId: string, message: ChatMessage) => void;
  plannerReady: () => boolean;
  update: (sessionId: string, messageId: string, content: string) => void;
  localProfile: () => string;
  log: (message: string) => void;
}

export class ProfileShareActions {
  private readonly viewModel: ProfileShareViewModel;
  private readonly bindings: ProfileShareActionBindings;
  constructor(viewModel: ProfileShareViewModel, bindings: ProfileShareActionBindings) {
    this.viewModel = viewModel;
    this.bindings = bindings;
  }
  localEnvelope(): ProfileShareEnvelope { return this.viewModel.buildEnvelope(this.bindings.snapshot()); }
  async receive(event: ProfileShareReceivedEvent): Promise<void> {
    let actions: ProfileShareReceiveActions = {
      openChat: this.bindings.openChat,
      createSession: this.bindings.createSession,
      append: this.bindings.append,
      plannerReady: this.bindings.plannerReady,
      update: this.bindings.update,
      localProfile: this.bindings.localProfile,
      log: this.bindings.log
    };
    await this.viewModel.receive(event, actions);
  }
}
