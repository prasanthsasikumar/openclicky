//
//  EmailAccountForm.swift
//  OpenClicky
//
//  The one account form: an email, then — only if that email already has an account — a 6-digit
//  code from the inbox. A new email is signed in straight away and the confirmation link can be
//  clicked whenever. Used by onboarding and by the account sheet. The view owns the task doing the
//  work and cancels it when it goes away.
//

import SwiftUI

struct EmailAccountForm: View {
    let onSignedIn: () -> Void
    var onUseOwnKey: (() -> Void)? = nil
    @ObservedObject private var auth = OpenClickyAuthSession.shared
    @State private var email = ""
    @State private var code = ""
    @State private var work = AccountWorkSlot()
    /// The address a new code is being sent to, so the code step stays up while it goes.
    @State private var resendingCodeTo: String?

    static func canSubmitEmail(_ raw: String) -> Bool {
        let email = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let at = email.firstIndex(of: "@"), at != email.startIndex else { return false }
        return email[email.index(after: at)...].contains(".")
    }
    static func canSubmitCode(_ raw: String) -> Bool {
        let digits = raw.filter { !$0.isWhitespace }
        return digits.count == 6 && digits.allSatisfy(\.isNumber)
    }

    var body: some View {
        EmailAccountFormContent(state: auth.emailFlow, codeError: auth.lastErrorText, email: $email, code: $code,
                                onSubmitEmail: submitEmail, onSubmitCode: submitCode,
                                onDifferentEmail: { work.cancel(); auth.resetFlow(); code = "" }, onUseOwnKey: onUseOwnKey,
                                resendingCodeTo: resendingCodeTo, onSendNewCode: sendNewCode)
            .onAppear { auth.forgetSettledFlow() }
            .onDisappear { work.cancel() }
            .onChange(of: auth.emailFlow) { _, state in
                if case .signedIn = state {
                    ShellSettingsRevision.shared.noteChanged()
                    onSignedIn()
                }
            }
    }

    private func submitEmail() {
        guard Self.canSubmitEmail(email), !work.isRunning else { return }
        let address = email.trimmingCharacters(in: .whitespacesAndNewlines)
        work.start { await auth.start(email: address) }
    }
    /// Asks /auth/start again for the same address, which mails a fresh code.
    private func sendNewCode() {
        guard case .needsCode(let address) = auth.emailFlow, !work.isRunning else { return }
        code = ""
        resendingCodeTo = address
        work.start {
            await auth.start(email: address)
            resendingCodeTo = nil
        }
    }
    private func submitCode() {
        guard Self.canSubmitCode(code), !work.isRunning else { return }
        let digits = code
        work.start { await auth.submitCode(digits) }
    }
}

