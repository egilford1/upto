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

struct Profile: View {
    @Environment(\.presentationMode) var presentationMode
    @AppStorage("signIn") var isSignIn: Bool = false
    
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
        UIApplication.shared.windows.first?.rootViewController?.present(alertController, animated: true)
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
