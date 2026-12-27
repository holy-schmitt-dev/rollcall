/// How the room under the header is shared between the desk and the list beneath it.
public enum SplitLayout {
    /// The desk's share before the user has moved the divider.
    public static let usualShare = 0.62
    public static let leastDesk = 200.0
    public static let leastList = 120.0

    /// The desk's height in `room` points, for the share the user chose. Neither part is squeezed away;
    /// when there is not room for both at their least, the list keeps its least and the desk at least half.
    public static func deskHeight(room: Double, share: Double) -> Double {
        guard room > 0 else { return 0 }
        let most = max(room - leastList, room / 2)
        let least = min(leastDesk, most)
        return min(max(room * share, least), most)
    }

    /// The share that puts the divider `desk` points down, kept within the same limits.
    public static func share(forDesk desk: Double, room: Double) -> Double {
        guard room > 0 else { return usualShare }
        return deskHeight(room: room, share: desk / room) / room
    }
}
