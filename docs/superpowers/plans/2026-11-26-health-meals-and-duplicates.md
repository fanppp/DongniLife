# Structured Meals and Duplicate Confirmation Implementation Plan

> **For agentic workers:** Use superpowers:subagent-driven-development to implement the scoped tasks below. The user approved execution and emulator testing on 2026-11-26.

**Goal:** Editable meal history with attachments, honest daily nutrition totals/advice, and user-confirmed duplicate handling for meals and express records.

**Architecture:** Pure meal and duplicate policies plus an atomic repository sit below platform file/attachment adapters. Health chat tools, share actions and the health detail panel call one service. A common confirmation broker presents duplicate candidates independently of model arguments.

**Tech Stack:** ArkTS/ArkUI, existing sandbox storage, Node behavioral tests, devecocli builds and emulator UI tests.

**Spec:** `docs/superpowers/specs/2026-11-26-health-meals-and-duplicate-confirmation-design.md`

## Global Constraints

- Five categories: breakfast/lunch/dinner/late/snack, shown as 早餐/午餐/晚餐/夜宵/闲时.
- Unknown nutrition stays undefined, never silently zero. Estimate labels required.
- Daily totals use local eatenAt. Keep createdAt and updatedAt independently.
- Continued duplicate save requires actual UI confirmation scoped to the draft and matching snapshot; cancellation never saves.
- Image attachments are owned independently of chat history; model-provided file paths are never trusted.
- Work on the existing feature branch and workspace; preserve prior user changes. No push or merge.

## Shared interfaces

`domain/health/MealModels.ts` owns:

```ts
export interface MealFood { name: string; portion: string; calories?: number; protein?: number; fat?: number; carbs?: number; nutritionSource: string; }
export interface MealAttachment { path: string; hash: string; }
export interface MealDraft { category: string; eatenAt: string; foods: MealFood[]; attachments: MealAttachment[]; source: string; sourceKey: string; notes?: string; }
export interface MealRecord extends MealDraft { id: string; createdAt: string; updatedAt: string; }
export interface MealDaySummary { date: string; mealCount: number; calories: number; protein: number; fat: number; carbs: number; missingCalories: number; missingProtein: number; missingFat: number; missingCarbs: number; estimated: boolean; }
```

Domain functions: `mealCategoryLabel(category)`, `summarizeMeals(records,date)`, `mealAdvice(summary)`, `copyMeal(record)`.

`domain/records/DuplicateRecordModels.ts` owns `DuplicateRecordPreview { id:string; title:string; detail:string; recordedAt:string; imagePaths:string[]; reason:string; }`, `DuplicateRecordRequest { title:string; matches:DuplicateRecordPreview[]; }`.

`services/records/DuplicateRecordConfirmation.ts`: singleton `duplicateRecordConfirmation` with `request(request, cancellation?) => Promise<boolean>`, `subscribe(handler)=>unsubscribe`, `cancelAll()=>void`. Its UI host is `components/DuplicateRecordHost.ets`, instantiated by the root and share result page.

`components/health/HealthMealPanel.ets` accepts `records:MealRecord[]`, `onSave:(id:string,draft:MealDraft,imageUris:string[])=>Promise<void>`, `onDelete:(id:string)=>Promise<void>`, `onPickImages:()=>Promise<string[]>`. It owns detail/edit selection, not persistence. Parent reloads records after a successful command.

## Task 1: Meal domain, atomic repository and migration

- [x] Write behavioral tests in `tools/test_meal_records.mjs` for validation, partial totals, local date, edit/delete, duplicate matches, retry, cancellation, recheck races, migration idempotency.
- [x] Implement pure models/policies and `services/health/MealRecordStore.ts` with injected persistence, clock and ID generation. Serial writes re-read current state; commit only after confirm and matching snapshot revalidation. Keep idempotent source keys and deleted migration tombstones.
- [x] Run Node tests, inspect real behavior, report exact exports to root.

## Task 2: Health detail UI

- [x] Read ArkUI API/rule references before writing components.
- [x] Create the panel using the shared interfaces: today totals/advice, history cards, read detail and editable five-category/food rows/time/attachments.
- [x] Preserve drafts on failed save, confirm delete, allow image preview/add/remove, accessible stable keys.
- [x] Add focused behavior/structural checks and report integration props. No AgentsPage or root composition edits.

## Task 3: Duplicate confirmation and express service

- [x] Write pure broker/policy tests covering cancel/continue/cancellation, missing fields, different codes, old records and operation idempotency.
- [x] Implement broker and shared scrollable popup host showing old record details/images; cancel pending requests on disappearance and logout.
- [x] Implement express duplicate matching/service using persistent history and real UI confirmation, preserving current signals; do not modify ShareIntentRouter, ShareMemoryWriter or Index (root owns integration).
- [x] Report exact interfaces and test output to root.

## Task 4: Platform service and all entry points

- [x] Create meal platform service over the atomic store and private durable image copies; migrate explicit old meal entries only, add source ownership checks.
- [x] Add save/query/statistics health tools, update health prompt and factory registration, propagate real user image paths and cancellation through RuntimeToolContext.
- [x] Wire AgentsPage via workspace/view model/page actions; health hides audit records and renders HealthMealPanel.
- [x] Route food shares and express shares/todos through shared services; attach original image and source operation key. Never claim save on cancel.
- [x] Read structured meals in recommendation dependencies; distinguish today's actual meals from older records and refresh after mutations.

## Task 5: Review, build and emulator verification

- [x] Run meal/duplicate tests, existing contract/core/regression suites and architecture checks.
- [x] Build signed HAP using hidden Start-Process devecocli wrapper; resolve all new compile errors.
- [x] Create/start the 2GB DongniHealthCheck emulator with devecocli, install/run and verify history/detail/edit/delete, nutrition updates, independent attachment persistence and both duplicate choices.
- [x] Review final diff against spec, fix findings and record actual validation/limitations.
- [x] Commit implementation after final verification.
