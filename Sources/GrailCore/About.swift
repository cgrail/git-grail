import Foundation

/// The version text of the About panel.
public enum About {
    /// The Info.plist key with the commit of the build. `scripts/bundle.sh` sets it.
    public static let commitKey = "GitGrailCommit"

    /// The build part of the version, for example "58, commit a8d571c". The About panel shows it after the version.
    /// Nil when the build has no commit, for example a build from Xcode. Then the panel shows the build number only.
    public static func build(_ info: [String: Any]) -> String? {
        guard let commit = info[commitKey] as? String, !commit.isEmpty else { return nil }
        let number = info["CFBundleVersion"] as? String ?? ""
        return number.isEmpty ? "commit \(commit)" : "\(number), commit \(commit)"
    }
}
