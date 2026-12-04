import Foundation

/// Resources that SwiftPM builds into a `.bundle` beside the executable.
///
/// `scripts/package.sh` places the bundle in `Contents/Resources` so codesign
/// can seal it. `Bundle.module` only looks in the app root, so check the app's
/// resource directory first and fall back to SwiftPM's bundle for `swift run`.
enum AppResources {
    static let inkdown: Bundle = {
        if let resources = Bundle.main.resourceURL,
           let packaged = Bundle(url: resources.appendingPathComponent("Inkdown_Inkdown.bundle")) {
            return packaged
        }
        return Bundle.module
    }()
}
