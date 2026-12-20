// swift-tools-version:5.10
// Kukkuniiaat Explorer — a Mac app for browsing the analyser's lexicon and
// seeing exactly how the keyboard ranks, predicts and corrects each word.
//   swift run -c release          (or ./make_app.sh for a double-clickable app)
import PackageDescription

let package = Package(
    name: "KukkuniiaatExplorer",
    platforms: [.macOS(.v14)],
    dependencies: [.package(path: "../../KalaallisutEngine")],
    targets: [
        .executableTarget(
            name: "KukkuniiaatExplorer",
            dependencies: [.product(name: "KalaallisutEngine", package: "KalaallisutEngine")]
        ),
    ]
)
