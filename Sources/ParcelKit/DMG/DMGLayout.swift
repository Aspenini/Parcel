import Foundation

/// Generates the AppleScript that arranges the disk image window in the Finder.
///
/// There is no command-line way to set icon positions or a background picture;
/// the Finder owns that state and writes it into the volume's `.DS_Store`. So
/// the image is mounted read-write, told how to look, and only then compressed.
public struct DMGLayout {
    public var volumeName: String
    public var windowWidth: Int
    public var windowHeight: Int
    public var iconSize: Int
    public var backgroundFileName: String?
    public var itemPositions: [(name: String, position: Point)]

    public init(
        volumeName: String,
        windowWidth: Int,
        windowHeight: Int,
        iconSize: Int,
        backgroundFileName: String?,
        itemPositions: [(name: String, position: Point)]
    ) {
        self.volumeName = volumeName
        self.windowWidth = windowWidth
        self.windowHeight = windowHeight
        self.iconSize = iconSize
        self.backgroundFileName = backgroundFileName
        self.itemPositions = itemPositions
    }

    public var isEmpty: Bool {
        backgroundFileName == nil && itemPositions.isEmpty
    }

    public func makeScript() -> String {
        let left = 200
        let top = 120
        var lines: [String] = []

        lines.append("tell application \"Finder\"")
        lines.append("  tell disk \"\(escape(volumeName))\"")
        lines.append("    open")
        lines.append("    set current view of container window to icon view")
        lines.append("    set toolbar visible of container window to false")
        lines.append("    set statusbar visible of container window to false")
        lines.append(
            "    set the bounds of container window to {\(left), \(top), \(left + windowWidth), \(top + windowHeight)}"
        )
        lines.append("    set viewOptions to the icon view options of container window")
        lines.append("    set arrangement of viewOptions to not arranged")
        lines.append("    set icon size of viewOptions to \(iconSize)")

        if let backgroundFileName {
            lines.append("    set background picture of viewOptions to file \".background:\(escape(backgroundFileName))\"")
        }
        for item in itemPositions {
            lines.append(
                "    set position of item \"\(escape(item.name))\" of container window to {\(item.position.x), \(item.position.y)}"
            )
        }

        lines.append("    update without registering applications")
        lines.append("    delay 1")
        lines.append("    close")
        lines.append("  end tell")
        lines.append("end tell")
        return lines.joined(separator: "\n")
    }

    private func escape(_ text: String) -> String {
        text.replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
    }
}
