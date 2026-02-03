import Foundation
import CoreGraphics

extension CGPoint {
    /// Calculate the angle in degrees at the vertex point, formed by two lines:
    /// one from vertex to point1, and one from vertex to point3.
    /// Returns the angle in degrees (0-180).
    static func angleBetween(point1: CGPoint, vertex: CGPoint, point3: CGPoint) -> Double {
        // Vector from vertex to point1
        let v1 = CGPoint(x: point1.x - vertex.x, y: point1.y - vertex.y)
        // Vector from vertex to point3
        let v2 = CGPoint(x: point3.x - vertex.x, y: point3.y - vertex.y)

        // Dot product
        let dotProduct = v1.x * v2.x + v1.y * v2.y

        // Magnitudes
        let magnitude1 = sqrt(v1.x * v1.x + v1.y * v1.y)
        let magnitude2 = sqrt(v2.x * v2.x + v2.y * v2.y)

        // Avoid division by zero
        guard magnitude1 > 0 && magnitude2 > 0 else {
            return 0
        }

        // Calculate angle using dot product formula
        var cosAngle = dotProduct / (magnitude1 * magnitude2)

        // Clamp to [-1, 1] to handle floating point errors
        cosAngle = max(-1, min(1, cosAngle))

        // Convert to degrees
        let angleRadians = acos(cosAngle)
        let angleDegrees = angleRadians * 180.0 / .pi

        return angleDegrees
    }

    /// Distance between two points
    func distance(to other: CGPoint) -> CGFloat {
        let dx = other.x - x
        let dy = other.y - y
        return sqrt(dx * dx + dy * dy)
    }
}
