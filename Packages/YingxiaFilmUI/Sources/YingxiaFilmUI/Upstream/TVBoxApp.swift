// GPL-3.0 Yingxia a30d601; app lifecycle extracted to YingxiaFilmDestination.swift.
import SwiftUI
import Perception
import YingxiaFilmCore

#if !os(tvOS)
/// What a `yingxia://import?url=` link opens: the subscription it names, and the viewer's agreement. A page
/// can point at a subscription, but nothing is downloaded before Add (#167).
struct SubscriptionImportView: View {
    let link: SubscriptionImportLink
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var adding = false
    @State private var failure: String?
    /// What the import added, shown before the sheet closes: a directory's subscriptions arrive switched off.
    @State private var added: String?

    var body: some View {
        WithPerceptionTracking {
            NavigationStack {
                WithPerceptionTracking {
                    VStack(alignment: .leading, spacing: 18) {
                        Image(systemName: "link.badge.plus")
                            .font(.system(size: 40)).foregroundStyle(Brand.accent)
                            .frame(maxWidth: .infinity)
                        Text(L10n.text("Add This Subscription?"))
                            .font(.title3.weight(.bold)).multilineTextAlignment(.center)
                            .frame(maxWidth: .infinity)
                        VStack(alignment: .leading, spacing: 10) {
                            field(L10n.text("Subscription URL"), link.address.absoluteString)
                            if let name = link.name { field(L10n.text("Name"), name) }
                        }
                        .padding(14)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentPanel(cornerRadius: 16)
                        Text(L10n.text("A page can only ask: Yingxia adds this subscription after you agree, never on its own."))
                            .font(.footnote).foregroundStyle(.secondary)
                        if let failure {
                            Label(failure, systemImage: "exclamationmark.triangle.fill")
                                .font(.callout).foregroundStyle(Brand.amber)
                        }
                        if let added {
                            Label(added, systemImage: "checkmark.circle.fill")
                                .font(.callout).foregroundStyle(.green)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(24)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                    .background { WithPerceptionTracking { Backdrop() } }
                    .navigationTitle(L10n.text("Subscription"))
                    .toolbar { WithPerceptionTracking {

                            if added == nil {
                                ToolbarItem(placement: .cancellationAction) {
                                    Button(L10n.text("Cancel")) { dismiss() }
                                }
                            }
                            ToolbarItem(placement: .confirmationAction) {
                                if added != nil { Button(L10n.text("Done")) { dismiss() }.fontWeight(.semibold) }
                                // Settings may be importing already, and the store takes one import at a time.
                                else if adding || store.importing { ProgressView() }
                                else { Button(L10n.text("Add"), action: add).fontWeight(.semibold) }
                            }

                     }}
                }
            }
            #if os(iOS)
            .presentationDetents([.medium, .large])
            #endif
        }
    }

    private func field(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            Text(value).font(.callout).lineLimit(3).truncationMode(.middle).textSelection(.enabled)
        }
    }

    private func add() {
        adding = true; failure = nil
        Task {
            await store.importSubscription(address: link.address.absoluteString, name: link.name)
            adding = false
            // Settings shows these too; here they say what did or did not arrive.
            if let error = store.importError { failure = error } else { added = store.notice ?? L10n.text("Done") }
        }
    }
}
#endif
