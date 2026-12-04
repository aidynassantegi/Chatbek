// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "Chatbek",
    platforms: [.macOS("13.3")],
    targets: [
        // whisper.cpp — локальное распознавание речи (как в Handy). Сами модели скачиваются в настройках.
        .binaryTarget(
            name: "whisper",
            url: "https://github.com/ggml-org/whisper.cpp/releases/download/b5454/whisper-b5454-xcframework.zip",
            checksum: "e57f8c48933000acabc13bb913fbe82805d483a2deff692cc6738836bd92393b"
        ),
        .executableTarget(
            name: "Chatbek",
            dependencies: ["whisper"],
            path: "Sources/Chatbek",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("AVFoundation"),
                .linkedFramework("Carbon"),
                .linkedFramework("ServiceManagement"),
            ]
        )
    ]
)
