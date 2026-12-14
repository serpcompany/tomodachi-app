import AuthenticationServices
import SwiftUI

// MARK: - Deleting the Zenbu account, drawn (#313)
//
// The sign-in sheet's steps that only deleting has: the question (what goes, what stays, why it asks for a sign-in),
// Apple's one more step (or, where Apple can't be, that nothing was deleted and where to delete it), and what Zenbu
// said: deleted, with Tomo still here and, for an App Store subscriber, that Apple keeps billing until they cancel it
// in the App Store (no button or link: the App Store is where it's cancelled). Signing in again is the sheet's own
// sign-in, the account's own way first (TomoZenbuCard.swift). What each step does is TomoZenbuAccount's.

extension TomoZenbuSignIn {
    /// "Delete your Zenbu account?": what goes, what stays, and why it asks for a sign-in first.
    var confirmStep: some View {
        #if os(macOS)
        let device = "zenbu.device.mac"
        #else
        let device = "zenbu.device.phone"
        #endif
        return VStack(alignment: .leading, spacing: 12) {
            Text(ui("zenbu.delete.title")).font(.title3.weight(.semibold))
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            Text(ui("zenbu.delete.body")).fixedSize(horizontal: false, vertical: true)
            Text(ui("zenbu.delete.keeps")).font(.subheadline).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Text(ui("zenbu.delete.why", ["device": ui(device)])).font(.subheadline).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            messages
            big(ui("zenbu.delete.go"), busy: flow.busy, disabled: false) { Task { await account.confirmDelete() } }
                .tint(.red)
                .padding(.top, 4)
                .accessibilityIdentifier("zenbu.deleteGo")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Apple's one more step, after Zenbu answered `apple_authorization_needed`. Where Apple can't be (a Debug build,
    /// the Mac), nothing was deleted, and the note says where the account can be.
    @ViewBuilder var appleStep: some View {
        if account.apple == .button {
            VStack(alignment: .leading, spacing: 12) {
                Text(ui("zenbu.delete.apple.title")).font(.title3.weight(.semibold))
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                Text(ui("zenbu.delete.apple.body")).fixedSize(horizontal: false, vertical: true)
                messages
                appleButton(action: deleteWithApple).padding(.top, 4)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            VStack(alignment: .leading, spacing: 12) {
                Text(ui("zenbu.delete.nothing")).font(.title3.weight(.semibold))
                    .accessibilityAddTraits(.isHeader)
                note(account.apple == .macNote ? "zenbu.delete.apple.mac" : "zenbu.delete.apple.debug",
                     id: "zenbu.deleteAppleNote")
                Button { account.cancel() } label: { Text(ui("zenbu.close")).frame(maxWidth: .infinity) }
                    .buttonStyle(.bordered).controlSize(.large)
                    .accessibilityIdentifier("zenbu.close")
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func deleteWithApple() {
        guard !working else { return }
        let authorize = appleSheet
        Task { await account.deleteWithApple(authorize: authorize) }
    }

    /// Deleted: Tomo, still here and waving, says so; signed out of Zenbu; and an App Store subscriber's note.
    var deletedStep: some View {
        VStack(spacing: 12) {
            if let lines = lang.target.zenbu {
                VStack(spacing: -110 * TomoZenbuSays.overlap) {
                    TomoZenbuSays(line: lines.stillHere).zIndex(1)
                    TomoZenbuTomo(moment: account.moment, card: .signedOut, greets: true).frame(width: 110, height: 110)
                }
            }
            Text(ui("zenbu.deleted.title")).font(.title3.weight(.semibold))
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("zenbu.deleted")
            Text(ui("zenbu.deleted.body")).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
            if flow.appStore { note("zenbu.deleted.appStore", id: "zenbu.appStore") }
            big(ui("zenbu.done"), busy: false, disabled: false) { account.cancel() }
                .padding(.top, 4)
                .accessibilityIdentifier("zenbu.done")
        }
    }
}
