import { readFile, stat } from 'node:fs/promises';
import { pathToFileURL } from 'node:url';
import path from 'node:path';

export function validateLocalTestReport(text) {
  const suites = new Map();
  let suite = '', awaitingResult = false, passed = 0, summary = null;
  for (const line of text.split(/\r?\n/)) {
    if (line.startsWith('class=')) {
      if (awaitingResult) throw new Error('Test result is missing');
      suite = line.slice(6).trim();
      if (!suite) throw new Error('Empty suite name');
      if (!suites.has(suite)) suites.set(suite, 0);
    } else if (line.startsWith('test=')) {
      if (!suite || awaitingResult || !line.slice(5).trim()) throw new Error('Invalid test entry');
      awaitingResult = true;
    } else if (line.startsWith('result=')) {
      if (!awaitingResult || line.slice(7).trim() !== 'Success') throw new Error('Test failed or has an invalid result');
      awaitingResult = false;
      passed++;
      suites.set(suite, suites.get(suite) + 1);
    } else if (line.startsWith('Tests run:')) {
      if (summary !== null || awaitingResult) throw new Error('Invalid summary');
      summary = /^Tests run:\s*(\d+),\s*Failure:\s*(\d+),\s*Error:\s*(\d+),\s*Pass:\s*(\d+),\s*Ignore:\s*(\d+)\s*$/.exec(line);
      if (summary === null) throw new Error('Invalid summary');
    } else if (line.trim()) {
      throw new Error('Unexpected report content');
    }
  }
  if (awaitingResult || summary === null || !suites.get('localUnitTest') || !suites.get('agentCoreContract')) {
    throw new Error('Required suites or summary are missing');
  }
  const [, total, failures, errors, reportedPass, ignored] = summary.map(Number);
  if (passed === 0 || failures !== 0 || errors !== 0 || ignored !== 0 || total !== passed || reportedPass !== passed) {
    throw new Error('Test totals do not match successful results');
  }
  return { passed, suites: suites.size };
}

async function main() {
  const reportPath = process.argv[2] ?? 'entry/.test/default/intermediates/test/coverage_data/test_result.txt';
  if (process.argv[3] !== undefined) {
    const since = Number(process.argv[3]);
    if (!Number.isFinite(since) || (await stat(reportPath)).mtimeMs < since) throw new Error('Test report is stale');
  }
  const result = validateLocalTestReport(await readFile(reportPath, 'utf8'));
  console.log(`Local tests: ${result.passed} passed in ${result.suites} suites`);
}

if (process.argv[1] && import.meta.url === pathToFileURL(path.resolve(process.argv[1])).href) {
  main().catch(error => { console.error(`Local test gate failed: ${error.message}`); process.exitCode = 1; });
}
