//
//  ShareViewController.swift
//  InstagramShare
//
//  Created by Elliot Gilford on 20/02/2025.
//

import UIKit
import Social
import UniformTypeIdentifiers
import Security
import FirebaseCore
import FirebaseAuth
import FirebaseFirestore

class ShareViewController: SLComposeServiceViewController {
    private let appGroupID = "group.com.conversationnotes.topic"
    private let payloadKey = "upto.share.payload"
    private let keychainAccessGroup = "WM6M6VL8AB.com.conversationnotes.topic"
    private var isSaving = false
    
    private struct PersistedSharePayload: Codable {
        let title: String
        let url: String?
        let imageUrl: String?
        let sourceApp: String?
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        configureFirebaseIfNeeded()
    }

    override func isContentValid() -> Bool {
        // Do validation of contentText and/or NSExtensionContext attachments here
        return true
    }

    override func didSelectPost() {
        if isSaving { return }
        isSaving = true
        setSavingUI()
        extractShareData { title, link in
            self.saveSharedItem(title: title, link: link)
        }
    }

    override func configurationItems() -> [Any]! {
        // To add configuration options via table cells at the bottom of the sheet, return an array of SLComposeSheetConfigurationItem here.
        return []
    }

    private func extractShareData(completion: @escaping (String?, String?) -> Void) {
        let items = extensionContext?.inputItems as? [NSExtensionItem] ?? []
        var foundURL: String?
        var foundText: String?

        let group = DispatchGroup()

        for item in items {
            let providers = item.attachments ?? []
            for provider in providers {
                if provider.hasItemConformingToTypeIdentifier(UTType.url.identifier) {
                    group.enter()
                    provider.loadItem(forTypeIdentifier: UTType.url.identifier, options: nil) { item, _ in
                        if let url = item as? URL {
                            foundURL = url.absoluteString
                        } else if let urlString = item as? String {
                            foundURL = urlString
                        }
                        group.leave()
                    }
                }

                if provider.hasItemConformingToTypeIdentifier(UTType.plainText.identifier) {
                    group.enter()
                    provider.loadItem(forTypeIdentifier: UTType.plainText.identifier, options: nil) { item, _ in
                        if let text = item as? String {
                            foundText = text
                        }
                        group.leave()
                    }
                }
            }
        }

        group.notify(queue: .main) {
            let typedText = self.contentText.trimmingCharacters(in: .whitespacesAndNewlines)
            let title = typedText.isEmpty ? foundText : typedText
            completion(title?.trimmingCharacters(in: .whitespacesAndNewlines), foundURL)
        }
    }

    private func saveSharedItem(title: String?, link: String?) {
        guard let user = Auth.auth().currentUser else {
            isSaving = false
            setIdleUI()
            presentErrorAlert(
                title: "Sign in required",
                message: "Open Upto and sign in once, then try sharing again.\n\nDebug: uid=nil, keychain=\(keychainAccessGroup)"
            )
            return
        }

        let trimmedTitle = (title ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedLink = link?.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalText = trimmedTitle.isEmpty ? (trimmedLink?.isEmpty == false ? "Link" : "Shared item") : trimmedTitle

        var data: [String: Any] = [
            "userId": user.uid,
            "field1": finalText,
            "selectedButton": "Media",
            "timeFrame": "Week",
            "createdAt": FieldValue.serverTimestamp()
        ]

        if let trimmedLink, !trimmedLink.isEmpty {
            data["linkURL"] = trimmedLink
            data["links"] = [[
                "id": UUID().uuidString,
                "url": trimmedLink,
                "title": trimmedTitle.isEmpty ? "Link" : trimmedTitle
            ]]
        }

        Firestore.firestore().collection("yourCollection").addDocument(data: data) { error in
            if let error = error {
                self.isSaving = false
                self.setIdleUI()
                self.presentErrorAlert(
                    title: "Couldn't save",
                    message: error.localizedDescription
                )
            } else {
                self.setSavedUI()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) {
                    self.extensionContext?.completeRequest(returningItems: [], completionHandler: nil)
                }
            }
        }
    }

