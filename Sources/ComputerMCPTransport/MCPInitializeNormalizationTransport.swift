import ComputerMCPCore
import Foundation
import Logging
import MCP

/// Keeps string-valued experimental capabilities and shares one handshake per connection.
package actor MCPInitializeNormalizationTransport: TransportWrapper {
  package nonisolated let wrapped: any Transport
  private typealias Incoming = AsyncThrowingStream<Data, any Error>
  private var incoming: (stream: Incoming, continuation: Incoming.Continuation)?
  private var generation = 0
  private var disconnectTask: Task<Void, Never>?
  private var initialInitializeID: JSONValue?
  private var initializeResponse: JSONValue?
  private var pendingInitializeIDs: [JSONValue] = []

  package nonisolated let logger: Logger

  package init(
    wrapping underlying: any Transport,
    logger: Logger = Logger(label: "computer-mcp.mcp-initialize-normalization")
  ) {
    self.wrapped = underlying
    self.logger = logger
  }

  package func connect() async throws {
    let generation = self.generation
    await disconnectTask?.value
    guard generation == self.generation else { throw MCPError.connectionClosed }
    disconnectTask = nil
    try await wrapped.connect()
    guard generation == self.generation else { throw MCPError.connectionClosed }
  }

  package func disconnect() async {
    if let disconnectTask {
      await disconnectTask.value
      return
    }
    // Retire the reader and any suspended handshake writes before allowing a reconnect.
    generation += 1
    incoming?.continuation.finish()
    incoming = nil
    initialInitializeID = nil
    initializeResponse = nil
    pendingInitializeIDs.removeAll()
    let task = Task { [wrapped] in await wrapped.disconnect() }
    disconnectTask = task
    await task.value
  }

  package func send(_ data: Data, options: TransportSendOptions) async throws {
    guard disconnectTask == nil else { throw MCPError.connectionClosed }
    guard
      let initialInitializeID,
      let response = MCPInitializeNormalization.initializationResponse(
        in: data,
        matching: initialInitializeID
      )
    else {
      try await wrapped.send(data, options: options)
      return
    }

    // The peer can reuse the ID as soon as bytes arrive, before send resumes.
    // Commit negotiation state before yielding to the underlying transport.
    if response.objectValue?["error"] == nil { initializeResponse = response }
    self.initialInitializeID = nil
    let pendingIDs = pendingInitializeIDs
    pendingInitializeIDs.removeAll()
    let generation = self.generation
    do {
      try await wrapped.send(data, options: options)
      for id in pendingIDs {
        guard generation == self.generation else { throw MCPError.connectionClosed }
        try await wrapped.send(
          MCPInitializeNormalization.replay(response: response, with: id)
        )
      }
    } catch {
      if generation == self.generation { await disconnect() }
      throw error
    }
  }

  package func receive() async -> AsyncThrowingStream<Data, any Error> {
    if let incoming { return incoming.stream }
    guard disconnectTask == nil else { return Incoming { $0.finish() } }
    let (stream, continuation) = Incoming.makeStream()
    incoming = (stream, continuation)
    let generation = self.generation
    // Publish the stream before suspension so concurrent callers share its one reader.
    let source = await wrapped.receive()
    guard generation == self.generation else { return stream }
    let forwarding = Task { [weak self] in
      do {
        for try await data in source {
          guard let self, !Task.isCancelled else { break }
          try await self.forwardMessage(data, generation: generation, to: continuation)
        }
        continuation.finish()
      } catch {
        continuation.finish(throwing: error)
      }
    }
    continuation.onTermination = { _ in forwarding.cancel() }
    return stream
  }

  private func forwardMessage(
    _ data: Data,
    generation: Int,
    to continuation: AsyncThrowingStream<Data, Swift.Error>.Continuation
  ) async throws {
    guard generation == self.generation, !Task.isCancelled else { return }
    let normalized = MCPInitializeNormalization.normalize(data)
    guard !isSessionless,
      let requestID = MCPInitializeNormalization.initializeRequestID(in: normalized)
    else {
      continuation.yield(normalized)
      return
    }

    if let initializeResponse {
      try await wrapped.send(
        MCPInitializeNormalization.replay(response: initializeResponse, with: requestID)
      )
    } else if initialInitializeID != nil {
      guard pendingInitializeIDs.count < 128 else {
        throw MCPError.invalidRequest("Too many concurrent initialization requests.")
      }
      pendingInitializeIDs.append(requestID)
    } else {
      initialInitializeID = requestID
      continuation.yield(normalized)
    }
  }
}

enum MCPInitializeNormalization {
  static func normalize(_ data: Data) -> Data {
    guard
      var message = (try? JSONDecoder().decode(JSONValue.self, from: data))?.objectValue,
      message["method"]?.stringValue == "initialize",
      var parameters = message["params"]?.objectValue,
      var capabilities = parameters["capabilities"]?.objectValue,
      let experimental = capabilities["experimental"]?.objectValue
    else {
      return data
    }

    let supported = experimental.filter { $0.value.stringValue != nil }
    if supported.count == experimental.count { return data }
    if supported.isEmpty {
      capabilities.removeValue(forKey: "experimental")
    } else {
      capabilities["experimental"] = .object(supported)
    }
    parameters["capabilities"] = .object(capabilities)
    message["params"] = .object(parameters)
    return (try? JSONEncoder().encode(JSONValue.object(message))) ?? data
  }

  static func initializeRequestID(in data: Data) -> JSONValue? {
    guard
      let message = try? JSONDecoder().decode(JSONValue.self, from: data),
      let object = message.objectValue,
      object["method"]?.stringValue == "initialize",
      let id = object["id"],
      id != .null
    else {
      return nil
    }
    return id
  }

  static func successfulResponse(in data: Data, matching id: JSONValue) -> JSONValue? {
    guard let response = initializationResponse(in: data, matching: id),
      response.objectValue?["error"] == nil
    else { return nil }
    return response
  }

  static func initializationResponse(in data: Data, matching id: JSONValue) -> JSONValue? {
    guard
      let response = try? JSONDecoder().decode(JSONValue.self, from: data),
      let object = response.objectValue,
      object["id"] == id
    else {
      return nil
    }
    if let result = object["result"]?.objectValue,
      result["protocolVersion"]?.stringValue != nil,
      result["capabilities"]?.objectValue != nil,
      result["serverInfo"]?.objectValue != nil
    {
      return response
    }
    if let error = object["error"]?.objectValue,
      error["code"]?.intValue != nil, error["message"]?.stringValue != nil
    {
      return response
    }
    return nil
  }

  static func replay(response: JSONValue, with id: JSONValue) throws -> Data {
    guard var object = response.objectValue else {
      throw MCPError.internalError("Cached initialize response is not a JSON object")
    }
    object["id"] = id
    return try JSONEncoder().encode(JSONValue.object(object))
  }
}
