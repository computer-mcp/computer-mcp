import ComputerMCPCore

extension ProjectToolProvider {
  static func toolDefinitions(toolMeta: JSONValue?) -> [ToolDefinition] {
    func readOnlyTool(
      name: String, title: String? = nil, description: String, inputSchema: JSONValue,
      paths: [ToolRequirement.Path]
    ) -> ToolDefinition {
      ToolDefinition(
        tool: MCPTool(
          name: name,
          title: title,
          description: description,
          inputSchema: inputSchema,
          annotations: MCPToolAnnotations(
            readOnlyHint: true, destructiveHint: false, openWorldHint: false),
          meta: toolMeta
        ),
        capability: CapabilityDescriptor(
          id: name, risk: .readOnly,
          requirement: .init(access: .read, paths: paths),
          projectRequirement: .required,
          localOnly: false, usesNetwork: false
        )
      )
    }

    return [
      readOnlyTool(
        name: "project.info",
        description:
          "Return a non-secret summary of the configured gateway project, policy, and providers.",
        inputSchema: objectSchema(),
        paths: [.project(.read)]
      ),
      readOnlyTool(
        name: "project.status",
        description:
          "Return read-only project root status, bounded top-level entry counts, and local VCS marker presence without reading file contents.",
        inputSchema: objectSchema(
          properties: [
            "include_hidden": boolSchema("Whether to include hidden top-level entries."),
            "max_entries": integerSchema(
              "Maximum top-level entries to scan before truncating. Defaults to 5000."),
          ]
        ),
        paths: [.project(.read)]
      ),
      readOnlyTool(
        name: "project.manifests",
        description:
          "Return existence/type metadata for a fixed catalog of common project manifest and config markers without reading file contents or inferring project type.",
        inputSchema: objectSchema(
          properties: [
            "include_missing": boolSchema(
              "Whether to include catalog entries that do not exist. Defaults to false."),
            "max_results": integerSchema(
              "Maximum catalog entries to return before truncating. Defaults to the catalog size."
            ),
          ]
        ),
        paths: [.project(.read)]
      ),
      readOnlyTool(
        name: "project.recent_files",
        description:
          "Return a bounded list of recently modified regular files under the configured project using filesystem metadata only. This does not read file contents, run Git, or infer project semantics.",
        inputSchema: objectSchema(
          properties: [
            "include_hidden": boolSchema(
              "Whether to include hidden files and directories. Defaults to false."),
            "max_results": integerSchema(
              "Maximum recent files to return after sorting. Defaults to 25."),
            "max_scan_entries": integerSchema(
              "Maximum filesystem entries to scan before truncating. Defaults to 10000."),
          ]
        ),
        paths: [.project(.read)]
      ),
      readOnlyTool(
        name: "project.directory_stats",
        description:
          "Return bounded directory-level shape statistics grouped by the first child under a project-contained path. Counts files, directories, symlinks, bytes, and common project file categories using metadata only. This does not read file contents, infer architecture, or run tools.",
        inputSchema: objectSchema(
          properties: [
            "path": stringSchema(
              "Optional project-relative directory path. Defaults to project root."),
            "include_hidden": boolSchema(
              "Whether to include hidden files and directories. Defaults to false."),
            "max_depth": integerSchema("Optional recursive depth per group. Defaults to 4."),
            "max_results": integerSchema(
              "Maximum directory groups to return after sorting. Defaults to 100."),
            "max_scan_entries": integerSchema(
              "Maximum filesystem entries to scan before truncating. Defaults to 20000."),
          ]
        ),
        paths: [.init("path", .listDirectory, defaultToProject: true)]
      ),
      readOnlyTool(
        name: "project.artifact_directories",
        description:
          "Return a bounded metadata-only list of common generated, build output, cache, dependency install, coverage, and temporary directories under a project-contained path. This does not read contents, run cleanup commands, or delete anything.",
        inputSchema: objectSchema(
          properties: [
            "path": stringSchema(
              "Optional project-relative directory path. Defaults to project root."),
            "include_hidden": boolSchema(
              "Whether to include hidden artifact/cache directories such as .build and .cache. Defaults to true."
            ),
            "max_depth": integerSchema("Optional recursive depth. Defaults to 8."),
            "max_results": integerSchema(
              "Maximum directories to return after sorting. Defaults to 200."),
            "max_scan_entries": integerSchema(
              "Maximum filesystem entries to scan before truncating. Defaults to 20000."),
          ]
        ),
        paths: [.init("path", .read, defaultToProject: true)]
      ),
      readOnlyTool(
        name: "project.empty_directories",
        description:
          "Return a bounded list of actually empty directories under a project-contained path using filesystem metadata only. This does not delete directories, run cleanup commands, or treat directories containing hidden entries as empty.",
        inputSchema: objectSchema(
          properties: [
            "path": stringSchema(
              "Optional project-relative directory path. Defaults to project root."),
            "include_hidden": boolSchema(
              "Whether to include hidden directories in traversal/results. Defaults to false."
            ),
            "max_depth": integerSchema("Optional recursive depth. Defaults to 8."),
            "max_results": integerSchema(
              "Maximum empty directories to return after sorting. Defaults to 200."),
            "max_scan_entries": integerSchema(
              "Maximum filesystem entries to scan before truncating. Defaults to 20000."),
          ]
        ),
        paths: [.init("path", .listDirectory, defaultToProject: true)]
      ),
      readOnlyTool(
        name: "project.git_changes",
        description:
          "Return structured project-relative Git working tree change entries using fixed git status porcelain output through the registered git CLI provider. This does not read file contents, run diff, or infer tasks.",
        inputSchema: objectSchema(
          properties: [
            "paths": stringArraySchema(
              "Optional literal project-relative paths passed after --."),
            "max_results": integerSchema(
              "Maximum change entries to return after parsing. Defaults to 200."),
            "timeout_ms": integerSchema("Optional timeout in milliseconds."),
          ]
        ),
        paths: [.init("paths[]", .read, defaultToProject: true)]
      ),
      readOnlyTool(
        name: "project.file_types",
        description:
          "Return a bounded extension histogram for regular files under the configured project using filesystem metadata only. This does not read file contents or infer project semantics.",
        inputSchema: objectSchema(
          properties: [
            "include_hidden": boolSchema(
              "Whether to include hidden files and directories. Defaults to false."),
            "max_groups": integerSchema(
              "Maximum extension groups to return after sorting. Defaults to 50."),
            "max_scan_entries": integerSchema(
              "Maximum filesystem entries to scan before truncating. Defaults to 10000."),
          ]
        ),
        paths: [.project(.read)]
      ),
      readOnlyTool(
        name: "project.large_files",
        description:
          "Return a bounded list of largest regular files under the configured project using filesystem metadata only. This does not read file contents, delete files, or run cleanup commands.",
        inputSchema: objectSchema(
          properties: [
            "include_hidden": boolSchema(
              "Whether to include hidden files and directories. Defaults to false."),
            "max_results": integerSchema(
              "Maximum files to return after sorting by size. Defaults to 25."),
            "max_scan_entries": integerSchema(
              "Maximum filesystem entries to scan before truncating. Defaults to 10000."),
          ]
        ),
        paths: [.project(.read)]
      ),
      readOnlyTool(
        name: "project.symlinks",
        description:
          "Return a bounded list of symbolic links under the configured project, including raw destinations and target containment metadata. This does not read target contents or follow links for execution.",
        inputSchema: objectSchema(
          properties: [
            "include_hidden": boolSchema(
              "Whether to include hidden files and directories. Defaults to false."),
            "max_results": integerSchema(
              "Maximum symlinks to return after sorting by project path. Defaults to 100."),
            "max_scan_entries": integerSchema(
              "Maximum filesystem entries to scan before truncating. Defaults to 10000."),
          ]
        ),
        paths: [.project(.read)]
      ),
      readOnlyTool(
        name: "project.executable_files",
        description:
          "Return a bounded list of executable regular files under the configured project using filesystem metadata only. This does not read file contents, infer script language, or execute files.",
        inputSchema: objectSchema(
          properties: [
            "include_hidden": boolSchema(
              "Whether to include hidden files and directories. Defaults to false."),
            "max_results": integerSchema(
              "Maximum executable files to return after sorting by project path. Defaults to 100."
            ),
            "max_scan_entries": integerSchema(
              "Maximum filesystem entries to scan before truncating. Defaults to 10000."),
          ]
        ),
        paths: [.project(.read)]
      ),
      readOnlyTool(
        name: "project.todos",
        description:
          "Search the configured project for common TODO-style marker tokens using bounded UTF-8 file reads. This returns mechanical line matches and does not summarize, infer priority, or execute commands.",
        inputSchema: objectSchema(
          properties: [
            "path": stringSchema(
              "Optional project-relative file or directory path. Defaults to project root."
            ),
            "markers": stringArraySchema(
              "Optional literal marker tokens to search for. Defaults to TODO, FIXME, HACK, and XXX."
            ),
            "case_sensitive": boolSchema(
              "Whether marker matching is case-sensitive. Defaults to false."),
            "include_hidden": boolSchema(
              "Whether to include hidden files and directories. Defaults to false."),
            "max_depth": integerSchema("Optional recursive depth. Defaults to 8."),
            "max_files": integerSchema("Optional scanned file cap. Defaults to 500."),
            "max_matches": integerSchema("Optional match cap. Defaults to 100."),
            "max_bytes_per_file": integerSchema(
              "Optional per-file read cap in bytes. Defaults to 1048576."),
          ]
        ),
        paths: [.init("path", .read, defaultToProject: true)]
      ),
      readOnlyTool(
        name: "project.env_files",
        description:
          "Find project env files such as .env and .env.local and return only variable key metadata. Values are always redacted and never returned.",
        inputSchema: objectSchema(
          properties: [
            "path": stringSchema(
              "Optional project-relative file or directory path. Defaults to project root."
            ),
            "include_hidden_directories": boolSchema(
              "Whether to recurse into hidden directories. Defaults to false."),
            "max_depth": integerSchema("Optional recursive depth. Defaults to 6."),
            "max_files": integerSchema("Optional env file cap. Defaults to 100."),
            "max_keys_per_file": integerSchema(
              "Optional key cap per env file. Defaults to 200."),
            "max_bytes_per_file": integerSchema(
              "Optional per-file read cap in bytes. Defaults to 262144."),
            "max_scan_entries": integerSchema(
              "Maximum filesystem entries to scan before truncating. Defaults to 20000."),
          ]
        ),
        paths: [.init("path", .read, defaultToProject: true)]
      ),
      readOnlyTool(
        name: "project.dependency_files",
        description:
          "Find common package manifest, dependency, lock, and checksum files under the project using filename metadata only. This does not read file contents, parse dependencies, or run package managers.",
        inputSchema: fileInventorySchema(maxDepth: 6, maxResults: 200),
        paths: [.init("path", .read, defaultToProject: true)]
      ),
      readOnlyTool(
        name: "project.project_roots",
        title: "Project Roots",
        description:
          "Group common dependency manifest, lock, requirements, and checksum files by containing directory to find candidate project roots using filename metadata only. This does not read manifests, infer build graphs, or run package managers.",
        inputSchema: objectSchema(
          properties: [
            "path": stringSchema(
              "Optional project-relative file or directory path. Defaults to project root."
            ),
            "include_hidden": boolSchema(
              "Whether to include hidden files and directories. Defaults to false."),
            "max_depth": integerSchema("Optional recursive depth. Defaults to 6."),
            "max_results": integerSchema(
              "Maximum candidate project roots to return after sorting. Defaults to 200."),
            "max_scan_entries": integerSchema(
              "Maximum filesystem entries to scan before truncating. Defaults to 20000."),
          ]
        ),
        paths: [.init("path", .read, defaultToProject: true)]
      ),
      readOnlyTool(
        name: "project.documentation_files",
        description:
          "Find README, AGENTS, CONTRIBUTING, SECURITY, SUPPORT, changelog, license, and docs-directory documentation files under the project using filename metadata only. This does not read contents, summarize documents, or infer policy.",
        inputSchema: fileInventorySchema(maxDepth: 6, maxResults: 200),
        paths: [.init("path", .read, defaultToProject: true)]
      ),
      readOnlyTool(
        name: "project.agent_files",
        description:
          "Find project agent instruction and skill entrypoint files such as AGENTS.md, CLAUDE.md, GEMINI.md, .github/copilot-instructions.md, Cursor/Windsurf rules, and skills/*/SKILL.md using path metadata only. This does not read instruction contents; use each row's file.read context to inspect selected files through the gateway.",
        inputSchema: fileInventorySchema(
          maxDepth: 8, maxResults: 100,
          includeHiddenDescription:
            "Whether to include hidden files and directories. Defaults to true because many agent instruction files live under hidden config directories."
        ),
        paths: [.init("path", .read, defaultToProject: true)]
      ),
      readOnlyTool(
        name: "project.instructions",
        description:
          "Return bounded instruction files and SKILL.md packages from each directory between the project root and the target path's scope. Reads fixed instruction filenames, rule directories, and packages in skills, .agents/skills, .claude/skills, .codex/skills, and .github/skills. Returns unchanged content, source, scope, and apply_order for the client to interpret.",
        inputSchema: objectSchema(
          properties: [
            "path": stringSchema(
              "Optional project-relative file or directory path. Defaults to project root. The path may be a future file that does not exist yet."
            ),
            "path_is_directory": boolSchema(
              "Whether to treat path as a directory. Defaults to filesystem metadata when the path exists, otherwise false unless path ends with '/'."
            ),
            "include_content": boolSchema(
              "Whether to include bounded UTF-8 instruction and skill content. Defaults to true."),
            "max_bytes_per_file": integerSchema(
              "Maximum instruction or skill bytes to read per file. Defaults to 65536."),
            "max_results": integerSchema(
              "Maximum instruction and skill files to return. Defaults to 50."),
          ]
        ),
        paths: [.init("path", .read, defaultToProject: true)]
      ),
      readOnlyTool(
        name: "project.test_files",
        description:
          "Find likely test/spec files under the project using path and filename metadata only. This does not read file contents, infer test frameworks, or run tests.",
        inputSchema: fileInventorySchema(maxDepth: 8, maxResults: 200),
        paths: [.init("path", .read, defaultToProject: true)]
      ),
      readOnlyTool(
        name: "project.ci_files",
        description:
          "Find common CI/CD and hosted build pipeline configuration files under the project using path and filename metadata only. This does not read YAML or JSON contents, infer pipeline semantics, or run automation.",
        inputSchema: fileInventorySchema(
          maxDepth: 8, maxResults: 200,
          includeHiddenDescription:
            "Whether to include hidden files and directories. Defaults to true because many CI configs live under hidden config directories."
        ),
        paths: [.init("path", .read, defaultToProject: true)]
      ),
      readOnlyTool(
        name: "project.infra_files",
        description:
          "Find likely infrastructure, deployment, container, orchestration, and platform configuration files such as Dockerfile, docker-compose, devcontainer, Kubernetes manifests, Helm charts, Terraform, Packer, Nomad, Pulumi, Serverless, Cloudflare Wrangler, Vercel, Netlify, Fly, Render, Railway, and Procfile using filename, extension, and infra-directory metadata only. This does not read config contents, parse IaC, infer topology, validate manifests, or run deployment tools; use returned context objects for explicit follow-up inspection through the gateway.",
        inputSchema: fileInventorySchema(
          maxDepth: 8, maxResults: 200,
          includeHiddenDescription:
            "Whether to include hidden files and directories. Defaults to false, but .devcontainer is scanned because it is a common infra directory."
        ),
        paths: [.init("path", .read, defaultToProject: true)]
      ),
      readOnlyTool(
        name: "project.config_files",
        description:
          "Find common editor, formatter, linter, toolchain, and build-tool configuration files under the project using path and filename metadata only. This does not read config contents, infer rules, or run tools.",
        inputSchema: fileInventorySchema(
          maxDepth: 8, maxResults: 200,
          includeHiddenDescription:
            "Whether to include hidden files and directories. Defaults to true because many config files are dotfiles."
        ),
        paths: [.init("path", .read, defaultToProject: true)]
      ),
      readOnlyTool(
        name: "project.ignore_files",
        description:
          "Find common ignore-rule files such as .gitignore, .dockerignore, .rgignore, .prettierignore, deployment ignore files, and agent context ignore files using path metadata only. This does not parse ignore rules, decide whether a path is ignored, or read file contents; use each row's file.read context to inspect selected files through the gateway.",
        inputSchema: fileInventorySchema(
          maxDepth: 8, maxResults: 200,
          includeHiddenDescription:
            "Whether to include hidden files and directories. Defaults to true because ignore files are usually dotfiles."
        ),
        paths: [.init("path", .read, defaultToProject: true)]
      ),
      readOnlyTool(
        name: "project.asset_files",
        description:
          "Find common project asset files such as images, icons, fonts, audio, video, PDFs, presentations, and design-source files under the project using extension and path metadata only. This does not read asset contents, generate previews, inspect dimensions, or infer usage.",
        inputSchema: fileInventorySchema(maxDepth: 8, maxResults: 500),
        paths: [.init("path", .read, defaultToProject: true)]
      ),
      readOnlyTool(
        name: "project.archive_files",
        description:
          "Find common archive, compressed stream, installer, disk image, and application package files under the project using extension and path metadata only. This does not list archive entries, extract files, inspect package manifests, or read contents; use returned archive.list context for supported formats.",
        inputSchema: fileInventorySchema(maxDepth: 8, maxResults: 500),
        paths: [.init("path", .read, defaultToProject: true)]
      ),
      readOnlyTool(
        name: "project.log_files",
        description:
          "Find likely log, process output, trace, and crash-report files under the project using filename, extension, and logs-directory metadata only. This does not read log contents, infer severity, summarize events, or follow live streams; use returned file.tail or file.search context for explicit follow-up inspection.",
        inputSchema: fileInventorySchema(maxDepth: 8, maxResults: 500),
        paths: [.init("path", .read, defaultToProject: true)]
      ),
      readOnlyTool(
        name: "project.data_files",
        description:
          "Find common data artifacts such as CSV, TSV, JSONL, SQLite, DuckDB, Parquet, Arrow, Avro, ORC, Excel, and structured files in data-like directories using path and extension metadata only. This does not read data contents, infer schemas, count rows, sample values, or inspect databases; use returned context objects for explicit follow-up inspection through the gateway.",
        inputSchema: fileInventorySchema(maxDepth: 8, maxResults: 500),
        paths: [.init("path", .read, defaultToProject: true)]
      ),
      readOnlyTool(
        name: "project.schema_files",
        description:
          "Find likely API, interface, data, and database schema/contract files such as OpenAPI, Swagger, AsyncAPI, GraphQL, Protocol Buffers, JSON Schema, Avro schema, Prisma, WSDL, XSD, Thrift, FlatBuffers, and SQL migrations using filename, extension, and schema-directory metadata only. This does not read schema contents, validate contracts, infer models, or inspect databases; use returned context objects for explicit follow-up inspection through the gateway.",
        inputSchema: fileInventorySchema(maxDepth: 8, maxResults: 500),
        paths: [.init("path", .read, defaultToProject: true)]
      ),
      readOnlyTool(
        name: "project.source_files",
        description:
          "Find likely source, script, component, markup, style, header, and query files under the project using file extension and path metadata only. This does not read source contents, infer architecture, or run tools. Tests are excluded by default; use include_tests when needed.",
        inputSchema: objectSchema(
          properties: [
            "path": stringSchema(
              "Optional project-relative file or directory path. Defaults to project root."
            ),
            "include_hidden": boolSchema(
              "Whether to include hidden files and directories. Defaults to false."),
            "include_tests": boolSchema(
              "Whether to include files that also match project.test_files. Defaults to false."
            ),
            "max_depth": integerSchema("Optional recursive depth. Defaults to 8."),
            "max_results": integerSchema(
              "Maximum matching files to return after sorting. Defaults to 500."),
            "max_scan_entries": integerSchema(
              "Maximum filesystem entries to scan before truncating. Defaults to 20000."),
          ]
        ),
        paths: [.init("path", .read, defaultToProject: true)]
      ),
      readOnlyTool(
        name: "project.outline",
        description:
          "Return a bounded mechanical outline across outline-capable project files by extracting Markdown headings and common source declarations. This does not summarize, infer architecture, build a semantic graph, or run tools.",
        inputSchema: objectSchema(
          properties: [
            "path": stringSchema(
              "Optional project-relative directory or file path. Defaults to project root."
            ),
            "include_hidden": boolSchema(
              "Whether to include hidden files and directories. Defaults to false."),
            "include_tests": boolSchema("Whether to include test files. Defaults to false."),
            "include_imports": boolSchema(
              "Whether to include import/use/require statements. Defaults to false."),
            "max_depth": integerSchema("Optional recursive depth. Defaults to 8."),
            "max_files": integerSchema(
              "Maximum outline-capable files to read. Defaults to 200."),
            "max_items": integerSchema(
              "Maximum outline items to return across files. Defaults to 1000."),
            "max_bytes_per_file": integerSchema(
              "Maximum bytes to scan per file. Defaults to 262144."),
            "max_scan_entries": integerSchema(
              "Maximum filesystem entries to scan before truncating. Defaults to 20000."),
          ]
        ),
        paths: [.init("path", .read, defaultToProject: true)]
      ),
      readOnlyTool(
        name: "project.commands",
        description:
          "Find deterministic project command entrypoints from common project manifests such as package.json scripts, Makefile targets, Justfile recipes, and standard SwiftPM/Cargo/Go commands. This reads only bounded manifest bytes, does not execute commands, and returns cli.exec context plus whether the suggested CLI provider is registered.",
        inputSchema: objectSchema(
          properties: [
            "path": stringSchema(
              "Optional project-relative file or directory path. Defaults to project root."
            ),
            "include_hidden": boolSchema(
              "Whether to include hidden files and directories. Defaults to false."),
            "max_depth": integerSchema("Optional recursive depth. Defaults to 4."),
            "max_results": integerSchema(
              "Maximum command entries to return after sorting. Defaults to 200."),
            "max_scan_entries": integerSchema(
              "Maximum filesystem entries to scan before truncating. Defaults to 20000."),
            "max_bytes_per_file": integerSchema(
              "Maximum manifest bytes to read per file. Defaults to 262144."),
          ]
        ),
        paths: [.init("path", .read, defaultToProject: true)]
      ),
      ToolDefinition(
        tool: MCPTool(
          name: "project.open",
          description: "Open the configured project or an in-project path with macOS open.",
          inputSchema: objectSchema(
            properties: [
              "path": stringSchema(
                "Optional project-relative path. Defaults to project root."),
              "application": stringSchema("Optional macOS application name for open -a."),
              "timeout_ms": integerSchema("Optional timeout in milliseconds."),
            ]
          ),
          annotations: MCPToolAnnotations(
            readOnlyHint: false, destructiveHint: false, idempotentHint: false, openWorldHint: false
          ),
          meta: toolMeta
        ),
        capability: CapabilityDescriptor(
          id: "project.open", risk: .projectWrite, requirement: .privacy(.desktopControl),
          projectRequirement: .required,
          localOnly: false, usesNetwork: false
        )
      ),
      ToolDefinition(
        tool: MCPTool(
          name: "project.reveal",
          description: "Reveal a project-contained path in Finder using macOS open -R.",
          inputSchema: objectSchema(
            properties: [
              "path": stringSchema(
                "Optional project-relative path. Defaults to project root."),
              "timeout_ms": integerSchema("Optional timeout in milliseconds."),
            ]
          ),
          annotations: MCPToolAnnotations(
            readOnlyHint: false, destructiveHint: false, idempotentHint: false, openWorldHint: false
          ),
          meta: toolMeta
        ),
        capability: CapabilityDescriptor(
          id: "project.reveal", risk: .projectWrite, requirement: .privacy(.desktopControl),
          projectRequirement: .required,
          localOnly: false, usesNetwork: false
        )
      ),
    ]
  }

