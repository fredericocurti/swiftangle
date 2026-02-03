import SwiftUI
import AppKit
import UniformTypeIdentifiers

struct ImageWindowView: View {
    @ObservedObject var viewModel: ImageViewModel
    @State private var imageSize: CGSize = .zero
    @State private var baseZoomScale: CGFloat = 1.0
    @State private var mouseLocation: CGPoint = .zero
    @State private var containerSize: CGSize = .zero
    @State private var showSidebar: Bool = true

    var body: some View {
        ZStack(alignment: .leading) {
            // Main content area (full width, behind sidebar)
            ZStack {
                if let nsImage = viewModel.image {
                    GeometryReader { geometry in
                        ZStack {
                            // Image
                            Image(nsImage: nsImage)
                                .resizable()
                                .aspectRatio(contentMode: .fit)
                                .background(
                                    GeometryReader { imageGeometry in
                                        Color.clear
                                            .onAppear {
                                                imageSize = calculateImageSize(
                                                    imageSize: nsImage.size,
                                                    containerSize: imageGeometry.size
                                                )
                                            }
                                            .onChange(of: imageGeometry.size) { newSize in
                                                imageSize = calculateImageSize(
                                                    imageSize: nsImage.size,
                                                    containerSize: newSize
                                                )
                                            }
                                            .task(id: nsImage) {
                                                // Ensure imageSize is recalculated when a new image loads
                                                // Task runs after initial layout, so geometry should be valid
                                                try? await Task.sleep(nanoseconds: 50_000_000) // 50ms
                                                if imageGeometry.size != .zero {
                                                    imageSize = calculateImageSize(
                                                        imageSize: nsImage.size,
                                                        containerSize: imageGeometry.size
                                                    )
                                                }
                                            }
                                    }
                                )

                            // Overlay for drawing points and lines
                            AngleOverlayView(
                                viewModel: viewModel,
                                imageSize: imageSize,
                                containerSize: geometry.size,
                                originalImageSize: nsImage.size,
                                zoomScale: viewModel.zoomScale,
                                panOffset: viewModel.panOffset
                            )
                        }
                        .scaleEffect(viewModel.zoomScale)
                        .offset(viewModel.panOffset)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                    .clipped()
                    .contentShape(Rectangle())
                    .gesture(
                        MagnificationGesture()
                            .onChanged { value in
                                let newScale = max(0.5, min(10.0, baseZoomScale * value))
                                let oldScale = viewModel.zoomScale

                                let center = CGPoint(x: containerSize.width / 2, y: containerSize.height / 2)
                                let mouseRelativeToCenter = CGPoint(
                                    x: mouseLocation.x - center.x,
                                    y: mouseLocation.y - center.y
                                )

                                let scaleFactor = newScale / oldScale
                                let newOffset = CGSize(
                                    width: viewModel.panOffset.width * scaleFactor + mouseRelativeToCenter.x * (1 - scaleFactor),
                                    height: viewModel.panOffset.height * scaleFactor + mouseRelativeToCenter.y * (1 - scaleFactor)
                                )

                                viewModel.zoomScale = newScale
                                viewModel.panOffset = newOffset
                            }
                            .onEnded { _ in
                                baseZoomScale = viewModel.zoomScale
                            }
                    )
                    .onContinuousHover { phase in
                        switch phase {
                        case .active(let location):
                            mouseLocation = location
                        case .ended:
                            break
                        }
                    }
                    .background(
                        GeometryReader { geo in
                            Color.clear.onAppear {
                                containerSize = geo.size
                            }.onChange(of: geo.size) { newSize in
                                containerSize = newSize
                            }
                        }
                    )
                    .onAppear {
                        baseZoomScale = viewModel.zoomScale
                    }
                    .onChange(of: viewModel.zoomScale) { newValue in
                        if newValue == 1.0 {
                            baseZoomScale = 1.0
                        }
                    }
                    .background(
                        EventCaptureView(viewModel: viewModel, containerSize: containerSize)
                    )
                    .overlay(alignment: .top) {
                        // Floating instruction pill
                        Text(instructionText)
                            .font(.caption)
                            .foregroundColor(.white)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(.black.opacity(0.6), in: Capsule())
                            .padding(12)
                    }
                    .overlay(alignment: .topTrailing) {
                        // Floating controls
                        HStack(spacing: 8) {
                            // Zoom indicator
                            Text("\(Int(viewModel.zoomScale * 100))%")
                                .font(.caption.monospacedDigit())
                                .foregroundColor(.white)

                            Button(action: { viewModel.resetZoom() }) {
                                Image(systemName: "1.magnifyingglass")
                                    .foregroundColor(.white)
                            }
                            .buttonStyle(.plain)
                            .disabled(viewModel.zoomScale == 1.0 && viewModel.panOffset == .zero)

                            Divider().frame(height: 14)

                            Button(action: { withAnimation(.spring(response: 0.3)) { showSidebar.toggle() } }) {
                                Image(systemName: showSidebar ? "sidebar.left" : "sidebar.left")
                                    .foregroundColor(.white)
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(.black.opacity(0.6), in: Capsule())
                        .padding(12)
                    }
                } else {
                    DropZoneView(viewModel: viewModel)
                }
            }
            .background(Color(nsColor: .windowBackgroundColor))

            // Glassy sidebar (overlaid on top)
            if showSidebar && viewModel.image != nil {
                GlassySidebar(viewModel: viewModel)
                    .frame(width: 200)
                    .transition(.move(edge: .leading).combined(with: .opacity))
            }
        }
        .frame(minWidth: 500, minHeight: 400)
        .onDrop(of: [.image, .fileURL], isTargeted: nil) { providers in
            handleDrop(providers: providers)
        }
        .alert("No Image in Clipboard", isPresented: $viewModel.showClipboardAlert) {
            Button("OK", role: .cancel) { }
        } message: {
            Text("Copy an image to your clipboard first, then try pasting again.")
        }
    }

    private var instructionText: String {
        if viewModel.measurement.isDrawingLine {
            return "Click to complete line"
        } else if viewModel.measurement.lines.isEmpty {
            return "Click to start drawing"
        } else if viewModel.measurement.intersections.isEmpty {
            return "Draw another line"
        } else if !viewModel.measurement.selectedAngleIds.isEmpty {
            return "Click dots to toggle angles"
        } else {
            return "Click dots to measure"
        }
    }

    private func calculateImageSize(imageSize: CGSize, containerSize: CGSize) -> CGSize {
        guard imageSize.width > 0 && imageSize.height > 0 else { return .zero }
        let widthRatio = containerSize.width / imageSize.width
        let heightRatio = containerSize.height / imageSize.height
        let ratio = min(widthRatio, heightRatio)
        return CGSize(width: imageSize.width * ratio, height: imageSize.height * ratio)
    }

    private func handleDrop(providers: [NSItemProvider]) -> Bool {
        for provider in providers {
            if provider.canLoadObject(ofClass: NSImage.self) {
                provider.loadObject(ofClass: NSImage.self) { image, _ in
                    if let nsImage = image as? NSImage {
                        DispatchQueue.main.async {
                            viewModel.loadImage(nsImage)
                        }
                    }
                }
                return true
            }

            if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
                provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { data, _ in
                    if let data = data as? Data,
                       let url = URL(dataRepresentation: data, relativeTo: nil) {
                        DispatchQueue.main.async {
                            viewModel.loadImage(from: url)
                        }
                    }
                }
                return true
            }
        }
        return false
    }
}

// MARK: - Glassy Sidebar

struct GlassySidebar: View {
    @ObservedObject var viewModel: ImageViewModel

    var body: some View {
        VStack(spacing: 0) {
            // Window drag area + controls
            WindowDragArea {
                HStack(spacing: 8) {
                    WindowControlButton(color: .red, action: {
                        NSApp.keyWindow?.close()
                    })
                    WindowControlButton(color: .yellow, action: {
                        NSApp.keyWindow?.miniaturize(nil)
                    })
                    WindowControlButton(color: .green, action: {
                        NSApp.keyWindow?.zoom(nil)
                    })
                    Spacer()
                }
                .padding(.horizontal, 16)
                .padding(.top, 12)
                .padding(.bottom, 8)
            }

            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    // Actions section
                SidebarSection(title: "Actions") {
                    HStack(spacing: 8) {
                        Button(action: { _ = viewModel.loadImageFromClipboard() }) {
                            Label("Paste", systemImage: "doc.on.clipboard")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)

                        Button(action: { viewModel.clearMeasurement() }) {
                            Label("Clear", systemImage: "trash")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                        .disabled(viewModel.measurement.lines.isEmpty)
                    }
                }

                Divider().opacity(0.3)

                // Colors section
                SidebarSection(title: "Colors") {
                    VStack(spacing: 10) {
                        HStack {
                            Text("Line")
                                .foregroundColor(.secondary)
                            Spacer()
                            ColorPicker("", selection: $viewModel.lineColor)
                                .labelsHidden()
                        }

                        HStack {
                            Text("Arc")
                                .foregroundColor(.secondary)
                            Spacer()
                            ColorPicker("", selection: $viewModel.arcColor)
                                .labelsHidden()
                        }
                    }
                }

                Divider().opacity(0.3)

                // Stroke section
                SidebarSection(title: "Stroke") {
                    VStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Line Width")
                                .font(.caption)
                                .foregroundColor(.secondary)
                            Slider(value: $viewModel.lineWidth, in: 1...8)
                        }

                        VStack(alignment: .leading, spacing: 4) {
                            Text("Arc Width")
                                .font(.caption)
                                .foregroundColor(.secondary)
                            Slider(value: $viewModel.arcWidth, in: 1...10)
                        }
                    }
                }

                Divider().opacity(0.3)

                // Display section
                SidebarSection(title: "Display") {
                    VStack(alignment: .leading, spacing: 10) {
                        Toggle("Show Line Dots", isOn: $viewModel.showLineDots)
                        Toggle("Show Indicator Dots", isOn: $viewModel.showAngleIndicators)
                        Toggle("Show Labels", isOn: $viewModel.showAngleLabels)
                        Toggle("DMS Format", isOn: $viewModel.showDMS)
                    }
                }

                Divider().opacity(0.3)

                // Size section
                SidebarSection(title: "Size & Position") {
                    VStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Dot Size")
                                .font(.caption)
                                .foregroundColor(.secondary)
                            Slider(value: $viewModel.dotSize, in: 3...12)
                        }

                        VStack(alignment: .leading, spacing: 4) {
                            Text("Label Size")
                                .font(.caption)
                                .foregroundColor(.secondary)
                            Slider(value: $viewModel.labelFontSize, in: 8...24)
                        }

                        VStack(alignment: .leading, spacing: 4) {
                            Text("Distance")
                                .font(.caption)
                                .foregroundColor(.secondary)
                            Slider(value: $viewModel.angleDisplayDistance, in: 0.3...4.0)
                        }

                        VStack(alignment: .leading, spacing: 4) {
                            Text("Opacity")
                                .font(.caption)
                                .foregroundColor(.secondary)
                            Slider(value: $viewModel.overlayOpacity, in: 0.1...1.0)
                        }
                    }
                }

                    Spacer()
                }
                .padding(16)
            }
        }
        .background(.ultraThinMaterial.opacity(0.975))
        .overlay(
            Rectangle()
                .frame(width: 1)
                .foregroundColor(.white.opacity(0.1)),
            alignment: .trailing
        )
    }
}

