import SwiftUI

public enum EDSProgressButtonState: Sendable {
    case idle, running, paused, completed
}

public enum EDSProgressValuePlacement: Sendable {
    case top, center, bottom, hidden
}

public struct EDSCircularProgressStyle {
    public var diameter: CGFloat
    public var ringWidth: CGFloat
    public var ringSpacing: CGFloat
    public var tint: Color?
    public var trackColor: Color?
    public var idleBackground: Color?
    public var runningBackground: Color?
    public var pausedBackground: Color?
    public var completedBackground: Color?
    public var startAngle: Angle

    public init(diameter: CGFloat = 160, ringWidth: CGFloat = 6, ringSpacing: CGFloat = 10,
                tint: Color? = nil, trackColor: Color? = nil, idleBackground: Color? = nil,
                runningBackground: Color? = nil, pausedBackground: Color? = nil,
                completedBackground: Color? = nil, startAngle: Angle = .degrees(-90)) {
        self.diameter = diameter
        self.ringWidth = ringWidth
        self.ringSpacing = ringSpacing
        self.tint = tint
        self.trackColor = trackColor
        self.idleBackground = idleBackground
        self.runningBackground = runningBackground
        self.pausedBackground = pausedBackground
        self.completedBackground = completedBackground
        self.startAngle = startAngle
    }

    var resolvedDiameter: CGFloat { diameter.isFinite ? max(44, diameter) : 160 }
    var resolvedWidth: CGFloat { ringWidth.isFinite ? min(resolvedDiameter / 8, max(1, ringWidth)) : 6 }
    var resolvedSpacing: CGFloat { ringSpacing.isFinite ? min(resolvedDiameter / 8, max(0, ringSpacing)) : 10 }
    var innerDiameter: CGFloat { resolvedDiameter - 2 * (resolvedWidth + resolvedSpacing) }
}
