// swift-tools-version: 5.9
import PackageDescription

// sfizz は scripts/build-sfizz.sh が .deps/sfizz に静的ライブラリとして用意する。
let sfizz = "\(Context.packageDirectory)/.deps/sfizz"

#if os(macOS)
let appTargets: [Target] = [
    .executableTarget(
        name: "ResidentPiano",
        dependencies: ["ResidentPianoCore", "RPEngine"],
        exclude: ["Info.plist"],
        resources: [.copy("Resources/Catalog"), .copy("Resources/Icons")]
    )
]
#else
// アプリ本体は AppKit と CoreMIDI を使う。Linux ではエンジンと共通部分だけをテストする。
let appTargets: [Target] = []
#endif

let package = Package(
    name: "ResidentPiano",
    platforms: [.macOS(.v13)],
    targets: [
        .target(
            name: "RPEngine",
            cxxSettings: [.unsafeFlags(["-I\(sfizz)/include"])],
            linkerSettings: [
                .unsafeFlags(["-L\(sfizz)/lib"]),
                .linkedLibrary("sfizz"),
                .linkedLibrary("m", .when(platforms: [.linux])),
                .linkedFramework("CoreFoundation", .when(platforms: [.macOS])),
                .linkedFramework("AudioToolbox", .when(platforms: [.macOS])),
                .linkedFramework("CoreAudio", .when(platforms: [.macOS])),
            ]
        ),
        .target(name: "ResidentPianoCore"),
        .executableTarget(name: "rp-fetch", dependencies: ["ResidentPianoCore"], path: "Tools/fetch"),
        .executableTarget(
            name: "rp-audit",
            dependencies: ["RPEngine"],
            path: "Tools/audit",
            cxxSettings: [.unsafeFlags(["-I\(sfizz)/include"])]
        ),
        .testTarget(name: "RPEngineTests", dependencies: ["RPEngine"]),
        .testTarget(name: "ResidentPianoCoreTests", dependencies: ["ResidentPianoCore"]),
    ] + appTargets,
    cxxLanguageStandard: .cxx17
)
