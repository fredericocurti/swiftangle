import SwiftUI
import AppKit

struct AngleOverlayView: View {
    @ObservedObject var viewModel: ImageViewModel
    let imageSize: CGSize          // Displayed image size on screen
    let containerSize: CGSize
    let originalImageSize: CGSize  // Original image dimensions for normalization
    var zoomScale: CGFloat = 1.0
    var panOffset: CGSize = .zero

    @State private var draggingEndpoint: (lineIndex: Int, isStart: Bool)? = nil

    private var lineWidth: CGFloat { viewModel.lineWidth }
    private var endpointRadius: CGFloat { viewModel.dotSize }
    private let hitTestRadius: CGFloat = 15
    private let snapRadius: CGFloat = 12  // Screen pixels for snapping endpoints together
    private var angleIndicatorRadius: CGFloat { viewModel.dotSize }  // Same size as line handles
    private let baseArcRadius: CGFloat = 18  // Base arc radius
    private let baseIndicatorDistance: CGFloat = 28  // Past the arc

    // Computed distances based on slider
    private var angleArcRadius: CGFloat { baseArcRadius * viewModel.angleDisplayDistance }
    private var indicatorDistance: CGFloat { baseIndicatorDistance * viewModel.angleDisplayDistance }
    // Label offset from indicators
    private var labelDistance: CGFloat { indicatorDistance + 31 }

