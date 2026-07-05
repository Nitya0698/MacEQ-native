// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "MacEQ",
    platforms: [.macOS("14.2")],
    targets: [
        .executableTarget(
            name: "MacEQ",
            path: "Sources/MacEQ",
            exclude: ["Info.plist"],
            linkerSettings: [
                // Embed Info.plist so macOS shows the audio-capture permission prompt
                .unsafeFlags([
                    "-Xlinker", "-sectcreate",
                    "-Xlinker", "__TEXT",
                    "-Xlinker", "__info_plist",
                    "-Xlinker", "Sources/MacEQ/Info.plist"
                ])
            ]
        )
    ]
)