struct WindowControlButton: View {
    let color: Color
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Circle()
            .fill(color)
            .frame(width: 12, height: 12)
            .overlay(
                Circle()
                    .strokeBorder(color.opacity(0.3), lineWidth: 0.5)
            )
            .scaleEffect(isHovered ? 1.1 : 1.0)
            .onHover { hovering in
                withAnimation(.easeInOut(duration: 0.15)) {
                    isHovered = hovering
                }
            }
            .onTapGesture {
                action()
            }
    }
}

struct WindowDragArea<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        content
            .background(WindowDragHandler())
    }
}

struct WindowDragHandler: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        let view = WindowDragView()
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {}
}

class WindowDragView: NSView {
    override func mouseDown(with event: NSEvent) {
        window?.performDrag(with: event)
    }
}

struct SidebarSection<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.headline)
                .foregroundColor(.primary)

            content
        }
    }
}

// MARK: - Event Capture View

struct EventCaptureView: NSViewRepresentable {
    @ObservedObject var viewModel: ImageViewModel
    var containerSize: CGSize

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        context.coordinator.containerSize = containerSize
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(viewModel: viewModel, containerSize: containerSize)
    }

    class Coordinator {
        var viewModel: ImageViewModel
        var containerSize: CGSize
        var scrollMonitor: Any?
        var keyMonitor: Any?

        init(viewModel: ImageViewModel, containerSize: CGSize) {
            self.viewModel = viewModel
            self.containerSize = containerSize
            setupScrollMonitor()
            setupKeyMonitor()
        }

        func setupScrollMonitor() {
            scrollMonitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
                guard let self = self else { return event }

                let delta = CGSize(
                    width: event.scrollingDeltaX * 1.1,
                    height: event.scrollingDeltaY * 1.1
                )

                DispatchQueue.main.async {
                    self.viewModel.panOffset = CGSize(
                        width: self.viewModel.panOffset.width + delta.width,
                        height: self.viewModel.panOffset.height + delta.height
                    )
                    self.viewModel.clampPanOffset(containerSize: self.containerSize)
                }

                return event
            }
        }

        func setupKeyMonitor() {
            keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                guard let self = self else { return event }

                // ESC key to cancel line drawing
                if event.keyCode == 53 && self.viewModel.measurement.isDrawingLine {
                    DispatchQueue.main.async {
                        self.viewModel.cancelLine()
                    }
                    return nil
                }

                // Cmd+Z to undo last line
                if event.keyCode == 6 && event.modifierFlags.contains(.command) && !self.viewModel.measurement.lines.isEmpty {
                    DispatchQueue.main.async {
                        self.viewModel.undoLastLine()
                    }
                    return nil
                }

                return event
            }
        }

        deinit {
            if let monitor = scrollMonitor {
                NSEvent.removeMonitor(monitor)
            }
            if let monitor = keyMonitor {
                NSEvent.removeMonitor(monitor)
            }
        }
    }
}

// MARK: - Drop Zone View

struct DropZoneView: View {
    @ObservedObject var viewModel: ImageViewModel

    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "photo.on.rectangle.angled")
                .font(.system(size: 48))
                .foregroundColor(.secondary)

            Text("Drop an image here")
                .font(.title2)
                .foregroundColor(.secondary)

            Text("or paste with ⌘V")
                .font(.subheadline)
                .foregroundColor(.secondary)

            Button("Open Image...") {
                openFilePicker()
            }
            .padding(.top, 8)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(nsColor: .controlBackgroundColor))
        .background(
            Button("") {
                if !viewModel.loadImageFromClipboard() {
                    viewModel.showClipboardAlert = true
                }
            }
            .keyboardShortcut("v", modifiers: .command)
            .opacity(0)
        )
    }

    private func openFilePicker() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.allowedContentTypes = [.image, .png, .jpeg, .tiff, .bmp, .gif]

        if panel.runModal() == .OK, let url = panel.url {
            viewModel.loadImage(from: url)
        }
    }
}
