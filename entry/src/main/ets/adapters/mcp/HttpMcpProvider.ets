import { http } from '@kit.NetworkKit';
import { JSON as ArkJSON } from '@kit.ArkTS';
import { AppRequests } from '../../../utils/AppRequests';
import { AgentScope } from '../../agent-core/runtime/AgentScope';
import { CancellationToken } from '../../agent-core/runtime/CancellationToken';
import { RuntimeTool, RuntimeToolResult } from '../../agent-core/runtime/AgentRuntimeTypes';
import { McpProvider, McpServerDescriptor } from '../../agent-core/plugins/mcp/McpProvider';

export interface HttpMcpProviderConfig {
  endpoint: string;
  apiKey: string;
  id: string;
  version: string;
  protocolVersion?: string;
}

interface McpJsonRpcResponse {
  result?: Object;
  error?: Object;
}

interface McpToolPayload {
  name: string;
  description?: string;
  inputSchema?: Object;
}

export class HttpMcpProvider implements McpProvider {
  readonly descriptor: McpServerDescriptor;
  private endpoint: string;
  private apiKey: string;
  private protocolVersion: string;
  private sessionId: string = '';
  private nextId: number = 1;

  constructor(config: HttpMcpProviderConfig) {
    if (config.endpoint.trim().length === 0 || config.id.trim().length === 0 || config.version.trim().length === 0) {
      throw new Error('MCP endpoint, id and version are required.');
    }
    this.endpoint = config.endpoint.trim();
    this.apiKey = config.apiKey.trim();
    this.protocolVersion = config.protocolVersion === undefined ? '2025-03-26' : config.protocolVersion;
    this.descriptor = { id: config.id, version: config.version, capabilities: ['tools'] };
  }

  async listTools(scope: AgentScope): Promise<RuntimeTool[]> {
    await this.initialize(scope);
    let response = await this.request('tools/list', {}, scope);
    let result = response.result as Record<string, Object>;
    let rawTools = result['tools'] as McpToolPayload[];
    if (rawTools === undefined) throw new Error('MCP tools/list returned no tools array.');
    return rawTools.map((tool: McpToolPayload): RuntimeTool => this.toRuntimeTool(tool, scope));
  }

  async dispose(_scope: AgentScope): Promise<void> { this.sessionId = ''; }

  private toRuntimeTool(tool: McpToolPayload, scope: AgentScope): RuntimeTool {
    if (tool.name === undefined || tool.name.trim().length === 0) throw new Error('MCP tool name is required.');
    return {
      definition: { name: tool.name, description: tool.description === undefined ? '' : tool.description,
        parameters: tool.inputSchema === undefined ? {} : tool.inputSchema },
      execute: async (_callId: string, argumentsText: string, token: CancellationToken): Promise<RuntimeToolResult> => {
        token.throwIfCancelled();
        let argumentsObject: Object = {};
        if (argumentsText.trim().length > 0) argumentsObject = JSON.parse(argumentsText) as Object;
        let response = await this.request('tools/call', { name: tool.name, arguments: argumentsObject }, scope);
        token.throwIfCancelled();
        let result = response.result as Record<string, Object>;
        let content = result['content'] === undefined ? JSON.stringify(result) : JSON.stringify(result['content']);
        let isError = result['isError'] === true;
        return { content: content, success: !isError, terminal: false };
      }
    };
  }

  private async initialize(scope: AgentScope): Promise<void> {
    if (this.sessionId.length > 0) return;
    let response = await this.request('initialize', {
      protocolVersion: this.protocolVersion,
      capabilities: {},
      clientInfo: { name: 'DongniLife', version: '1.0.0' }
    }, scope);
    let result = response.result as Record<string, Object>;
    let negotiated = result['protocolVersion'] as string;
    if (negotiated !== undefined && negotiated.length > 0) this.protocolVersion = negotiated;
    await this.request('notifications/initialized', {}, scope);
  }

  private async request(method: string, params: Object, _scope: AgentScope): Promise<McpJsonRpcResponse> {
    let requestId = this.nextId++;
    let body = { jsonrpc: '2.0', id: requestId, method: method, params: params };
    let headers: Record<string, string> = { 'Content-Type': 'application/json', 'Accept': 'application/json, text/event-stream',
      'MCP-Protocol-Version': this.protocolVersion };
    if (this.apiKey.length > 0) headers['Authorization'] = 'Bearer ' + this.apiKey;
    if (this.sessionId.length > 0) headers['Mcp-Session-Id'] = this.sessionId;
    let requestOptions: http.HttpRequestOptions = { method: http.RequestMethod.POST, header: headers,
      extraData: ArkJSON.stringify(body), connectTimeout: 10000, readTimeout: 120000, expectDataType: http.HttpDataType.STRING };
    let request = AppRequests.createHttp();
    let response = await request.request(this.endpoint, requestOptions);
    request.destroy();
    let session = response.header['mcp-session-id'] as string;
    if (session !== undefined && session.length > 0) this.sessionId = session;
    if (response.responseCode < 200 || response.responseCode >= 300) throw new Error('MCP HTTP ' + response.responseCode.toString());
    let parsed = JSON.parse(response.result as string) as McpJsonRpcResponse;
    if (parsed.error !== undefined) throw new Error('MCP ' + method + ' failed: ' + JSON.stringify(parsed.error));
    return parsed;
  }
}
