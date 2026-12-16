// swift-tools-version:5.9
//
// USB Port Mapper — mappatura porte USB per Hackintosh / OpenCore.
//
// Struttura:
//  • USBMapCore   → logica pura (modelli, validazione, generazione kext, salvataggio progetto).
//                   Dipende solo da Foundation: è testabile e indipendente dall'interfaccia.
//  • USBPortMapper → app SwiftUI + lettura IORegistry/IOKit + monitoraggio hot‑plug.
//
// Apri questo file con Xcode (File ▸ Open… ▸ Package.swift) oppure esegui `swift run`.

import PackageDescription

let package = Package(
    name: "USBPortMapper",
    defaultLocalization: "it",
    platforms: [.macOS(.v13)],
    products: [
        .executable(name: "USBPortMapper", targets: ["USBPortMapper"]),
        .library(name: "USBMapCore", targets: ["USBMapCore"])
    ],
    targets: [
        .target(
            name: "USBMapCore",
            path: "Sources/USBMapCore"
        ),
        .executableTarget(
            name: "USBPortMapper",
            dependencies: ["USBMapCore"],
            path: "Sources/USBPortMapper",
            resources: [.process("Resources")],   // icona usata quando l'app gira da Xcode / swift run
            linkerSettings: [
                .linkedFramework("IOKit"),
                .linkedFramework("AppKit")
            ]
        ),
        .testTarget(
            name: "USBMapCoreTests",
            dependencies: ["USBMapCore"],
            path: "Tests/USBMapCoreTests"
        )
    ]
)
