/// Brings the desk in on the machine that is picked and puts it back when nothing is.
///
/// The user's own zooming and moving wins: a desk they have moved since the last pick is left where
/// they put it, and a desk they had already brought closer stays that close.
public struct DeskFocus: Sendable, Equatable {
    /// How close the desk comes to a picked machine: a little, so its neighbours stay in view.
    public static let closeness = 1.5

    /// Where the desk was before the first machine was picked.
    private var before: DeskCamera?
    /// Where picking last left it.
    private var left: DeskCamera?

    public init() {}

    /// The view for a machine just picked. `point` is where it is drawn when the whole desk shows.
    public mutating func pick(at point: DeskPoint, from camera: DeskCamera, width: Double, height: Double) -> DeskCamera {
        if before == nil { before = camera }
        var next = camera
        next.focus(on: point, zoom: max(camera.zoom, Self.closeness), width: width, height: height)
        left = next
        return next
    }

    /// The view once nothing is picked: back where it was, unless the user has moved the desk since.
    public mutating func release(from camera: DeskCamera, width: Double, height: Double) -> DeskCamera {
        defer {
            before = nil
            left = nil
        }
        guard let before, isUntouched(camera) else { return camera }
        var next = camera
        next.stepBack(to: before, width: width, height: height)
        return next
    }

    /// The view after the picked machine has moved in the view (the desk was turned, the window changed
    /// size): the machine is kept in the middle, unless the user has moved the desk since.
    public mutating func follow(to point: DeskPoint, from camera: DeskCamera, width: Double, height: Double) -> DeskCamera {
        guard isUntouched(camera) else { return camera }
        var next = camera
        next.focus(on: point, zoom: camera.zoom, width: width, height: height)
        left = next
        return next
    }

    /// Whether the desk is still as close and in the same place as picking left it. A turn is not a move.
    private func isUntouched(_ camera: DeskCamera) -> Bool {
        guard let left else { return false }
        return camera.zoom == left.zoom && camera.x == left.x && camera.y == left.y
    }
}
