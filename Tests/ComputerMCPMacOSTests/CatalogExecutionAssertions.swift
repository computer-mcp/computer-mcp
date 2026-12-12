import Darwin
import Foundation
import Testing

@testable import ComputerMCPGateway

func expectCatalogExecutionsReleased(database: GatewayDatabase, providerHome: URL) throws {
  let pids = try FileManager.default.contentsOfDirectory(atPath: providerHome.path)
    .filter { $0.hasPrefix("pid-") }.compactMap { Int32($0.dropFirst(4)) }
  try expectCatalogExecutionsReleased(database: database, pids: pids)
}

func expectCatalogExecutionsReleased(database: GatewayDatabase, pids: [Int32]) throws {
  #expect(!pids.isEmpty)
  let records = try database.configuredPermissionStore().readWithDatabase { database, _ in
    try ExecutionRuntimeRecord.all(database)
  }
  for pid in pids {
    #expect(kill(pid, 0) == -1 && errno == ESRCH, "Catalog process \(pid) must be joined")
    let matches = records.filter { record in
      record.children.values.contains { $0.recovery?.root.processID == pid }
    }
    #expect(!matches.isEmpty, "Catalog process \(pid) must have an execution receipt")
    for record in matches {
      #expect(record.admissionFinished && record.completed)
      #expect(record.children.values.allSatisfy { $0.completed && $0.released })
      #expect(record.scratchDirectory == nil)
    }
  }
}
