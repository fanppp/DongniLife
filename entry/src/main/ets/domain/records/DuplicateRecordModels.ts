export interface DuplicateRecordPreview {
  id: string;
  title: string;
  detail: string;
  recordedAt: string;
  imagePaths: string[];
  reason: string;
}

export interface DuplicateRecordRequest {
  title: string;
  matches: DuplicateRecordPreview[];
  draftSummary?: string;
}

export interface DuplicateRecordCancellation {
  readonly isCancelled: boolean;
  onCancel(listener: () => void): () => void;
}
