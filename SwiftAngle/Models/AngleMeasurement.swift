import Foundation
import CoreGraphics

struct MeasurementPoint: Identifiable, Equatable {
    let id = UUID()
    var position: CGPoint

    init(_ position: CGPoint) {
        self.position = position
    }

    init(x: CGFloat, y: CGFloat) {
        self.position = CGPoint(x: x, y: y)
    }
}

struct Line: Identifiable, Equatable {
    let id: UUID
    var start: CGPoint
    var end: CGPoint

    init(start: CGPoint, end: CGPoint) {
        self.id = UUID()
        self.start = start
        self.end = end
    }

    var isComplete: Bool {
        start != end
    }
}

struct Intersection: Identifiable {
    // Stable ID based on the two line IDs
    let id: String
    let point: CGPoint
    let line1: Line
    let line2: Line

    init(point: CGPoint, line1: Line, line2: Line) {
        // Create stable ID from line IDs (sorted to ensure consistency)
        let ids = [line1.id.uuidString, line2.id.uuidString].sorted()
        self.id = "\(ids[0])_\(ids[1])"
        self.point = point
        self.line1 = line1
        self.line2 = line2
    }

    // Check if a point is at (or very close to) the intersection
    private func isAtIntersection(_ p: CGPoint) -> Bool {
        let dist = hypot(p.x - point.x, p.y - point.y)
        return dist < 0.001  // Very small threshold in normalized coords
    }

    // The angles at this intersection (4 for crossing lines, 2 for shared endpoint)
    func angles() -> [AngleQuadrant] {
        // Get directions, excluding any endpoints that are AT the intersection
        var directions: [CGFloat] = []

        if !isAtIntersection(line1.start) {
            directions.append(atan2(line1.start.y - point.y, line1.start.x - point.x))
        }
        if !isAtIntersection(line1.end) {
            directions.append(atan2(line1.end.y - point.y, line1.end.x - point.x))
        }
        if !isAtIntersection(line2.start) {
            directions.append(atan2(line2.start.y - point.y, line2.start.x - point.x))
        }
        if !isAtIntersection(line2.end) {
            directions.append(atan2(line2.end.y - point.y, line2.end.x - point.x))
        }

        // Sort directions
        directions.sort()

        // Handle different cases based on number of distinct rays
        if directions.count == 2 {
            // Shared endpoint: only 2 rays = 2 angles
            let angle1 = directions[1] - directions[0]
            let angle2 = 2 * .pi - angle1

            return [
                AngleQuadrant(id: "\(id)_0", startAngle: directions[0], endAngle: directions[1], intersection: point),
                AngleQuadrant(id: "\(id)_1", startAngle: directions[1], endAngle: directions[0] + 2 * .pi, intersection: point)
            ]
        } else if directions.count >= 4 {
            // Normal crossing: 4 rays = 4 angles
            return [
                AngleQuadrant(id: "\(id)_0", startAngle: directions[0], endAngle: directions[1], intersection: point),
                AngleQuadrant(id: "\(id)_1", startAngle: directions[1], endAngle: directions[2], intersection: point),
                AngleQuadrant(id: "\(id)_2", startAngle: directions[2], endAngle: directions[3], intersection: point),
                AngleQuadrant(id: "\(id)_3", startAngle: directions[3], endAngle: directions[0] + 2 * .pi, intersection: point)
            ]
        } else if directions.count == 3 {
            // One shared endpoint: 3 rays = 3 angles
            return [
                AngleQuadrant(id: "\(id)_0", startAngle: directions[0], endAngle: directions[1], intersection: point),
                AngleQuadrant(id: "\(id)_1", startAngle: directions[1], endAngle: directions[2], intersection: point),
                AngleQuadrant(id: "\(id)_2", startAngle: directions[2], endAngle: directions[0] + 2 * .pi, intersection: point)
            ]
        }

        return []
    }
}

struct AngleQuadrant: Identifiable {
    let id: String  // Stable ID
    let startAngle: CGFloat  // radians
    let endAngle: CGFloat    // radians
    let intersection: CGPoint

    // The angular span of this quadrant (always positive, going counterclockwise)
    var angleSpan: CGFloat {
        var diff = endAngle - startAngle
        while diff <= 0 { diff += 2 * .pi }
        while diff > 2 * .pi { diff -= 2 * .pi }
        return diff
    }

    var degrees: CGFloat {
        return angleSpan * 180 / .pi
    }

    // Middle angle for positioning the indicator (bisects the angle)
    var midAngle: CGFloat {
        return startAngle + angleSpan / 2
    }
}

