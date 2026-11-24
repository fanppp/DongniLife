import { CollectionInsightViewModel, CollectionViewModel } from './CollectionModels';
import { collectionTabSpecByIndex, collectionTabSpecs } from './CollectionTabSpec';

export function defaultCollectionInsights(): CollectionInsightViewModel[] {
  let eat: CollectionInsightViewModel = { color: '#8066FF', name: '吃', value: '0%', widthValue: '0%' };
  let travel: CollectionInsightViewModel = { color: '#5B8DFF', name: '行', value: '0%', widthValue: '0%' };
  let live: CollectionInsightViewModel = { color: '#FFB14B', name: '住', value: '0%', widthValue: '0%' };
  let work: CollectionInsightViewModel = { color: '#42C995', name: '办公', value: '0%', widthValue: '0%' };
  return [eat, travel, live, work];
}

export function createEmptyCollectionViewModels(): CollectionViewModel[] {
  return collectionTabSpecs().map((spec): CollectionViewModel => ({
    title: spec.title || '采集记录', countLabel: '0 条', lastUpdatedLabel: '暂无同步', groups: [], rows: [],
    insights: defaultCollectionInsights(), insightSummary: '同步后，这里会展示采集数据和聊天中提取的相关信息。', empty: true
  }));
}

export function collectionViewModelByTabIndex(viewModels: CollectionViewModel[], tabIndex: number): CollectionViewModel {
  let specs = collectionTabSpecs();
  let targetSpec = collectionTabSpecByIndex(tabIndex);
  let targetIndex = 0;
  for (let index = 0; index < specs.length; index++) {
    if (specs[index].tabIndex === targetSpec.tabIndex) { targetIndex = index; break; }
  }
  if (targetIndex < viewModels.length) return viewModels[targetIndex];
  let emptyViews = createEmptyCollectionViewModels();
  return targetIndex < emptyViews.length ? emptyViews[targetIndex] : emptyViews[0];
}
