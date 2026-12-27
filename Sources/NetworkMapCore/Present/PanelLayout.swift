/// How wide the detail panel beside the desk is.
public enum PanelLayout {
    public static let least = 300.0
    /// The room the desk and the list keep beside the panel.
    public static let leastBeside = 600.0

    /// The panel's width in a window `window` points wide. `chosen` is where the user dragged its edge to,
    /// or 0 before they have: then it takes about a third. Neither side is squeezed away.
    public static func width(window: Double, chosen: Double) -> Double {
        guard chosen > 0 else { return min(440, max(340, window * 0.32)) }
        let most = max(least, min(window - leastBeside, window * 0.6))
        return min(max(chosen, least), most)
    }
}
