//
//  Profile.swift
//  NoteTestUI
//
//  Created by Elliot Gilford on 07/12/2023.
//

import Foundation
import SwiftUI
import UIKit
import PhotosUI
import Firebase
import FirebaseCore
import GoogleSignIn
import FirebaseAuth
import FirebaseFirestore
import FirebaseStorage

struct Profile: View {
    private static let actionButtonWidth: CGFloat = 300
    
    @Environment(\.presentationMode) var presentationMode
    @AppStorage("signIn") var isSignIn: Bool = false
    @AppStorage(ProfilePhotoStorageKey.url) private var profilePhotoURL: String = ""
    
    @State private var selectedPhotoItem: PhotosPickerItem?
    @State private var isUploadingProfilePhoto = false
    
    var body: some View {
        VStack {
            Spacer()
            
            // Logo and Title
            VStack(spacing: 22) {
                ProfileCircleAvatar(urlString: profilePhotoURL, size: 80)
                    .padding(.bottom, -15)
                
                PhotosPicker(selection: $selectedPhotoItem, matching: .images, photoLibrary: .shared()) {
                    HStack(spacing: 6) {
                        if isUploadingProfilePhoto {
                            ProgressView()
                                .scaleEffect(0.85)
                        }
                        Text(isUploadingProfilePhoto ? "Uploading…" : "Choose profile photo")
                            .font(.subheadline.weight(.medium))
                    }
                    .foregroundColor(.white)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 10)
                    .background(Color.black)
                    .cornerRadius(22)
                }
                .disabled(isUploadingProfilePhoto)
                .onChange(of: selectedPhotoItem) { newItem in
                    Task {
                        guard let newItem else { return }
                        guard let data = try? await newItem.loadTransferable(type: Data.self) else { return }
                        await MainActor.run {
                            uploadProfilePhoto(data: data)
                            selectedPhotoItem = nil
                        }
                    }
                }
                
                VStack(spacing: 0) {
                    Text("UPTO")
                        .font(.largeTitle)
                        .fontWeight(.bold)
                        .padding(.bottom, -10) // Negative padding to reduce space below the text

                    Text("notes")
                        .font(.largeTitle)
                        .fontWeight(.bold)
                        .padding(.top, -10) // Negative padding to reduce space above the text
                }
                .padding(.bottom, 30) // Adjust the padding as needed
                
                Text("Logbook for your interesting moments.")
                    .font(.title3)
                    .fontWeight(.light)
                    .multilineTextAlignment(.center)
            }
            .padding(.bottom, 50) // Adjust the padding as needed
            
            VStack(spacing: 14) {
                Button(action: signOut) {
                    Text("Sign Me Out")
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                }
                .foregroundColor(.white)
                .background(Color.black)
                .cornerRadius(30)
                
                Button(action: deleteAccount) {
                    Text("Delete Account")
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                }
                .foregroundColor(.white)
                .background(Color.black)
                .cornerRadius(30)
            }
            .frame(width: Self.actionButtonWidth)
            
            Spacer()
        }
        .navigationBarTitle("", displayMode: .inline)
        .navigationBarBackButtonHidden(true)
        .navigationBarItems(leading: Button(action: {
            self.presentationMode.wrappedValue.dismiss()
        }) {
            Image(systemName: "chevron.left")
                .foregroundColor(.black)
        })
    }


    func signOut() {
        do {
            try Auth.auth().signOut()
            print("Signoutpart1a")
            profilePhotoURL = ""
            UserDefaults.standard.set(false, forKey: "signIn") // Update sign-in status
            // Optionally, navigate away from the profile page after signing out
            print("Signoutpart1b")
            print("Signoutpart1c")
            isSignIn = false
            print("Signoutpart1d")

        } catch let signOutError as NSError {
            print("Error signing out: %@", signOutError)
        }
    }
    
    func deleteAccount() {
        print("Signoutpart1aa")

        // Confirmation dialog before deleting the account
        let alertController = UIAlertController(title: "Delete Account", message: "Are you sure you want to delete your account? This action cannot be undone.", preferredStyle: .alert)
        alertController.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        alertController.addAction(UIAlertAction(title: "Delete", style: .destructive, handler: { _ in
            performAccountDeletion()
        }))
        let windowScene = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .first(where: { $0.activationState == .foregroundActive })
        let root = windowScene?.windows.first(where: { $0.isKeyWindow })?.rootViewController
        root?.present(alertController, animated: true)
    }
    
    func performAccountDeletion() {
        print("Signoutpart1ab")
            guard let user = Auth.auth().currentUser else { return }

            // Delete user data from Firestore
            let db = Firestore.firestore()
            db.collection("users").document(user.uid).delete { error in
                if let error = error {
                    print("Error deleting user data: \(error)")
                    return
                }

                // Delete user account from Firebase Authentication
                user.delete { error in
                    if let error = error {
                        print("Error deleting user account: \(error)")
                    } else {
                        DispatchQueue.main.async {
                            UserDefaults.standard.set(false, forKey: "signIn")
                            profilePhotoURL = ""
                            presentationMode.wrappedValue.dismiss()
                        }
                    }
                }
                print("change to false after deleting")
                isSignIn = false
            }
        }
    
    
}

extension Profile {
    fileprivate func uploadProfilePhoto(data: Data) {
        guard let uid = Auth.auth().currentUser?.uid else { return }
        guard let jpeg = Self.jpegDataForProfileUpload(from: data) else { return }
        isUploadingProfilePhoto = true
        let ref = Storage.storage().reference().child("profilePhotos/\(uid).jpg")
        ref.putData(jpeg, metadata: nil) { _, error in
            if let error = error {
                DispatchQueue.main.async {
                    isUploadingProfilePhoto = false
                    print("profile photo upload error: \(error.localizedDescription)")
                }
                return
            }
            ref.downloadURL { url, error in
                DispatchQueue.main.async {
                    isUploadingProfilePhoto = false
                    if let url {
                        profilePhotoURL = url.absoluteString
                    } else if let error {
                        print("profile photo downloadURL error: \(error.localizedDescription)")
                    }
                }
            }
        }
    }
    
    fileprivate static func jpegDataForProfileUpload(from data: Data, maxDimension: CGFloat = 720) -> Data? {
        guard let image = UIImage(data: data) else { return nil }
        let size = image.size
        let maxSide = max(size.width, size.height)
        let scaled: UIImage
        if maxSide <= maxDimension {
            scaled = image
        } else {
            let s = maxDimension / maxSide
            let newSize = CGSize(width: floor(size.width * s), height: floor(size.height * s))
            let renderer = UIGraphicsImageRenderer(size: newSize)
            scaled = renderer.image { _ in
                image.draw(in: CGRect(origin: .zero, size: newSize))
            }
        }
        return scaled.jpegData(compressionQuality: 0.85)
    }
}
