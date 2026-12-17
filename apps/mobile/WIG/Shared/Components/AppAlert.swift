import SwiftUI

// Keep alert tint separate from the presenting screen's blue controls.
// Native destructive roles continue to supply the system red styling.
extension View {
    func appAlert<Actions: View>(
        _ title: LocalizedStringKey,
        isPresented: Binding<Bool>,
        @ViewBuilder actions: () -> Actions
    ) -> some View {
        appAlert(title, isPresented: isPresented, actions: actions, message: { EmptyView() })
    }

    func appAlert<S: StringProtocol, Actions: View>(
        _ title: S,
        isPresented: Binding<Bool>,
        @ViewBuilder actions: () -> Actions
    ) -> some View {
        appAlert(title, isPresented: isPresented, actions: actions, message: { EmptyView() })
    }

    func appConfirmationDialog<Actions: View, Message: View>(
        _ title: LocalizedStringKey,
        isPresented: Binding<Bool>,
        titleVisibility: Visibility = .automatic,
        @ViewBuilder actions: () -> Actions,
        @ViewBuilder message: () -> Message
    ) -> some View {
        background {
            Color.clear
                .confirmationDialog(title, isPresented: isPresented, titleVisibility: titleVisibility, actions: actions, message: message)
                .tint(.white)
        }
    }

    func appAlert<Actions: View, Message: View>(
        _ title: LocalizedStringKey,
        isPresented: Binding<Bool>,
        @ViewBuilder actions: () -> Actions,
        @ViewBuilder message: () -> Message
    ) -> some View {
        background {
            Color.clear
                .alert(title, isPresented: isPresented, actions: actions, message: message)
                .tint(.white)
        }
    }

    func appAlert<S: StringProtocol, Actions: View, Message: View>(
        _ title: S,
        isPresented: Binding<Bool>,
        @ViewBuilder actions: () -> Actions,
        @ViewBuilder message: () -> Message
    ) -> some View {
        background {
            Color.clear
                .alert(title, isPresented: isPresented, actions: actions, message: message)
                .tint(.white)
        }
    }

    func appAlert<Item: Identifiable>(
        item: Binding<Item?>,
        content: @escaping (Item) -> Alert
    ) -> some View {
        background {
            Color.clear
                .alert(item: item, content: content)
                .tint(.white)
        }
    }
}
