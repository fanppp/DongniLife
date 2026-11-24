export const HUAWEI_ACCOUNT_SESSION_KEY: string = 'huaweiAccountSessionActive';
export const AI_LOGIN_REQUIRED_MESSAGE: string = '请先到我的中登录，解锁此功能。';

export interface AiAuthorizationPort {
  isAllowed(): boolean;
}

export interface AiAccessPort extends AiAuthorizationPort {
  ensure(showPrompt: boolean): boolean;
}
