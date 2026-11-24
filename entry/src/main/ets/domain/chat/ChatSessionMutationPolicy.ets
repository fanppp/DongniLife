export function chatSessionMutationIsBusy(cloudThinking: boolean, localThinking: boolean,
  restoringLocalSession: boolean): boolean {
  return cloudThinking || localThinking || restoringLocalSession;
}
