// swift-tools-version: 6.2.3

import PackageDescription

let subprocessDependency: Package.Dependency =
  .package(url: "https://github.com/swiftlang/swift-subprocess.git", .upToNextMinor(from: "1.0.2"))

let cryptoDependency: Package.Dependency =
  .package(url: "https://github.com/apple/swift-crypto.git", .upToNextMinor(from: "4.5.2"))

let tomlDependency: Package.Dependency =
  .package(url: "https://github.com/mattt/swift-toml.git", from: "2.0.0")

let yamsDependency: Package.Dependency =
  .package(url: "https://github.com/jpsim/Yams.git", from: "6.2.2")

let grdbDependency: Package.Dependency =
  .package(url: "https://github.com/groue/GRDB.swift.git", from: "7.11.1")

let nioDependency: Package.Dependency =
  .package(url: "https://github.com/apple/swift-nio.git", .upToNextMinor(from: "2.101.2"))

let loggingDependency: Package.Dependency =
  .package(url: "https://github.com/apple/swift-log.git", from: "1.14.0")

let mcpDependency: Package.Dependency =
  .package(
    url: "https://github.com/swift-library/swift-mcp-sdk.git",
    revision: "f98540c1cb2eb11e0a5397114d027240a51b48fd"
  )

// Platform-neutral targets; they build on macOS and on Linux.
let neutralTargets: [Target] =
  [
    .target(
      name: "ComputerMCPPermissions",
      dependencies: [.product(name: "Crypto", package: "swift-crypto")]),
    .testTarget(
      name: "ComputerMCPPermissionsTests", dependencies: ["ComputerMCPPermissions"],
      resources: [.copy("Fixtures")]),
    .executableTarget(
      name: "computer-mcp-execution-bootstrap", path: "Sources/ComputerMCPExecutionBootstrap"),
    .target(name: "ComputerMCPSandbox"),
    .target(
      name: "ComputerMCPEgress",
      dependencies: [
        "ComputerMCPSandbox",
        .product(name: "NIOCore", package: "swift-nio"),
        .product(name: "NIOPosix", package: "swift-nio"),
        .product(name: "NIOConcurrencyHelpers", package: "swift-nio"),
      ]),
    .testTarget(
      name: "ComputerMCPEgressTests",
      dependencies: [
        "ComputerMCPEgress", "ComputerMCPSandbox",
        .product(name: "NIOCore", package: "swift-nio"),
        .product(name: "NIOPosix", package: "swift-nio"),
      ]),
    .testTarget(name: "ComputerMCPSandboxTests", dependencies: ["ComputerMCPSandbox"]),
    .target(
      name: "ComputerMCPCore",
      dependencies: ["ComputerMCPPermissions", .product(name: "Crypto", package: "swift-crypto")]
    ),
    .target(name: "ComputerMCPPlatform", dependencies: ["ComputerMCPCore"]),
    .target(name: "CSystemPOSIX"),
    .target(name: "CSystemZlib", linkerSettings: [.linkedLibrary("z")]),
    .target(
      name: "ComputerMCPPlatformPOSIX",
      dependencies: ["ComputerMCPPlatform", "CSystemPOSIX", "ComputerMCPSandbox"]),
    .target(
      name: "ComputerMCPConfiguration",
      dependencies: [
        "ComputerMCPPermissions",
        "ComputerMCPCore", "ComputerMCPPlatform", .product(name: "TOML", package: "swift-toml"),
      ]
    ),
    .target(
      name: "ComputerMCPWorktrees",
      dependencies: [
        "ComputerMCPPlatformPOSIX", "CSystemZlib",
        .product(name: "Crypto", package: "swift-crypto"),
      ]),
    .testTarget(
      name: "ComputerMCPWorktreesTests",
      dependencies: [
        "ComputerMCPWorktrees", "ComputerMCPPersistence", "ComputerMCPPlatformPOSIX",
        "ComputerMCPTestSupport",
      ]),
    .target(
      name: "ComputerMCPPersistence",
      dependencies: [
        "ComputerMCPWorktrees",
        "ComputerMCPCore", "ComputerMCPPermissions", "ComputerMCPPlatform",
        .product(name: "GRDB", package: "GRDB.swift"),
      ]
    ),
    .target(
      name: "ComputerMCPProcess",
      dependencies: [
        "ComputerMCPPermissions",
        "ComputerMCPConfiguration", "ComputerMCPCore", "ComputerMCPPlatform",
        "ComputerMCPPlatformPOSIX", "ComputerMCPSandbox",
        .product(name: "NIOConcurrencyHelpers", package: "swift-nio"),
      ]
    ),
    .target(
      name: "ComputerMCPToolKit",
      dependencies: [
        "ComputerMCPWorktrees",
        "ComputerMCPCore", "ComputerMCPConfiguration", "ComputerMCPPlatform",
        "ComputerMCPPlatformPOSIX", "ComputerMCPProcess",
      ]
    ),
    .target(
      name: "ComputerMCPToolsFiles",
      dependencies: [
        "ComputerMCPPlatformPOSIX",
        "ComputerMCPToolKit", "ComputerMCPCore", "ComputerMCPConfiguration", "ComputerMCPPlatform",
        .product(name: "Crypto", package: "swift-crypto"),
      ]),
    .testTarget(
      name: "ComputerMCPToolsFilesTests",
      dependencies: [
        "ComputerMCPWorktrees", "CSystemPOSIX",
        "ComputerMCPToolsFiles", "ComputerMCPToolKit", "ComputerMCPCore",
        "ComputerMCPConfiguration", "ComputerMCPPlatform", "ComputerMCPPlatformPOSIX",
        "ComputerMCPProcess", "ComputerMCPTestSupport",
      ]),
    .target(
      name: "ComputerMCPToolsProject",
      dependencies: [
        "ComputerMCPPlatformPOSIX",
        "ComputerMCPToolsFiles", "ComputerMCPToolKit", "ComputerMCPCore",
        "ComputerMCPConfiguration",
        .product(name: "TOML", package: "swift-toml"),
      ]),
    .testTarget(
      name: "ComputerMCPToolsProjectTests",
      dependencies: [
        "ComputerMCPWorktrees",
        "ComputerMCPToolsProject", "ComputerMCPToolsFiles", "ComputerMCPToolKit",
        "ComputerMCPCore", "ComputerMCPConfiguration", "ComputerMCPPlatform",
        "ComputerMCPTestSupport",
      ]),
    .target(
      name: "ComputerMCPToolsMCP",
      dependencies: [
        "ComputerMCPToolKit", "ComputerMCPCore", "ComputerMCPConfiguration",
        "ComputerMCPDownstream",
      ]),
    .testTarget(
      name: "ComputerMCPToolsMCPTests",
      dependencies: [
        "ComputerMCPPermissions",
        "ComputerMCPToolsMCP", "ComputerMCPToolKit", "ComputerMCPCore",
        "ComputerMCPConfiguration", "ComputerMCPDownstream", "ComputerMCPTestSupport",
      ]),
    .target(
      name: "ComputerMCPToolsSystem",
      dependencies: [
        "ComputerMCPToolKit", "ComputerMCPCore", "ComputerMCPConfiguration", "ComputerMCPPlatform",
      ]),
    .testTarget(
      name: "ComputerMCPToolsSystemTests",
      dependencies: [
        "ComputerMCPToolsSystem", "ComputerMCPToolKit", "ComputerMCPCore",
        "ComputerMCPConfiguration", "ComputerMCPPlatform", "ComputerMCPTestSupport",
      ]),
    .target(
      name: "ComputerMCPToolsStructured",
      dependencies: [
        "ComputerMCPPlatformPOSIX",
        "ComputerMCPToolKit", "ComputerMCPCore", "ComputerMCPConfiguration", "ComputerMCPPlatform",
        .product(name: "TOML", package: "swift-toml"),
        .product(name: "Yams", package: "Yams"),
      ]),
    .testTarget(
      name: "ComputerMCPToolsStructuredTests",
      dependencies: [
        "ComputerMCPToolsStructured", "ComputerMCPToolKit", "ComputerMCPCore",
        "ComputerMCPConfiguration", "ComputerMCPProcess",
        "ComputerMCPPlatform", "ComputerMCPTestSupport",
      ]),
    .target(
      name: "ComputerMCPToolsSkills",
      dependencies: [
        "ComputerMCPPlatformPOSIX",
        "ComputerMCPToolKit", "ComputerMCPToolsStructured", "ComputerMCPCore",
        "ComputerMCPConfiguration",
      ]),
    .testTarget(
      name: "ComputerMCPToolsSkillsTests",
      dependencies: [
        "ComputerMCPToolsSkills", "ComputerMCPToolKit", "ComputerMCPCore",
        "ComputerMCPConfiguration",
        "ComputerMCPTestSupport",
      ]),
    .target(
      name: "ComputerMCPAuthorization",
      dependencies: [
        "ComputerMCPCore", .product(name: "Crypto", package: "swift-crypto"),
        .product(name: "NIOCore", package: "swift-nio"),
        .product(name: "NIOPosix", package: "swift-nio"),
      ]),
    .testTarget(
      name: "ComputerMCPAuthorizationTests",
      dependencies: [
        "ComputerMCPAuthorization", "ComputerMCPCore",
        .product(name: "NIOCore", package: "swift-nio"),
        .product(name: "NIOPosix", package: "swift-nio"),
      ]),
    .target(
      name: "ComputerMCPToolsGit",
      dependencies: [
        "ComputerMCPToolKit", "ComputerMCPCore", "ComputerMCPConfiguration", "ComputerMCPPlatform",
      ]),
    .testTarget(
      name: "ComputerMCPToolsGitTests",
      dependencies: [
        "ComputerMCPWorktrees",
        "ComputerMCPToolsGit", "ComputerMCPToolKit", "ComputerMCPCore", "ComputerMCPConfiguration",
        "ComputerMCPPlatform", "ComputerMCPPlatformPOSIX", "ComputerMCPProcess",
        "ComputerMCPTestSupport",
      ]),
    .target(
      name: "ComputerMCPToolsCLI",
      dependencies: [
        "ComputerMCPToolKit", "ComputerMCPCore", "ComputerMCPConfiguration", "ComputerMCPProcess",
        "ComputerMCPPlatform", "ComputerMCPPlatformPOSIX",
        .product(name: "Crypto", package: "swift-crypto"),
      ]),
    .testTarget(
      name: "ComputerMCPToolsCLITests",
      dependencies: [
        "ComputerMCPToolsCLI", "ComputerMCPToolKit", "ComputerMCPCore", "ComputerMCPConfiguration",
        "ComputerMCPPlatform", "ComputerMCPPlatformPOSIX", "ComputerMCPProcess",
        "ComputerMCPPermissions", "ComputerMCPSandbox",
        "ComputerMCPTestSupport", .product(name: "Crypto", package: "swift-crypto"),
      ]),
    .target(
      name: "ComputerMCPToolsShell",
      dependencies: [
        "ComputerMCPToolKit", "ComputerMCPCore", "ComputerMCPConfiguration", "ComputerMCPProcess",
        "ComputerMCPPlatform",
      ]),
    .testTarget(
      name: "ComputerMCPToolsShellTests",
      dependencies: [
        "ComputerMCPToolsShell", "ComputerMCPToolKit", "ComputerMCPCore",
        "ComputerMCPConfiguration", "ComputerMCPPlatform", "ComputerMCPPlatformPOSIX",
        "ComputerMCPProcess", "ComputerMCPTestSupport",
      ]),
    .target(
      name: "ComputerMCPPlugins",
      dependencies: [
        "ComputerMCPPermissions",
        "ComputerMCPCore", "ComputerMCPConfiguration", "ComputerMCPPlatform",
        "ComputerMCPPlatformPOSIX", "ComputerMCPDownstream", "ComputerMCPProcess",
        "ComputerMCPSandbox",
        .product(name: "Crypto", package: "swift-crypto"),
        .product(name: "TOML", package: "swift-toml"),
        .product(name: "NIOConcurrencyHelpers", package: "swift-nio"),
      ]
    ),
    .testTarget(
      name: "ComputerMCPPluginsTests",
      dependencies: [
        "ComputerMCPPlugins", "ComputerMCPCore", "ComputerMCPConfiguration", "ComputerMCPPlatform",
        "ComputerMCPTestSupport", .product(name: "Crypto", package: "swift-crypto"),
      ],
      resources: [.copy("Fixtures")]
    ),
    .target(
      name: "ComputerMCPTransport",
      dependencies: [
        "ComputerMCPCore", "ComputerMCPConfiguration", "ComputerMCPPlatform",
        "ComputerMCPPlatformPOSIX",
        .product(name: "Crypto", package: "swift-crypto"),
        .product(name: "MCP", package: "swift-mcp-sdk"),
        .product(name: "Logging", package: "swift-log"),
        .product(name: "NIOConcurrencyHelpers", package: "swift-nio"),
        .product(name: "NIOCore", package: "swift-nio"),
        .product(name: "NIOPosix", package: "swift-nio"),
      ]
    ),
    .target(
      name: "ComputerMCPDownstream",
      dependencies: [
        "ComputerMCPCore", "ComputerMCPConfiguration", "ComputerMCPPlatform",
        "ComputerMCPPlatformPOSIX", "ComputerMCPProcess", "ComputerMCPTransport",
        .product(name: "Crypto", package: "swift-crypto"),
        .product(name: "MCP", package: "swift-mcp-sdk"),
        .product(name: "Logging", package: "swift-log"),
      ]
    ),
    .testTarget(
      name: "ComputerMCPDownstreamTests",
      dependencies: [
        "ComputerMCPSandbox",
        "ComputerMCPDownstream", "ComputerMCPCore", "ComputerMCPConfiguration",
        "ComputerMCPPlatform",
        "ComputerMCPProcess", "ComputerMCPTestSupport",
        .product(name: "MCP", package: "swift-mcp-sdk"),
      ]
    ),
    .target(
      name: "ComputerMCPGateway",
      dependencies: [
        "ComputerMCPWorktrees",
        "ComputerMCPSandbox", "ComputerMCPEgress",
        "ComputerMCPPermissions",
        "ComputerMCPAuthorization",
        "ComputerMCPPlugins", "ComputerMCPToolsProject", "ComputerMCPConfiguration",
        "ComputerMCPCore", "ComputerMCPPersistence", "ComputerMCPPlatform",
        "ComputerMCPPlatformPOSIX", "ComputerMCPProcess", "ComputerMCPDownstream",
        "ComputerMCPTransport", "ComputerMCPTunnels", "ComputerMCPToolKit",
        .product(name: "Crypto", package: "swift-crypto"),
        .product(name: "GRDB", package: "GRDB.swift"),
        .product(name: "MCP", package: "swift-mcp-sdk"),
        .product(name: "Logging", package: "swift-log"),
        .product(name: "NIOConcurrencyHelpers", package: "swift-nio"),
        .product(name: "NIOCore", package: "swift-nio"),
        .product(name: "NIOHTTP1", package: "swift-nio"),
        .product(name: "NIOPosix", package: "swift-nio"),
      ],
      exclude: ["ComputerMCPGateway.docc"]
    ),
    .testTarget(
      name: "ComputerMCPGatewayTests",
      dependencies: [
        "ComputerMCPWorktrees",
        "ComputerMCPSandbox", "ComputerMCPEgress",
        "ComputerMCPPermissions",
        "ComputerMCPAuthorization",
        "ComputerMCPConfiguration",
        "ComputerMCPCore",
        "ComputerMCPDownstream",
        "ComputerMCPGateway",
        "ComputerMCPPersistence",
        "ComputerMCPPlatform",
        "ComputerMCPPlatformPOSIX",
        "ComputerMCPPlugins",
        "ComputerMCPProcess",
        "ComputerMCPTestSupport",
        "ComputerMCPTransport",
        "ComputerMCPToolKit",
        "ComputerMCPToolsCLI",
        "ComputerMCPToolsFiles",
        "ComputerMCPToolsGit",
        "ComputerMCPToolsMCP",
        "ComputerMCPToolsShell",
        "ComputerMCPToolsSystem",
        "ComputerMCPToolsProject",
        "ComputerMCPToolsStructured",
        "ComputerMCPToolsSkills",
        .product(name: "Crypto", package: "swift-crypto"),
        .product(name: "GRDB", package: "GRDB.swift"),
        .product(name: "MCP", package: "swift-mcp-sdk"),
        .product(name: "NIOConcurrencyHelpers", package: "swift-nio"),
        .product(name: "NIOCore", package: "swift-nio"),
        .product(name: "NIOHTTP1", package: "swift-nio"),
        .product(name: "NIOPosix", package: "swift-nio"),
      ]
    ),
    .target(
      name: "ComputerMCPControlPlane",
      dependencies: [
        "ComputerMCPPermissions",
        "ComputerMCPAuthorization",
        "ComputerMCPGateway", "ComputerMCPPlugins", "ComputerMCPToolsProject",
        "ComputerMCPDownstream", "ComputerMCPConfiguration", "ComputerMCPCore",
        "ComputerMCPPersistence", "ComputerMCPPlatform", "ComputerMCPPlatformPOSIX",
        "ComputerMCPProcess", "ComputerMCPTransport", "ComputerMCPTunnels",
        .product(name: "Crypto", package: "swift-crypto"),
        .product(name: "MCP", package: "swift-mcp-sdk"),
      ]
    ),
    .testTarget(
      name: "ComputerMCPControlPlaneTests",
      dependencies: [
        "ComputerMCPPermissions",
        "ComputerMCPAuthorization", "ComputerMCPConfiguration",
        "ComputerMCPDownstream", "ComputerMCPProcess",
        "ComputerMCPControlPlane", "ComputerMCPGateway", "ComputerMCPCore",
        "ComputerMCPPersistence", .product(name: "GRDB", package: "GRDB.swift"),
        "ComputerMCPPlatform", "ComputerMCPPlatformPOSIX", "ComputerMCPTunnels",
        "ComputerMCPTestSupport", "ComputerMCPWorktrees",
      ]
    ),
    .target(
      name: "ComputerMCPTunnels",
      dependencies: [
        "ComputerMCPCore", "ComputerMCPConfiguration", "ComputerMCPPlatform",
        "ComputerMCPProcess",
      ]
    ),
    .testTarget(
      name: "ComputerMCPTunnelsTests",
      dependencies: [
        "ComputerMCPTunnels", "ComputerMCPCore", "ComputerMCPConfiguration",
        "ComputerMCPPlatform", "ComputerMCPProcess", "ComputerMCPTestSupport",
      ]
    ),
    .target(
      name: "ComputerMCPFixtureSupport",
      dependencies: ["ComputerMCPPersistence", "ComputerMCPPlatform", "ComputerMCPTunnels"],
      path: "Tests/ComputerMCPFixtureSupport"),
    .target(
      name: "ComputerMCPTestSupport",
      dependencies: [
        "ComputerMCPFixtureSupport",
        "ComputerMCPCore", "ComputerMCPPlatform", "ComputerMCPProcess", "ComputerMCPSandbox",
        "ComputerMCPPersistence", "ComputerMCPPlatformPOSIX",
        "ComputerMCPConfiguration", "ComputerMCPTunnels", "ComputerMCPPlugins",
        .product(name: "Crypto", package: "swift-crypto"),
      ],
      path: "Tests/ComputerMCPTestSupport", resources: [.copy("Fixtures")]),
    .target(
      name: "ComputerMCPCatalogHTTPTestSupport",
      dependencies: ["ComputerMCPPlugins"],
      path: "Tests/ComputerMCPCatalogHTTPTestSupport"),
    .testTarget(
      name: "ComputerMCPTransportTests",
      dependencies: [
        "ComputerMCPTransport", "ComputerMCPCore", "ComputerMCPTestSupport",
        .product(name: "MCP", package: "swift-mcp-sdk"),
        .product(name: "Logging", package: "swift-log"),
      ]
    ),
    .testTarget(
      name: "ComputerMCPCoreTests",
      dependencies: ["ComputerMCPCore", "ComputerMCPPermissions", "ComputerMCPTestSupport"]),
    .testTarget(
      name: "ComputerMCPPlatformTests",
      dependencies: ["ComputerMCPPlatform", "ComputerMCPTestSupport"]
    ),
    .testTarget(
      name: "ComputerMCPToolKitTests",
      dependencies: [
        "ComputerMCPToolKit", "ComputerMCPConfiguration", "ComputerMCPCore", "ComputerMCPPlatform",
        "ComputerMCPPlatformPOSIX", "ComputerMCPProcess", "ComputerMCPSandbox",
        "ComputerMCPTestSupport",
      ]
    ),
    .testTarget(
      name: "ComputerMCPPlatformPOSIXTests",
      dependencies: ["ComputerMCPPlatform", "ComputerMCPPlatformPOSIX", "ComputerMCPSandbox"]
    ),
    .testTarget(
      name: "ComputerMCPPersistenceTests",
      dependencies: [
        "ComputerMCPWorktrees",
        "ComputerMCPPermissions", "ComputerMCPPlatform", "ComputerMCPCore",
        "ComputerMCPPersistence", "ComputerMCPPlatformPOSIX",
        .product(name: "GRDB", package: "GRDB.swift"),
      ],
      resources: [.copy("Fixtures")]
    ),
    .testTarget(
      name: "ComputerMCPProcessTests",
      dependencies: [
        "ComputerMCPPermissions", "ComputerMCPSandbox",
        "ComputerMCPConfiguration", "ComputerMCPCore", "ComputerMCPPlatform",
        "ComputerMCPPlatformPOSIX", "ComputerMCPProcess", "ComputerMCPTestSupport",
      ]
    ),
    .testTarget(
      name: "ComputerMCPConfigurationTests",
      dependencies: [
        "ComputerMCPPermissions",
        "ComputerMCPConfiguration", "ComputerMCPCore", "ComputerMCPPlatform",
        "ComputerMCPTestSupport",
      ]
    ),
  ]

