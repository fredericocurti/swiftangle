import SwiftUI
import AppKit

@main
struct SwiftAngleApp: App {
    @StateObject private var viewModel = ImageViewModel()
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate

    var body: some Scene {
        MenuBarExtra("SwiftAngle", systemImage: "angle") {
            MenuBarView(viewModel: viewModel)
        }

        Window("SwiftAngle - Angle Measurement", id: "image-window") {
            ImageWindowView(viewModel: viewModel)
                .onAppear {
                    // Show dock icon when window opens
                    NSApp.setActivationPolicy(.regular)
                    NSApp.activate(ignoringOtherApps: true)
                }
                .onDisappear {
                    // Hide dock icon when window closes
                    NSApp.setActivationPolicy(.accessory)
                }
                .background(WindowAccessor())
        }
        .defaultSize(width: 800, height: 600)
        .handlesExternalEvents(matching: ["open"])
    }
}

class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // Start as accessory (menu bar only), dock icon shown when window opens
        NSApp.setActivationPolicy(.accessory)

        // Open the main window via URL scheme
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
            if let url = URL(string: "swiftangle://open") {
                NSWorkspace.shared.open(url)
            }
        }
    }
}

// Helper to access and configure the NSWindow
struct WindowAccessor: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        DispatchQueue.main.async {
            if let window = view.window {
                // Remove title bar completely
                window.styleMask.remove(.titled)
                window.styleMask.insert(.fullSizeContentView)
                window.styleMask.insert(.resizable)

                // Don't make entire window movable - we'll handle it in sidebar
                window.isMovableByWindowBackground = false
                window.backgroundColor = .clear

                // Add rounded corners
                window.contentView?.wantsLayer = true
                window.contentView?.layer?.cornerRadius = 10
                window.contentView?.layer?.masksToBounds = true
            }
        }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {}
}
