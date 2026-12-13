import ComputerMCPCore
import Foundation
import MCP

extension JSONValue {
  package var sdkValue: MCP.Value {
    switch self {
    case .string(let value):
      return .string(value)
    case .integer(let value):
      return .int(Int(value))
    case .number(let value):
      let rounded = value.rounded()
      if rounded.isFinite,
        rounded == value,
        rounded >= Double(Int.min),
        rounded < -Double(Int.min)
      {
        return .int(Int(rounded))
      }
      return .double(value)
    case .bool(let value):
      return .bool(value)
    case .object(let value):
      return .object(value.mapValues(\.sdkValue))
    case .array(let value):
      return .array(value.map(\.sdkValue))
    case .null:
      return .null
    }
  }

  package init(sdkValue: MCP.Value) {
    switch sdkValue {
    case .null:
      self = .null
    case .bool(let value):
      self = .bool(value)
    case .int(let value):
      self = .integer(Int64(value))
    case .double(let value):
      self = .number(value)
    case .string(let value):
      self = .string(value)
    case .array(let value):
      self = .array(value.map(JSONValue.init(sdkValue:)))
    case .object(let value):
      self = .object(value.mapValues(JSONValue.init(sdkValue:)))
    }
  }
}

extension MCPTool {
  package var sdkTool: MCP.Tool {
    MCP.Tool(
      name: name,
      description: description,
      inputSchema: inputSchema.sdkValue,
      title: title,
      annotations: annotations?.sdkAnnotations ?? [],
      outputSchema: outputSchema?.sdkValue,
      meta: exportedMetadata?.sdkMetadata
    )
  }
}

extension MCPToolAnnotations {
  package var sdkAnnotations: MCP.Tool.Annotations {
    MCP.Tool.Annotations(
      readOnlyHint: readOnlyHint,
      destructiveHint: destructiveHint,
      idempotentHint: idempotentHint,
      openWorldHint: openWorldHint
    )
  }
}

extension JSONValue {
  package var sdkMetadata: MCP.Metadata? {
    guard let object = objectValue else {
      return nil
    }
    return MCP.Metadata(fields: object.mapValues(\.sdkValue))
  }
}

extension JSONValue {
  package static func sdkToolResult(_ result: MCP.CallTool.Result) throws -> JSONValue {
    try validateResultType(result.resultType)
    return try sdkToolResult(
      content: result.content, structuredContent: result.structuredContent,
      isError: result.isError, meta: result.meta)
  }

  package static func sdkToolResult(
    content: [MCP.Tool.Content],
    structuredContent: MCP.Value?,
    isError: Bool?,
    meta: MCP.Metadata?
  ) throws -> JSONValue {
    try validateContent(content)
    var object: [String: JSONValue] = [
      "content": .array(try content.map { try JSONValue.encoded($0) }),
      "isError": isError.map(JSONValue.bool) ?? .null,
    ]
    if let structuredContent {
      object["structuredContent"] = JSONValue(sdkValue: structuredContent)
    }
    if let meta {
      object["_meta"] = .object(meta.fields.mapValues(JSONValue.init(sdkValue:)))
    }
    return .object(object)
  }

  package func sdkCallToolResult() throws -> MCP.CallTool.Result {
    let object = objectValue
    if object?["content"]?.arrayValue != nil {
      var result = try JSONDecoder().decode(
        MCP.CallTool.Result.self, from: JSONEncoder().encode(self))
      try Self.validateResultType(result.resultType)
      try Self.validateContent(result.content)
      if object?["structuredContent"] == .null { result.structuredContent = .null }
      return result
    }

    return MCP.CallTool.Result(
      content: [.text(encodedText())],
      structuredContent: object?["structuredContent"]?.sdkValue,
      isError: object?["isError"]?.boolValue ?? false,
      meta: object?["_meta"]?.sdkMetadata
    )
  }

  private static func validateResultType(_ type: MCP.ResultType) throws {
    // Task and input-required results can have empty content and a false error flag.
    guard type == .complete else {
      throw DecodingError.dataCorrupted(
        .init(codingPath: [], debugDescription: "Expected a completed MCP tool result."))
    }
  }

  private static func validateContent(_ content: [MCP.Tool.Content]) throws {
    // The SDK retains unknown blocks. The host must reject the entire result in either direction.
    for case .unknown in content {
      throw DecodingError.dataCorrupted(
        .init(codingPath: [], debugDescription: "Unknown MCP tool content type."))
    }
  }

  private func encodedText() -> String {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    guard let data = try? encoder.encode(self) else {
      return "\(self)"
    }
    return String(decoding: data, as: UTF8.self)
  }
}