#if os(macOS)
  let package = Package(
    name: "computer-mcp",
    defaultLocalization: "en",
    platforms: [
      .macOS(.v15)
    ],
    products: [
      .executable(
        name: "computer-mcp",
        targets: ["computer-mcp"]
      ),
      .executable(
        name: "ComputerMCPApp",
        targets: ["ComputerMCPApp"]
      ),
    ],
    dependencies: [
      .package(url: "https://github.com/apple/swift-argument-parser", from: "1.8.2"),
      loggingDependency,
      nioDependency,
      subprocessDependency,
      cryptoDependency,
      grdbDependency,
      yamsDependency,
      tomlDependency,
      mcpDependency,
    ],
    targets: neutralTargets + [
      .target(
        name: "ComputerMCPDarwinTestSupport",
        dependencies: [
          "ComputerMCPProcess", "ComputerMCPPlatformDarwin", "ComputerMCPTestSupport",
        ],
        path: "Tests/ComputerMCPDarwinTestSupport"),
      .systemLibrary(name: "CSystemArchive"),
      .target(name: "CDarwinExecution"),
      .executableTarget(
        name: "ComputerMCPExecutionProbe",
        dependencies: [
          "ComputerMCPSandbox", "ComputerMCPProcess", "ComputerMCPPlatformDarwin",
          .product(name: "Subprocess", package: "swift-subprocess"),
        ], path: "Tests/ComputerMCPExecutionProbe"),
      .target(
        name: "ComputerMCPPlatformDarwin",
        dependencies: [
          "CDarwinExecution", "CSystemArchive", "ComputerMCPCore", "ComputerMCPPlatform",
          "ComputerMCPPlatformPOSIX",
          "ComputerMCPSandbox", .product(name: "Subprocess", package: "swift-subprocess"),
        ]
      ),
      .target(
        name: "ComputerMCPComputerUse",
        dependencies: ["ComputerMCPCore", "ComputerMCPPlatform"]
      ),
      .testTarget(
        name: "ComputerMCPComputerUseTests",
        dependencies: [
          "ComputerMCPComputerUse", "ComputerMCPCore", "ComputerMCPPlatform",
          "ComputerMCPTestSupport",
        ]
      ),
      .target(
        name: "ComputerMCPMacOS",
        dependencies: [
          "ComputerMCPEgress",
          "ComputerMCPPlugins",
          "ComputerMCPComputerUse",
          "ComputerMCPToolsShell",
          "ComputerMCPToolsCLI",
          "ComputerMCPToolsGit",
          "ComputerMCPToolsStructured",
          "ComputerMCPToolsSkills",
          "ComputerMCPToolsFiles",
          "ComputerMCPToolsProject",
          "ComputerMCPToolsSystem",
          "ComputerMCPToolsMCP",
          "ComputerMCPDownstream",
          "ComputerMCPControlPlane", "ComputerMCPGateway", "ComputerMCPConfiguration",
          "ComputerMCPCore",
          "ComputerMCPPlatform",
          "ComputerMCPPersistence", "ComputerMCPPlatformDarwin", "ComputerMCPProcess",
          "ComputerMCPTransport",
          "ComputerMCPTunnels", "ComputerMCPToolKit",
        ]
      ),
      .executableTarget(
        name: "computer-mcp",
        dependencies: [
          "ComputerMCPPlugins", "ComputerMCPPlatformDarwin",
          "ComputerMCPToolsCLI",
          "ComputerMCPControlPlane", "ComputerMCPGateway",
          "ComputerMCPMacOS",
          "ComputerMCPConfiguration",
          "ComputerMCPCore",
          "ComputerMCPPersistence",
          "ComputerMCPPlatform",
          "ComputerMCPProcess",
          "ComputerMCPTransport",
          "ComputerMCPTunnels",
          .product(name: "ArgumentParser", package: "swift-argument-parser"),
        ]
      ),
      .executableTarget(
        name: "ComputerMCPApp",
        dependencies: [
          "ComputerMCPAuthorization",
          "ComputerMCPPlugins",
          "ComputerMCPComputerUse",
          "ComputerMCPToolsSkills",
          "ComputerMCPDownstream",
          "ComputerMCPControlPlane", "ComputerMCPGateway", "ComputerMCPMacOS",
          "ComputerMCPConfiguration",
          "ComputerMCPCore",
          "ComputerMCPPlatform",
          "ComputerMCPPlatformDarwin", "ComputerMCPProcess",
          "ComputerMCPTunnels",
        ],
        exclude: ["Resources/Localizable.xcstrings"],
        // Copy the generated tables intact to preserve the locale directory names in native builds.
        resources: [
          .copy("Resources/en.lproj"),
          .copy("Resources/zh-Hans.lproj"),
        ]
      ),
      .target(
        name: "ComputerMCPMacOSTestSupport",
        dependencies: [
          "ComputerMCPConfiguration", "ComputerMCPControlPlane", "ComputerMCPCore",
          "ComputerMCPFixtureSupport", "ComputerMCPGateway", "ComputerMCPMacOS",
          "ComputerMCPPersistence", "ComputerMCPPlatform", "ComputerMCPPlatformDarwin",
          "ComputerMCPPlugins", "ComputerMCPProcess", "ComputerMCPSandbox",
          "ComputerMCPTunnels",
        ],
        path: "Tests/ComputerMCPMacOSTestSupport"),
      .executableTarget(
        name: "computer-mcp-plugin-smoke",
        dependencies: [
          "ComputerMCPConfiguration", "ComputerMCPControlPlane", "ComputerMCPCore",
          "ComputerMCPGateway", "ComputerMCPMacOSTestSupport", "ComputerMCPPermissions",
          "ComputerMCPPlatform", "ComputerMCPPlatformDarwin", "ComputerMCPPlugins",
          "ComputerMCPProcess", "ComputerMCPTransport",
        ],
        path: "Tests/ComputerMCPPluginSmoke"),
      .testTarget(
        name: "ComputerMCPMacOSTests",
        dependencies: [
          "ComputerMCPMacOSTestSupport",
          "ComputerMCPCatalogHTTPTestSupport",
          "ComputerMCPWorktrees",
          "ComputerMCPSandbox", "ComputerMCPPermissions",
          "computer-mcp", "computer-mcp-execution-bootstrap",
          "ComputerMCPComputerUse",
          "ComputerMCPControlPlane",
          "ComputerMCPConfiguration",
          "ComputerMCPCore",
          "ComputerMCPDownstream",
          "ComputerMCPGateway",
          "ComputerMCPMacOS",
          "ComputerMCPPersistence",
          "ComputerMCPPlatform",
          "ComputerMCPPlatformDarwin",
          "ComputerMCPPlatformPOSIX",
          "ComputerMCPPlugins",
          "ComputerMCPProcess",
          "ComputerMCPTestSupport",
          "ComputerMCPToolKit",
          "ComputerMCPToolsCLI",
          "ComputerMCPToolsFiles",
          "ComputerMCPToolsSystem",
          "ComputerMCPToolsGit",
          "ComputerMCPToolsMCP",
          "ComputerMCPToolsShell",
          "ComputerMCPToolsSkills",
          "ComputerMCPToolsStructured",
          "ComputerMCPToolsProject",
          "ComputerMCPTransport",
          "ComputerMCPTunnels",
          .product(name: "Crypto", package: "swift-crypto"),
          .product(name: "GRDB", package: "GRDB.swift"),
          .product(name: "MCP", package: "swift-mcp-sdk"),
          .product(name: "NIOConcurrencyHelpers", package: "swift-nio"),
          .product(name: "ArgumentParser", package: "swift-argument-parser"),
        ],
        resources: [.copy("Fixtures")]
      ),
      .testTarget(
        name: "ComputerMCPControlPlaneDarwinTests",
        dependencies: [
          "ComputerMCPControlPlane", "ComputerMCPComputerUse", "ComputerMCPGateway",
          "ComputerMCPCore", "ComputerMCPTransport", "ComputerMCPTestSupport",
        ]
      ),
      .testTarget(
        name: "ComputerMCPGatewayDarwinTests",
        dependencies: [
          "ComputerMCPCore",
          "ComputerMCPGateway",
          "ComputerMCPPlatform",
          "ComputerMCPProcess",
          "ComputerMCPTestSupport",
        ]
      ),
      .testTarget(
        name: "ComputerMCPPlatformDarwinTests",
        dependencies: [
          .product(name: "NIOCore", package: "swift-nio"),
          "ComputerMCPCore", "ComputerMCPPlatform", "ComputerMCPPlatformDarwin",
          "ComputerMCPSandbox", "ComputerMCPEgress", "ComputerMCPProcess",
          "ComputerMCPExecutionProbe", "computer-mcp-execution-bootstrap", "ComputerMCPTestSupport",
        ], resources: [.copy("Fixtures")]
      ),
      .testTarget(
        name: "ComputerMCPToolsFilesDarwinTests",
        dependencies: [
          "ComputerMCPToolsFiles", "ComputerMCPToolKit", "ComputerMCPCore",
          "ComputerMCPConfiguration", "ComputerMCPPlatformDarwin", "ComputerMCPProcess",
          "ComputerMCPTestSupport",
        ]),
      .testTarget(
        name: "ComputerMCPToolsProjectDarwinTests",
        dependencies: [
          "ComputerMCPToolsProject", "ComputerMCPToolKit", "ComputerMCPCore",
          "ComputerMCPPlatform",
          "ComputerMCPConfiguration", "ComputerMCPPlatformDarwin", "ComputerMCPTestSupport",
        ]),
      .testTarget(
        name: "ComputerMCPToolsSystemDarwinTests",
        dependencies: [
          "ComputerMCPToolsSystem", "ComputerMCPToolKit", "ComputerMCPCore",
          "ComputerMCPConfiguration", "ComputerMCPPlatformDarwin", "ComputerMCPTestSupport",
        ]),
      .testTarget(
        name: "ComputerMCPToolsStructuredDarwinTests",
        dependencies: [
          "ComputerMCPToolsStructured",
          "ComputerMCPToolKit", "ComputerMCPCore",
          "ComputerMCPConfiguration", "ComputerMCPPlatformDarwin", "ComputerMCPTestSupport",
        ]),
      .testTarget(
        name: "ComputerMCPPluginsDarwinTests",
        dependencies: [
          "ComputerMCPCatalogHTTPTestSupport",
          "ComputerMCPPlugins", "ComputerMCPCore", "ComputerMCPConfiguration",
          "ComputerMCPPlatform",
          "ComputerMCPPlatformDarwin", "ComputerMCPProcess", "ComputerMCPTransport",
          "ComputerMCPTestSupport",
          .product(name: "MCP", package: "swift-mcp-sdk"),
        ]
      ),
      .testTarget(
        name: "ComputerMCPAppTests",
        dependencies: [
          "ComputerMCPAuthorization",
          "ComputerMCPCatalogHTTPTestSupport",
          "ComputerMCPPlugins",
          "ComputerMCPApp", "ComputerMCPControlPlane", "ComputerMCPGateway",
          "ComputerMCPMacOS",
          "ComputerMCPConfiguration",
          "ComputerMCPCore",
          "ComputerMCPPlatform", "ComputerMCPPlatformDarwin", "ComputerMCPProcess",
          "ComputerMCPTransport",
          "ComputerMCPTunnels",
          "ComputerMCPTestSupport",
        ]
      ),
    ]
  )
  for target in package.targets where target.type == .test {
    target.dependencies.append("ComputerMCPDarwinTestSupport")
    if target.name == "ComputerMCPGatewayTests" {
      target.dependencies.append("ComputerMCPPlatformDarwin")
    }
  }
#elseif os(Linux)
  for target in neutralTargets where target.name == "ComputerMCPTestSupport" {
    target.dependencies.append("computer-mcp-execution-bootstrap")
  }
  let package = Package(
    name: "computer-mcp",
    dependencies: [
      cryptoDependency, grdbDependency, nioDependency, subprocessDependency,
      tomlDependency, yamsDependency, loggingDependency, mcpDependency,
    ],
    targets: neutralTargets
  )

#else
  #error("Computer MCP supports package manifests on macOS and Linux.")
#endif
