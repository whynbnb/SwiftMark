// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "SwiftMark",
    platforms: [.macOS(.v15)],
    products: [
        .executable(name: "SwiftMark", targets: ["SwiftMark"]),
    ],
    targets: [
        .executableTarget(
            name: "SwiftMark",
            dependencies: ["CMemmark"],
            path: "SwiftMark",
            exclude: ["Info.plist", "Resources"],
            swiftSettings: [
                .swiftLanguageMode(.v6),
            ],
            linkerSettings: [
                .linkedFramework("DiskArbitration"),
                .linkedFramework("IOKit"),
                .linkedLibrary("pthread"),
                .linkedLibrary("m"),
            ]
        ),
        .target(
            name: "CMemmark",
            dependencies: [],
            path: "CMemmark",
            cSettings: [
                .headerSearchPath("include"),
            ]
        ),
    ],
    cLanguageStandard: .c11
)
