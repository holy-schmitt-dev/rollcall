/// How the desk drawing is scaled and placed in a view.
public struct DeskFit: Sendable, Equatable {
    /// A desk with one machine on it is not blown up past this.
    public static let most = 8.0

    public var scale: Double
    public var x: Double
    public var y: Double

    public init(scale: Double, x: Double, y: Double) {
        self.scale = scale
        self.x = x
        self.y = y
    }

    /// The largest fit that shows the whole desk, centred, with room above for a lifted machine and its name tag.
    public static func fitting(
        _ scene: DeskScene, width: Double, height: Double, padding: Double = 16, headroom: Double = 10
    ) -> DeskFit {
        fitting(
            deskWidth: scene.width, deskDepth: scene.depth, deskTop: scene.top, width: width, height: height, padding: padding,
            headroom: headroom)
    }

    /// The same for a desk of any size, so a view can ease from one size to the next.
    public static func fitting(
        deskWidth: Double, deskDepth: Double, deskTop: Double, width: Double, height: Double, padding: Double = 16,
        headroom: Double = 10
    ) -> DeskFit {
        fitting(
            left: -deskDepth * 0.866, right: deskWidth * 0.866, top: deskTop - headroom,
            bottom: (deskWidth + deskDepth) * 0.5 + DeskLayout.slab, width: width, height: height, padding: padding)
    }

    /// The largest fit that shows a drawing with these edges, centred: for a desk that is part of the way round a turn.
    public static func fitting(
        left: Double, right: Double, top: Double, bottom: Double, width: Double, height: Double, padding: Double = 16
    ) -> DeskFit {
        let scale = min(most, max(width - 2 * padding, 1) / (right - left), max(height - 2 * padding, 1) / (bottom - top))
        return DeskFit(scale: scale, x: (width - (left + right) * scale) / 2, y: (height - (top + bottom) * scale) / 2)
    }

    /// A point of the drawing, in the view.
    public func point(_ point: DeskPoint) -> DeskPoint {
        DeskPoint(point.x * scale + x, point.y * scale + y)
    }

    /// A point of the view, on the drawing.
    public func desk(_ point: DeskPoint) -> DeskPoint {
        DeskPoint((point.x - x) / scale, (point.y - y) / scale)
    }
}
