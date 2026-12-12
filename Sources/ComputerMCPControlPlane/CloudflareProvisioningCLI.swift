import ComputerMCPProcess
import Foundation

/// A runner returns only after both streams have drained and throws on nonzero exit.
package struct CloudflareProvisioningCommand: Sendable {
  package let executable: String
  package let arguments: [String]
  package let directory: URL
  package let environment: [String: String]
  package let stdout: @Sendable (Data) async throws -> Void
  package let stderr: @Sendable (Data) async throws -> Void

  func execute(using launcher: ExecutionLauncher) async throws {
    // A prepared provider or helper context would override the selected environment.
    guard try PreparedExecutionContext.current() == nil, HostCommandEnvironment.current == nil
    else { throw CloudflareProvisioningError.commandFailed }
    let output = Pipe()
    let diagnostics = Pipe()
    let (events, signal) = AsyncStream<Bool>.makeStream()
    let failed: @Sendable (Error) async -> Void = { _ in signal.yield(false) }
    let out = try ProcessOutputReader(
      handle: output.fileHandleForReading, consume: stdout, onError: failed)
    let err = try ProcessOutputReader(
      handle: diagnostics.fileHandleForReading, consume: stderr, onError: failed)
    out.start()
    err.start()
    let process: ManagedServiceProcess
    do {
      defer {
        try? output.fileHandleForWriting.close()
        try? diagnostics.fileHandleForWriting.close()
      }
      process = try await ExecutionAdministration.$current.withValue(
        .init(mode: .fullAccess, environment: try .init(fullAccessVariables: environment))
      ) {
        try await ManagedServiceProcess.start(
          launcher: launcher, executable: executable, arguments: arguments,
          directory: directory, environment: environment,
          output: output.fileHandleForWriting.fileDescriptor,
          error: diagnostics.fileHandleForWriting.fileDescriptor
        ) { signal.yield($0.terminationStatus == 0) }
      }
    } catch {
      await out.stop(drainRemainingOutput: false)
      await err.stop(drainRemainingOutput: false)
      throw error
    }

    var iterator = events.makeAsyncIterator()
    let succeeded = await iterator.next() == true
    if !succeeded { await process.stop() }
    await out.stop(drainRemainingOutput: succeeded)
    await err.stop(drainRemainingOutput: succeeded)
    // An overflow or malformed final chunk can arrive during the drain after a zero exit.
    signal.finish()
    guard succeeded, await iterator.next() == nil else {
      throw CloudflareProvisioningError.commandFailed
    }
  }
}

struct CloudflareProvisioningCLI: Sendable {
  let node: String
  let entry: String
  let runtime: URL
  let run: @Sendable (CloudflareProvisioningCommand) async throws -> Void
  private let profile = "computer-mcp-" + UUID().uuidString.lowercased()
  private var home: URL { runtime.appendingPathComponent(profile, isDirectory: true) }
  private var config: URL { home.appendingPathComponent(".config", isDirectory: true) }

  func prepare() throws {
    guard node.hasPrefix("/"), entry.hasPrefix("/") else {
      throw CloudflareProvisioningError.commandFailed
    }
    let manager = FileManager.default
    let permissions: [FileAttributeKey: Any] = [.posixPermissions: 0o700]
    do {
      try manager.createDirectory(
        at: home, withIntermediateDirectories: false, attributes: permissions)
      do {
        try manager.createDirectory(
          at: config, withIntermediateDirectories: false, attributes: permissions)
      } catch {
        try? manager.removeItem(at: home)
        throw error
      }
    } catch {
      throw CloudflareProvisioningError.storage
    }
  }

  func authorize(onCode: @escaping @Sendable (CloudflareDeviceCode) -> Void) async throws {
    _ = try await invoke(
      [
        "auth", "create", profile, "--device", "--no-browser", "--scopes", "account:read",
        "zone:read", "cfone:read", "cfone:write", "dns_records:read", "dns_records:edit",
      ], timeout: 300, onCode: onCode)
  }

  func removeProfile() async -> Bool {
    let removed = try? await invoke(["auth", "delete", profile], timeout: 15)
    do {
      try FileManager.default.removeItem(at: home)
      return removed != nil
    } catch {
      return false
    }
  }

  func request(_ arguments: [String], accountID: String? = nil) async throws -> Response {
    try await invoke(arguments + ["--profile", profile], accountID: accountID, timeout: 60)
  }

  struct Response: Sendable {
    var stdout = Data()
    var stderr = Data()

    func decode<Value: Decodable>(_ type: Value.Type) throws -> Value {
      do { return try JSONDecoder().decode(type, from: stdout) } catch {
        throw CloudflareProvisioningError.invalidResponse
      }
    }
  }

