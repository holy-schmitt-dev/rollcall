/// The most the app will read from, or wait for, any one device.
public enum Bounds {
    public static let bytes = 64 * 1024
    public static let time: Duration = .seconds(3)
}
