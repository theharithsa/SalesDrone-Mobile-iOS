import Dynatrace
import FirebaseCore
import FirebaseMessaging
import SwiftUI
import UserNotifications

@MainActor
final class SalesDronePush: NSObject, ObservableObject, UIApplicationDelegate, UNUserNotificationCenterDelegate, MessagingDelegate {
    @Published private(set) var destination: AppRoute?
    @Published private(set) var status = ""
    private weak var session: AppSession?
    private let enabledKey = "salesdrone.push.enabledAccount"
    private let rotateTokenKey = "salesdrone.push.rotateToken"
    private let idKey = "salesdrone.push.installation"
    private var registration: Task<Void, Never>?
    private var deviceID: String {
        if let saved = UserDefaults.standard.string(forKey: idKey) { return saved }
        let id = UUID().uuidString
        UserDefaults.standard.set(id, forKey: idKey)
        return id
    }
    func application(
        _ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        return true
    }

    func connect(_ session: AppSession) {
        self.session = session
        guard FirebaseApp.app() != nil else { return }
        Messaging.messaging().delegate = self
        guard session.mode == .live, let uid = session.uid else {
            destination = nil
            return
        }
        if UserDefaults.standard.string(forKey: enabledKey) == uid { UIApplication.shared.registerForRemoteNotifications() }
    }

    func enable(_ session: AppSession) async {
        guard session.mode == .live, let uid = session.uid, FirebaseApp.app() != nil else { return }
        do {
            let allowed = try await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .badge, .sound])
            guard allowed else {
                status = "Allow SalesDrone notifications in iPhone Settings."
                return
            }
            guard session.uid == uid, session.mode == .live else { return }
            let previous = UserDefaults.standard.string(forKey: enabledKey)
            if UserDefaults.standard.bool(forKey: rotateTokenKey) || (previous != nil && previous != uid) {
                try await Messaging.messaging().deleteToken()
                UserDefaults.standard.removeObject(forKey: rotateTokenKey)
            }
            guard session.uid == uid, session.mode == .live else { return }
            UserDefaults.standard.set(uid, forKey: enabledKey)
            status = "Registering this iPhone…"
            connect(session)
        } catch { status = "Couldn’t register this iPhone. Try again." }
    }

    func isRegisteredHere(_ id: String, for session: AppSession) -> Bool {
        guard let uid = session.uid, UserDefaults.standard.string(forKey: enabledKey) == uid else { return false }
        return UserDefaults.standard.string(forKey: idKey) == id
    }

    func disable(_ session: AppSession) async throws {
        guard let uid = session.uid, UserDefaults.standard.string(forKey: enabledKey) == uid else { return }
        let pending = registration
        pending?.cancel()
        registration = nil
        UserDefaults.standard.removeObject(forKey: enabledKey)
        UserDefaults.standard.set(true, forKey: rotateTokenKey)
        UIApplication.shared.unregisterForRemoteNotifications()
        UNUserNotificationCenter.current().removeAllDeliveredNotifications()
        status = "Notifications are off."
        await pending?.value
        var failure: Error?
        do {
            if let api = session.api {
                let _: APIEmpty = try await api.request("/devices/" + deviceID, method: "DELETE", body: [String: String]())
            }
        } catch { failure = error }
        if FirebaseApp.app() != nil {
            try await Messaging.messaging().deleteToken()
            UserDefaults.standard.removeObject(forKey: rotateTokenKey)
        }
        if let failure { throw failure }

    }

    func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        guard FirebaseApp.app() != nil else { return }
        Messaging.messaging().apnsToken = deviceToken
        Task {
            do { upload(try await Messaging.messaging().token()) } catch { status = "Couldn’t obtain a messaging token. Try again." }
        }
    }
    func application(_ application: UIApplication, didFailToRegisterForRemoteNotificationsWithError error: Error) {
        status = "Push registration is unavailable for this build or device."
    }
    nonisolated func messaging(_ messaging: Messaging, didReceiveRegistrationToken fcmToken: String?) {
        guard let fcmToken else { return }
        Task { @MainActor in self.upload(fcmToken) }
    }
    private func upload(_ token: String) {
        guard let session, session.mode == .live, let uid = session.uid, let api = session.api,
            UserDefaults.standard.string(forKey: enabledKey) == uid
        else { return }
        registration?.cancel()
        registration = Task {
            do {
                let _: APIEmpty = try await api.request(
                    "/devices", method: "POST", body: ["id": deviceID, "label": "SalesDrone for iPhone", "token": token])
                if !Task.isCancelled && session.uid == uid { status = "This iPhone is registered." }
            } catch { if !Task.isCancelled && session.uid == uid { status = "Couldn’t register this iPhone. Try again." } }
        }
    }

    nonisolated static func route(_ link: String) -> AppRoute? {
        guard link.hasPrefix("/"), let url = URLComponents(string: link), url.host == nil, url.scheme == nil, url.fragment == nil else {
            return nil
        }
        func valid(_ id: String) -> Bool {
            id.range(of: #"^[a-zA-Z0-9_:-][a-zA-Z0-9_.:-]{0,149}$"#, options: .regularExpression) != nil
        }
        if url.path == "/tasks", let id = url.queryItems?.first(where: { $0.name == "task" })?.value, valid(id) { return .task(id) }
        if url.path == "/leads", let id = url.queryItems?.first(where: { $0.name == "lead" })?.value, valid(id) { return .lead(id) }
        let path = url.path.split(separator: "/")
        if path.count == 2, path[0] == "leads", valid(String(path[1])) { return .lead(String(path[1])) }
        return nil
    }

    func consume() { destination = nil }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        guard let link = response.notification.request.content.userInfo["url"] as? String, let route = Self.route(link) else { return }
        await MainActor.run { self.destination = route }
    }
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async
        -> UNNotificationPresentationOptions
    {
        await MainActor.run {
            guard let session = self.session, session.mode == .live, let uid = session.uid,
                UserDefaults.standard.string(forKey: self.enabledKey) == uid
            else { return [] }
            return [.banner, .list, .sound]
        }
    }
}

struct PushSettings: View {
    @EnvironmentObject private var session: AppSession
    @EnvironmentObject private var push: SalesDronePush
    @State private var working = false
    @State private var error: String?
    var body: some View {
        Form {
            if session.mode == .live {
                Button("Enable reminders on this iPhone") {
                    MobileTelemetry.action("Enable reminders on this iPhone")
                    Task {
                        working = true
                        await push.enable(session)
                        working = false
                    }
                }.withCustomInstrumentationConfig(.useControlName("Enable reminders on this iPhone"), .doNotReportStateVariable)
                Button("Disable on this iPhone") {
                    MobileTelemetry.action("Disable on this iPhone")
                    Task {
                        working = true
                        defer { working = false }
                        do { try await push.disable(session) } catch { self.error = error.localizedDescription }
                    }
                }.withCustomInstrumentationConfig(.useControlName("Disable on this iPhone"), .doNotReportStateVariable)
                if !push.status.isEmpty { Text(push.status) }
                NavigationLink("Registered devices") {
                    NotificationDevices().trackDestination("View notification devices")
                }.withCustomInstrumentationConfig(.useControlName("View notification devices"), .doNotReportStateVariable)
            } else {
                Text("Sign in to receive workspace notifications on this iPhone.")
            }
        }.disabled(working).navigationTitle("Push notifications").repError($error)
    }
}
