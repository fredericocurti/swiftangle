import SwiftUI
import AppKit

class ImageViewModel: ObservableObject {
    @Published var image: NSImage?
    @Published var measurement = LineMeasurement()
    @Published var showClipboardAlert = false
    @Published var overlayOpacity: Double = 1.0
    @Published var lineWidth: CGFloat = 3.0
    @Published var lineColor: Color = .red
    @Published var arcColor: Color = .cyan
    @Published var arcWidth: CGFloat = 4.5  // 1.5x default line width
    @Published var showLineDots: Bool = true
    @Published var showAngleIndicators: Bool = true
    @Published var showAngleLabels: Bool = true
    @Published var showDMS: Bool = false  // Show degrees, minutes, seconds
    @Published var angleDisplayDistance: CGFloat = 1.0  // Multiplier for arc/indicator/label distance from center
    @Published var labelFontSize: CGFloat = 12.0  // Font size for angle labels
    @Published var dotSize: CGFloat = 6.0  // Size of handle and indicator dots
    @Published var zoomScale: CGFloat = 1.0
    @Published var panOffset: CGSize = .zero
    @Published var currentMousePosition: CGPoint? = nil  // For line preview while drawing

    func resetZoom() {
        zoomScale = 1.0
        panOffset = .zero
    }

    // Clamp pan offset to reasonable limits based on zoom level
    func clampPanOffset(containerSize: CGSize) {
        // Allow panning up to 50% of container size at zoom level 1
        // Scale the limit with zoom level
        let maxPan = max(containerSize.width, containerSize.height) * zoomScale * 0.5
        panOffset = CGSize(
            width: max(-maxPan, min(maxPan, panOffset.width)),
            height: max(-maxPan, min(maxPan, panOffset.height))
        )
    }

    func loadImageFromClipboard() -> Bool {
        let pasteboard = NSPasteboard.general

        // Try file URL first (e.g. copying a file in Finder)
        // This must come before NSImage(pasteboard:) which would load the file icon instead
        if let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: nil) as? [URL],
           let url = urls.first,
           url.isFileURL,
           let image = NSImage(contentsOf: url) {
            applyImage(image)
            return true
        }

        // Fall back to direct image data (e.g. copying image content from a browser or editor)
        if let image = NSImage(pasteboard: pasteboard) {
            applyImage(image)
            return true
        }

        return false
    }

    func loadImage(from url: URL) {
        guard let image = NSImage(contentsOf: url) else { return }
        applyImage(image)
    }

    func loadImage(_ nsImage: NSImage) {
        applyImage(nsImage)
    }

    private func applyImage(_ nsImage: NSImage) {
        self.image = nsImage
        self.measurement.clear()
        self.resetZoom()
    }

    // Line drawing
    func startLine(at point: CGPoint) {
        measurement.startLine(at: point)
    }

    func completeLine(at point: CGPoint) {
        measurement.completeLine(at: point)
        currentMousePosition = nil
    }

    func cancelLine() {
        measurement.cancelLine()
        currentMousePosition = nil
    }

    func updateLineEndpoint(lineIndex: Int, isStart: Bool, to point: CGPoint) {
        if isStart {
            measurement.updateLineStart(at: lineIndex, to: point)
        } else {
            measurement.updateLineEnd(at: lineIndex, to: point)
        }
    }

    func finalizeEndpointMove() {
        measurement.finalizeEndpointMove()
    }

    // Angle selection (toggle)
    func toggleAngle(_ id: String) {
        measurement.toggleAngle(id)
    }

    func undoLastLine() {
        measurement.removeLastLine()
    }

    func clearMeasurement() {
        measurement.clear()
        currentMousePosition = nil
    }

    func clearAll() {
        image = nil
        measurement.clear()
        currentMousePosition = nil
    }
}
