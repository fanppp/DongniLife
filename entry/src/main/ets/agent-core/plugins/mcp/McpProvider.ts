import { AgentScope } from '../../runtime/AgentScope';
import { RuntimeTool } from '../../runtime/AgentRuntimeTypes';

export interface McpServerDescriptor {
  id: string;
  version: string;
  capabilities: string[];
}

export interface McpProvider {
  readonly descriptor: McpServerDescriptor;
  listTools(scope: AgentScope): Promise<RuntimeTool[]>;
  dispose?(scope: AgentScope): Promise<void>;
}

/** Built-in provider for deterministic/local tools; useful when no remote MCP server is configured. */
export class StaticMcpProvider implements McpProvider {
  readonly descriptor: McpServerDescriptor;
  private tools: RuntimeTool[];

  constructor(descriptor: McpServerDescriptor, tools: RuntimeTool[]) {
    if (descriptor.id.trim().length === 0 || descriptor.version.trim().length === 0) {
      throw new Error('MCP provider id and version are required.');
    }
    this.descriptor = { id: descriptor.id, version: descriptor.version,
      capabilities: descriptor.capabilities.slice() };
    this.tools = tools.slice();
  }

  async listTools(_scope: AgentScope): Promise<RuntimeTool[]> { return this.tools.slice(); }
}

export class McpToolCatalog {
  private providers: McpProvider[];

  constructor(providers: McpProvider[]) {
    this.providers = providers.slice();
  }

  async listTools(scope: AgentScope): Promise<RuntimeTool[]> {
    let tools: RuntimeTool[] = [];
    let owners: Map<string, string> = new Map<string, string>();
    let providerIds: Map<string, boolean> = new Map<string, boolean>();
    for (let i = 0; i < this.providers.length; i++) {
      let provider = this.providers[i];
      if (provider.descriptor.id.trim().length === 0 || provider.descriptor.version.trim().length === 0) {
        throw new Error('MCP provider id and version are required.');
      }
      if (providerIds.has(provider.descriptor.id)) {
        throw new Error('Duplicate MCP provider id ' + provider.descriptor.id + '.');
      }
      providerIds.set(provider.descriptor.id, true);
      let providerTools = await provider.listTools(scope);
      for (let j = 0; j < providerTools.length; j++) {
        let tool = providerTools[j];
        let name = tool.definition.name;
        if (name.trim().length === 0) {
          throw new Error('MCP provider ' + provider.descriptor.id + ' returned a tool without a name.');
        }
        let owner = owners.get(name);
        if (owner !== undefined) {
          throw new Error('Duplicate MCP tool name ' + name + ' from providers ' + owner + ' and ' +
            provider.descriptor.id + '.');
        }
        owners.set(name, provider.descriptor.id);
        tools.push(tool);
      }
    }
    return tools;
  }

  async dispose(scope: AgentScope): Promise<void> {
    for (let i = this.providers.length - 1; i >= 0; i--) {
      if (this.providers[i].dispose !== undefined) {
        await this.providers[i].dispose!(scope);
      }
    }
  }
}
