import Foundation

/// The official runtime's host contract is implemented by the isolated WebKit
/// engine, not its in-process JSContext/URLSession transport. This typealias is
/// the active native adaptation, not a second, dormant runtime.
typealias LXScriptRuntime = CodaCustomSourceRuntime
