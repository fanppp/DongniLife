import { QueryOptions } from './CollectionModels';
import { memorySceneConfigs, normalizeMemorySceneId, WorkflowSceneConfig } from '../../utils/WorkflowSceneConfig';

export interface CollectionTabSpec {
  tabIndex: number;
  tabId: string;
  title: string;
  query: QueryOptions;
}

export function collectionTabSpecs(): CollectionTabSpec[] {
  return memorySceneConfigs().map((scene: WorkflowSceneConfig): CollectionTabSpec => ({
    tabIndex: scene.sceneId, tabId: scene.tabId, title: scene.label + '记录',
    query: { keywords: [], domains: [], entities: [], date: '', month: '', startDate: '', endDate: '',
      workflowSceneIds: [scene.sceneId], limit: 0 }
  }));
}

export function collectionTabSpecByIndex(index: number): CollectionTabSpec {
  let specs = collectionTabSpecs();
  let normalizedIndex = normalizeMemorySceneId(index);
  for (let spec of specs) {
    if (spec.tabIndex === normalizedIndex) return spec;
  }
  return specs[0];
}
