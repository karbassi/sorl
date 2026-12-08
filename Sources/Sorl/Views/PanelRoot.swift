import SwiftUI
import SorlCore

struct PanelRoot: View {
    let engine: PlayerEngine
    let settings: AppSettings
    let service: YTDLPService
    let state: PanelState
    let cloudSync: CloudSync
    let updater: Updater
    @State private var toasts = ToastCenter()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack(alignment: .top) {
            if state.showingSettings {
                page(height: PanelStyle.drawerHeight) { SettingsView() }
                    .transition(sheetTransition)
                    .zIndex(1)
            } else if state.drawerOpen {
                page(height: PanelStyle.drawerHeight) { DrawerPage() }
                    .transition(sheetTransition)
                    .zIndex(1)
            } else if engine.track != nil || engine.isResolving || engine.upNext.current != nil {
                page(height: PanelStyle.playerHeight + (ProblemBanner.isShowing(engine: engine, service: service) ? PanelStyle.bannerHeight + 8 : 0)) {
                    PlayerView().toasts(toasts, bottomInset: 60)
                }
                    .transition(.opacity)
            } else {
                page(height: nil) { NothingPlayingView().toasts(toasts) }
                    .transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background { PanelStyle.panelBackground.transaction { $0.animation = nil } }
        .mask {
            RoundedRectangle(cornerRadius: PanelController.cornerRadius, style: .continuous)
                .transaction { $0.animation = nil }
        }
        .environment(engine)
        .environment(settings)
        .environment(service)
        .environment(state)
        .environment(toasts)
        .environment(cloudSync)
        .environment(updater)
        .environment(\.forcedHover, state.forcedHover)
        .onChange(of: state.demoToast?.id) {
            guard let toast = state.demoToast else { return }
            toasts.show(toast.message, actionTitle: toast.action, action: toast.action == nil ? nil : {})
        }
        .onChange(of: engine.notice) {
            guard let notice = engine.notice else { return }
            toasts.show(notice)
            engine.clearNotice()
        }
        .onChange(of: state.pasteRequest) {
            guard let request = state.pasteRequest else { return }
            state.pasteRequest = nil
            PasteRouter.handle(request, engine: engine, state: state, toasts: toasts)
        }
        .onChange(of: state.drawerOpen) {
            if state.demoScreen == nil { toasts.dismiss() }
            if state.drawerOpen { state.pastePrompt = nil }
        }
        .onChange(of: state.showingSettings) { toasts.dismiss() }
    }

    private var sheetTransition: AnyTransition {
        reduceMotion ? .opacity : .asymmetric(
            insertion: .move(edge: .bottom),
            removal: .move(edge: .bottom).combined(with: .opacity)
        )
    }

    @ViewBuilder
    private func page<Content: View>(height: CGFloat?, @ViewBuilder _ content: () -> Content) -> some View {
        Group {
            if let height {
                content()
                    .frame(width: PanelStyle.width, height: min(height, state.maxContentHeight), alignment: .top)
            } else {
                ScrollView(.vertical) {
                    content().frame(width: PanelStyle.width)
                }
                .scrollBounceBehavior(.basedOnSize)
                .frame(width: PanelStyle.width)
                .frame(maxHeight: state.maxContentHeight)
                .fixedSize(horizontal: false, vertical: true)
            }
        }
        .background(PanelStyle.panelBackground)
        .onGeometryChange(for: CGSize.self) { proxy in
            proxy.size
        } action: { size in
            state.controller?.contentSizeChanged(size)
        }
    }
}
