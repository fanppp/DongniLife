import { test } from 'node:test';
import assert from 'node:assert/strict';
import { validateLocalTestReport } from './check_local_test_results.mjs';

const valid = 'class=localUnitTest\ntest=one\nresult=Success\nclass=agentCoreContract\ntest=two\nresult=Success\n' +
  'Tests run: 2, Failure: 0, Error: 0, Pass: 2, Ignore: 0\n';

test('accepts both suites with consistent passing results', () => {
  assert.equal(validateLocalTestReport(valid).passed, 2);
});

test('rejects failed, missing, ignored, or inconsistent reports', () => {
  for (const report of [valid.replace('result=Success', 'result=Failure'),
    valid.replace('class=agentCoreContract', 'class=other'),
    valid.replace('Ignore: 0', 'Ignore: 1'), valid.replace('Tests run: 2', 'Tests run: 3'),
    valid.replace('result=Success\n', ''),
    'class=localUnitTest\nclass=agentCoreContract\ntest=two\nresult=Success\nTests run: 1, Failure: 0, Error: 0, Pass: 1, Ignore: 0\n', '']) {
    assert.throws(() => validateLocalTestReport(report));
  }
});
