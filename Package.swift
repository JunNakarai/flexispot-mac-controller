// swift-tools-version: 5.9

import PackageDescription

let package = Package(
    name: "flexispot-mac-controller",
    platforms: [
        .macOS(.v12)
    ],
    products: [
        .executable(name: "flexispot-command", targets: ["flexispot-command"]),
        .executable(name: "flexispot-menubar", targets: ["flexispot-menubar"]),
        .executable(name: "generate-icons", targets: ["generate-icons"])
    ],
    targets: [
        .executableTarget(
            name: "flexispot-command",
            path: "Sources",
            exclude: [
                "flexispot-menubar.swift",
                "generate-icons.swift"
            ],
            sources: ["flexispot-command.swift"]
        ),
        .executableTarget(
            name: "flexispot-menubar",
            path: "Sources",
            exclude: [
                "flexispot-command.swift",
                "generate-icons.swift"
            ],
            sources: ["flexispot-menubar.swift"]
        ),
        .executableTarget(
            name: "generate-icons",
            path: "Sources",
            exclude: [
                "flexispot-command.swift",
                "flexispot-menubar.swift"
            ],
            sources: ["generate-icons.swift"]
        )
    ]
)
