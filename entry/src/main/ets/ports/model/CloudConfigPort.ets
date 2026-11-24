import { CloudModelConfig } from './CloudModelConfig';
import { DataManagerModelConfig } from '../../domain/data/SyncTypes';

export interface CloudConfigPort {
  read(): CloudModelConfig;
  syncModel(): DataManagerModelConfig;
  plannerReady(): boolean;
  chatReady(): boolean;
}
