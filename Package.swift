// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "CutlassEditor",
    platforms: [.iOS(.v17)],
    products: [
        .library(name: "CutlassEditor", targets: ["CutlassEditor"]),
    ],
    targets: [
        .systemLibrary(
            name: "cutlass_ffi_bindingsFFI",
            path: "Sources/cutlass_ffi_bindingsFFI"
        ),
        .target(
            name: "CutlassEditor",
            dependencies: ["cutlass_ffi_bindingsFFI"],
            path: "apps/ios/ios",
            exclude: ["MyApp.swift"],
            resources: [.process("Assets.xcassets")],
            swiftSettings: [
                .swiftLanguageMode(.v5),
                .defaultIsolation(MainActor.self),
            ]
        ),
    ]
)
