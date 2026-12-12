import SwiftUI
import Perception

// All imported Film targets now require iOS 17, which provides native Observation.
// Use the system wrapper with the current Perception compatibility layer.
typealias AppBindable<Value> = SwiftUI.Bindable<Value>
