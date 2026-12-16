# 问题记录

这份文档记录项目里实际遇到过的问题，供以后遇到类似情况时查阅。

每条记录先说明问题是什么，再依次写清楚五件事：

1. 原因：问题是怎么产生的
2. 后果：问题造成了什么影响
3. 解决办法：具体改了什么
4. 为什么这样解决：为什么不采用别的做法
5. 效果：改完以后结果如何

记录的写法：

- 开头列出日期、涉及的文件和发现方式，方便对照代码复查。
- 尽量用大白话，专业词第一次出现时用一句话解释。
- "效果"只写实际验证过的结果，并注明验证方法。

## 问题一览

| 编号 | 日期 | 问题 | 涉及文件 | 状态 |
| --- | --- | --- | --- | --- |
| ISSUE-001 | 2026-12-16 | 工具的返回类型改了，一处包装代码没有跟着改，应用编译失败 | `PersonalMemoryAgentService.ets` | 已修复（`dev/next-phone`） |

## ISSUE-001 工具的返回类型改了，一处包装代码没有跟着改，应用编译失败

- 日期：2026-12-16
- 涉及文件：`entry/src/main/ets/agents/personal-memory/PersonalMemoryAgentService.ets`
- 相关修改：`entry/src/main/ets/utils/ChatToolRegistry.ets` 中 `ChatTool` 的 `execute`
- 发现方式：执行 `devecocli build` 构建应用

### 问题是什么

把一笔在 `main` 分支上完成的修改搬到 `dev/next-phone` 分支以后，自动化测试全部通过（契约检查 620 项），但构建应用时失败。编译器（把写好的代码翻译成手机能运行的程序的工具）报了下面的错：

```
10505001 ArkTS Compiler Error
Type 'string | ChatToolOutcome' is not assignable to type 'string'.
  Type 'ChatToolOutcome' is not assignable to type 'string'.
At File: entry/src/main/ets/agents/personal-memory/PersonalMemoryAgentService.ets:145:7
```

翻译过来是：有一处代码承诺"交出来的是一段文字"，但它实际交出来的也可能是另一种东西（一个叫 `ChatToolOutcome` 的对象），两者对不上。

### 原因

先说两个背景。

第一，这里说的"工具"是 AI 助手可以调用的一个功能，例如保存一餐。每个工具都有一个叫 `execute` 的函数，负责真正执行。每个函数都有一个"返回类型"，相当于它对外的承诺：执行完以后交出来的是什么样的数据。这笔修改扩大了 `execute` 的承诺：以前只交一段文字，现在还可以交一个 `ChatToolOutcome` 对象。这个对象里放着结果内容和一个叫 `isError` 的标记，用来明白地告诉系统"这次执行出错了"。

第二，个人记忆助手在调用工具时，给 `execute` 外面又包了一层。这一层只做一件事：在工具执行前后各检查一次用户是否仍然授权，然后把工具的结果原样交出去。问题在于，外层的承诺还停留在旧写法上，写的是"只返回一段文字"：

```ts
let executeQuery = tool.execute;
tool.execute = async (argsText: string, toolContext: ChatToolExecutionContext): Promise<string> => {
  await this.requireAuthorized(context);
  let result = await executeQuery(argsText, toolContext);
  await this.requireAuthorized(context);
  return result;
};
```

里面的工具现在可能交出 `ChatToolOutcome` 对象，外面这一层却仍然承诺只交文字。编译器发现两者不一致，就拒绝继续构建。

这个问题到构建时才被发现，是因为之前的验证只有自动化测试。本项目的测试在运行前会把代码里的类型信息去掉（`tools/run_contract_tests.mjs` 加载源码时使用了 `stripTypeScriptTypes`），所以类型对不对，测试看不到。

### 后果

- `dev/next-phone` 分支上的应用无法构建。编译任务 `CompileArkTS` 失败，这次构建生成不了安装包。
- 自动化测试全部通过，没有给出任何提示。如果只看测试结果，这个问题要到有人构建应用时才会暴露。
- 这段包装代码在 `main` 分支上是同样的写法，所以这笔修改在 `main` 上也需要修改这一处，否则同样无法构建。这一点是根据代码得出的，没有在 `main` 上实际构建验证。

### 解决办法

修改 `PersonalMemoryAgentService.ets`，让外层的承诺与里面的工具保持一致，一共改了两行：

```ts
import { ChatToolExecutionContext, ChatToolOutcome, ChatToolRegistry } from '../../utils/ChatToolRegistry';

tool.execute = async (argsText: string, toolContext: ChatToolExecutionContext): Promise<string | ChatToolOutcome> => {
```

修复已经应用在 `dev/next-phone` 分支。

### 为什么这样解决

这一层包装的职责只是检查授权、原样转交结果，它不需要关心结果的具体内容。所以让它承诺"可以交文字，也可以交 `ChatToolOutcome` 对象"，与里面的工具保持一致，是最直接的做法。改动只有两行，检查授权的逻辑没有变化。

当时还考虑过另外两种做法，都没有采用：

- 在包装里把结果强行转成文字。这样也能通过编译，但会丢掉工具特意标出的"出错了"标记，正好抵消这笔修改想要达到的效果。
- 撤回这笔修改，不让工具返回 `ChatToolOutcome` 对象。这样等于放弃"工具可以明确报告出错"这个功能。

### 效果

- 重新执行 `devecocli build`，构建成功，生成了签名安装包 `entry/build/default/outputs/default/entry-default-signed.hap`。
- 修复后重新运行自动化测试：契约检查 620 项全部通过；个人智能和个人记忆的三个测试文件 `test_personal_intelligence.mjs`、`test_personal_intelligence_loop.mjs`、`test_personal_memory_view.mjs` 也全部通过（分别为 21 项、18 项、6 项）。
- 这笔修改的功能得以保留：工具明确报告出错时，系统会如实记为失败。

### 经验

- 自动化测试通过，不代表应用能构建。本项目的测试会去掉类型信息，查不出类型错误。修改了一个函数的返回类型以后，尤其是很多地方都在使用的函数，要执行一次 `devecocli build`。
- 改了一个被多处使用的函数以后，出错的往往不是这次改过的文件，而是调用它的其他文件。`devecocli check arkts` 只检查交给它的 `.ets` 文件，并且不检查 `.ts` 文件，所以不能只检查这次改动过的文件。这次事先对改动过的 8 个 `.ets` 文件做过检查，没有报错，问题是在完整构建时才发现的。
