//
//  Profile.swift
//  NoteTestUI
//
//  Created by Elliot Gilford on 07/12/2023.
//

import Foundation
import SwiftUI
import Firebase
import FirebaseCore
import GoogleSignIn
import FirebaseAuth
import FirebaseFirestore
import FirebaseFunctions

struct Profile: View {
    @Environment(\.presentationMode) var presentationMode
    @AppStorage("signIn") var isSignIn: Bool = false
    
    @State private var isTriggeringClustering = false
    @State private var triggerResultText: String?
    
    var body: some View {
        

        VStack {
            Spacer()
            
            // Logo and Title
            VStack(spacing: 22) {
                // Replace "dot.circle.fill" with your logo image
                Image(systemName: "dot.circle.fill")
                    .resizable()
                    .scaledToFit()
                    .frame(width: 80, height: 80)
                    .padding(.bottom, -15)
                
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
                
                Text("The notes app for better conversation.")
                    .font(.title3)
                    .fontWeight(.light)
                    .multilineTextAlignment(.center)
            }
            .padding(.bottom, 50) // Adjust the padding as needed
            
            // Your profile view content
            Button("Sign Me Out", action: signOut)
                .foregroundColor(.white)
                .padding()
                .background(Color.black)
                .cornerRadius(30)
//                .frame(height: 100)
                .padding(.horizontal, 0)
            
        // Delete Account Button
            Button("Delete Account", action: deleteAccount)
                .foregroundColor(.white)
                .padding()
                .background(Color.black) // Use a color that indicates a destructive action
                .cornerRadius(30)
                .frame(height: 50)
                .padding(.horizontal, 24)
            
            #if DEBUG
            VStack(spacing: 10) {
                Button(isTriggeringClustering ? "Running clustering…" : "Run clustering now (dev)") {
                    triggerClustering()
                }
                .disabled(isTriggeringClustering)
                .foregroundColor(.white)
                .padding()
                .background(Color.black.opacity(isTriggeringClustering ? 0.4 : 1))
                .cornerRadius(30)
                .frame(height: 50)
                .padding(.horizontal, 24)
                
                if let triggerResultText {
                    Text(triggerResultText)
                        .font(.system(size: 12))
                        .foregroundColor(.gray)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 24)
                }
            }
            .padding(.top, 16)
            #endif
            
            Spacer()
        }
        Spacer()
            .navigationBarTitle("", displayMode: .inline) // Set the title of the sign-out screen
                        .navigationBarBackButtonHidden(true) // Hide the default back button
                        .navigationBarItems(leading: Button(action: {
                            self.presentationMode.wrappedValue.dismiss() // Action to dismiss the view
                        }) {
                            Image(systemName: "chevron.left") // Custom back arrow icon
                                .foregroundColor(.black) // Set the color of the back arrow
                        })
    }


    func signOut() {
        do {
            try Auth.auth().signOut()
            print("Signoutpart1a")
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
                        UserDefaults.standard.set(false, forKey: "signIn") // Update sign-in status
                        presentationMode.wrappedValue.dismiss() // Dismiss the profile view
                    }
                }
                print("change to false after deleting")
                isSignIn = false
            }
        }
    
    
}

extension Profile {
    func triggerClustering() {
        guard Auth.auth().currentUser != nil else {
            triggerResultText = "Not signed in."
            return
        }
        
        isTriggeringClustering = true
        triggerResultText = nil
        
        // Uses the in-Firebase local clustering function (no Cloud Run required).
        // This callable is deployed in europe-west3 (to match Firestore eur3).
        let callable = Functions.functions(region: "europe-west3").httpsCallable("runClusteringNow")
        callable.call(["label": true, "location": true, "dedup": true]) { result, error in
            DispatchQueue.main.async {
                isTriggeringClustering = false
                if let error = error {
                    triggerResultText = error.localizedDescription
                    return
                }
                
                if let data = result?.data as? [String: Any] {
                    let eligible = data["eligible"] as? Int
                    let clusters = data["clusters"] as? Int
                    let version = data["version"] as? Int
                    let message = data["message"] as? String
                    
                    var parts: [String] = []
                    if let message, !message.isEmpty { parts.append(message) }
                    if let eligible { parts.append("Eligible: \(eligible)") }
                    if let clusters { parts.append("Clusters: \(clusters)") }
                    if let version { parts.append("Version: \(version)") }
                    parts.append("Refresh View tab in ~10–30s.")
                    triggerResultText = parts.joined(separator: "\n")
                } else {
                    triggerResultText = "Triggered. Refresh View tab in ~10–30s."
                }
            }
        }
    }
}
