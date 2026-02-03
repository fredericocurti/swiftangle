import SwiftUI
import AppKit
import UniformTypeIdentifiers

struct MenuBarView: View {
    @ObservedObject var viewModel: ImageViewModel
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button("Paste from Clipboard") {
                if viewModel.loadImageFromClipboard() {
                    openWindow(id: "image-window")
                } else {
                    showNoImageAlert()
                }
            }
            .keyboardShortcut("v", modifiers: .command)

            Button("Open Image...") {
                openFilePicker()
            }
            .keyboardShortcut("o", modifiers: .command)

            Divider()

            if viewModel.image != nil {
                Button("Show Window") {
                    openWindow(id: "image-window")
                    NSApp.activate(ignoringOtherApps: true)
                }

                Button("Clear Image") {
                    viewModel.clearAll()
                }

                Divider()
            }

            Text("Drop image here or paste")
                .font(.caption)
                .foregroundColor(.secondary)

            Divider()

            Button("Quit") {
                NSApplication.shared.terminate(nil)
            }
            .keyboardShortcut("q", modifiers: .command)
        }
        .padding(8)
        .onChange(of: viewModel.shouldOpenWindow) { shouldOpen in
            if shouldOpen {
                openWindow(id: "image-window")
                viewModel.shouldOpenWindow = false
            }
        }
    }

    private func openFilePicker() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.allowedContentTypes = [.image, .png, .jpeg, .tiff, .bmp, .gif]

        if panel.runModal() == .OK, let url = panel.url {
            viewModel.loadImage(from: url)
            openWindow(id: "image-window")
        }
    }

    private func showNoImageAlert() {
        let alert = NSAlert()
        alert.messageText = "No Image in Clipboard"
        alert.informativeText = "Copy an image to your clipboard first, then try pasting again."
        alert.alertStyle = .informational
        alert.addButton(withTitle: "OK")
        alert.runModal()
    }
}
