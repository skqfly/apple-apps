import Foundation

/// Controls whether bundled/fixture demo content may be shown without a real GitHub sign-in.
/// Always false in Release builds so unauthenticated launches show zero site content.
enum AppLaunchMode {
    static var allowsDemoContent: Bool {
        #if DEBUG
        let args = ProcessInfo.processInfo.arguments
        return args.contains("--uitest-signed-in")
            || args.contains("--uitest-content")
            || args.contains("--uitest-long-photo")
        #else
        return false
        #endif
    }

    static var simulatesSignedIn: Bool {
        #if DEBUG
        return ProcessInfo.processInfo.arguments.contains("--uitest-signed-in")
        #else
        return false
        #endif
    }
}
