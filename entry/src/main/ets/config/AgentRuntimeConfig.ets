// Agent Runtime 生产装配的韧性参数（单一来源，主/子 Agent 共用）。
// 这些能力此前已在 agent-core 实现但生产未接线：模型调用无超时、无重试、无熔断，工具无超时，模型交互无账本。
export const AGENT_MODEL_TIMEOUT_MS: number = 90 * 1000;
/** 单次工具执行超时：磁盘 I/O / EXIF 解析卡住不能拖死整轮。 */
export const AGENT_TOOL_TIMEOUT_MS: number = 30 * 1000;
export const AGENT_RETRY_MAX_ATTEMPTS: number = 2;
export const AGENT_RETRY_INITIAL_DELAY_MS: number = 250;
export const AGENT_CIRCUIT_FAILURE_THRESHOLD: number = 3;
export const AGENT_CIRCUIT_OPEN_MS: number = 10 * 1000;
/** RunRecorder 落盘根目录（各 Agent 沙箱内）。 */
export const AGENT_RUN_RECORDS_ROOT: string = 'observability/runs';
