# PersonalIntelligence 接入

分支：`feat/personal-intelligence-integration`。默认使用本地华为账号模式，身份验证服务接口后续接入。

## 数据链路

- `entry/libs/personal_intelligence_core-1.0.2.har` 是固定本地依赖，应用构建不依赖外部源工程。首页经现有推荐端口使用 HAR 的评估、证据过滤、审计、投递和 Feedback；保留餐食、快递、出行的规则候选。
- 完整事件索引快照经人物归属校验后导入 Source/Event/Memory。导入可重试；更新、删除、恢复记录会更新证据与推荐。人物不明确或属于他人的聊天记录不成为当前用户事实。
- 场景中的有限餐食、信号、画像快照仅作为推荐证据，使用 upsert，不作为删除来源的依据，也不重复生成长期事实。餐饮事件复用主导入链路的来源。
- 投递和卡片投影在同一事务提交。重复 Feedback 幂等；已拒绝/完成事项在撤销前不再生成。候选撤回或变化后，旧卡片不能继续提交普通反馈，历史仍可查询和撤销。
- 聊天新增 `query_personal_memory`，返回当前账号事实及证据；`query_events` 继续查原始事件与日历。Memory 分页固定查询时间，游标十分钟有效；授权、删除与实际过期检查仍然执行。
- Outbox/Inbox 驱动推荐重评；失败保留事件，后续同步重试。

## 身份、存储与旧数据归属

正式应用默认使用本地华为账号模式：已有 Account Kit 登录且账号状态校验通过时，使用 `SHA-256("dongni-life-local-openid-v1:" + openID)` 作为本机稳定 subject，数据库与 HUKS 密钥按该 subject 隔离。设置页显示服务状态；没有华为账号登录时，不打开数据库，不使用临时用户，不回退旧推荐反馈存储。

本地模式的 subject 只用于当前应用的本地数据隔离，不代表服务端认证，也不能直接用于跨设备同步。退出账号、账号切换或 Account Kit 状态失效会立即关闭运行时。后续配置 `IntelligenceIdentityVerifier` 后，服务端返回的身份会替代本地 subject，成为新的数据命名空间。

服务端就绪后，在应用启动的组合入口调用 `HarmonyIntelligenceRuntime.configureIdentityVerifier(serverVerifiedIdentityAdapter)`。适配器实现 `verify(context, session)`：取得当前 Account Kit 授权凭据，经已认证的服务端验证后，返回 `VerifiedIntelligenceIdentity`：

- `subjectId`：服务端验证的 GroupUnionID。
- `subjectGroupId`：关联主体组。
- `keyVersion`：持久密钥版本，首次为 1。
- `sessionRevision`：传入会话的 revision，防止验证期间换号。
- `expiresAt`：服务端有效期，UTC ISO 字符串。

OpenID 只绑定 Account Kit 会话，不能作为 subject，也不能仅凭客户端上报的 OpenID 完成服务端认证。令牌不进入核心数据库。

数据库按主体组与 subject 分区；HUKS 持久 HMAC 密钥按用户与版本隔离。退出立即失效旧服务与缓存，事务在会话变化时回滚，工作结束后关闭连接。丢失密钥或版本变化时拒绝访问，不静默生成替代密钥。自动密钥轮换未实现。

旧采集目录仍是本机目录：首次导入绑定账号归属，切换账号后不会再次导入新账号，退出不会清除归属。旧目录跨账号转移未实现；原有采集页面仍是本机数据视图。

## HAR 来源与验证

源工程：`D:\0work\PersonalIntelligence\personal-intelligence-core`。为普通采集记录补充了 `MemoryEventType.SourceRecorded`，补丁保存在 `tools/patches/personal-intelligence-source-recorded.patch`。1.0.2 另包含撤销、重复负反馈冷却和已投递候选资格查询，补丁保存在 `tools/patches/personal-intelligence-feedback-undo.patch`；先后应用两个补丁再构建 HAR。

HAR 与源码树 SHA-256 记录在 `entry/libs/personal-intelligence-provenance.json`。Node 测试执行匹配的源码，不执行 HarmonyOS ABC；加载前验证两个指纹，不匹配时拒绝运行。可用 `PI_CORE_SOURCE` 指定同版本源码目录。

更新依赖时，先在匹配源工程应用补丁并重新构建 `personal_intelligence_core`，复制 HAR，再执行 `node tools/verify_pi_artifact.mjs --record` 更新指纹，最后重新验证。

```powershell
node tools/verify_pi_artifact.mjs
node --experimental-transform-types --loader ./tools/personal-intelligence-loader.mjs --test tools/test_personal_intelligence.mjs
node tools/run_contract_tests.mjs
node tools/test_architecture_gate.mjs
node tools/test_local_test_results.mjs
node tools/check-layer-dependencies.mjs
node tools/check-single-composition-root.mjs
node tools/check-index-dependencies.mjs
$piBuild = Start-Process -FilePath devecocli.cmd -ArgumentList 'build','--modules','entry' -WorkingDirectory (Get-Location) -WindowStyle Hidden -Wait -PassThru
$piBuild.ExitCode
```

