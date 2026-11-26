import test from 'node:test';
import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';

const panel = new URL('../entry/src/main/ets/components/health/HealthMealPanel.ets', import.meta.url);

test('meal panel uses the same local daily summary for displayed information and advice', async () => {
  const source = await readFile(panel, 'utf8');
  assert.match(source, /summarizeMeals\(this\.records, /);
  assert.match(source, /@Watch\('updateToday'\) records/);
  assert.match(source, /mealAdvice\(this\.today\.summary\)/);
  for (const metric of ['Calories', 'Protein', 'Fat', 'Carbs']) {
    assert.ok(source.includes(`summary.missing${metric}`));
  }
  assert.match(source, /summary\.estimated/);
});

test('meal edit keeps its draft unless save resolves and deletes only through confirmation', async () => {
  const source = await readFile(panel, 'utf8');
  assert.match(source, /await this\.onSave\([\s\S]*?this\.editing = false[\s\S]*?catch[\s\S]*?this\.errorText =/);
  assert.match(source, /showAlertDialog\([\s\S]*?primaryButton:[\s\S]*?secondaryButton:[\s\S]*?this\.deleteMeal\(/);
  assert.match(source, /await this\.onDelete\([\s\S]*?this\.sheetVisible = false/);
});
