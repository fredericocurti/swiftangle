import SwiftUI
import AppKit
import ObjectiveC
import UniformTypeIdentifiers

@main
class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    static private(set) var shared: AppDelegate!

    let viewModel = ImageViewModel()
    private var statusItem: NSStatusItem?
    private(set) var mainWindow: NSWindow?

    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        AppDelegate.shared = delegate
        app.delegate = delegate

        // Swizzle sendEvent to intercept Cmd+Q before the menu system processes it
        Self.swizzleSendEvent()

        app.run()
    }

    /// Swizzle NSApplication.sendEvent so Cmd+Q closes the window instead of terminating.
    /// sendEvent is called BEFORE performKeyEquivalent, so this is the only reliable
    /// interception point that runs before menu key equivalents.
    private static func swizzleSendEvent() {
        let appClass: AnyClass = NSApplication.self
        let originalSel = #selector(NSApplication.sendEvent(_:))
        let swizzledSel = #selector(NSApplication.sa_sendEvent(_:))

        guard let originalMethod = class_getInstanceMethod(appClass, originalSel),
              let swizzledMethod = class_getInstanceMethod(appClass, swizzledSel) else {
            return
        }
        method_exchangeImplementations(originalMethod, swizzledMethod)
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        setupMainMenu()
        setupStatusItem()

        // Open window on launch
        showMainWindow()
    }

    // Clicking dock icon reopens the window
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag { showMainWindow() }
        return true
    }

    // MARK: - Window

    func showMainWindow() {
        if let window = mainWindow {
            window.makeKeyAndOrderFront(nil)
        } else {
            createMainWindow()
        }
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
    }

    private func createMainWindow() {
        let window = KeyableWindow(
            contentRect: NSRect(x: 0, y: 0, width: 800, height: 600),
            styleMask: [.fullSizeContentView, .resizable, .miniaturizable],
            backing: .buffered,
            defer: false
        )

        window.contentView = NSHostingView(rootView: ImageWindowView(viewModel: viewModel))
        window.isMovableByWindowBackground = false
        window.backgroundColor = .clear
        window.contentView?.wantsLayer = true
        window.contentView?.layer?.cornerRadius = 10
        window.contentView?.layer?.masksToBounds = true
        window.delegate = self
        window.center()
        window.makeKeyAndOrderFront(nil)

        mainWindow = window
    }

    // MARK: - NSWindowDelegate

    func windowWillClose(_ notification: Notification) {
        mainWindow = nil
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
            NSApp.setActivationPolicy(.accessory)
        }
    }

    // MARK: - Main Menu

    /// Replace the default app menu so there is no Cmd+Q bound to terminate.
    /// Our event monitor handles Cmd+Q instead (closes window, keeps app alive).
    private func setupMainMenu() {
        let mainMenu = NSMenu()
        let appMenuItem = NSMenuItem()
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "About SwiftAngle", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        appMenu.addItem(.separator())

        let hideItem = NSMenuItem(title: "Hide SwiftAngle", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        appMenu.addItem(hideItem)
        let hideOthersItem = NSMenuItem(title: "Hide Others", action: #selector(NSApplication.hideOtherApplications(_:)), keyEquivalent: "h")
        hideOthersItem.keyEquivalentModifierMask = [.command, .option]
        appMenu.addItem(hideOthersItem)
        appMenu.addItem(withTitle: "Show All", action: #selector(NSApplication.unhideAllApplications(_:)), keyEquivalent: "")

        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Quit SwiftAngle", action: #selector(quitApp), keyEquivalent: "")
        appMenuItem.submenu = appMenu
        mainMenu.addItem(appMenuItem)
        NSApp.mainMenu = mainMenu
    }

    // MARK: - Status Item

    private func setupStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem?.button?.image = NSImage(
            systemSymbolName: "angle",
            accessibilityDescription: "SwiftAngle"
        )

        let menu = NSMenu()
        menu.delegate = self

        menu.addItem(menuItem("Paste from Clipboard", action: #selector(pasteFromClipboard)))
        menu.addItem(menuItem("Open Image...", action: #selector(openImageFile)))
        menu.addItem(.separator())

        let showItem = menuItem("Show Window", action: #selector(showMainWindowAction))
        showItem.tag = 100
        menu.addItem(showItem)

        let clearItem = menuItem("Clear Image", action: #selector(clearImage))
        clearItem.tag = 101
        menu.addItem(clearItem)

        menu.addItem(.separator())

        let infoItem = NSMenuItem(title: "Drop image here or paste", action: nil, keyEquivalent: "")
        infoItem.isEnabled = false
        menu.addItem(infoItem)

        menu.addItem(.separator())
        menu.addItem(menuItem("Quit SwiftAngle", action: #selector(quitApp)))

        statusItem?.menu = menu
    }

    private func menuItem(_ title: String, action: Selector) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        return item
    }

    // MARK: - Actions

    @objc private func pasteFromClipboard() {
        if viewModel.loadImageFromClipboard() {
            showMainWindow()
        }
    }

    @objc private func openImageFile() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.allowedContentTypes = [.image, .png, .jpeg, .tiff, .bmp, .gif]

        if panel.runModal() == .OK, let url = panel.url {
            viewModel.loadImage(from: url)
            showMainWindow()
        }
    }

    @objc private func showMainWindowAction() {
        showMainWindow()
    }

    @objc private func clearImage() {
        viewModel.clearAll()
    }

    @objc private func quitApp() {
        NSApp.terminate(nil)
    }
}

extension AppDelegate: NSMenuDelegate {
    func menuNeedsUpdate(_ menu: NSMenu) {
        let hasImage = viewModel.image != nil
        menu.item(withTag: 100)?.isHidden = !hasImage
        menu.item(withTag: 101)?.isHidden = !hasImage
    }
}

// MARK: - Keyable Window

class KeyableWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

// MARK: - sendEvent swizzle

extension NSApplication {
    /// After swizzling, this IS the original sendEvent (names are swapped).
    /// We intercept Cmd+Q key-down events and close the window instead.
    @objc func sa_sendEvent(_ event: NSEvent) {
        if event.type == .keyDown,
           event.keyCode == 12, // Q key
           event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command {
            // Close the main window instead of letting the menu system call terminate
            if let delegate = self.delegate as? AppDelegate {
                delegate.mainWindow?.close()
            }
            return // swallow the event — don't pass to menu system
        }
        // Call the original sendEvent (after swizzle, sa_sendEvent points to the original)
        self.sa_sendEvent(event)
    }
}