struct LineMeasurement {
    var lines: [Line] = []
    var currentLineStart: CGPoint? = nil  // When drawing a new line
    var selectedAngleIds: Set<String> = []  // Which angle indicators are selected (can be multiple)
    private var processedIntersectionIds: Set<String> = []  // Track intersections we've auto-processed

    var isDrawingLine: Bool {
        currentLineStart != nil
    }

    // Find all intersections between lines
    var intersections: [Intersection] {
        var result: [Intersection] = []
        for i in 0..<lines.count {
            for j in (i+1)..<lines.count {
                if let point = lineIntersection(lines[i], lines[j]) {
                    result.append(Intersection(point: point, line1: lines[i], line2: lines[j]))
                }
            }
        }
        return result
    }

    mutating func startLine(at point: CGPoint) {
        currentLineStart = point
    }

    mutating func completeLine(at point: CGPoint) {
        guard let start = currentLineStart else { return }
        if start.distance(to: point) > 0.01 {  // Minimum line length
            lines.append(Line(start: start, end: point))
            // Auto-select smallest angle for any new intersections
            autoSelectSmallestAnglesForNewIntersections()
        }
        currentLineStart = nil
    }

    // Auto-select the smallest angle for any intersection we haven't processed yet
    private mutating func autoSelectSmallestAnglesForNewIntersections() {
        for intersection in intersections {
            // Skip if we've already processed this intersection
            if processedIntersectionIds.contains(intersection.id) {
                continue
            }

            // Mark as processed
            processedIntersectionIds.insert(intersection.id)

            // Find the smallest angle
            let angles = intersection.angles()
            if let smallestAngle = angles.min(by: { $0.degrees < $1.degrees }) {
                selectedAngleIds.insert(smallestAngle.id)
            }
        }
    }

    mutating func cancelLine() {
        currentLineStart = nil
    }

    mutating func updateLineEnd(at index: Int, to point: CGPoint) {
        guard index >= 0 && index < lines.count else { return }
        lines[index].end = point
    }

    mutating func updateLineStart(at index: Int, to point: CGPoint) {
        guard index >= 0 && index < lines.count else { return }
        lines[index].start = point
    }

    // Call this after dragging ends to auto-select angles for new intersections
    mutating func finalizeEndpointMove() {
        autoSelectSmallestAnglesForNewIntersections()
    }

    mutating func toggleAngle(_ id: String) {
        if selectedAngleIds.contains(id) {
            selectedAngleIds.remove(id)
        } else {
            selectedAngleIds.insert(id)
        }
    }

    func isAngleSelected(_ id: String) -> Bool {
        selectedAngleIds.contains(id)
    }

    mutating func removeLastLine() {
        guard !lines.isEmpty else { return }
        lines.removeLast()
        // Clear selections and processed state since intersections may have changed
        selectedAngleIds.removeAll()
        processedIntersectionIds.removeAll()
    }

    mutating func clear() {
        lines.removeAll()
        currentLineStart = nil
        selectedAngleIds.removeAll()
        processedIntersectionIds.removeAll()
    }

    // Check if two points are the same (within tolerance)
    private func pointsEqual(_ p1: CGPoint, _ p2: CGPoint, tolerance: CGFloat = 0.001) -> Bool {
        return hypot(p1.x - p2.x, p1.y - p2.y) < tolerance
    }

    // Calculate intersection point of two lines
    private func lineIntersection(_ line1: Line, _ line2: Line) -> CGPoint? {
        // First check for shared endpoints (stable detection)
        if pointsEqual(line1.start, line2.start) { return line1.start }
        if pointsEqual(line1.start, line2.end) { return line1.start }
        if pointsEqual(line1.end, line2.start) { return line1.end }
        if pointsEqual(line1.end, line2.end) { return line1.end }

        // Parametric line intersection for crossing lines
        let x1 = line1.start.x, y1 = line1.start.y
        let x2 = line1.end.x, y2 = line1.end.y
        let x3 = line2.start.x, y3 = line2.start.y
        let x4 = line2.end.x, y4 = line2.end.y

        let denom = (x1 - x2) * (y3 - y4) - (y1 - y2) * (x3 - x4)
        if abs(denom) < 0.0001 { return nil }  // Lines are parallel

        let t = ((x1 - x3) * (y3 - y4) - (y1 - y3) * (x3 - x4)) / denom
        let u = -((x1 - x2) * (y1 - y3) - (y1 - y2) * (x1 - x3)) / denom

        // Check if intersection is within both line segments (with small tolerance)
        let tolerance: CGFloat = 0.001
        if t >= -tolerance && t <= 1 + tolerance && u >= -tolerance && u <= 1 + tolerance {
            let x = x1 + t * (x2 - x1)
            let y = y1 + t * (y2 - y1)
            return CGPoint(x: x, y: y)
        }
        return nil
    }
}
