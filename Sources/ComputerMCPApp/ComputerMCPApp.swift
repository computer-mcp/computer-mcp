import AppKit
import SwiftUI

final class ComputerMCPApplicationDelegate: NSObject, NSApplicationDelegate {
  weak var model: ComputerMCPAppModel?
  private var isPreparingToTerminate = false

  func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
    false
  }

  func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
    guard let model else {
      return .terminateNow
    }
    guard !isPreparingToTerminate else {
      return .terminateLater
    }
    isPreparingToTerminate = true
    Task {
      await model.prepareForTermination()
      sender.reply(toApplicationShouldTerminate: true)
    }
    return .terminateLater
  }
}

@main
@MainActor
struct ComputerMCPApp: App {
  @NSApplicationDelegateAdaptor(ComputerMCPApplicationDelegate.self)
  private var applicationDelegate

  @StateObject private var model: ComputerMCPAppModel

  init() {
    let networkPreferences = AppNetworkPreferences(defaults: .standard)
    let controlPlane: any AppControlPlane
    do {
      controlPlane = try LiveAppControlPlane(networkPreferences: networkPreferences)
    } catch {
      controlPlane = UnavailableControlPlane(
        reason: AppLocalization.formatted(
          "Computer MCP could not initialize: %@",
          AppLocalization.errorDescription(error)
        )
      )
    }
    self.init(controlPlane: controlPlane, networkPreferences: networkPreferences)
  }

  init(controlPlane: any AppControlPlane, networkPreferences: AppNetworkPreferences? = nil) {
    _model = StateObject(
      wrappedValue: ComputerMCPAppModel(
        controlPlane: controlPlane, cloudflarePreferences: .standard,
        networkPreferences: networkPreferences)
    )
  }

  var body: some Scene {
    WindowGroup("Computer MCP", id: "control-center") {
      AppShellView()
        .environmentObject(model)
        .task {
          applicationDelegate.model = model
          model.start()
        }
        .frame(minWidth: 800, minHeight: 560)
    }
    .defaultSize(width: 840, height: 720)
    .windowToolbarStyle(.unified)
    .windowResizability(.contentMinSize)
    .commands {
      SidebarCommands()
      CommandGroup(after: .appInfo) {
        Button("Show Welcome") {
          model.showWelcome()
        }
      }
    }

    MenuBarExtra {
      MenuBarStatusView()
        .environmentObject(model)
    } label: {
      ClientAccessMenuLabel(model: model.clientAccess, serviceSystemImage: model.menuBarSystemImage)
        .labelStyle(.titleAndIcon)
    }
    .menuBarExtraStyle(.menu)
  }
}

private struct MenuBarStatusView: View {
  @Environment(\.openWindow) private var openWindow
  @EnvironmentObject private var model: ComputerMCPAppModel

  var body: some View {
    AppLocalization.verbatimText(
      AppLocalization.formatted(
        "Computer MCP: %@",
        model.menuBarStatusText
      )
    )

    Divider()

    ClientAccessMenuStatus(model: model.clientAccess) {
      model.selectedSection = .profiles
      model.refresh(.profiles)
      openWindow(id: "control-center")
      NSApplication.shared.activate(ignoringOtherApps: true)
    }

    Button {
      openWindow(id: "control-center")
      NSApplication.shared.activate(ignoringOtherApps: true)
    } label: {
      Label("Open Computer MCP", systemImage: "macwindow")
    }

    Button {
      model.refreshAll()
    } label: {
      Label("Refresh", systemImage: "arrow.clockwise")
    }

    Divider()

    if model.currentServiceState == .running {
      Button {
        model.stopGateway()
      } label: {
        Label("Stop Gateway", systemImage: "stop.fill")
      }
      .disabled(model.isActionRunning("gateway.stop"))
    } else {
      Button {
        model.startGateway()
      } label: {
        Label("Start Gateway", systemImage: "play.fill")
      }
      .disabled(model.isActionRunning("gateway.start"))
    }

    Divider()

    Button("Quit Computer MCP") {
      NSApplication.shared.terminate(nil)
    }
    .keyboardShortcut("q")
  }
}
