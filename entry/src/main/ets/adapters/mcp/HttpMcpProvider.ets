import { http } from '@kit.NetworkKit';
import { JSON as ArkJSON } from '@kit.ArkTS';
import { AppRequests } from '../../utils/AppRequests';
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

interface McpToolDefinitionPayload { name: string; description: string; parameters: Object; }
interface McpCallParams { name: string; arguments: Object; }
interface McpClientInfo { name: string; version: string; }
interface McpInitializeParams { protocolVersion: string; capabilities: Object; clientInfo: McpClientInfo; }
interface McpRpcRequest { jsonrpc: string; id: number; method: string; params: Object; }
interface McpEmptyParams {}

export function parseMcpResponse(raw: string): McpJsonRpcResponse {
  let trimmed = raw.trim();
  if (trimmed.startsWith('data:') || trimmed.startsWith('event:') || trimmed.startsWith('id:') ||
    trimmed.startsWith('retry:') || trimmed.startsWith(':')) {
    let lines = trimmed.split('\n');
    for (let i = lines.length - 1; i >= 0; i--) {
      let line = lines[i].trim();
      if (line.startsWith('data:')) {
        let data = line.substring('data:'.length).trim();
        if (data.length > 0 && data !== '[DONE]') return JSON.parse(data) as McpJsonRpcResponse;
      }
    }
    throw new Error('MCP SSE response contained no data frame.');
  }
  return JSON.parse(trimmed) as McpJsonRpcResponse;
}

export class HttpMcpProvider implements McpProvider {
  readonly descriptor: McpServerDescriptor;
  private endpoint: string;
  private apiKey: string;
  private protocolVersion: string;
  private sessionId: string = '';
  private nextId: number = 1;

  constructor(config: HttpMcpProviderConfig) {
    let endpoint = config.endpoint.trim();
    if (endpoint.length === 0 || config.id.trim().length === 0 || config.version.trim().length === 0) {
      throw new Error('MCP endpoint, id and version are required.');
    }
    if (!endpoint.startsWith('http://') && !endpoint.startsWith('https://')) {
      throw new Error('MCP endpoint must use http:// or https://.');
    }
    this.endpoint = endpoint;
    this.apiKey = config.apiKey.trim();
    this.protocolVersion = config.protocolVersion === undefined ? '2025-03-26' : config.protocolVersion;
    this.descriptor = { id: config.id, version: config.version, capabilities: ['tools'] };
  }

  async listTools(scope: AgentScope): Promise<RuntimeTool[]> {
    await this.initialize(scope);
    let response = await this.request('tools/list', {} as McpEmptyParams, scope);
    let result = response.result as Record<string, Object>;
    let rawTools = result['tools'] as McpToolPayload[];
    if (rawTools === undefined) throw new Error('MCP tools/list returned no tools array.');
    return rawTools.map((tool: McpToolPayload): RuntimeTool => this.toRuntimeTool(tool, scope));
  }

  async dispose(_scope: AgentScope): Promise<void> { this.sessionId = ''; }

  private toRuntimeTool(tool: McpToolPayload, scope: AgentScope): RuntimeTool {
    if (tool.name === undefined || tool.name.trim().length === 0) throw new Error('MCP tool name is required.');
    let definition: McpToolDefinitionPayload = { name: tool.name,
      description: tool.description === undefined ? '' : tool.description,
      parameters: tool.inputSchema === undefined ? {} as McpEmptyParams : tool.inputSchema };
    return {
      definition: definition,
      execute: async (_callId: string, argumentsText: string, token: CancellationToken): Promise<RuntimeToolResult> => {
        token.throwIfCancelled();
        let argumentsObject: Object = {} as McpEmptyParams;
        if (argumentsText.trim().length > 0) argumentsObject = JSON.parse(argumentsText) as Object;
        let callParams: McpCallParams = { name: tool.name, arguments: argumentsObject };
        let response = await this.request('tools/call', callParams, scope);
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
    let initParams: McpInitializeParams = {
      protocolVersion: this.protocolVersion,
      capabilities: {} as McpEmptyParams,
      clientInfo: { name: 'DongniLife', version: '1.0.0' }
    };
    let response = await this.request('initialize', initParams, scope);
    let result = response.result as Record<string, Object>;
    let negotiated = result['protocolVersion'] as string;
    if (negotiated !== undefined && negotiated.length > 0) this.protocolVersion = negotiated;
    await this.request('notifications/initialized', {} as McpEmptyParams, scope);
  }

  private async request(method: string, params: Object, _scope: AgentScope): Promise<McpJsonRpcResponse> {
    let requestId = this.nextId++;
    let body: McpRpcRequest = { jsonrpc: '2.0', id: requestId, method: method, params: params };
    let headers: Record<string, string> = { 'Content-Type': 'application/json', 'Accept': 'application/json, text/event-stream',
      'MCP-Protocol-Version': this.protocolVersion };
    if (this.apiKey.length > 0) headers['Authorization'] = 'Bearer ' + this.apiKey;
    if (this.sessionId.length > 0) headers['Mcp-Session-Id'] = this.sessionId;
    let requestOptions: http.HttpRequestOptions = { method: http.RequestMethod.POST, header: headers,
      extraData: ArkJSON.stringify(body), connectTimeout: 10000, readTimeout: 120000, expectDataType: http.HttpDataType.STRING };
    let request = AppRequests.createHttp();
    let response: http.HttpResponse;
    try {
      response = await request.request(this.endpoint, requestOptions);
    } finally {
      AppRequests.destroyHttp(request);
    }
    let session = this.headerValue(response.header, 'mcp-session-id');
    if (session !== undefined && session.length > 0) this.sessionId = session;
    if (response.responseCode < 200 || response.responseCode >= 300) throw new Error('MCP HTTP ' + response.responseCode.toString());
    let raw = response.result as string;
    if (raw === undefined || raw.trim().length === 0) {
      // Streamable HTTP notifications commonly acknowledge with 202 and no body.
      if (method.indexOf('notifications/') === 0) return {};
      throw new Error('MCP ' + method + ' returned an empty response.');
    }
    let parsed = parseMcpResponse(raw);
    if (parsed.error !== undefined) throw new Error('MCP ' + method + ' failed: ' + JSON.stringify(parsed.error));
    return parsed;
  }

  private headerValue(headers: Object, name: string): string {
    let expected = name.toLowerCase();
    let typedHeaders = headers as Record<string, string>;
    let keys = Object.keys(typedHeaders);
    for (let i = 0; i < keys.length; i++) {
      if (keys[i].toLowerCase() === expected) return typedHeaders[keys[i]];
    }
    return '';
  }

}
