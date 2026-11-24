export interface QueryOptions {
  keywords: string[];
  keywordOperator?: string;
  includeTodoDeadlineInTimeRange?: boolean;
  domains: string[];
  entities: string[];
  date: string;
  month: string;
  startDate: string;
  endDate: string;
  workflowSceneIds: number[];
  limit: number;
}

export interface CollectionRowViewModel {
  id: string; title: string; source: string; time: string; meta: string; status: string; domain: string;
}
export interface CollectionImageViewModel { ref: string; uri: string; available: boolean; label: string; }
export interface CollectionGalleryDetailViewModel {
  id: string; uri: string; title: string; category: string; summary: string; details: string[]; tags: string[];
  ocrText: string; date: string; captureTime: string; captureDevice: string; captureLocation: string;
  address: string; poiName: string; mapUrl: string;
}
export interface CollectionEventViewModel {
  id: string; summary: string; fullText: string; normalizedFact: string; source: string; time: string;
  firstSeenTime: string; lastSeenTime: string; meta: string; status: string; domain: string;
  imageRefs: CollectionImageViewModel[]; galleryDetails: CollectionGalleryDetailViewModel[]; thumbnailUri: string;
}
export interface CollectionGroupViewModel {
  id: string; title: string; source: string; time: string; meta: string; status: string; domain: string;
  eventCount: number; thumbnailUri: string; events: CollectionEventViewModel[];
}
export interface CollectionInsightViewModel { color: string; name: string; value: string; widthValue: string; }
export interface CollectionViewModel {
  title: string; countLabel: string; lastUpdatedLabel: string; groups: CollectionGroupViewModel[];
  rows: CollectionRowViewModel[]; insights: CollectionInsightViewModel[]; insightSummary: string; empty: boolean;
}
