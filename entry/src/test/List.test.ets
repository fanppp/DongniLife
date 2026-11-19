import localUnitTest from './LocalUnit.test';
import agentCoreContractTest from './AgentCoreContract.test';

export default function testsuite() {
  localUnitTest();
  agentCoreContractTest();
}
