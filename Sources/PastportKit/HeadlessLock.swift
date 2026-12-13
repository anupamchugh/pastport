import Foundation

/// An explicit switch for a process that must read history without a Touch ID prompt.
///
/// The installed app and the CLI stay locked unless this process was started with
/// `--no-lock` or `PASTPORT_NO_LOCK=1`. Neither value is written into the app bundle.
public enum HeadlessLock {
    public static let environmentKey = "PASTPORT_NO_LOCK"

    public static func requested(arguments: [String], environment: [String: String]) -> Bool {
        if arguments.contains("--no-lock") { return true }
        return environment[environmentKey] == "1"
    }
}
