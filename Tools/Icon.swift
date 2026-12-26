import Foundation

// Rowan v3 exports include the white tile. Select by physical pixels so
// both 16pt @2x and 32pt @1x use the optically corrected 32px artwork.
let images = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent().deletingLastPathComponent()
    .appendingPathComponent("Resources/AppIcon/PNG", isDirectory: true)
let folder = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
let set = folder.appendingPathComponent("AppIcon.iconset", isDirectory: true)

func png(_ pixels: Int) throws -> Data {
    let name = pixels == 1024 ? "LznPlayer.png" : "LznPlayer-\(pixels).png"
    return try Data(contentsOf: images.appendingPathComponent(name))
}

do {
    try FileManager.default.createDirectory(at: set, withIntermediateDirectories: true)
    for scale in 1...2 {
        let suffix = scale == 1 ? "" : "@2x"
        for points in [16, 32, 128, 256, 512] {
            let name = "icon_\(points)x\(points)\(suffix).png"
            try png(points * scale).write(to: set.appendingPathComponent(name))
        }
        try png(128 * scale).write(to: folder.appendingPathComponent("Mark\(suffix).png"))
    }

    let tool = Process()
    tool.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
    tool.arguments = ["--convert", "icns", set.path, "-o", folder.appendingPathComponent("AppIcon.icns").path]
    try tool.run()
    tool.waitUntilExit()
    exit(tool.terminationStatus)
} catch {
    fputs("无法生成 LznPlayer 图标：\(error.localizedDescription)\n", stderr)
    exit(1)
}