2026-11-26 验证：新增 14 项 SQLite/核心集成检查、原项目 574 项契约检查、架构门禁测试、本地报告检查和上游核心 Node 测试套件均通过。单组合根与 Index 边界检查为 0 违规；层依赖仍有原来的 2 处 `MainTabPresentationActions` → 页面依赖，无新增违规。主应用生成 signed HAP，独立验证宿主生成 unsigned HAP。

**尚未验收**：真实身份服务端联调；设备端 RDB/HUKS 运行。现有模拟器启动后未连接 hdc，复查为 stopped，无活动设备；编译成功不代表设备测试通过。

## 独立设备验证宿主

`tools/pi-device-check/Index.ets` 使用明确标注的测试身份，仅复制进独立包 `com.dongni.pi.hostcheck`，不进入主应用。

```powershell
./tools/prepare_pi_device_check.ps1
# 在 .cache/pi-host-check 中按上面的 Start-Process 方式构建 entry，然后：
Set-Location .cache/pi-host-check
devecocli run --module entry --device <serial> --skip-build
devecocli log --bundle-name com.dongni.pi.hostcheck --device <serial> --from 1m --tail 200
```

通过标准是日志和页面出现 `PI_HOST_DEVICE_CHECK: PASS`，覆盖真实 RDB、HUKS 持久指纹、Memory、推荐投递、反馈抑制、Outbox 和退出失效。该结果也不能替代真实 GroupUnionID 服务端联调。

## 分享结果与推荐反馈修复（2026-11-26）

- 分享分析结果使用受页面高度约束的 Scroll，长内容和操作栏可上下滚动。
- 首页「此刻推荐 → 反馈记录」可查看有用、不感兴趣和已完成的记录，并撤销误操作。核心反馈以追加方式保留；撤销不删除原始审计记录。过期、撤回或证据已删除的推荐不会因撤销而复活。
- 取快递候选来自分享识别出的取件信号，使用端侧模板生成。7 天内同一账号、领域、场景累计两次明确负反馈后，同类推荐暂停 7 天，其他场景不受影响。持久化的 Rejected 同样计数，因此升级前已有反馈继续生效；撤销的反馈不计数。
- 已投递卡片也重新通过核心资格检查，重启后仍执行冷却。刷新有效期不会使点击目标失效，但已过期投递不能续期复活或重复展示。
- 验证：21 项真实 SQLite/核心集成测试、575 项原契约检查、10 项分享/聊天/同步回归检查通过，上游核心 254 项 Node 测试通过。分享页 Scroll 已在手机布局中确认；最终新版设备交互验收受手机锁屏阻挡。

## 个人智能闭环模块（2026-12-10）

`intelligence/` 按 [PersonalIntelligenceLoopArchitecture.md](PersonalIntelligenceLoopArchitecture.md) 分为 contracts、datacore、memorycore、proactive、domains 五个内层模块，根目录保留为 HAR 网关与平台装配。模块职责、与 HAR 的契约映射和扩展方式见 [PersonalIntelligenceModuleDesign.md](PersonalIntelligenceModuleDesign.md)。

- `IntelligenceMemory.open` 需要显式提供抽取规则（Memory Core 的 `PiMemoryFormation`），网关本身不再内置"一条来源一条事实"的写死逻辑。
- `query_personal_memory` 经 Memory Service 按用途读取。健康领域的情景记忆只用于健康管理，不进入主 Agent 上下文。
- 餐食与行程保存后经 `PiDomainEventPublisher` 发布规范事件，业务记录 ID 即幂等键。运行时未打开时事件先登记到按身份分区的事件日志，下一次刷新重放。
- 既有来源的编码保持不变，升级不需要重导入。
- 主动引擎把五阶段评估的评分写入提案，供 HAR 排序使用；领域策略默认以 shadow 模式运行，只记录决策。
- 首页的"猜你喜欢"已并入"此刻推荐"：推荐卡片在上，三条建议在下；没有卡片时直接显示建议。
- 饭点的"吃了什么"提醒原来要求先有餐食记录或填过资料才出现，现在有近期的饮食相关记录也可以出现，并把它们列为依据。

新增验证命令：

```powershell
node tools/check-intelligence-layers.mjs
node --experimental-transform-types --loader ./tools/personal-intelligence-loader.mjs --test tools/test_personal_intelligence_loop.mjs
```

## 个人记忆页面（2026-12-11）

"我的"页顶部新增"个人记忆"入口，进入独立页面。页面显示记忆服务状态、按六类记忆的占比统计、等待确认的候选、目标和全部记忆。
每条记忆可以查看依据来源、允许用途和有效期，并可以选择"不再记住"（需要点两次）。未登录华为账号时页面显示原因和返回提示。

页面经 `PersonalMemoryPort` 与 `PersonalMemoryViewModel` 访问记忆，平台适配 `PersonalMemoryAdapter` 使用 Memory Service，以管理用途读取。

```powershell
node --experimental-transform-types --loader ./tools/personal-intelligence-loader.mjs --test tools/test_personal_memory_view.mjs
```
