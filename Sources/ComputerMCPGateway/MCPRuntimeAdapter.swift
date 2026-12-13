import ComputerMCPConfiguration
import ComputerMCPCore
import ComputerMCPDownstream
import ComputerMCPTransport
import Foundation
import MCP

/// Runs the gateway through the MCP Swift SDK.
package enum MCPRuntimeAdapter: Sendable {
  @TaskLocal package static var requestTrace: GatewayTransportTrace?

  package static func makeGatewayServer(
    configuration: GatewayConfiguration,
    registry: any GatewayAsyncToolServing,
    transportTrace: GatewayTransportTrace? = nil,
    supportsNotifications: Bool = true
  ) async -> MCP.Server {
    let instructions = serverInstructions(for: configuration)
    let server = MCP.Server(
      info: Implementation(
        name: configuration.server.name, version: ComputerMCPCLI.version,
        title: "Computer MCP Gateway"),
      instructions: instructions,
      capabilities: .init(tools: .init(listChanged: supportsNotifications)),
      configuration: .handshake
    )

    await registerGatewayHandlers(
      server: server,
      configuration: configuration,
      registry: registry,
      transportTrace: transportTrace,
      supportsNotifications: supportsNotifications
    )
    return server
  }

  package static func runStdioGateway(
    configuration: GatewayConfiguration,
    registry: any GatewayAsyncToolServing
  ) async throws {
    let server = await makeGatewayServer(configuration: configuration, registry: registry)
    let transport = MCPInitializeNormalizationTransport(wrapping: StdioTransport())
    do {
      try await server.start(transport: transport)
      try await server.waitUntilFinished()
      await registry.shutdown()
    } catch {
      await registry.shutdown()
      throw error
    }
  }

  package static func runHTTPGateway(
    configuration: GatewayConfiguration,
    registry: any GatewayAsyncToolServing,
    host: String?,
    port: Int?,
    publicBaseURL: String?,
    control: GatewayHTTPControlConfiguration? = nil
  ) async throws {
    let http = configuration.server.http
    let runtime = GatewayHTTPRuntime(
      configuration: configuration,
      registry: registry,
      host: host ?? http.host,
      port: port ?? http.port,
      publicBaseURL: publicBaseURL ?? http.publicBaseURL,
      control: control
    )
    do {
      try await runtime.start()
      await runtime.stop()
    } catch {
      await runtime.stop()
      throw error
    }
  }

  private static func registerGatewayHandlers(
    server: MCP.Server,
    configuration: GatewayConfiguration,
    registry: any GatewayAsyncToolServing,
    transportTrace: GatewayTransportTrace?,
    supportsNotifications: Bool
  ) async {
    if supportsNotifications {
      let changes = registry.toolChanges(context: .empty)
      let notifier = MCPToolCatalogNotifier(
        registry: registry, changes: changes,
        initialCatalog: try? await registry.listToolsAsync(context: .empty))
      await server.addNotificationHandler(for: InitializedNotification.self) { [weak server] _ in
        if let server { await notifier.start(server: server) }
      }
    }

    await server.setHandler(for: MCP.ListTools.self) { _, _ in
      try await registry.refreshTools(context: .empty)
      return MCP.ListTools.Result(
        tools: try await registry.listToolsAsync(context: .empty).map(\.sdkTool))
    }

    await server.setHandler(for: MCP.CallTool.self) { params, _ in
      try Task.checkCancellation()
      let arguments: JSONValue?
      if let sdkArguments = params.arguments {
        arguments = .object(sdkArguments.mapValues(JSONValue.init(sdkValue:)))
      } else {
        arguments = .object([:])
      }

      do {
        let result = try await $requestTrace.withValue(transportTrace) {
          try await registry.callToolForMCPAsync(
            name: params.name, arguments: arguments, context: .empty)
        }
        try Task.checkCancellation()
        return try result.sdkCallToolResult()
      } catch GatewayToolError.invalidArguments(let message) {
        throw MCPError.invalidParams(message)
      }
    }
  }

  private static func serverInstructions(for configuration: GatewayConfiguration) -> String {
    var sections = [
      "Use only tools exposed by this MCP server for local computer access."
    ]
    if !configuration.cli.commands.isEmpty {
      sections.append(
        "For registered CLIs, inspect cli.status, cli.describe, and cli.help, then execute argv through cli.exec; never translate returned help into an out-of-gateway local command."
      )
    }
    if !configuration.mcp.servers.isEmpty {
      sections.append(
        "Discover downstream MCP capabilities through mcp.tools.list or mcp.tools.describe and invoke them through mcp.tools.call."
      )
    }
    sections.append("The gateway is deterministic and does not select tools or plan.")
    return sections.joined(separator: " ")
  }
}
