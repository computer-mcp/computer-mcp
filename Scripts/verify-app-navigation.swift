import AppKit
import ApplicationServices
import Foundation

func fail(_ text: String, code: Int32 = 1) -> Never {
  FileHandle.standardError.write(Data((text + "\n").utf8))
  exit(code)
}

guard CommandLine.arguments.count == 3, let pid = Int32(CommandLine.arguments[1]) else {
  fail("Usage: verify-app-navigation.swift PID APP_PATH")
}
let appURL = URL(fileURLWithPath: CommandLine.arguments[2]).standardizedFileURL
guard let application = NSRunningApplication(processIdentifier: pid),
  application.bundleURL?.standardizedFileURL == appURL
else { fail("The requested process is not the installed candidate App") }
guard AXIsProcessTrusted() else {
  fail(
    "Required action: grant Accessibility access to the application running release acceptance, then resume.",
    code: 75)
}
application.activate()
let root = AXUIElementCreateApplication(pid)
AXUIElementSetMessagingTimeout(root, 2)

func attribute(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
  var value: CFTypeRef?
  return AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success ? value : nil
}

func find(_ identifier: String) -> AXUIElement? {
  var queue = [root]
  var index = 0
  while index < queue.count, index < 2_000 {
    let element = queue[index]
    index += 1
    if attribute(element, "AXIdentifier") as? String == identifier { return element }
    queue.append(contentsOf: attribute(element, kAXChildrenAttribute) as? [AXUIElement] ?? [])
  }
  return nil
}

func waitFor(_ identifier: String) -> AXUIElement? {
  let deadline = Date().addingTimeInterval(5)
  repeat {
    if let element = find(identifier) { return element }
    RunLoop.current.run(until: Date().addingTimeInterval(0.05))
  } while Date() < deadline
  return nil
}

func descendants(_ element: AXUIElement) -> [AXUIElement] {
  var queue = [element]
  var index = 0
  while index < queue.count, index < 2_000 {
    let current = queue[index]
    index += 1
    queue.append(contentsOf: attribute(current, kAXChildrenAttribute) as? [AXUIElement] ?? [])
  }
  return Array(queue.prefix(index))
}

// The sidebar search is in the split view before its splitter; the detail page is after it.
let sidebarSearches = descendants(root).flatMap { split -> [AXUIElement] in
  guard attribute(split, kAXRoleAttribute) as? String == kAXSplitGroupRole,
    let children = attribute(split, kAXChildrenAttribute) as? [AXUIElement],
    let separator = children.firstIndex(where: {
      attribute($0, kAXRoleAttribute) as? String == kAXSplitterRole
    }),
    children.dropFirst(separator + 1).flatMap({ descendants($0) }).contains(where: {
      (attribute($0, kAXIdentifierAttribute) as? String)?.hasPrefix("page.") == true
    })
  else { return [] }
  return children.prefix(separator).flatMap { descendants($0) }.filter {
    attribute($0, kAXRoleAttribute) as? String == kAXTextFieldRole
      && attribute($0, kAXSubroleAttribute) as? String == kAXSearchFieldSubrole
  }
}
guard sidebarSearches.count == 1 else { fail("Could not uniquely locate sidebar search") }
guard let searchValue = attribute(sidebarSearches[0], kAXValueAttribute) as? String else {
  fail("Could not read sidebar search")
}
if !searchValue.isEmpty {
  let search = sidebarSearches[0]
  guard
    AXUIElementSetAttributeValue(search, kAXFocusedAttribute as CFString, kCFBooleanTrue)
      == .success
  else { fail("Could not focus sidebar search") }
  var range = CFRange(location: 0, length: searchValue.utf16.count)
  guard let selection = AXValueCreate(.cfRange, &range),
    AXUIElementSetAttributeValue(search, kAXSelectedTextRangeAttribute as CFString, selection)
      == .success
  else { fail("Could not select sidebar search text") }
  guard
    AXUIElementSetAttributeValue(search, kAXSelectedTextAttribute as CFString, "" as CFString)
      == .success
  else { fail("Could not clear sidebar search") }
}

func selectPage(_ page: String) {
  guard let item = waitFor("navigation." + page) else { fail("Missing navigation item: " + page) }
  var row = item
  var selected = false
  for _ in 0..<6 {
    if attribute(row, kAXRoleAttribute) as? String == kAXRowRole {
      selected =
        AXUIElementSetAttributeValue(row, kAXSelectedAttribute as CFString, kCFBooleanTrue)
        == .success
      break
    }
    guard let parent = attribute(row, kAXParentAttribute),
      CFGetTypeID(parent) == AXUIElementGetTypeID()
    else { break }
    row = unsafeBitCast(parent, to: AXUIElement.self)
  }
  guard selected, waitFor("page." + page) != nil else {
    fail("Navigation did not display page: " + page)
  }
}

selectPage("home")
guard let detailsLink = waitFor("settings.open.gatewayDetails") else {
  fail("Missing Gateway Details link on home")
}
guard AXUIElementPerformAction(detailsLink, kAXPressAction as CFString) == .success,
  waitFor("page.gatewayDetails") != nil
else { fail("Gateway Details link did not display its page") }
selectPage("gatewayDetails")
let remainingPages = [
  "localClients", "chatgpt", "cloudflare", "general", "projects", "profiles", "providers",
  "plugins", "tunnels", "permissions", "audit", "diagnostics", "home",
]
for page in remainingPages { selectPage(page) }
let pages = ["home", "gatewayDetails"] + remainingPages
let result: [String: Any] = [
  "status": "passed", "pid": pid, "pages": pages, "scope": "navigation and page availability",
]
FileHandle.standardOutput.write(
  try JSONSerialization.data(withJSONObject: result, options: [.sortedKeys]))
print()
