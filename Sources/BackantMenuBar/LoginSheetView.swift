import SwiftUI

struct LoginSheetView: View {
    @ObservedObject var vm: AppViewModel
    @Binding var isPresented: Bool
    @State var selectedTarget: TargetKind

    @State private var accountLabel = ""
    @State private var usePasswordFallback = false
    @State private var email = ""
    @State private var password = ""
    @State private var isSubmitting = false
    @State private var statusHint: String?
    @State private var errorMessage: String?
    @State private var loginCancellation: ProcessCancellationToken?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                BackantAppIconView(size: 32)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Sign in to Backant")
                        .font(.system(size: 15, weight: .bold))
                    Text("Shared securely via macOS Keychain for Desktop, CLI & AI agents")
                        .font(.system(size: 11))
                        .foregroundColor(.secondary)
                }
                Spacer()
            }

            Divider()

            VStack(alignment: .leading, spacing: 6) {
                Text("Target Stack")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(.secondary)
                Picker("Target Stack", selection: $selectedTarget) {
                    Text("Cloud (Prod)").tag(TargetKind.cloud)
                    Text("Staging").tag(TargetKind.staging)
                    Text("Local").tag(TargetKind.local)
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .disabled(isSubmitting)

                Text(vm.service.apiUrl(for: selectedTarget))
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundColor(.secondary)
            }

            VStack(alignment: .leading, spacing: 5) {
                Text("Account Label (optional)")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(.secondary)
                TextField("e.g. Personal, Work, Client A", text: $accountLabel)
                    .textFieldStyle(.roundedBorder)
                    .disabled(isSubmitting)
            }

            if !usePasswordFallback {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: "lock.shield.fill")
                            .foregroundColor(.indigo)
                            .font(.system(size: 14))
                        Text("Opens your browser with OAuth 2.1 + PKCE (S256). Works with email/password, MFA, and future SSO providers without sharing passwords with the app.")
                            .font(.system(size: 11.5))
                            .foregroundColor(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(10)
                    .background(Color.indigo.opacity(0.08))
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.indigo.opacity(0.2), lineWidth: 1))
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                }
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    TextField("Email", text: $email)
                        .textFieldStyle(.roundedBorder)
                        .disabled(isSubmitting)
                    SecureField("Password", text: $password)
                        .textFieldStyle(.roundedBorder)
                        .disabled(isSubmitting)
                        .onSubmit { submitPasswordLogin() }
                }
            }

            if let status = statusHint {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text(status)
                        .font(.system(size: 11.5))
                        .foregroundColor(.secondary)
                }
            }

            if let err = errorMessage {
                Text(err)
                    .font(.system(size: 11.5))
                    .foregroundColor(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Divider()

            HStack {
                Button(usePasswordFallback ? "Use Browser Sign In" : "Use Email & Password") {
                    usePasswordFallback.toggle()
                    errorMessage = nil
                }
                .buttonStyle(.link)
                .font(.system(size: 11.5))
                .disabled(isSubmitting)

                Spacer()

                Button("Cancel") {
                    cancelLogin()
                }
                .keyboardShortcut(.cancelAction)

                if !usePasswordFallback {
                    Button {
                        submitBrowserLogin()
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "safari")
                            Text(isSubmitting ? "Waiting…" : "Continue in Browser")
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.indigo)
                    .keyboardShortcut(.defaultAction)
                    .disabled(isSubmitting)
                } else {
                    Button {
                        submitPasswordLogin()
                    } label: {
                        Text(isSubmitting ? "Signing in…" : "Sign In")
                            .frame(minWidth: 64)
                    }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
                    .disabled(isSubmitting || email.isEmpty || password.isEmpty)
                }
            }
        }
        .padding(20)
        .frame(width: 430)
        .onDisappear {
            loginCancellation?.cancel()
            loginCancellation = nil
        }
    }

    private func cancelLogin() {
        loginCancellation?.cancel()
        loginCancellation = nil
        isSubmitting = false
        statusHint = nil
        isPresented = false
    }

    private func submitBrowserLogin() {
        isSubmitting = true
        errorMessage = nil
        statusHint = "Browser opened — approve access in Backant to finish signing in…"
        let svc = vm.service
        let target = selectedTarget
        let label = accountLabel
        let token = ProcessCancellationToken()
        loginCancellation = token
        Task.detached(priority: .userInitiated) {
            let res = svc.browserLogin(target: target, label: label, cancellationToken: token)
            await MainActor.run {
                if token.isCancelled {
                    return
                }
                self.loginCancellation = nil
                self.isSubmitting = false
                self.statusHint = nil
                if res.ok {
                    self.vm.showToast(res.message)
                    self.isPresented = false
                    Task { await self.vm.refresh(forceNpmCheck: false) }
                } else {
                    self.errorMessage = res.message
                }
            }
        }
    }

    private func submitPasswordLogin() {
        isSubmitting = true
        errorMessage = nil
        statusHint = "Signing in via Backant CLI…"
        let svc = vm.service
        let target = selectedTarget
        let mail = email
        let pass = password
        let label = accountLabel
        Task.detached(priority: .userInitiated) {
            let res = svc.passwordLogin(target: target, email: mail, password: pass, label: label)
            await MainActor.run {
                self.isSubmitting = false
                self.statusHint = nil
                if res.ok {
                    self.vm.showToast(res.message)
                    self.isPresented = false
                    Task { await self.vm.refresh(forceNpmCheck: false) }
                } else {
                    self.errorMessage = res.message
                }
            }
        }
    }
}