    var body: some View {
        Canvas { context, size in
            let offset = imageOffset

            // LAYER 1: Draw angle arcs first (behind everything)
            for intersection in viewModel.measurement.intersections {
                let point = normalizedToScreen(intersection.point, offset: offset)
                let screenAngles = calculateScreenSpaceAngles(for: intersection, at: point, offset: offset)
                let angles = intersection.angles()

                for i in 0..<angles.count {
                    if viewModel.measurement.isAngleSelected(angles[i].id) {
                        drawAngleArcScreenSpace(context: context, center: point, startAngle: screenAngles[i].start, angleSpan: screenAngles[i].span)
                    }
                }
            }

            // LAYER 2: Draw completed lines (on top of arcs)
            for line in viewModel.measurement.lines {
                let start = normalizedToScreen(line.start, offset: offset)
                let end = normalizedToScreen(line.end, offset: offset)

                var path = Path()
                path.move(to: start)
                path.addLine(to: end)
                context.stroke(path, with: .color(viewModel.lineColor), lineWidth: lineWidth)
            }

            // LAYER 3: Draw line being drawn (preview)
            if let startPoint = viewModel.measurement.currentLineStart,
               let mousePos = viewModel.currentMousePosition {
                let start = normalizedToScreen(startPoint, offset: offset)
                let end = normalizedToScreen(mousePos, offset: offset)

                var path = Path()
                path.move(to: start)
                path.addLine(to: end)
                context.stroke(path, with: .color(viewModel.lineColor.opacity(0.6)), lineWidth: lineWidth)

                // Draw start endpoint
                if viewModel.showLineDots {
                    drawEndpoint(context: context, at: start, isDragging: false)
                }
            }

            // LAYER 4: Draw endpoints for completed lines
            if viewModel.showLineDots {
                for line in viewModel.measurement.lines {
                    let start = normalizedToScreen(line.start, offset: offset)
                    let end = normalizedToScreen(line.end, offset: offset)
                    let lineIndex = viewModel.measurement.lines.firstIndex(where: { $0.id == line.id })
                    drawEndpoint(context: context, at: start, isDragging: draggingEndpoint?.lineIndex == lineIndex && draggingEndpoint?.isStart == true)
                    drawEndpoint(context: context, at: end, isDragging: draggingEndpoint?.lineIndex == lineIndex && draggingEndpoint?.isStart == false)
                }
            }

            // LAYER 5: Draw intersection dots and angle indicators
            for intersection in viewModel.measurement.intersections {
                let point = normalizedToScreen(intersection.point, offset: offset)
                let screenAngles = calculateScreenSpaceAngles(for: intersection, at: point, offset: offset)
                let angles = intersection.angles()

                // Draw angle indicators and labels around the intersection
                for i in 0..<angles.count {
                    let midAngle = screenAngles[i].mid
                    let degrees = screenAngles[i].degrees
                    let isSelected = viewModel.measurement.isAngleSelected(angles[i].id)

                    // Draw indicator circle (if enabled)
                    if viewModel.showAngleIndicators {
                        let indicatorPos = CGPoint(
                            x: point.x + cos(midAngle) * indicatorDistance,
                            y: point.y + sin(midAngle) * indicatorDistance
                        )

                        let indicatorRect = CGRect(
                            x: indicatorPos.x - angleIndicatorRadius,
                            y: indicatorPos.y - angleIndicatorRadius,
                            width: angleIndicatorRadius * 2,
                            height: angleIndicatorRadius * 2
                        )

                        // Background
                        context.fill(
                            Circle().path(in: indicatorRect),
                            with: .color(isSelected ? .blue : .orange)
                        )

                        // Border
                        context.stroke(
                            Circle().path(in: indicatorRect),
                            with: .color(.white),
                            lineWidth: 1.5
                        )
                    }

                    // Draw angle label if selected and labels enabled
                    if isSelected && viewModel.showAngleLabels {
                        drawAngleLabelScreenSpace(context: context, center: point, midAngle: midAngle, degrees: degrees)
                    }
                }
            }
        }
        .opacity(viewModel.overlayOpacity)
        .contentShape(Rectangle())
        .onContinuousHover { phase in
            switch phase {
            case .active(let location):
                if viewModel.measurement.isDrawingLine {
                    let offset = imageOffset
                    let normalized = screenToNormalized(location, offset: offset)
                    let clamped = CGPoint(
                        x: max(0, min(1, normalized.x)),
                        y: max(0, min(1, normalized.y))
                    )
                    viewModel.currentMousePosition = clamped
                }

                // Update cursor based on what's under the mouse
                updateCursor(at: location)
            case .ended:
                NSCursor.arrow.set()
            }
        }
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { value in
                    handleDrag(at: value.location, startLocation: value.startLocation)
                }
                .onEnded { value in
                    handleDragEnd(at: value.location, startLocation: value.startLocation)
                }
        )
    }

    private var imageOffset: CGPoint {
        CGPoint(
            x: (containerSize.width - imageSize.width) / 2,
            y: (containerSize.height - imageSize.height) / 2
        )
    }

    // Check if a normalized point is at the intersection
    private func isAtIntersection(_ p: CGPoint, intersection: CGPoint) -> Bool {
        let dist = hypot(p.x - intersection.x, p.y - intersection.y)
        return dist < 0.001
    }

    // Calculate screen-space angles for an intersection
    private func calculateScreenSpaceAngles(for intersection: Intersection, at point: CGPoint, offset: CGPoint) -> [(start: CGFloat, span: CGFloat, mid: CGFloat, degrees: CGFloat)] {
        let line1Start = normalizedToScreen(intersection.line1.start, offset: offset)
        let line1End = normalizedToScreen(intersection.line1.end, offset: offset)
        let line2Start = normalizedToScreen(intersection.line2.start, offset: offset)
        let line2End = normalizedToScreen(intersection.line2.end, offset: offset)

        // Only include directions for endpoints that aren't at the intersection
        var directions: [CGFloat] = []
        if !isAtIntersection(intersection.line1.start, intersection: intersection.point) {
            directions.append(atan2(line1Start.y - point.y, line1Start.x - point.x))
        }
        if !isAtIntersection(intersection.line1.end, intersection: intersection.point) {
            directions.append(atan2(line1End.y - point.y, line1End.x - point.x))
        }
        if !isAtIntersection(intersection.line2.start, intersection: intersection.point) {
            directions.append(atan2(line2Start.y - point.y, line2Start.x - point.x))
        }
        if !isAtIntersection(intersection.line2.end, intersection: intersection.point) {
            directions.append(atan2(line2End.y - point.y, line2End.x - point.x))
        }
        directions.sort()

        var result: [(start: CGFloat, span: CGFloat, mid: CGFloat, degrees: CGFloat)] = []
        let count = directions.count
        for i in 0..<count {
            let startAngle = directions[i]
            let endAngle = i < count - 1 ? directions[i + 1] : directions[0] + 2 * .pi
            var angleSpan = endAngle - startAngle
            while angleSpan <= 0 { angleSpan += 2 * .pi }
            let midAngle = startAngle + angleSpan / 2
            let degrees = angleSpan * 180 / .pi
            result.append((start: startAngle, span: angleSpan, mid: midAngle, degrees: degrees))
        }
        return result
    }

    // Convert normalized coordinates (0-1) to screen coordinates
    private func normalizedToScreen(_ normalized: CGPoint, offset: CGPoint) -> CGPoint {
        let screenX = normalized.x * imageSize.width + offset.x
        let screenY = normalized.y * imageSize.height + offset.y
        return CGPoint(x: screenX, y: screenY)
    }

    // Convert screen coordinates to normalized coordinates (0-1)
    private func screenToNormalized(_ screen: CGPoint, offset: CGPoint) -> CGPoint {
        guard imageSize.width > 0 && imageSize.height > 0 else { return .zero }
        let normalizedX = (screen.x - offset.x) / imageSize.width
        let normalizedY = (screen.y - offset.y) / imageSize.height
        return CGPoint(x: normalizedX, y: normalizedY)
    }

    private func drawEndpoint(context: GraphicsContext, at position: CGPoint, isDragging: Bool) {
        let radius = isDragging ? endpointRadius + 2 : endpointRadius

        // White border
        let outerRect = CGRect(
            x: position.x - radius - 2,
            y: position.y - radius - 2,
            width: (radius + 2) * 2,
            height: (radius + 2) * 2
        )
        context.fill(Circle().path(in: outerRect), with: .color(.white))

        // Red fill
        let innerRect = CGRect(
            x: position.x - radius,
            y: position.y - radius,
            width: radius * 2,
            height: radius * 2
        )
        context.fill(Circle().path(in: innerRect), with: .color(.red))
    }

    private func drawAngleArcScreenSpace(context: GraphicsContext, center: CGPoint, startAngle: CGFloat, angleSpan: CGFloat) {
        var path = Path()
        path.addArc(
            center: center,
            radius: angleArcRadius,
            startAngle: Angle(radians: startAngle),
            endAngle: Angle(radians: startAngle + angleSpan),
            clockwise: false
        )
        context.stroke(path, with: .color(viewModel.arcColor), lineWidth: viewModel.arcWidth)
    }

    private func drawAngleLabelScreenSpace(context: GraphicsContext, center: CGPoint, midAngle: CGFloat, degrees: CGFloat) {
        // Position label using the computed labelDistance property
        let labelPos = CGPoint(
            x: center.x + cos(midAngle) * labelDistance,
            y: center.y + sin(midAngle) * labelDistance
        )

        let fontSize = viewModel.labelFontSize
        let angleText: String
        let boxWidth: CGFloat

        if viewModel.showDMS {
            // Convert to degrees, minutes, seconds
            let totalSeconds = degrees * 3600
            let d = Int(totalSeconds / 3600)
            let m = Int((totalSeconds.truncatingRemainder(dividingBy: 3600)) / 60)
            let s = Int(totalSeconds.truncatingRemainder(dividingBy: 60))
            angleText = "\(d)° \(m)' \(s)\""
            boxWidth = fontSize * 5.8
        } else {
            angleText = String(format: "%.1f°", degrees)
            boxWidth = fontSize * 4.2
        }

        let text = Text(angleText)
            .font(.system(size: fontSize, weight: .bold))
            .foregroundColor(.white)

        // Background sized to fit the text
        let boxHeight = fontSize * 1.7
        let bgRect = CGRect(x: labelPos.x - boxWidth/2, y: labelPos.y - boxHeight/2, width: boxWidth, height: boxHeight)
        context.fill(RoundedRectangle(cornerRadius: 4).path(in: bgRect), with: .color(.black.opacity(0.8)))

        context.draw(text, at: labelPos)
    }

    // Update cursor based on what's under the mouse
    private func updateCursor(at location: CGPoint) {
        // Check if hovering over an endpoint (draggable)
        if findEndpointNear(location) != nil {
            NSCursor.openHand.set()
            return
        }

        // Check if hovering over an angle indicator (clickable)
        if viewModel.showAngleIndicators && findAngleIndicatorNear(location) != nil {
            NSCursor.pointingHand.set()
            return
        }

        // Default cursor
        NSCursor.crosshair.set()
    }

    // Find endpoint near a location for dragging
    // Iterates in reverse to prefer most recently created lines (when handles overlap)
    private func findEndpointNear(_ location: CGPoint) -> (lineIndex: Int, isStart: Bool)? {
        let offset = imageOffset

        // Iterate in reverse to prefer newer lines when handles are stacked
        for index in (0..<viewModel.measurement.lines.count).reversed() {
            let line = viewModel.measurement.lines[index]
            let startScreen = normalizedToScreen(line.start, offset: offset)
            let endScreen = normalizedToScreen(line.end, offset: offset)

            let distToStart = hypot(location.x - startScreen.x, location.y - startScreen.y)
            let distToEnd = hypot(location.x - endScreen.x, location.y - endScreen.y)

            if distToStart <= hitTestRadius {
                return (index, true)
            }
            if distToEnd <= hitTestRadius {
                return (index, false)
            }
        }
        return nil
    }

    // Find angle indicator near a location
    private func findAngleIndicatorNear(_ location: CGPoint) -> String? {
        let offset = imageOffset

        for intersection in viewModel.measurement.intersections {
            let point = normalizedToScreen(intersection.point, offset: offset)
            let screenAngles = calculateScreenSpaceAngles(for: intersection, at: point, offset: offset)
            let angles = intersection.angles()

            for i in 0..<angles.count {
                let indicatorPos = CGPoint(
                    x: point.x + cos(screenAngles[i].mid) * indicatorDistance,
                    y: point.y + sin(screenAngles[i].mid) * indicatorDistance
                )

                let distance = hypot(location.x - indicatorPos.x, location.y - indicatorPos.y)
                if distance <= angleIndicatorRadius + 10 {  // Generous hit area
                    return angles[i].id
                }
            }
        }
        return nil
    }

    private func handleDrag(at location: CGPoint, startLocation: CGPoint) {
        let offset = imageOffset

        // Don't start dragging endpoints if we're currently drawing a line
        if viewModel.measurement.isDrawingLine {
            return
        }

        // If we haven't started dragging yet, check if we're near an endpoint
        if draggingEndpoint == nil {
            if let endpoint = findEndpointNear(startLocation) {
                draggingEndpoint = endpoint
            }
        }

        // If we're dragging an endpoint, update its position
        if let endpoint = draggingEndpoint {
            let normalized = screenToNormalized(location, offset: offset)
            var clamped = CGPoint(
                x: max(0, min(1, normalized.x)),
                y: max(0, min(1, normalized.y))
            )

            // Check for snap targets (other endpoints)
            if let snapTarget = findSnapTarget(for: location, excludingLine: endpoint.lineIndex, excludingStart: endpoint.isStart) {
                clamped = snapTarget
            }

            viewModel.updateLineEndpoint(lineIndex: endpoint.lineIndex, isStart: endpoint.isStart, to: clamped)
        }
    }

    // Find an endpoint to snap to (excluding the one being dragged)
    private func findSnapTarget(for screenLocation: CGPoint, excludingLine: Int, excludingStart: Bool) -> CGPoint? {
        let offset = imageOffset

        for (index, line) in viewModel.measurement.lines.enumerated() {
            // Check start endpoint
            if !(index == excludingLine && excludingStart) {
                let startScreen = normalizedToScreen(line.start, offset: offset)
                let dist = hypot(screenLocation.x - startScreen.x, screenLocation.y - startScreen.y)
                if dist <= snapRadius {
                    return line.start
                }
            }

            // Check end endpoint
            if !(index == excludingLine && !excludingStart) {
                let endScreen = normalizedToScreen(line.end, offset: offset)
                let dist = hypot(screenLocation.x - endScreen.x, screenLocation.y - endScreen.y)
                if dist <= snapRadius {
                    return line.end
                }
            }
        }

        return nil
    }

    private func handleDragEnd(at location: CGPoint, startLocation: CGPoint) {
        let offset = imageOffset

        // If we were dragging an endpoint, finalize and end the drag
        if draggingEndpoint != nil {
            viewModel.finalizeEndpointMove()
            draggingEndpoint = nil
            return
        }

        // Check if click is within image bounds
        let imageRect = CGRect(
            x: offset.x,
            y: offset.y,
            width: imageSize.width,
            height: imageSize.height
        )
        guard imageRect.contains(location) else { return }

        // Convert to normalized coordinates
        let normalizedPoint = screenToNormalized(location, offset: offset)
        var clampedPoint = CGPoint(
            x: max(0, min(1, normalizedPoint.x)),
            y: max(0, min(1, normalizedPoint.y))
        )

        // Check for snap to existing endpoints
        if let snapTarget = findSnapTargetForNewPoint(screenLocation: location) {
            clampedPoint = snapTarget
        }

        // If we're drawing a line, complete it (even if near existing endpoint - snap to it)
        if viewModel.measurement.isDrawingLine {
            viewModel.completeLine(at: clampedPoint)
            return
        }

        // Not drawing - check if we clicked on an angle indicator
        if let angleId = findAngleIndicatorNear(location) {
            viewModel.toggleAngle(angleId)
            return
        }

        // Check if we clicked on an existing endpoint (would start drag, handled by handleDrag)
        if findEndpointNear(location) != nil {
            return
        }

        // Start a new line
        viewModel.startLine(at: clampedPoint)
    }

    // Find an endpoint to snap to when creating a new point
    private func findSnapTargetForNewPoint(screenLocation: CGPoint) -> CGPoint? {
        let offset = imageOffset

        for line in viewModel.measurement.lines {
            let startScreen = normalizedToScreen(line.start, offset: offset)
            let endScreen = normalizedToScreen(line.end, offset: offset)

            if hypot(screenLocation.x - startScreen.x, screenLocation.y - startScreen.y) <= snapRadius {
                return line.start
            }
            if hypot(screenLocation.x - endScreen.x, screenLocation.y - endScreen.y) <= snapRadius {
                return line.end
            }
        }
        return nil
    }
}