/// The form's look for one state, with no state of its own.
struct EmailAccountFormContent: View {
    let state: OpenClickyAuthSession.EmailFlowState
    /// Shown under the code field after a wrong code.
    var codeError: String? = nil
    @Binding var email: String
    @Binding var code: String
    let onSubmitEmail: () -> Void
    let onSubmitCode: () -> Void
    let onDifferentEmail: () -> Void
    var onUseOwnKey: (() -> Void)? = nil
    /// Set while a new code is on its way: the code step stays up for that address.
    var resendingCodeTo: String? = nil
    var onSendNewCode: () -> Void = {}

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            switch state {
            case .needsCode(let address), .checkingCode(let address): codeStep(address)
            case .sending where resendingCodeTo != nil: codeStep(resendingCodeTo ?? "")
            default: emailStep
            }
        }
    }

    private var isSending: Bool { state == .sending }
    private var isChecking: Bool {
        if case .checkingCode = state { return true }
        return false
    }

    private var emailStep: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                TextField(L.t("your email"), text: $email)
                    .textFieldStyle(.roundedBorder).textContentType(.emailAddress)
                    .onSubmit(onSubmitEmail)
                Button(isSending ? L.t("one moment…") : L.t("continue"), action: onSubmitEmail)
                    .buttonStyle(.borderedProminent)
                    .tint(SettingsLook.accent)
                    .keyboardShortcut(.defaultAction)
                    .disabled(isSending || !EmailAccountForm.canSubmitEmail(email))
                    .pointerCursor()
            }
            Text(L.t("no password. we'll send a link to confirm it's you."))
                .font(SettingsLook.caption).foregroundStyle(.secondary)
            if case .failed(let message) = state {
                Text(message).font(SettingsLook.caption).foregroundStyle(SettingsLook.danger).fixedSize(horizontal: false, vertical: true)
            }
            if let onUseOwnKey {
                Button(L.t("use my own key instead"), action: onUseOwnKey)
                    .buttonStyle(.plain).font(SettingsLook.caption).foregroundStyle(SettingsLook.accent).pointerCursor()
            }
        }
    }

    private func codeStep(_ address: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(L.f("you already have an account. we sent a 6-digit code to {0}.", address))
                .font(SettingsLook.body(13)).foregroundStyle(.primary).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                TextField(L.t("123456"), text: $code)
                    .textFieldStyle(.roundedBorder).textContentType(.oneTimeCode).frame(width: 120)
                    .onSubmit(onSubmitCode)
                Button(isChecking ? L.t("checking…") : L.t("sign in"), action: onSubmitCode)
                    .buttonStyle(.borderedProminent)
                    .tint(SettingsLook.accent)
                    .keyboardShortcut(.defaultAction)
                    .disabled(isChecking || !EmailAccountForm.canSubmitCode(code))
                    .pointerCursor()
            }
            if let codeError {
                Text(codeError).font(SettingsLook.caption).foregroundStyle(SettingsLook.danger).fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 14) {
                Button(isSending ? L.t("sending…") : L.t("send a new code"), action: onSendNewCode)
                    .buttonStyle(.plain).font(SettingsLook.caption).foregroundStyle(SettingsLook.accent).pointerCursor()
                    .disabled(isSending || isChecking)
                Button(L.t("use a different email"), action: onDifferentEmail)
                    .buttonStyle(.plain).font(SettingsLook.caption).foregroundStyle(SettingsLook.accent).pointerCursor()
            }
        }
    }
}

/// A guest's "type the code from the email" field: the 6-digit code confirms the address (the
/// link still works; on a backend without /auth/confirm this field hides itself).
struct GuestConfirmationCodeField: View {
    /// Called once the email is confirmed (or already was), so the row can reload the account.
    let onConfirmed: () -> Void
    @ObservedObject private var auth = OpenClickyAuthSession.shared
    @State private var code = ""
    @State private var errorText: String?
    @State private var isChecking = false
    @State private var work = AccountWorkSlot()

    var body: some View {
        if auth.confirmByCodeSupported {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    TextField(L.t("code from the email"), text: $code)
                        .textFieldStyle(.roundedBorder).textContentType(.oneTimeCode).frame(width: 150)
                        .onSubmit(confirm)
                    Button(isChecking ? L.t("checking…") : L.t("confirm"), action: confirm)
                        .pointerCursor()
                        .disabled(isChecking || !EmailAccountForm.canSubmitCode(code))
                }
                if let errorText {
                    Text(errorText).font(SettingsLook.caption).foregroundStyle(SettingsLook.danger).fixedSize(horizontal: false, vertical: true)
                }
            }
            .onDisappear { work.cancel() }
        }
    }

    private func confirm() {
        guard EmailAccountForm.canSubmitCode(code), !work.isRunning else { return }
        let digits = code
        isChecking = true
        errorText = nil
        work.start {
            let message = await auth.confirmEmail(code: digits)
            isChecking = false
            errorText = message
            if message == nil && auth.confirmByCodeSupported {
                code = ""
                onConfirmed()
            }
        }
    }
}
