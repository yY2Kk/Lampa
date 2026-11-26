import SwiftUI
import WebKit
import AVFoundation

// Адрес по умолчанию
let defaultAddress = "https://lampa.mx"
let addressKey = "homeAddress"

@main
struct LampaApp: App {
    init() {
        // Звук видео при выключенном звонке, в фоне и в "картинке в картинке"
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .preferredColorScheme(.dark)
        }
    }
}

struct ContentView: View {
    @StateObject private var model = BrowserModel()
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            WebView(webView: model.webView)
            if let message = model.errorText {
                errorScreen(message)
            }
        }
        // Меню: долгое нажатие двумя пальцами
        .confirmationDialog("Меню", isPresented: $model.showMenu, titleVisibility: .visible) {
            Button("Перезагрузить") { model.reload() }
            Button("Изменить адрес") { model.showAddress = true }
            Button("Отмена", role: .cancel) {}
        }
        .sheet(isPresented: $model.showAddress) {
            AddressView(model: model)
        }
        // Экран не гаснет, пока приложение открыто
        .onAppear { UIApplication.shared.isIdleTimerDisabled = true }
        .onChange(of: scenePhase) { phase in
            UIApplication.shared.isIdleTimerDisabled = (phase == .active)
        }
    }

    private func errorScreen(_ message: String) -> some View {
        ZStack {
            Color.black.ignoresSafeArea()
            VStack(spacing: 20) {
                Text("Не удалось загрузить страницу")
                    .font(.title3.bold())
                Text(model.address)
                    .foregroundColor(.secondary)
                Text(message)
                    .font(.footnote)
                    .foregroundColor(.secondary)
                Button("Повторить") { model.load() }
                    .buttonStyle(.borderedProminent)
                Button("Изменить адрес") { model.showAddress = true }
            }
            .multilineTextAlignment(.center)
            .padding(24)
        }
    }
}

struct AddressView: View {
    @ObservedObject var model: BrowserModel
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var invalid = false

    var body: some View {
        NavigationView {
            Form {
                Section(header: Text("Адрес"),
                        footer: Text(invalid ? "Проверьте адрес" : "Например: lampa.mx")) {
                    TextField("https://", text: $text)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .disableAutocorrection(true)
                }
                Button("Вернуть стандартный") { text = defaultAddress }
            }
            .navigationTitle("Адрес сайта")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Отмена") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Сохранить") {
                        if model.setAddress(text) {
                            dismiss()
                        } else {
                            invalid = true
                        }
                    }
                }
            }
        }
        .navigationViewStyle(.stack)
        .onAppear { text = model.address }
    }
}

struct WebView: UIViewRepresentable {
    let webView: WKWebView

    func makeUIView(context: Context) -> WKWebView { webView }

    func updateUIView(_ uiView: WKWebView, context: Context) {}
}

@MainActor
final class BrowserModel: NSObject, ObservableObject, WKNavigationDelegate,
                          WKUIDelegate, UIGestureRecognizerDelegate {
    @Published var errorText: String?
    @Published var showMenu = false
    @Published var showAddress = false
    @Published private(set) var address =
        UserDefaults.standard.string(forKey: addressKey) ?? defaultAddress

    let webView: WKWebView

    override init() {
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        config.allowsPictureInPictureMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        if #available(iOS 15.4, *) {
            config.preferences.isElementFullscreenEnabled = true
        }
        webView = WKWebView(frame: .zero, configuration: config)
        super.init()

        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.isOpaque = false
        webView.backgroundColor = .black
        webView.scrollView.backgroundColor = .black
        webView.scrollView.contentInsetAdjustmentBehavior = .never

        let press = UILongPressGestureRecognizer(target: self, action: #selector(longPress(_:)))
        press.numberOfTouchesRequired = 2
        press.minimumPressDuration = 0.8
        press.delegate = self
        webView.addGestureRecognizer(press)

        load()
    }

    // Открыть сохранённый адрес
    func load() {
        errorText = nil
        guard let url = URL(string: address) else {
            errorText = "Неверный адрес"
            return
        }
        webView.load(URLRequest(url: url, timeoutInterval: 20))
    }

    func reload() {
        if errorText == nil, webView.url != nil {
            webView.reload()
        } else {
            load()
        }
    }

    func setAddress(_ input: String) -> Bool {
        var value = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if !value.contains("://") { value = "https://" + value }
        guard let url = URL(string: value),
              let scheme = url.scheme?.lowercased(),
              ["http", "https"].contains(scheme),
              let host = url.host, !host.isEmpty
        else { return false }

        address = value
        UserDefaults.standard.set(value, forKey: addressKey)
        load()
        return true
    }

    @objc private func longPress(_ gesture: UILongPressGestureRecognizer) {
        if gesture.state == .began { showMenu = true }
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                           shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
        true
    }

    // Ссылки на внешние приложения (плееры, Telegram и т.п.)
    func webView(_ webView: WKWebView,
                 decidePolicyFor navigationAction: WKNavigationAction) async -> WKNavigationActionPolicy {
        guard let url = navigationAction.request.url,
              let scheme = url.scheme?.lowercased(),
              !["http", "https", "about", "blob", "data"].contains(scheme)
        else { return .allow }

        UIApplication.shared.open(url, options: [:], completionHandler: nil)
        return .cancel
    }

    // Ссылки "в новом окне" открываем в этом же
    func webView(_ webView: WKWebView,
                 createWebViewWith configuration: WKWebViewConfiguration,
                 for navigationAction: WKNavigationAction,
                 windowFeatures: WKWindowFeatures) -> WKWebView? {
        if navigationAction.targetFrame == nil {
            webView.load(navigationAction.request)
        }
        return nil
    }

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        errorText = nil
    }

    func webView(_ webView: WKWebView,
                 didFailProvisionalNavigation navigation: WKNavigation!,
                 withError error: Error) {
        show(error)
    }

    func webView(_ webView: WKWebView,
                 didFail navigation: WKNavigation!,
                 withError error: Error) {
        show(error)
    }

    private func show(_ error: Error) {
        let e = error as NSError
        // Отменённые и прерванные переходы ошибкой не считаются
        if e.domain == NSURLErrorDomain && e.code == NSURLErrorCancelled { return }
        if e.domain == "WebKitErrorDomain" && (e.code == 102 || e.code == 204) { return }
        errorText = e.localizedDescription
    }

    // Перезагрузка, если iOS выгрузила страницу из памяти
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        reload()
    }
}
