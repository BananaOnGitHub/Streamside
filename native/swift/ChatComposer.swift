import SwiftUI
import UIKit

enum ChatDelivery {
    case sent, rejected, unconfirmed
}

@MainActor
struct ChatComposer: View {
    let available: Bool
    let focus: FocusState<Bool>.Binding
    let send: @MainActor (String) async -> ChatDelivery
    @State private var draft = ""
    @State private var feedback: String?
    @State private var recoverableDraft: String?
    @State private var submittedDraft: String?
    @State private var editedWhileSending = false
    @State private var sending: Task<Void, Never>?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    private var message: String {
        draft.trimmingCharacters(in: .whitespacesAndNewlines)
            .components(separatedBy: .newlines).joined(separator: " ")
    }

    var body: some View {
        let text = message
        let tooLong = text.utf16.count > 500
        VStack(alignment: .leading, spacing: 4) {
            if let note = tooLong ? "Messages can be up to 500 characters." : feedback {
                HStack {
                    Text(note).foregroundStyle(.secondary).accessibilityIdentifier("chat.send-status")
                    if let recoverableDraft, draft.isEmpty, available, sending == nil {
                        Button("Restore draft") {
                            draft = recoverableDraft
                            self.recoverableDraft = nil
                            feedback = nil
                        }
                    }
                }.font(.caption)
            }
            if #available(iOS 26.0, *), !reduceTransparency {
                GlassEffectContainer(spacing: 6) {
                    controls(text: text, tooLong: tooLong)
                }
            } else {
                controls(text: text, tooLong: tooLong)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 6)
        .onChange(of: available) { enabled in
            if !enabled {
                focus.wrappedValue = false
                cancelSend()
            }
        }
        .onDisappear {
            focus.wrappedValue = false
            cancelSend()
        }
    }

    private func controls(text: String, tooLong: Bool) -> some View {
        let sendingMessage = sending != nil
        let showSend = sendingMessage || !text.isEmpty
        let draftInput = Binding(get: { draft }, set: { value in
            guard draft != value else { return }
            draft = value
            if sending != nil { editedWhileSending = true }
            else if recoverableDraft == nil { feedback = nil }
        })
        return HStack(alignment: .bottom, spacing: 8) {
            TextField(available ? "Send a message" : "Chat is unavailable", text: draftInput, axis: .vertical)
                .lineLimit(1...3)
                .focused(focus)
                .textFieldStyle(.plain)
                .submitLabel(.send)
                .onSubmit { submit() }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .frame(minHeight: 44)
                .disabled(!available)
                .accessibilityIdentifier("chat.message-input")
                .modifier(ChatComposerSurface(shape: RoundedRectangle(cornerRadius: 22, style: .continuous), interactive: false))

            if showSend {
                Button(action: submit) {
                    // Maintain one glass surface through the press/release and
                    // delivery phases. Only the contents of the circle change.
                    ZStack {
                        if sendingMessage {
                            ProgressView().transition(.opacity)
                        } else {
                            Image(systemName: "arrow.up")
                                .font(.body.weight(.semibold))
                                .transition(.opacity)
                        }
                    }
                    .animation(.easeInOut(duration: reduceMotion ? 0.12 : 0.20), value: sendingMessage)
                    .frame(width: 44, height: 44)
                    .contentShape(.interaction, Circle())
                    .modifier(ChatComposerSurface(shape: Circle(), interactive: true))
                }
                .buttonStyle(.plain)
                .contentShape(.interaction, Circle())
                // submit() rejects another in-flight send. Keeping the
                // button enabled lets glass finish its natural release.
                .disabled(!available || (tooLong && !sendingMessage))
                .accessibilityLabel("Send message")
                .accessibilityValue(sendingMessage ? "Sending" : "Ready")
                .accessibilityIdentifier("chat.send")
                .transition(reduceMotion ? .opacity : .offset(x: 58).combined(with: .opacity))
            }
        }
        .animation(.easeOut(duration: reduceMotion ? 0.16 : 0.25), value: showSend)
    }

    private func submit() {
        let text = message
        guard available, sending == nil, !text.isEmpty, text.utf16.count <= 500 else { return }
        feedback = nil
        recoverableDraft = nil
        submittedDraft = draft
        editedWhileSending = false
        draft = ""
        sending = Task {
            let result = await send(text)
            guard !Task.isCancelled else { return }
            finishSend(result)
        }
    }

    private func finishSend(_ result: ChatDelivery) {
        let submitted = submittedDraft
        submittedDraft = nil
        sending = nil
        switch result {
        case .sent: break
        case .rejected:
            feedback = "Twitch didn’t accept this message."
            if !editedWhileSending, let submitted { draft = submitted }
            else { recoverableDraft = submitted }
        case .unconfirmed:
            // Twitch may have posted the message even without a receipt.
            // Keep it recoverable without putting it back in the send field.
            feedback = "Delivery couldn’t be confirmed."
            recoverableDraft = submitted
        }
    }

    private func cancelSend() {
        guard let sending else { return }
        sending.cancel()
        finishSend(.unconfirmed)
    }
}

private struct ChatComposerSurface<Outline: Shape>: ViewModifier {
    let shape: Outline
    let interactive: Bool
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    func body(content: Content) -> some View {
        if reduceTransparency {
            content.background(Color(uiColor: .secondarySystemBackground), in: shape)
        } else if #available(iOS 26.0, *) {
            content.glassEffect(.regular.interactive(interactive), in: shape)
        } else {
            content.background(.regularMaterial, in: shape)
        }
    }
}
