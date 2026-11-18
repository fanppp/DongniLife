# -*- coding: utf-8 -*-
# HomePage：移除 GUI 任务执行按钮链路（推荐/建议卡片保留，Memory 驱动展示不变）
import io, re
P = r"D:\000agent\DongniLife\entry\src\main\ets\pages\home\HomePage.ets"
t = io.open(P, encoding="utf-8").read()

def rep(old, new, tag=""):
    global t
    if old not in t: raise SystemExit("NOT FOUND ["+tag+"]: "+old[:80])
    t = t.replace(old, new, 1)

# imports
rep("""import {
  HomeTaskSuggestion,
  HomeTaskSuggestionEvidence,
  homeTaskSuggestionCategoryLabel,
  buildHomeTaskExecutionRequest,
  buildQwenTaskHandoff,
  homeTaskShortDraft,
  homeTaskExecutionDescription,
  HOME_TASK_DESCRIPTION_LIMIT
} from './HomeTaskSuggestion';
import { HomeTaskExecutionSheet } from '../../components/HomeTaskExecutionSheet';
""", """import {
  HomeTaskSuggestion,
  HomeTaskSuggestionEvidence,
  homeTaskSuggestionCategoryLabel
} from './HomeTaskSuggestion';
""", "imports")

# callbacks + state
rep("""  onExecuteAgentTask: (taskDescription: string, keepTargetAppAfterFinish: boolean) => Promise<void> =
""", "", "cb-exec")
# 找到 onExecuteAgentTask 的第二行
i = t.find("    async (taskDescription: string, keepTargetAppAfterFinish: boolean): Promise<void> => {};\n")
if i >= 0:
    t = t[:i] + t[i+len("    async (taskDescription: string, keepTargetAppAfterFinish: boolean): Promise<void> => {};\n"):]
rep("""  @State agentTaskDraft: string = '';
  @State agentTaskSubmitting: boolean = false;
  @State agentTaskSubmittingAction: string = '';
  @State private executionSheetOpen: boolean = false;
  @State private executionCandidate: HomeTaskSuggestion = { id: '', title: '', task: '', reason: '', category: 'life', evidence: [] };
""", "", "state")

# openRecommendationDetail 里的 draft 行
rep("    this.agentTaskDraft = homeTaskShortDraft(item.agentTask, item.title);\n", "", "draft-assign")

# 方法删除
def cut_method(start_sig, end_anchor):
    global t
    i = t.find(start_sig)
    if i < 0: raise SystemExit("METHOD NOT FOUND: " + start_sig[:60])
    j = t.find(end_anchor, i)
    if j < 0: raise SystemExit("END NOT FOUND after: " + start_sig[:60])
    t = t[:i] + t[j:]

cut_method("  private buildQwenCollaborationTask(task: string): string {",
           "  @Builder RecommendationFilterButton(label: string, showAll: boolean) {")
cut_method("  private executeTaskSuggestion(item: HomeTaskSuggestion): void {",
           "  private openTaskSuggestionDetail(item: HomeTaskSuggestion): void {")

# 任务建议卡片：执行按钮 -> 去掉（保留分类标签行）
rep("""      Row() {
        Text(homeTaskSuggestionCategoryLabel(item.category))
          .fontSize(10)
          .fontWeight(FontWeight.Medium)
          .fontColor(AppTheme.text(this.taskSuggestionAccent(item.category)))
          .layoutWeight(1)
          .maxLines(1)
        Button(this.agentTaskButtonLabel('guess-' + item.id, '执行'))
          .width(58)
          .height(24)
          .padding(0)
          .fontSize(11)
          .fontWeight(FontWeight.Medium)
          .fontColor(AppTheme.text(this.agentTaskSubmitting ? '#A4A8B3' : this.taskSuggestionAccent(item.category)))
          .backgroundColor(AppTheme.background(this.agentTaskSubmitting ? '#F1F2F5' : this.taskSuggestionTint(item.category)))
          .borderRadius(12)
          .enabled(!this.agentTaskSubmitting)
          .onClick(() => {
            this.executeTaskSuggestion(item);
          })
      }
      .width('100%')
      .margin({ top: 12 })""", """      Row() {
        Text(homeTaskSuggestionCategoryLabel(item.category))
          .fontSize(10)
          .fontWeight(FontWeight.Medium)
          .fontColor(AppTheme.text(this.taskSuggestionAccent(item.category)))
          .layoutWeight(1)
          .maxLines(1)
      }
      .width('100%')
      .margin({ top: 12 })""", "card-btn")

# 任务建议详情：底部“执行这个任务”按钮列
rep("""      Column() {
        Button(this.agentTaskButtonLabel('guess-' + item.id, '执行这个任务'))
          .width('100%')
          .height(48)
          .fontSize(15)
          .fontWeight(FontWeight.Bold)
          .fontColor(AppTheme.text(Color.White))
          .backgroundColor(AppTheme.filledBackground(this.agentTaskSubmitting ? '#B6BDD0' : this.taskSuggestionAccent(item.category)))
          .borderRadius(16)
          .enabled(!this.agentTaskSubmitting)
          .onClick(() => {
            this.executeTaskSuggestion(item);
          })
      }
      .width('100%')
      .padding({ left: 18, right: 18, top: 10, bottom: 16 })
      .backgroundColor(AppTheme.background(Color.White))
      .shadow({ radius: 14, color: AppTheme.shadow('#12000000'), offsetX: 0, offsetY: -5 })
""", "", "detail-btn")

# 推荐详情 overlay：执行任务块
i = t.find("        if (item.agentTask.length > 0) {")
assert i > 0
j = t.find("""          .alignItems(HorizontalAlign.Start)
          .width('100%')
          .margin({ top: 18 })
        }
""", i)
assert j > 0
t = t[:i] + t[j + len("""          .alignItems(HorizontalAlign.Start)
          .width('100%')
          .margin({ top: 18 })
        }
"""):]

# bindSheet
rep("""    .backgroundColor(AppTheme.background(Color.White))
    .bindSheet($$this.executionSheetOpen, this.TaskExecutionSheetContent(), {
      height: SheetSize.FIT_CONTENT,
      title: { title: '选择执行方式' },
      backgroundColor: AppTheme.background('#FFFFFF'),
      showClose: true
    })
  }
}""", """    .backgroundColor(AppTheme.background(Color.White))
  }
}""", "bindSheet")

io.open(P,"w",encoding="utf-8",newline="\n").write(t)
left = [l for l in t.split("\n") if re.search(r"agentTask|executionSheet|executionCandidate|submitAgentTask|HomeTaskExecutionSheet", l)]
print("HomePage cleaned. 残留:", len(left))
for l in left: print("  ", l.strip()[:90])
