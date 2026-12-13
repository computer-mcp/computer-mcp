/// The active HTTP origin belongs to a single tunnel run.
package protocol HTTPOriginLifecycle: Sendable {
  func hasRejectedCredential() async -> Bool
  func stop() async
}
