import Foundation

/// Every imported upstream preference is owned by Film, never Readcc/Coda/short drama.
/// No existing host preferences are migrated implicitly.
public enum YingxiaFilmStorage {
    public static let defaults = UserDefaults(suiteName: "readcc.yingxia.film")!
    public static func scoped(_ root: URL) -> URL {
        if root.pathComponents.contains("YingxiaFilm") { return root }
        let value = root.appendingPathComponent("YingxiaFilm", isDirectory: true)
        try? FileManager.default.createDirectory(at: value, withIntermediateDirectories: true)
        return value
    }
    public static var applicationSupportDirectory: URL {
        scoped(FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0])
    }
    public static var cachesDirectory: URL {
        scoped(FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0])
    }
    public static var documentsDirectory: URL {
        scoped(FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0])
    }
}

/// A process-wide Node singleton cannot be restarted after CatVod claimed it.
/// The host MUST install an ownership decision before allowing CatPawOpen sources.
/// Denied ownership produces upstream's real error path, never a fake result.
public enum YingxiaFilmRuntimeOwnership {
    private static let lock = NSLock()
    private static var decision: (@Sendable () -> Bool)?
    private static var pythonDecision: (@Sendable () -> Bool)?
    public static func installPythonClaim(_ claim: @escaping @Sendable () -> Bool) {
        lock.lock(); pythonDecision = claim; lock.unlock()
    }
    static func claimPython() -> Bool {
        lock.lock(); let claim = pythonDecision; lock.unlock()
        return claim?() ?? false
    }
    public static func installNodeClaim(_ claim: @escaping @Sendable () -> Bool) {
        lock.lock(); decision = claim; lock.unlock()
    }
    static func claimNode() -> Bool {
        lock.lock(); let claim = decision; lock.unlock()
        return claim?() ?? false
    }
}
