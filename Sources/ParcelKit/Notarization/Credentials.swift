import Foundation

/// Keychain-backed notarization credentials.
///
/// Parcel never reads, stores or transports the secrets themselves: it hands
/// the terminal to `notarytool store-credentials`, which prompts the user and
/// writes the result into the keychain. A `.parcel` file only ever names the
/// profile, which is what makes it safe to commit.
public enum Credentials {
    /// The keychain service `notarytool` stores its profiles under.
    static let keychainService = "com.apple.gke.notary.tool"

    public static func add(profile: String) throws {
        let toolchain = Toolchain.shared
        let (launchPath, prefix): (String, [String])
        if let direct = toolchain.path(for: .notarytool) {
            (launchPath, prefix) = (direct, [])
        } else {
            (launchPath, prefix) = (try toolchain.require(.xcrun), ["notarytool"])
        }

        let console = Console.shared
        console.line("notarytool will ask for your Apple ID, team identifier and an app-specific password.")
        console.line(console.dim("The credentials go straight into your keychain; Parcel never sees them."))
        console.blank()

        let status = try Shell.runInteractive(launchPath, prefix + ["store-credentials", profile])
        guard status == 0 else {
            throw ParcelError("notarytool could not store the profile '\(profile)'.")
        }

        console.blank()
        console.success("Stored keychain profile '\(profile)'")
        console.line("Reference it from a configuration with:")
        console.line("")
        console.line("    [Notarization]")
        console.line("    Enabled=true")
        console.line("    Profile=\(profile)")
    }

    /// True when a profile of this name is present in the keychain.
    public static func exists(profile: String) -> Bool {
        guard let security = Toolchain.shared.path(for: .security) else { return false }
        let result = try? Shell.run(security, [
            "find-generic-password", "-s", keychainService, "-a", profile,
        ])
        return result?.succeeded ?? false
    }

    public static func check(profile: String) throws {
        let console = Console.shared
        if exists(profile: profile) {
            console.success("Keychain profile '\(profile)' is available")
        } else {
            throw ParcelError(
                "No keychain profile named '\(profile)'.",
                hint: "Create it with 'parcel credentials add \(profile)'."
            )
        }
    }

    public static func remove(profile: String) throws {
        guard exists(profile: profile) else {
            throw ParcelError("No keychain profile named '\(profile)'.")
        }
        let security = try Toolchain.shared.require(.security)
        try Shell.check(
            security, ["delete-generic-password", "-s", keychainService, "-a", profile],
            failureMessage: "Could not remove the keychain profile '\(profile)'."
        )
        Console.shared.success("Removed keychain profile '\(profile)'")
    }
}
