import SwiftUI

/// Compatibility for existing in-app routes. The former dedicated iDuanJu
/// presentation now opens the same Yingxia page and the same existing LX store.
/// No player, navigation root, source manifest or trust record is replaced.
struct IDJMusicSourcesSettingsView: View {
    var body: some View { YingxiaMusicSettingsView() }
}
