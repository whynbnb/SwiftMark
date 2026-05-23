// swift-tools-version: 5.9

import PackageDescription

let package = Package(
    name: "SwiftMark",
    platforms: [.macOS(.v13)],
    products: [
        .executable(name: "SwiftMark", targets: ["SwiftMark"]),
    ],
    targets: [
        .executableTarget(
            name: "SwiftMark",
            dependencies: ["CMemmark"],
            path: "Sources/SwiftMark",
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
            path: "Sources/CMemmark",
            cSettings: [
                .headerSearchPath("."),
            ]
        ),
    ],
    cLanguageStandard: .c11
)
