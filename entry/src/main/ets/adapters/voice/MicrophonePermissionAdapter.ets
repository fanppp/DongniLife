import { abilityAccessCtrl, common, Permissions } from '@kit.AbilityKit';
import { MicrophonePermissionPort } from '../../ports/voice/MicrophonePermissionPort';

export class MicrophonePermissionAdapter implements MicrophonePermissionPort {
  private readonly context: () => common.UIAbilityContext;
  constructor(context: () => common.UIAbilityContext) { this.context = context; }

  async request(): Promise<boolean> {
    let permissions: Permissions[] = ['ohos.permission.MICROPHONE'];
    let result = await abilityAccessCtrl.createAtManager().requestPermissionsFromUser(this.context(), permissions);
    for (let i = 0; i < result.permissions.length; i++) {
      if (result.permissions[i] === 'ohos.permission.MICROPHONE' && result.authResults[i] === 0) return true;
    }
    return false;
  }
}
