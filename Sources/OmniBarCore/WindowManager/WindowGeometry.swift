import CoreGraphics
import Foundation

public enum WindowGeometry {
    public static func frameForDisplayMove(
        current: CGRect,
        sourceVisible: CGRect,
        targetVisible: CGRect
    ) -> CGRect {
        let newW = min(current.width, targetVisible.width)
        let newH = min(current.height, targetVisible.height)
        let relCenterX = sourceVisible.width > 0 ? (current.midX - sourceVisible.minX) / sourceVisible.width : 0.5
        let relCenterY = sourceVisible.height > 0 ? (current.midY - sourceVisible.minY) / sourceVisible.height : 0.5
        let desiredX = round(targetVisible.minX + relCenterX * targetVisible.width - newW / 2)
        let desiredY = round(targetVisible.minY + relCenterY * targetVisible.height - newH / 2)
        let newX = min(max(targetVisible.minX, desiredX), targetVisible.maxX - newW)
        let newY = min(max(targetVisible.minY, desiredY), targetVisible.maxY - newH)
        return CGRect(x: newX, y: newY, width: newW, height: newH)
    }
}
