import Foundation

/// The one thing the app ever does with admin rights, and only when the user asks for it: read this
/// Mac's own table of neighbours, which macOS 27 hides from apps. That table holds each device's
/// hardware address, and the hardware address says who made the device.
///
/// The command is fixed text. Nothing from the network or from the user is put into it, nothing is
/// installed, nothing is changed, and nothing is sent to any device: the table is read from this Mac.
/// macOS shows its own password prompt; the app never sees the password.
public enum AdminRead {
    public static let prompt =
        "Roll Call wants to read the hardware addresses of the devices on this network, to work out who made each one. "
        + "Nothing is installed or changed."

    static let script = "do shell script \"/usr/sbin/arp -an\" with prompt \"\(prompt)\" with administrator privileges"

    /// The system's own script runner, given the command as one argument: no shell reads it.
    static let tool = "/usr/bin/osascript"
    static let arguments = ["-e", script]

    /// The devices that have a hardware address in what the command printed.
    static func entries(from output: String) -> [NeighbourEntry] {
        // AppleScript hands lines back separated by carriage returns.
        let text = output.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        return NeighbourTable.parse(text).filter { $0.hardwareAddress != nil }
    }

    /// What a run came to. nil when the tool could not be started, the user said no at the prompt, or
    /// nothing with a hardware address came back.
    static func read(_ output: String?) -> [NeighbourEntry]? {
        let found = output.map(entries) ?? []
        return found.isEmpty ? nil : found
    }

    /// Shows the macOS password prompt and reads the table.
    public static func neighbours() async -> [NeighbourEntry]? {
        read(await SocketKit.offload { ToolRunner.run(tool, arguments) })
    }
}