  private static func fileInventorySchema(
    maxDepth: Int,
    maxResults: Int,
    includeHiddenDescription: String =
      "Whether to include hidden files and directories. Defaults to false."
  ) -> JSONValue {
    objectSchema(
      properties: [
        "path": stringSchema(
          "Optional project-relative file or directory path. Defaults to project root."
        ),
        "include_hidden": boolSchema(includeHiddenDescription),
        "max_depth": integerSchema("Optional recursive depth. Defaults to \(maxDepth)."),
        "max_results": integerSchema(
          "Maximum matching files to return after sorting. Defaults to \(maxResults)."),
        "max_scan_entries": integerSchema(
          "Maximum filesystem entries to scan before truncating. Defaults to 20000."),
      ]
    )
  }

  private static func objectSchema(
    properties: [String: JSONValue] = [:],
    required: [String] = []
  ) -> JSONValue {
    var object: [String: JSONValue] = [
      "type": .string("object"),
      "properties": .object(properties),
      "additionalProperties": .bool(false),
    ]
    if !required.isEmpty {
      object["required"] = .array(required.map { .string($0) })
    }
    return .object(object)
  }

  private static func stringSchema(_ description: String) -> JSONValue {
    .object(["type": .string("string"), "description": .string(description)])
  }

  private static func integerSchema(_ description: String) -> JSONValue {
    .object(["type": .string("integer"), "description": .string(description)])
  }

  private static func boolSchema(_ description: String) -> JSONValue {
    .object(["type": .string("boolean"), "description": .string(description)])
  }

  private static func stringArraySchema(_ description: String) -> JSONValue {
    .object([
      "type": .string("array"),
      "items": .object(["type": .string("string")]),
      "description": .string(description),
    ])
  }
}
