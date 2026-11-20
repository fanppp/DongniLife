import { DataManagerFacade } from '../../datamanager/DataManagerFacade';
import { QueryOptions, QueryResult } from '../../datamanager/DataManagerTypes';
import { createQueryEventsTool } from '../../datamanager/DataManagerQueryEventsTool';
import { ChatToolRegistry } from '../../utils/ChatToolRegistry';

export class MainDataManagerService {
  private facade: DataManagerFacade | null = null;

  initialize(filesDir: string, registry: ChatToolRegistry): DataManagerFacade | null {
    if (filesDir.length === 0) return null;
    this.facade = new DataManagerFacade(filesDir);
    this.facade.ensureReady();
    registry.registerTool(createQueryEventsTool(
      (): boolean => this.facade !== null && this.facade.hasBuiltIndexes(),
      (options: QueryOptions): QueryResult => {
        if (this.facade === null) throw new Error('DataManager is not initialized.');
        return this.facade.queryIndexedEvents(options);
      }
    ));
    return this.facade;
  }

  current(): DataManagerFacade | null { return this.facade; }
}
