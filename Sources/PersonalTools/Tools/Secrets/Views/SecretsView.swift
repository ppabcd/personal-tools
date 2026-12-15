import SwiftUI

struct SecretsView: View {
    private enum Screen {
        case list
        case edit(SecretEntry)
    }

    @EnvironmentObject private var popoverController: PopoverController
    @EnvironmentObject private var store: SecretStore
    @State private var screen = Screen.list

    var body: some View {
        currentScreen
            .onAppear(perform: store.reload)
            .onDisappear(perform: store.forget)
            .onChange(of: popoverController.presentationCount) { screen = .list }
    }

    @ViewBuilder
    private var currentScreen: some View {
        switch screen {
        case .list:
            SecretListView(onAdd: { screen = .edit(SecretEntry()) }, onOpen: { screen = .edit($0) })
        case .edit(let entry):
            EditSecretView(entry: entry, onClose: { screen = .list })
        }
    }
}
