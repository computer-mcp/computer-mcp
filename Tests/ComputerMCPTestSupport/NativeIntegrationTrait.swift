import Testing

package var nativeSandboxAvailable: Bool {
  #if os(macOS)
    true
  #else
    false
  #endif
}

/// A native function acquires one permit before Swift Testing starts any case
/// deadlines. Its cases run in sequence while independent functions can overlap.
package struct NativeIntegrationTrait: TestTrait, SuiteTrait, TestScoping {
  package var isRecursive: Bool { true }

  package func scopeProvider(for test: Test, testCase: Test.Case?) -> Self? {
    testCase == nil && !test.isSuite ? self : nil
  }

  package func provideScope(
    for test: Test, testCase: Test.Case?, performing function: @Sendable () async throws -> Void
  ) async throws {
    let capacity = NativeIntegrationCapacity.shared
    await capacity.acquire()
    do {
      try Task.checkCancellation()
      if test.isParameterized {
        try await ParallelizationTrait.serialized.provideScope(
          for: test, testCase: testCase, performing: function)
      } else {
        try await function()
      }
    } catch {
      await capacity.release()
      throw error
    }
    await capacity.release()
  }
}

extension Trait where Self == NativeIntegrationTrait {
  package static var nativeIntegration: Self { .init() }
}

private actor NativeIntegrationCapacity {
  static let shared = NativeIntegrationCapacity()
  private var available = 4
  private var waiters: [CheckedContinuation<Void, Never>] = []

  func acquire() async {
    if available > 0 {
      available -= 1
    } else {
      await withCheckedContinuation { waiters.append($0) }
    }
  }

  func release() {
    if waiters.isEmpty {
      available += 1
    } else {
      waiters.removeFirst().resume()
    }
  }
}
