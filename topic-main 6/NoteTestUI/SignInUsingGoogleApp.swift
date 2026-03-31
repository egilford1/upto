
//
//  SignInUsingGoogleApp.swift
//  NoteTestUI
//
//  Created by Elliot Gilford on 07/12/2023.
//
import UIKit
import Foundation
import SwiftUI
import Firebase
import FirebaseCore
import GoogleSignIn
import FirebaseAuth
import FirebaseFirestore
import FirebaseMessaging

@main
struct SignInUsingGoogleApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    @AppStorage("signIn") var isSignIn = false
    
//// to remove
//    init() {
//        print("isSignIn")
//        print(isSignIn)
//    }


    var body: some Scene {
        WindowGroup {
            // MainTabView(isSignedIn: $isSignIn)
            Group {
                if !isSignIn {
                    SignUp()
                } else {
                    AppTabView() // Replace with your main content view
                }
            }
            .onOpenURL { url in
                SharePayloadStore.shared.handleIncomingURL(url)
            }
        }
    }
}
    

func handleUniversalLink(_ url: URL) {
    SharePayloadStore.shared.handleIncomingURL(url)
}





struct MainTabView: View {
    @Binding var isSignedIn: Bool
    
    var body: some View {
        TabView {
            BlankView()
            //insert the windows copy somewhere here and point back to add view
                .tabItem {
                    Label("Search", systemImage: "magnifyingglass")
                }

            BlankView()
                .tabItem {
                    Label("Search", systemImage: "magnifyingglass")
                }

            BlankView()
                .tabItem {
                    Label("Profile", systemImage: "person")
                }
        }
    }
}

    


class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate, MessagingDelegate {
    
    var window: UIWindow?

    
    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey : Any]? = nil) -> Bool {
        
        if let window = window {
            window.overrideUserInterfaceStyle = .light
        }
        
        FirebaseApp.configure()
        do {
            try Auth.auth().useUserAccessGroup("WM6M6VL8AB.com.conversationnotes.topic")
        } catch {
            print("Keychain access group error: \(error)")
        }
        
        // Set up Firebase Messaging
        if #available(iOS 10.0, *) {
            // For iOS 10 and above
            UNUserNotificationCenter.current().delegate = self
            let authOptions: UNAuthorizationOptions = [.alert, .badge, .sound]
            UNUserNotificationCenter.current().requestAuthorization(
                options: authOptions,
                completionHandler: { _, _ in })
        } else {
            // For iOS 9 and below
            let settings: UIUserNotificationSettings = UIUserNotificationSettings(types: [.alert, .badge, .sound], categories: nil)
            application.registerUserNotificationSettings(settings)
        }
        
        application.registerForRemoteNotifications()
        
        // Set the messaging delegate
        Messaging.messaging().delegate = self
    

        
        // Additional Firebase or other configurations can go here
        return true
    }

    func application(
        _ application: UIApplication,
        continue userActivity: NSUserActivity,
        restorationHandler: @escaping ([UIUserActivityRestoring]?) -> Void
    ) -> Bool {
        if userActivity.activityType == NSUserActivityTypeBrowsingWeb,
           let url = userActivity.webpageURL {
            SharePayloadStore.shared.handleIncomingURL(url)
            return true
        }
        return false
    }

    
    // This method will be called with the device token
    func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        let tokenParts = deviceToken.map { data -> String in
            return String(format: "%02.2hhx", data)
        }
        let token = tokenParts.joined()
        print("Device Token: \(token)")
        
        // If using Firebase Cloud Messaging (FCM)
        Messaging.messaging().apnsToken = deviceToken
    }
    
    func application(_ application: UIApplication, didFailToRegisterForRemoteNotificationsWithError error: Error) {
        print("Failed to register: \(error)")
    }
    
    private func registerForPushNotifications(_ application: UIApplication) {
        UNUserNotificationCenter.current().delegate = self
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .badge, .sound]) { granted, _ in
            print("Permission granted: \(granted)")
            guard granted else { return }
            DispatchQueue.main.async {
                application.registerForRemoteNotifications()
            }
        }
    }
    
    
    
    // MARK: - UNUserNotificationCenterDelegate Methods
    
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification, withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        if #available(iOS 14.0, *) {
            completionHandler([.banner, .list, .badge, .sound])
        } else {
            completionHandler([.alert, .badge, .sound])
        }
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse, withCompletionHandler completionHandler: @escaping () -> Void) {
        completionHandler()
    }

    // MARK: - Firebase MessagingDelegate Methods
    
    func messaging(_ messaging: Messaging, didReceiveRegistrationToken fcmToken: String?) {
        print("Firebase registration token: \(String(describing: fcmToken))")
        let dataDict: [String: String] = ["token": fcmToken ?? ""]
        NotificationCenter.default.post(name: Notification.Name("FCMToken"), object: nil, userInfo: dataDict)
        // TODO: If necessary, send token to application server.
    }
    
    @available(iOS 9.0, *)
    func application(_ application: UIApplication, open url: URL, options: [UIApplication.OpenURLOptionsKey: Any]) -> Bool {
        return GIDSignIn.sharedInstance.handle(url)
    }

}

//// Dummy views for illustration
//struct SignUpView: View {
//    var body: some View {
//        // Your sign-up view code here
//        Text("Sign Up View")
//    }
//}
//
//struct ContentView: View {
//    var body: some View {
//        // Your main content view code here
//        Text("Content View")
//    }
//}

