/// How the user has moved the desk: closer, across, and round in quarter turns.
public struct DeskCamera: Sendable, Equatable {
    /// The closest the desk can be brought, as a multiple of the size that shows all of it.
    public static let closest = 6.0

    /// 1 shows the whole desk.
    public private(set) var zoom = 1.0
    /// How far the drawing is moved in the view, in points.
    public private(set) var x = 0.0
    public private(set) var y = 0.0
    /// Quarter turns, 0 to 3. Each one swings the desk's left corner round to the front: anticlockwise
    /// as seen from above.
    public private(set) var turns = 0

    public init() {}

    public var isHome: Bool { self == DeskCamera() }

    /// The fit with the camera on it: grown about the middle of the view, then moved. The move is held
    /// to what this view allows, so a window made smaller never leaves the desk out of sight.
    public func applied(to fit: DeskFit, width: Double, height: Double) -> DeskFit {
        let reach = reach(width: width, height: height)
        let cx = width / 2, cy = height / 2
        return DeskFit(
            scale: fit.scale * zoom, x: cx + (fit.x - cx) * zoom + min(max(x, -reach.x), reach.x),
            y: cy + (fit.y - cy) * zoom + min(max(y, -reach.y), reach.y))
    }

    /// Brings the desk closer or further by a factor, keeping what is under `point` of the view where it is.
    public mutating func zoom(by factor: Double, at point: DeskPoint, width: Double, height: Double) {
        let next = min(max(zoom * factor, 1), Self.closest)
        let change = next / zoom
        x = (point.x - width / 2) * (1 - change) + x * change
        y = (point.y - height / 2) * (1 - change) + y * change
        zoom = next
        keepInView(width: width, height: height)
    }

    /// Moves the desk across the view. It only goes as far as zooming has pushed it out of view.
    public mutating func pan(x dx: Double, y dy: Double, width: Double, height: Double) {
        x += dx
        y += dy
        keepInView(width: width, height: height)
    }

    /// Brings the desk this close with one spot in the middle of the view, as far as the desk can move.
    /// `point` is where the spot is drawn when the whole desk shows.
    public mutating func focus(on point: DeskPoint, zoom closeness: Double, width: Double, height: Double) {
        zoom = min(max(closeness, 1), Self.closest)
        x = (width / 2 - point.x) * zoom
        y = (height / 2 - point.y) * zoom
        keepInView(width: width, height: height)
    }

    /// Goes back to how close and where an earlier view was. The desk stays turned the way it is now.
    public mutating func stepBack(to earlier: DeskCamera, width: Double, height: Double) {
        zoom = earlier.zoom
        x = earlier.x
        y = earlier.y
        keepInView(width: width, height: height)
    }

    public mutating func turn(by quarters: Int) {
        turns = ((turns + quarters) % 4 + 4) % 4
    }

    public mutating func goHome() {
        self = DeskCamera()
    }

    /// A camera part of the way from this one to another, for easing. The turn is the other's.
    public func towards(_ other: DeskCamera, _ amount: Double) -> DeskCamera {
        var result = other
        result.zoom = zoom + (other.zoom - zoom) * amount
        result.x = x + (other.x - x) * amount
        result.y = y + (other.y - y) * amount
        return result
    }

    private func reach(width: Double, height: Double) -> (x: Double, y: Double) {
        ((zoom - 1) * width / 2, (zoom - 1) * height / 2)
    }

    private mutating func keepInView(width: Double, height: Double) {
        let reach = reach(width: width, height: height)
        x = min(max(x, -reach.x), reach.x)
        y = min(max(y, -reach.y), reach.y)
    }
}
