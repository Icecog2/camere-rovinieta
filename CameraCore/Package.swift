// swift-tools-version:5.9
import PackageDescription

// Logica aplicatiei (traseu, sens, grupare, alerte), fara nimic de iOS,
// ca sa se poata testa cu `swift test` pe runner-ul macOS din GitHub Actions.
let package = Package(
    name: "CameraCore",
    platforms: [.iOS(.v17), .macOS(.v13)],
    products: [
        .library(name: "CameraCore", targets: ["CameraCore"])
    ],
    targets: [
        .target(name: "CameraCore"),
        .testTarget(name: "CameraCoreTests", dependencies: ["CameraCore"])
    ]
)
