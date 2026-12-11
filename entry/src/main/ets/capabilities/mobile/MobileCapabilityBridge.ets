import { SelfHdcTestConfig } from '../../utils/selfhdc/SelfHdcTestRunner';
import { MobileCapability } from './MobileCapability';

// 供通过路由打开、无法用属性注入的页面（手机 HDC 设置页）访问手机能力。
// 由组合根在创建能力后登记；页面只经这里发起，不直接持有执行器。
export class MobileCapabilityBridge {
  private static capability: MobileCapability | null = null;

  static register(capability: MobileCapability | null): void {
    MobileCapabilityBridge.capability = capability;
  }

  static runDeviceTest(config: SelfHdcTestConfig): Promise<void> {
    let capability = MobileCapabilityBridge.capability;
    if (capability === null) {
      return Promise.reject(new Error('手机能力尚未初始化，请返回首页后重试'));
    }
    return capability.runDeviceTest(config);
  }

  static cancelActive(): void {
    MobileCapabilityBridge.capability?.cancelActive();
  }

  /** 暂停/继续按钮：暂停状态由 Harness 决定。继续时先把目标应用切回前台，再恢复执行。 */
  static togglePauseActive(): void {
    MobileCapabilityBridge.capability?.togglePauseActive().catch((): void => {});
  }
}
