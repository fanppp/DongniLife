// 默认领域注册表：新增领域 = 新增一个 PiDomainAdapter 实现 + 在这里注册一次。

import { PiDomainRegistry } from './PiDomainAdapter';
import { PiTravelDomain } from './travel/PiTravelDomain';
import { PiHealthDomain } from './health/PiHealthDomain';

export function piCreateDomainRegistry(): PiDomainRegistry {
  const registry = new PiDomainRegistry();
  registry.register(new PiTravelDomain());
  registry.register(new PiHealthDomain());
  return registry;
}