    private func presentErrorAlert(title: String, message: String) {
        presentAlert(title: title, message: message)
    }

    private func presentAlert(title: String, message: String) {
        if !Thread.isMainThread {
            DispatchQueue.main.async { self.presentAlert(title: title, message: message) }
            return
        }
        let alert = UIAlertController(
            title: title,
            message: message,
            preferredStyle: .alert
        )
        alert.addAction(UIAlertAction(title: "OK", style: .default) { _ in
            self.extensionContext?.completeRequest(returningItems: [], completionHandler: nil)
        })
        present(alert, animated: true, completion: nil)
    }

    private func setSavingUI() {
        if !Thread.isMainThread {
            DispatchQueue.main.async { self.setSavingUI() }
            return
        }
        navigationItem.leftBarButtonItem?.isEnabled = false
        navigationItem.rightBarButtonItem?.isEnabled = false
        textView.isEditable = false

        let indicator = UIActivityIndicatorView(style: .medium)
        indicator.startAnimating()
        navigationItem.titleView = indicator
    }

    private func setSavedUI() {
        if !Thread.isMainThread {
            DispatchQueue.main.async { self.setSavedUI() }
            return
        }
        navigationItem.leftBarButtonItem?.isEnabled = false
        navigationItem.rightBarButtonItem?.isEnabled = false
        textView.isEditable = false

        let imageView = UIImageView(image: UIImage(systemName: "checkmark.circle.fill"))
        imageView.tintColor = .systemGreen
        navigationItem.titleView = imageView
    }

    private func setIdleUI() {
        if !Thread.isMainThread {
            DispatchQueue.main.async { self.setIdleUI() }
            return
        }
        navigationItem.titleView = nil
        navigationItem.leftBarButtonItem?.isEnabled = true
        navigationItem.rightBarButtonItem?.isEnabled = true
        textView.isEditable = true
    }

    private func configureFirebaseIfNeeded() {
        if FirebaseApp.app() == nil {
            FirebaseApp.configure()
        }
        if let keychainIssue = validateKeychainAccessGroup() {
            isSaving = false
            setIdleUI()
            presentErrorAlert(
                title: "Keychain error",
                message: keychainIssue
            )
            return
        }
        do {
            try Auth.auth().useUserAccessGroup(keychainAccessGroup)
        } catch {
            isSaving = false
            setIdleUI()
            presentErrorAlert(
                title: "Keychain error",
                message: detailedKeychainErrorMessage(error)
            )
        }
    }

    private func validateKeychainAccessGroup() -> String? {
        let account = "upto.share.keychain.test"
        let service = Bundle.main.bundleIdentifier ?? "upto.share"
        let data = "test".data(using: .utf8) ?? Data()

        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrAccount as String: account,
            kSecAttrService as String: service,
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlock,
            kSecAttrAccessGroup as String: keychainAccessGroup
        ]

        let status = SecItemAdd(query as CFDictionary, nil)
        if status == errSecDuplicateItem {
            query.removeValue(forKey: kSecValueData as String)
            let deleteStatus = SecItemDelete(query as CFDictionary)
            if deleteStatus == errSecSuccess {
                return nil
            }
            return "Keychain delete failed: \(keychainStatusMessage(deleteStatus))"
        }
        if status != errSecSuccess {
            return "Keychain add failed: \(keychainStatusMessage(status))"
        }

        let deleteStatus = SecItemDelete(query as CFDictionary)
        if deleteStatus != errSecSuccess {
            return "Keychain delete failed: \(keychainStatusMessage(deleteStatus))"
        }
        return nil
    }

    private func keychainStatusMessage(_ status: OSStatus) -> String {
        let message = SecCopyErrorMessageString(status, nil) as String? ?? "Unknown"
        return "\(message) (code: \(status))"
    }

    private func detailedKeychainErrorMessage(_ error: Error) -> String {
        let nsError = error as NSError
        let code = nsError.code
        let domain = nsError.domain
        return "\(nsError.localizedDescription) (domain: \(domain), code: \(code))"
    }
}