  private func invoke(
    _ arguments: [String], accountID: String? = nil, timeout: Int,
    onCode: (@Sendable (CloudflareDeviceCode) -> Void)? = nil
  ) async throws -> Response {
    try Task.checkCancellation()
    var env = [
      "HOME": home.path, "XDG_CONFIG_HOME": config.path, "TMPDIR": home.path,
      "NO_COLOR": "1", "CLOUDFLARE_AUTH_USE_KEYRING": "true", "CF_SEND_TELEMETRY": "false",
      // Prevent cf from resolving another CLI or a compliance region from an ancestor project.
      "CF_DELEGATION": "1", "CLOUDFLARE_COMPLIANCE_REGION": "public",
    ]
    env["CLOUDFLARE_ACCOUNT_ID"] = accountID
    let (expiry, deadline) = AsyncStream<Duration>.makeStream()
    let output = Capture(onCode: onCode, deadline: deadline)
    let command = CloudflareProvisioningCommand(
      executable: node, arguments: [entry] + arguments, directory: home, environment: env,
      stdout: { try await output.append($0, diagnostics: false) },
      stderr: { try await output.append($0, diagnostics: true) })
    do {
      try await withThrowingTaskGroup(of: Void.self) { group in
        group.addTask {
          try Task.checkCancellation()
          try await run(command)
        }
        group.addTask {
          try await Task.sleep(for: .seconds(timeout))
          throw CloudflareProvisioningError.timeout
        }
        if onCode != nil {
          group.addTask {
            for await duration in expiry {
              try await Task.sleep(for: duration)
              throw CloudflareProvisioningError.timeout
            }
            throw CancellationError()
          }
        }
        defer { group.cancelAll() }
        try await group.next()
      }
      return try await output.response()
    } catch {
      try Task.checkCancellation()
      if error as? CloudflareProvisioningError == .timeout {
        throw CloudflareProvisioningError.timeout
      }
      throw onCode == nil ? CloudflareProvisioningError.commandFailed : .loginFailed
    }
  }

  private actor Capture {
    private var data = Response()
    private var onCode: (@Sendable (CloudflareDeviceCode) -> Void)?
    private let deadline: AsyncStream<Duration>.Continuation
    private let limit = Date().addingTimeInterval(300)

    init(
      onCode: (@Sendable (CloudflareDeviceCode) -> Void)?,
      deadline: AsyncStream<Duration>.Continuation
    ) {
      self.onCode = onCode
      self.deadline = deadline
    }

    func append(_ chunk: Data, diagnostics: Bool) throws {
      if !diagnostics {
        guard chunk.count <= 1_048_576 - data.stdout.count else {
          throw CloudflareProvisioningError.invalidResponse
        }
        data.stdout.append(chunk)
        return
      }
      guard chunk.count <= 65_536 - data.stderr.count else {
        throw CloudflareProvisioningError.invalidResponse
      }
      let end = Data(" to approve this request.".utf8)
      let start = max(0, data.stderr.count - end.count + 1)
      data.stderr.append(chunk)
      guard let onCode, let range = data.stderr.range(of: end, in: start..<data.stderr.endIndex)
      else { return }
      let prompt = String(decoding: data.stderr[..<range.upperBound], as: UTF8.self)
      let code = try CloudflareDeviceCode(prompt: prompt, limit: limit)
      self.onCode = nil
      deadline.yield(.seconds(code.expiresAt.timeIntervalSinceNow))
      onCode(code)
    }

    func response() throws -> Response {
      guard onCode == nil else { throw CloudflareProvisioningError.loginFailed }
      return data
    }
  }
}

extension CloudflareDeviceCode {
  fileprivate init(prompt: String, limit: Date) throws {
    let lines = prompt.split(whereSeparator: \.isNewline).map {
      $0.trimmingCharacters(in: .whitespaces)
    }.filter { !$0.isEmpty }.suffix(5)
    let fields = Array(lines)
    guard fields.count == 5, fields[0] == "To authorize cf, please visit:",
      fields[1].wholeMatch(of: #/https:\/\/dash\.cloudflare\.com\/[a-zA-Z0-9_/-]*/#) != nil,
      var url = URLComponents(string: fields[1]), url.host == "dash.cloudflare.com",
      fields[2] == "and enter the code:",
      fields[3].wholeMatch(of: #/[a-zA-Z0-9][a-zA-Z0-9-]{3,15}/#) != nil,
      let time = fields[4].wholeMatch(
        of:
          #/You have (?:(\d{1,2}) minutes?(?: and )?)?(?:(\d{1,3}) seconds?)? to approve this request\./#
      )
    else { throw CloudflareProvisioningError.loginFailed }
    let seconds = (time.1.flatMap { Int($0) } ?? 0) * 60 + (time.2.flatMap { Int($0) } ?? 0)
    url.queryItems = [URLQueryItem(name: "user_code", value: fields[3])]
    guard let link = url.url, seconds > 0, limit > Date() else {
      throw CloudflareProvisioningError.loginFailed
    }
    self.init(
      verificationURL: link, userCode: fields[3],
      expiresAt: min(limit, Date().addingTimeInterval(TimeInterval(seconds))))
  }
}
