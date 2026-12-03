import ComputerMCPTunnels

package struct FixedOpenAITunnelHTTPProxyResolver: OpenAITunnelHTTPProxyResolving {
  package var value: String?

  package init(value: String? = nil) {
    self.value = value
  }

  package func systemHTTPProxy() -> String? {
    value
  }
}
