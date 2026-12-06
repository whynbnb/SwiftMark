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
            path: "SwiftMark",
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
