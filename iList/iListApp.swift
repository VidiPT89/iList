import SwiftUI

@main
struct iListApp: App {
    @StateObject private var session = SessionViewModel()
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("colorSchemePreference") private var colorSchemePreference: Int = 0
    @AppStorage("languagePreference") private var languagePreference: String = "pt-PT"
    @State private var showSplash = !AppConfig.isDemo

    init() { AppLanguage.configure() }

    var body: some Scene {
        WindowGroup {
            ZStack {
                if showSplash || session.phase == .loading {
                    SplashView()
                        .transition(.opacity)
                } else {
                    content
                        .transition(.opacity)
                }
            }
            .environmentObject(session)
            .animation(.easeOut(duration: 0.35), value: showSplash)
            .animation(.easeOut(duration: 0.3), value: session.phase)
            .onOpenURL { url in
                Task { await session.handle(url: url) }
            }
            // Links universais (https://ividi.dev/ilist/join?code=…)
            .onContinueUserActivity(NSUserActivityTypeBrowsingWeb) { activity in
                if let url = activity.webpageURL { Task { await session.handle(url: url) } }
            }
            .onChange(of: scenePhase) { _, phase in
                switch phase {
                case .background: session.lockIfNeeded()
                case .active: Task { await session.refresh() }
                default: break
                }
            }
            .sessionAlerts(session, enabled: !showsLock && !session.sheetShowsAlerts)
            .sheet(isPresented: $session.needsNewPassword) {
                NewPasswordView().sheetSessionAlerts(session).environmentObject(session)
            }
            .onAppear {
                applyColorScheme(colorSchemePreference)
                AppLockWindow.shared.update(visible: showsLock, session: session)
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
                    showSplash = false
                }
            }
            .onChange(of: showsLock) { _, visible in
                AppLockWindow.shared.update(visible: visible, session: session)
            }
            .onChange(of: colorSchemePreference) { _, v in applyColorScheme(v) }
            // No fim, para os alertas e as folhas acima também seguirem o idioma da app.
            .environment(\.locale, Locale(identifier: languagePreference))
        }
    }

    private var showsLock: Bool {
        session.isLocked && !showSplash && session.phase != .loading && session.phase != .signedOut
    }

    @ViewBuilder
    private var content: some View {
        switch session.phase {
        case .loading, .signedOut:
            LoginView()
        case .needsName:
            OnboardingNameView()
        case .needsHousehold:
            HouseholdSetupView()
        case .unreachable:
            UnreachableView()
        case .ready:
            if let household = session.currentHousehold, let userId = session.userId {
                HomeView(household: household, userId: userId)
            }
        }
    }

    private func applyColorScheme(_ preference: Int) {
        let style: UIUserInterfaceStyle
        switch preference {
        case 1: style = .light
        case 2: style = .dark
        default: style = .unspecified
        }
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap { $0.windows }
            .forEach { $0.overrideUserInterfaceStyle = style }
    }
}

extension View {
    /// Alerta só com uma mensagem e "OK". Limpa-a fora da atualização do ecrã, que é quando o
    /// SwiftUI avisa que o alerta fechou.
    func messageAlert(_ message: String?, enabled: Bool = true, clear: @escaping @MainActor () -> Void) -> some View {
        alert(Text(verbatim: message ?? ""), isPresented: Binding(
            get: { enabled && message != nil },
            set: { shown in if !shown { Task { clear() } } }
        )) {
            Button("OK", role: .cancel) {}
        }
    }

    /// Para as folhas: um alerta pedido pelo ecrã de baixo fechava-as, e perdia-se o que lá estava escrito.
    func sheetSessionAlerts(_ session: SessionViewModel) -> some View {
        sessionAlerts(session, enabled: session.sheetShowsAlerts && !session.isLocked)
            .onAppear { session.sheetShowsAlerts = true }
            .onDisappear { session.sheetShowsAlerts = false }
    }

    /// Erros, avisos e confirmações da sessão. Com a app bloqueada, só a janela do bloqueio os mostra.
    func sessionAlerts(_ session: SessionViewModel, enabled: Bool = true) -> some View {
        self
            .messageAlert(session.errorMessage, enabled: enabled) { session.errorMessage = nil }
            .messageAlert(session.infoMessage, enabled: enabled && session.errorMessage == nil) {
                session.infoMessage = nil
            }
            .alert("signout.pending.title", isPresented: Binding(
                get: { enabled && session.confirmLosingChanges },
                set: { shown in Task { session.confirmLosingChanges = shown } }
            )) {
                Button("action.cancel", role: .cancel) {}
                Button("settings.signOut", role: .destructive) { Task { await session.endSession() } }
            } message: {
                Text("signout.pending.message")
            }
    }
}
