import ComputerMCPDownstream
import ComputerMCPMacOS
import ComputerMCPPermissions
import ComputerMCPProcess
import ComputerMCPTestSupport
import ComputerMCPToolKit
import ComputerMCPToolsMCP
import Foundation
import NIOConcurrencyHelpers
import Testing

@testable import ComputerMCPConfiguration
@testable import ComputerMCPCore
@testable import ComputerMCPGateway
@testable import ComputerMCPPlatform

#if os(macOS)
  import ComputerMCPDarwinTestSupport
#endif

@Suite(.nativeIntegration, .serialized, .timeLimit(.minutes(1)))
struct MCPProviderWorkNativeTests {
  @Test
  func runtimeResolvesCachedNativeAndGenericContinuationsWithoutDispatch() async throws {
    try await withProvider(preload: false) { _, originalServer, _, authority in
      var server = originalServer
      server.exposure = .reexport
      server.prefix = "fixture"
      server.allowAnyTool = true
      server.toolRisks = ["start": .readOnly, "inspect": .readOnly, "finish": .readOnly]
      let profile = try #require(
        try authority.database.profiles().first { $0.id == .chatGPTOperate })
      let runtime = try await GatewayRuntime.make(
        configuration: GatewayConfiguration(
          runtime: .init(caller: .localMCP, profileID: profile.id),
          profiles: [.init(grant: profile)], mcp: .init(servers: [server])),
        context: authority.callerContext, database: authority.database,
        registeredProjects: authority.database.projects(),
        platform: MacOSPlatform.services(launcher: authority.launcher), plugins: [],
        bundledPlugins: .init(packages: [], issues: []))
      _ = try runtime.makeControlSession()
      try fixtureApproveLocalProvider(
        server, database: authority.database, runtime: runtime.permissionRuntime,
        permissions: fixturePermissions([.project("fixture"): .granted(.write)]), fullAccess: true)
      do {
        let discovered = try await runtime.callToolAsync(
          name: "mcp.tools.list", arguments: .object(["server": .string(server.id)]),
          context: .empty)
        try #require(discovered.objectValue?["isError"] == .bool(false))
        try await runtime.refreshTools(context: .empty)
        _ = try await runtime.callToolAsync(
          name: "fixture.start", arguments: .object([:]), context: .empty)
        try await wait { runtime.ownedWork.snapshot.contains { $0.kind == .mcpResource } }
        let native = JSONValue.object(["handle": .integer(9_007_199_254_740_993)])
        let generic = JSONValue.object([
          "server": .string(server.id), "tool": .string("inspect"), "arguments": native,
        ])
        let first = try #require(
          try runtime.continuationLookup(
            name: "fixture.inspect", arguments: native, projectID: "fixture"))
        #expect(first.observation.matches.count == 1)
        #expect(first.reference == .init(serverID: server.id, toolName: "inspect"))
        #expect(runtime.unambiguousProjectID == "fixture")
        for name in ["mcp.tools.call"] {
          let arguments = generic
          let lookup = try #require(
            try runtime.continuationLookup(name: name, arguments: arguments, projectID: "fixture")
          )
          #expect(lookup.observation == first.observation)
          #expect(lookup.reference == first.reference && lookup.projectID == first.projectID)
        }
        #expect(
          try runtime.continuationLookup(
            name: "fixture.inspect", arguments: native, projectID: "other") == nil)
        #expect(
          try runtime.continuationLookup(name: "unknown", arguments: native, projectID: "fixture")
            == nil)
        #expect(
          try runtime.continuationLookup(
            name: "project.list", arguments: nil, projectID: "fixture") == nil)
        let inspected = try await runtime.callToolAsync(
          name: "fixture.inspect", arguments: native, context: .empty)
        #expect(
          inspected.objectValue?["structuredContent"]?.objectValue?["call_count"] == .integer(2))
        _ = try await runtime.callToolAsync(
          name: "fixture.finish", arguments: .object([:]), context: .empty)
        try await wait { runtime.ownedWork.snapshot.isEmpty }
        let retirement = try #require(runtime.beginRetirementIfDrained())
        await retirement.value
        await #expect(throws: GatewayToolError.self) {
          try await runtime.callToolAsync(
            name: "fixture.start", arguments: .object([:]), context: .empty)
        }
      } catch {
        await runtime.shutdown()
        throw error
      }
      await runtime.shutdown()
    }
  }

  @Test
  func exactContinuationRevalidatesAcquisitionAndCurrentAuthorization() async throws {
    try await withProvider { client, server, work, authority in
      let started = try await call(client, server, "start", authority: authority)
      try await wait { work.snapshot.contains { $0.kind == .mcpResource } }
      let arguments = JSONValue.object(["handle": .integer(9_007_199_254_740_993)])
      let target = try await continuationTarget(work, server: server, arguments: arguments)
      var configured = server
      configured.allowAnyTool = true
      configured.toolRisks = ["inspect": .readOnly]
      let configuration = GatewayConfiguration(mcp: .init(servers: [configured]))
      func policy(_ allowed: Bool) -> MCPToolAccessPolicy {
        .init(
          configuration: configuration,
          grant: .init(
            id: .chatGPTOperate,
            permissions: fixturePermissions([
              .mcpServer(server.id): allowed ? .granted(.read) : .denied
            ]),
            allowedCallers: [.secureTunnel]))
      }
      let current = NIOLockedValueBox(policy(true))
      let authorized = AuthorizedMCPClient(
        base: client, policy: policy(true), policyProvider: { _ in current.withLockedValue { $0 } })
      // The policy's selected tools do not change the already-connected transport config.
      let result = try await authorized.callToolAsync(
        server: server, name: "inspect", arguments: arguments, requestID: nil,
        context: authority.continuing(target))
      #expect(
        result.objectValue?["structuredContent"]?.objectValue?["pid"] == started.objectValue?["pid"]
      )
      let revoked = policy(false)
      current.withLockedValue { $0 = revoked }
      await #expect(throws: GatewayToolError.self) {
        try await authorized.callToolAsync(
          server: server, name: "inspect", arguments: arguments, requestID: nil,
          context: authority.continuing(target))
      }
      _ = try await call(client, server, "finish", authority: authority)
      try await wait { work.snapshot.isEmpty }
      _ = try await call(client, server, "start", authority: authority)
      try await wait { work.snapshot.contains { $0.kind == .mcpResource } }
      let next = try await continuationTarget(work, server: server, arguments: arguments)
      #expect(target.connectionID == next.connectionID && target.instanceID == next.instanceID)
      #expect(target.resources != next.resources)
      await #expect(throws: GatewayToolError.self) {
        try await client.callToolAsync(
          server: server, name: "inspect", arguments: arguments, requestID: nil,
          context: authority.continuing(target))
      }
      let inspected = try await client.callToolAsync(
        server: server, name: "inspect", arguments: arguments, requestID: nil,
        context: authority.continuing(next))
      #expect(
        inspected.objectValue?["structuredContent"]?.objectValue?["call_count"] == .integer(5))
      #expect(
        inspected.objectValue?["structuredContent"]?.objectValue?["pid"]
          == started.objectValue?["pid"])
      _ = try await call(client, server, "finish", authority: authority)
      try await wait { work.snapshot.isEmpty }
    }
  }

  @Test(arguments: ["status", "events", "requests", "cancel"])
  func existingConnectionRevalidatesSelectedOwnerInsideDetachedBridge(operation: String)
    async throws
  {
    try await withProvider { client, server, work, authority in
      let started = try await call(client, server, "start", authority: authority)
      try await wait { work.snapshot.contains { $0.kind == .mcpResource } }
      var selected = try await continuationTarget(
        work, server: server, arguments: .object(["handle": .integer(9_007_199_254_740_993)]))
      selected.selectedOwnershipID = UUID()
      let context = try authority.continuing(selected)
      let blocking = BlockingOperationExecutor(label: "selected-owner-test")
      do {
        _ = try await blocking.perform {
          switch operation {
          case "status": return try client.connectionStatus(server: server, context: context)
          case "events":
            return try client.readEvents(
              server: server, afterCursor: 0, maxResults: 10, context: context)
          case "requests": return try client.activeRequests(server: server, context: context)
          default:
            return try client.cancelRequest(
              server: server, requestID: "unknown", reason: nil, context: context)
          }
        }
        Issue.record("A nonexistent selected owner reached an existing connection operation.")
      } catch {
        #expect(error.localizedDescription.contains("mcp.continuation_unavailable"))
      }
      let inspected = try await call(client, server, "inspect", authority: authority)
      #expect(inspected.objectValue?["pid"] == started.objectValue?["pid"])
      _ = try await call(client, server, "finish", authority: authority)
      try await wait { work.snapshot.isEmpty }
    }
  }

  @Test(arguments: [false, true])
  func directConfiguredToolsRejectsAStaleContinuationWithoutDiscoveryOrReplacement(
    asynchronous: Bool
  ) async throws {
    try await withProvider(preload: false) { client, original, _, authority in
      var server = original
      server.exposure = .reexport
      server.prefix = "fixture"
      server.allowedTools = ["inspect"]
      server.toolRisks = ["inspect": .readOnly]
      let script = try #require(server.args.first)
      let root = URL(fileURLWithPath: script).deletingLastPathComponent()
      let environment = ToolEnvironment(
        launcher: authority.launcher,
        configuration: .init(mcp: .init(servers: [server]), projectDirectory: root))
      let scopedClient = client.makeScopedClient(
        workingDirectory: environment.configuration.projectDirectory,
        environment: environment.environment,
        hostContext: authority.hostContext)
      let provider = ConfiguredMCPToolProvider(environment: environment, mcpClient: scopedClient)
      try authority.reconfigure(server)
      let discoveryServer = server
      let selected = MCPContinuationTarget(
        projectID: "fixture", reference: .init(serverID: server.id, toolName: "inspect"),
        connectionID: UUID(), instanceID: UUID(), resources: [:])
      let context = try authority.continuing(selected)
      let blocking = BlockingOperationExecutor(label: "configured-selected-connection-test")
      do {
        _ = try await blocking.perform {
          try scopedClient.listTools(server: discoveryServer, context: authority.context)
        }
        _ = try await blocking.perform { try provider.definitions() }
        let starts = try String(
          contentsOf: authority.providerMarker(root.appendingPathComponent("starts")),
          encoding: .utf8)
        let discoveries = try String(
          contentsOf: authority.providerMarker(root.appendingPathComponent("discoveries")),
          encoding: .utf8)
        do {
          if asynchronous {
            _ = try await provider.callToolAsync(
              .init(
                name: "fixture.inspect", arguments: .object([:]), context: context))
          } else {
            _ = try await blocking.perform {
              try provider.callTool(
                .init(
                  name: "fixture.inspect", arguments: .object([:]), context: context))
            }
          }
          Issue.record("Configured tool execution accepted an unavailable selected connection.")
        } catch {
          #expect(error.localizedDescription.contains("mcp.continuation_unavailable"))
        }
        #expect(starts == "started\n")
        #expect(
          try String(
            contentsOf: authority.providerMarker(root.appendingPathComponent("starts")),
            encoding: .utf8) == starts)
        #expect(
          try String(
            contentsOf: authority.providerMarker(root.appendingPathComponent("discoveries")),
            encoding: .utf8)
            == discoveries)
        let source = try #require(try authority.hostContext.providerSource?(server))
        let discovery = try source.prepareDiscovery(nil, nil)
        defer { try? discovery.finishAdmission() }
        #expect(
          try scopedClient.connectionStatus(
            server: server, context: .init(executionAuthority: discovery)
          ).objectValue?[
            "state"]
            == .string("connected"))
        await scopedClient.shutdown()
      } catch {
        await scopedClient.shutdown()
        throw error
      }
    }
  }

  @Test(arguments: [false, true], ["fixture", ""])
  func directConfiguredToolsSelectedReexportDoesNotStartAnotherRegistration(
    asynchronous: Bool, prefix: String
  ) async throws {
    try await withProvider(preload: false) { client, original, work, authority in
      var server = original
      server.exposure = .reexport
      server.prefix = prefix
      server.allowedTools = ["start", "inspect", "finish"]
      server.toolRisks = ["start": .readOnly, "inspect": .readOnly, "finish": .readOnly]
      var other = server
      other.id = "other"
      other.prefix = "other"
      let script = try #require(server.args.first)
      let root = URL(fileURLWithPath: script).deletingLastPathComponent()
      var hostContext = authority.hostContext
      hostContext.ownedWork = work
      let environment = ToolEnvironment(
        launcher: authority.launcher,
        configuration: .init(mcp: .init(servers: [other, server]), projectDirectory: root))
      let scopedClient = client.makeScopedClient(
        workingDirectory: environment.configuration.projectDirectory,
        environment: environment.environment,
        hostContext: hostContext)
      let provider = ConfiguredMCPToolProvider(environment: environment, mcpClient: scopedClient)
      try authority.reconfigure(server)
      let discoveryServer = server
      do {
        let blocking = BlockingOperationExecutor(label: "configured-reexport-test")
        _ = try await blocking.perform {
          try scopedClient.listTools(server: discoveryServer, context: authority.context)
        }
        _ = try await blocking.perform { try provider.definitions() }
        let started = try await scopedClient.callToolAsync(
          server: server, name: "start", arguments: .object([:]), requestID: nil,
          context: authority.context)
        try await wait { work.snapshot.contains { $0.kind == .mcpResource } }
        let arguments = JSONValue.object(["handle": .integer(9_007_199_254_740_993)])
        let target = try await continuationTarget(work, server: server, arguments: arguments)
        let context = try authority.continuing(target)
        let name = prefix.isEmpty ? "inspect" : "\(prefix).inspect"
        let starts = try String(
          contentsOf: authority.providerMarker(root.appendingPathComponent("starts")),
          encoding: .utf8)
        let discoveries = try String(
          contentsOf: authority.providerMarker(root.appendingPathComponent("discoveries")),
          encoding: .utf8)
        let result: JSONValue
        if asynchronous {
          result = try await provider.callToolAsync(
            .init(
              name: name, arguments: arguments, context: context))
        } else {
          result = try await blocking.perform {
            try provider.callTool(.init(name: name, arguments: arguments, context: context))
          }
        }
        #expect(result.objectValue?["isError"] != .bool(true))
        #expect(
          result.objectValue?["structuredContent"]?.objectValue?["pid"]
            == started.objectValue?["structuredContent"]?.objectValue?["pid"])
        #expect(
          try scopedClient.connectionStatus(server: other, context: .empty).objectValue?[
            "state"] == .string("not_started"))
        #expect(starts == "started\nstarted\n")
        #expect(
          try String(
            contentsOf: authority.providerMarker(root.appendingPathComponent("starts")),
            encoding: .utf8) == starts)
        #expect(
          try String(
            contentsOf: authority.providerMarker(root.appendingPathComponent("discoveries")),
            encoding: .utf8)
            == discoveries)
        _ = try await scopedClient.callToolAsync(
          server: server, name: "finish", arguments: .object([:]), requestID: nil,
          context: authority.context)
        try await wait { work.snapshot.isEmpty }
        await scopedClient.shutdown()
      } catch {
        await scopedClient.shutdown()
        throw error
      }
    }
  }

  @Test
  func missingSelectedConnectionCannotStartOrReplaceAProvider() async throws {
    try await withProvider { client, server, work, authority in
      let started = try await call(client, server, "start", authority: authority)
      try await wait { work.snapshot.contains { $0.kind == .mcpResource } }
      let arguments = JSONValue.object(["handle": .integer(9_007_199_254_740_993)])
      let target = try await continuationTarget(work, server: server, arguments: arguments)
      let blocking = BlockingOperationExecutor(label: "continuation-selection-test")
      var replacement = server
      replacement.args.append("changed")
      let changed = replacement
      await #expect(throws: GatewayToolError.self) {
        try await blocking.perform {
          try client.listTools(server: changed, context: authority.continuing(target))
        }
      }
      let unchanged = try await call(client, server, "inspect", authority: authority)
      #expect(unchanged.objectValue?["pid"] == started.objectValue?["pid"])
      try await withProvider(preload: false) { other, otherServer, _, otherAuthority in
        await #expect(throws: GatewayToolError.self) {
          try await other.callToolAsync(
            server: otherServer, name: "inspect", arguments: arguments, requestID: nil,
            context: otherAuthority.continuing(target))
        }
        await #expect(throws: GatewayToolError.self) {
          try await blocking.perform {
            try other.startToolCall(
              server: otherServer, name: "inspect", arguments: arguments, requestID: "detached",
              context: otherAuthority.continuing(target))
          }
        }
        let script = try #require(otherServer.args.first)
        let marker = try otherAuthority.providerMarker(
          URL(fileURLWithPath: script).deletingLastPathComponent().appendingPathComponent("starts"))
        #expect(
          !FileManager.default.fileExists(atPath: marker.path))
      }
      _ = try await call(client, server, "finish", authority: authority)
      try await wait { work.snapshot.isEmpty }
    }
  }

  private func continuationTarget(
    _ work: GatewayOwnedWork, server: MCPServerConfig, arguments: JSONValue
  ) async throws -> MCPContinuationTarget {
    let deadline = ContinuousClock.now + .seconds(5)
    while true {
      let lookup = try work.continuations.lookup(
        projectID: "fixture", registrationID: server.id, tool: "inspect", arguments: arguments)
      if lookup.pendingConnections.isEmpty, let match = lookup.matches.first {
        return MCPContinuationTarget(
          projectID: "fixture", reference: .init(serverID: server.id, toolName: "inspect"),
          connectionID: match.connectionID, instanceID: match.instanceID,
          resources: [match.resource: match.acquiredBy])
      }
      try #require(ContinuousClock.now < deadline, "Continuation ownership did not settle")
      try await Task.sleep(for: .milliseconds(10))
    }
  }

  @Test
  func ordinaryProviderRetainsWorkAfterReplyAndRecoversObservation() async throws {
    try await withProvider { client, server, work, authority in
      let started = try await call(client, server, "start", authority: authority)
      #expect(started.objectValue?["host_services"] == .bool(false))
      #expect(
        started.objectValue?["acquired_by"]?.stringValue.flatMap(UUID.init(uuidString:)) != nil)
      #expect(started.objectValue?["acquired_by"] != .string("caller-forged"))
      try await wait { work.snapshot.contains { $0.kind == .mcpResource && !$0.uncertain } }
      #expect(!work.snapshot.contains { $0.kind == .mcpRequest })
      _ = try await call(client, server, "invalid", authority: authority)
      try await wait { work.snapshot.contains { $0.kind == .mcpResource && $0.uncertain } }
      _ = try await call(client, server, "valid", authority: authority)
      try await wait { work.snapshot.contains { $0.kind == .mcpResource && !$0.uncertain } }
      _ = try await call(client, server, "finish", authority: authority)
      try await wait { work.snapshot.isEmpty }
      await client.shutdown()
      #expect(work.snapshot.isEmpty)
    }
  }

  @Test
  func stalledObservationIsSingleFlightAndDoesNotTerminateProvider() async throws {
    try await withProvider { client, server, work, authority in
      let started = try await call(client, server, "start", authority: authority)
      try await wait { work.snapshot.contains { $0.kind == .mcpResource } }
      _ = try await call(client, server, "hold", authority: authority)
      try await wait { work.snapshot.contains { $0.kind == .mcpResource && $0.uncertain } }
      let first = try await call(client, server, "inspect", authority: authority)
      #expect(first.objectValue?["pid"] == started.objectValue?["pid"])
      #expect(first.objectValue?["pending_reads"] == .integer(1))
      try await Task.sleep(for: .milliseconds(1_100))
      let second = try await call(client, server, "inspect", authority: authority)
      #expect(second.objectValue?["pending_reads"] == .integer(1))
      #expect(second.objectValue?["read_count"] == first.objectValue?["read_count"])
      _ = try await call(client, server, "unhold", authority: authority)
      try await wait { work.snapshot.contains { $0.kind == .mcpResource && !$0.uncertain } }
      _ = try await call(client, server, "finish", authority: authority)
      try await wait { work.snapshot.isEmpty }
    }
  }

  @Test
  func confirmedProviderExitCannotAssertDetachedWorkCompletion() async throws {
    try await withProvider { client, server, work, authority in
      _ = try await call(client, server, "start", authority: authority)
      try await wait { work.snapshot.contains { $0.kind == .mcpResource } }
      _ = try await call(client, server, "hold", authority: authority)
      try await wait { work.snapshot.contains { $0.kind == .mcpResource && $0.uncertain } }
      await client.shutdown()
      #expect(work.snapshot.contains { $0.kind == .mcpResource && $0.uncertain })
      #expect(work.snapshot.contains { $0.kind == .mcpObservation && $0.uncertain })
      #expect(!work.snapshot.contains { $0.kind == .mcpRequest })
    }
  }

  private func withProvider(
    preload: Bool = true,
    _ body: (MCPProxyClient, MCPServerConfig, GatewayOwnedWork, ProxyExecutionFixture) async throws
      -> Void
  ) async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
    defer { try? FileManager.default.removeItem(at: root) }
    let script = root.appendingPathComponent("provider.pl")
    try Self.provider.write(to: script, atomically: true, encoding: .utf8)
    let work = GatewayOwnedWork()
    let server = MCPServerConfig(
      id: "work-provider", transport: .stdio, command: protocolFixturePerl, args: [script.path],
      startupTimeoutMs: protocolFixtureStartupTimeoutMs, requestTimeoutMs: 5_000,
      hostServices: false)
    let authority = try ProxyExecutionFixture(server: server, root: root, ownedWork: work)
    let client = authority.client
    let blocking = BlockingOperationExecutor(label: "provider-fixture-lifecycle")
    do {
      if preload {
        _ = try await blocking.perform {
          try client.listTools(server: server, context: authority.context)
        }
      }
      try await body(client, server, work, authority)
    } catch {
      try? await blocking.perform { try authority.close() }
      throw error
    }
    try await blocking.perform { try authority.close() }
  }

  private func call(
    _ client: MCPProxyClient, _ server: MCPServerConfig, _ name: String,
    authority: ProxyExecutionFixture
  ) async throws -> JSONValue {
    let result = try await client.callToolAsync(
      server: server, name: name,
      arguments: .object(["acquired_by": .string("caller-forged")]), requestID: nil,
      context: authority.context)
    return result.objectValue?["structuredContent"] ?? .null
  }

  private func wait(_ condition: () -> Bool) async throws {
    let deadline = ContinuousClock.now + .seconds(10)
    while !condition() && ContinuousClock.now < deadline {
      try await Task.sleep(for: .milliseconds(10))
    }
    try #require(condition())
  }

  private static let provider = #"""
    use strict;
    use warnings;
    use JSON::PP qw(decode_json encode_json);
    $| = 1;

    sub mark {
        my ($name, $text) = @_;
        open my $marker, '>>', "$ENV{HOME}/$name" or die "open $name: $!";
        print {$marker} "$text\n";
        close $marker or die "close $name: $!";
    }
    sub reply {
        my ($id, $result) = @_;
        print encode_json({jsonrpc => '2.0', id => $id, result => $result}), "\n";
    }

    mark('starts', 'started');
    open my $random, '<:raw', '/dev/urandom' or die "open random: $!";
    read($random, my $bytes, 16) == 16 or die "read random: $!";
    close $random or die "close random: $!";
    my $hex = unpack('H*', $bytes);
    substr($hex, 12, 1, '4');
    substr($hex, 16, 1, sprintf('%x', 8 + (hex(substr($hex, 16, 1)) & 3)));
    my $instance = join('-', unpack('A8 A4 A4 A4 A12', $hex));
    my $uri = 'computer-mcp://runtime/work/v1';
    my ($revision, $read_count, $call_count, $holding, $invalid) = (0, 0, 0, 0, 0);
    my @resources;
    my @pending;
    my @names = qw(start finish hold unhold invalid valid inspect);
    while (my $line = <STDIN>) {
        my $request = decode_json($line);
        next unless exists $request->{id};
        my $method = $request->{method};
        my $params = $request->{params} // {};
        my $result;
        if ($method eq 'initialize') {
            $result = {
                protocolVersion => '2025-11-25', capabilities => {tools => {}, resources => {}},
                serverInfo => {name => 'work-fixture', version => '1'}};
        } elsif ($method eq 'tools/list') {
            mark('discoveries', 'listed');
            $result = {tools => [map {
                my $meta = {'io.github.computer-mcp/work' => {format_version => 1, uri => $uri}};
                if ($_ eq 'inspect') {
                    $meta->{'io.github.computer-mcp/continuation'} = {
                        format_version => 1, selectors => [{kind => 'session', handles => {id => '/handle'}}]};
                }
                {name => $_, inputSchema => {type => 'object'}, _meta => $meta}
            } @names]};
        } elsif ($method eq 'resources/read') {
            die 'Unexpected resource' unless $params->{uri} eq $uri;
            ++$read_count;
            my $text = $invalid ? 'malformed' : encode_json({
                format_version => 1, instance_id => $instance, revision => $revision,
                resources => \@resources});
            $result = {contents => [{uri => $uri, mimeType => 'application/json', text => $text}]};
            if ($holding) {
                push @pending, [$request->{id}, $result];
                next;
            }
        } elsif ($method eq 'tools/call') {
            ++$call_count;
            my $name = $params->{name};
            my $invocation = ($params->{_meta} // {})->{'io.github.computer-mcp/work-invocation'};
            if ($name eq 'start') {
                die 'Missing work invocation' unless defined $invocation;
                @resources = ({kind => 'session', id => 9007199254740993, acquired_by => $invocation,
                    state => 'active'});
                ++$revision;
            } elsif ($name eq 'finish') {
                @resources = ();
                ++$revision;
            } elsif ($name eq 'hold') {
                $holding = 1;
            } elsif ($name eq 'unhold') {
                $holding = 0;
                reply(@$_) for @pending;
                @pending = ();
            } elsif ($name eq 'invalid') {
                $invalid = 1;
            } elsif ($name eq 'valid') {
                $invalid = 0;
            }
            $result = {content => [], structuredContent => {
                acquired_by => $invocation, pid => $$, read_count => $read_count, call_count => $call_count,
                pending_reads => scalar @pending,
                host_services => exists $ENV{COMPUTER_MCP_HOST_FD} ? JSON::PP::true : JSON::PP::false}};
        } else {
            die "Unexpected method $method";
        }
        reply($request->{id}, $result);
    }
    """#
}
