import SwiftUI
import UIKit

enum ChatDelivery {
    case sent, rejected, unconfirmed
}

@MainActor
struct ChatComposer: View {
    let available: Bool
    let focus: FocusState<Bool>.Binding
    @Binding var reply: ChatReplyTarget?
    let send: @MainActor (String, String?) async -> ChatDelivery

    private struct Draft {
        let text: String
        let reply: ChatReplyTarget?
    }
    @State private var draft = ""
    @State private var feedback: String?
    @State private var recoverableDraft: Draft?
    @State private var submittedDraft: Draft?
    @State private var editedWhileSending = false
    @State private var sending: Task<Void, Never>?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    init(available: Bool, focus: FocusState<Bool>.Binding, reply: Binding<ChatReplyTarget?>,
         send: @escaping @MainActor (String, String?) async -> ChatDelivery) {
        self.available = available
        self.focus = focus
        self._reply = reply
        self.send = send
    }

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
                    if let recoverableDraft, draft.isEmpty, reply == nil, available, sending == nil {
                        Button("Restore draft") {
                            restore(recoverableDraft)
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
            VStack(spacing: 0) {
                if let reply {
                    replyStrip(reply)
                    Divider().padding(.horizontal, 14)
                }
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
            }
            .modifier(ChatComposerSurface(shape: RoundedRectangle(cornerRadius: 22, style: .continuous), interactive: false))
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: reply != nil)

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

    private func replyStrip(_ target: ChatReplyTarget) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "arrowshape.turn.up.left.fill")
                .foregroundStyle(Color.accentColor)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text("Replying to \(target.author)")
                    .font(.caption.weight(.semibold))
                    .lineLimit(1)
                    .accessibilityIdentifier("chat.reply.author")
                Text(verbatim: target.excerpt)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .accessibilityIdentifier("chat.reply.excerpt")
            }
            Spacer(minLength: 0)
            Button {
                reply = nil
            } label: {
                Image(systemName: "xmark")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Cancel reply")
            .accessibilityIdentifier("chat.reply.cancel")
        }
        .padding(.leading, 14)
    }

    private func restore(_ submitted: Draft) {
        draft = submitted.text
        reply = submitted.reply
    }

    private func submit() {
        let text = message
        guard available, sending == nil, !text.isEmpty, text.utf16.count <= 500 else { return }
        feedback = nil
        recoverableDraft = nil
        let target = reply
        submittedDraft = Draft(text: draft, reply: target)
        editedWhileSending = false
        draft = ""
        reply = nil
        sending = Task {
            let result = await send(text, target?.id)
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
            if !editedWhileSending, reply == nil, let submitted { restore(submitted) }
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
