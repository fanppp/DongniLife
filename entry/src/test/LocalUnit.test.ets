import { describe, beforeAll, beforeEach, afterEach, afterAll, it, expect } from '@ohos/hypium';
import { agentRouteTargetForDomain } from '../main/ets/services/agent/AgentRouteIntent';
import { DataSyncOperationCoordinator } from '../main/ets/services/data/DataSyncOperationCoordinator';

export default function localUnitTest() {
  describe('localUnitTest', () => {
    // Defines a test suite. Two parameters are supported: test suite name and test suite function.
    beforeAll(() => {
      // Presets an action, which is performed only once before all test cases of the test suite start.
      // This API supports only one parameter: preset action function.
    });
    beforeEach(() => {
      // Presets an action, which is performed before each unit test case starts.
      // The number of execution times is the same as the number of test cases defined by **it**.
      // This API supports only one parameter: preset action function.
    });
    afterEach(() => {
      // Presets a clear action, which is performed after each unit test case ends.
      // The number of execution times is the same as the number of test cases defined by **it**.
      // This API supports only one parameter: clear action function.
    });
    afterAll(() => {
      // Presets a clear action, which is performed after all test cases of the test suite end.
      // This API supports only one parameter: clear action function.
    });
    it('assertContain', 0, () => {
      // Defines a test case. This API supports three parameters: test case name, filter parameter, and test case function.
      let a = 'abc';
      let b = 'b';
      // Defines a variety of assertion methods, which are used to declare expected boolean conditions.
      expect(a).assertContain(b);
      expect(a).assertEqual(a);
    });

    it('agentRouteTargetForDomain strips marker and maps domains', 0, () => {
      expect(agentRouteTargetForDomain('行程#123')).assertEqual('travel');
      expect(agentRouteTargetForDomain('health#456')).assertEqual('health');
      expect(agentRouteTargetForDomain('custom#789')).assertEqual('custom');
    });

    it('data sync coordinator gates concurrent operations', 0, () => {
      let coordinator = new DataSyncOperationCoordinator();
      let first = coordinator.begin();
      expect(first === 1).assertEqual(true);
      expect(coordinator.begin() === null).assertEqual(true);
      coordinator.end();
      let second = coordinator.begin();
      expect(second === 2).assertEqual(true);
    });
  });
}
