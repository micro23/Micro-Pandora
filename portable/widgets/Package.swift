// swift-tools-version: 6.0
import PackageDescription

// Exercise the shared model on macOS without a connected phone or simulator.
let package = Package(
    name: "WidgetChecks",
    platforms: [.macOS(.v15)],
    targets: [
        .target(name: "WidgetModel", path: ".", exclude: ["Tests", "WidgetBridge.swift", "Widgets.swift"],
                sources: ["Playback.swift", "WidgetArtwork.swift", "LiveStation.swift"], swiftSettings: [.define("WIDGET_EXTENSION")]),
        .testTarget(name: "WidgetTests", dependencies: ["WidgetModel"], path: "Tests"),
    ]
)
