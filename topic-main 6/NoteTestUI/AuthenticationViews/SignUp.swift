//
//  SignUp.swift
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
import AuthenticationServices

struct SignUp: View {
    private var appleSignInDelegate = AppleSignInDelegate()
    @AppStorage("signIn") var isSignIn = false
    init() {
        appleSignInDelegate.onSignInComplete = { result in
            switch result {
            case .success(let authorization):
                if let appleIDCredential = authorization.credential as? ASAuthorizationAppleIDCredential,
                   let appleIDToken = appleIDCredential.identityToken,
                   let idTokenString = String(data: appleIDToken, encoding: .utf8) {
                    
                    let credential = OAuthProvider.credential(withProviderID: "apple.com", idToken: idTokenString, rawNonce: nil)
                    Auth.auth().signIn(with: credential) { authResult, error in
                        if let error = error {
                            print("Firebase authentication error: \(error.localizedDescription)")
                            return
                        }
                        UserDefaults.standard.set(true, forKey: "signIn")
                        // Handle successful sign-in
                    }
                }
            case .failure(let error):
                print("Apple Sign-In error: \(error.localizedDescription)")
                // Handle sign-in error
            }
        }
        print("initfinished")
    }
    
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
                
                Text("Note taking for better conversation.")
                    .font(.title3)
                    .fontWeight(.light)
                    .multilineTextAlignment(.center)
                
            }
            .padding(.bottom, 50) // Adjust the padding as needed
            
            
            
            
            AppleSignInBtn {
                          print("Attempting Apple Sign-In")
                          performAppleSignIn()
                      }
            
            
            GoogleSigInBtn {
                print("Attempting Google Sign-In")
                guard let clientID = FirebaseApp.app()?.options.clientID else { return }
                
                // Create Google Sign In configuration object.
                let config = GIDConfiguration(clientID: clientID)
                
                // Start the sign-in flow!
                GIDSignIn.sharedInstance.configuration = config
                GIDSignIn.sharedInstance.signIn(withPresenting: self.getRootViewController()) { signResult, error in
                    if let error = error {
                        print("Google Sign-In error: \(error.localizedDescription)")
                        return
                    }
                    
                    guard let user = signResult?.user,
                          let idToken = user.idToken else { return }
                    
                    let accessToken = user.accessToken
                    
                    print("Google Sign-In succeeded: User \(user.profile?.name ?? "Unknown")")
                    
                    let credential = GoogleAuthProvider.credential(withIDToken: idToken.tokenString, accessToken: accessToken.tokenString)
                    
                    // Use the credential to authenticate with Firebase
                    Auth.auth().signIn(with: credential) { authResult, error in
                        if let error = error {
                            print("Firebase authentication error: \(error.localizedDescription)")
                            return
                        }
                        
                        if let authResult = authResult {
                            if authResult.additionalUserInfo?.isNewUser == true {
                                print("New user created")
                                // Perform additional actions for new users, like saving user details
                                // Example: save user details to Firestore or perform some setup
                            } else {
                                print("Existing user signed in")
                            }
                            isSignIn = true
                            UserDefaults.standard.set(true, forKey: "signIn")
                            // Handle successful sign-in
                        } else {
                            print("Firebase authentication failed: No authResult")
                            // Optionally, handle the failure, e.g., reset UI or show a message
                        }
                    }
                }
            }
            
//            GoogleSigInBtn {
//                print("Attempting Google Sign-In")
//                // TODO: - Call the sign method here
//                guard let clientID = FirebaseApp.app()?.options.clientID else { return }
//                
//                // Create Google Sign In tconfiguration object.
//                let config = GIDConfiguration(clientID: clientID)
//                
//                // Start the sign in flow!
//                GIDSignIn.sharedInstance.configuration = config
//                GIDSignIn.sharedInstance.signIn(withPresenting: self.getRootViewController()) { signResult, error in
//                    if let error = error {
//                        print("Google Sign-In error: \(error.localizedDescription)")
//                        return
//                    }
//                    
//                    guard let user = signResult?.user,
//                          let idToken = user.idToken else { return }
//                    
//                    let accessToken = user.accessToken
//                    
//                    print("Google Sign-In succeeded: User \(user.profile?.name ?? "Unknown")")
//                    
//                    
//                    let credential = GoogleAuthProvider.credential(withIDToken: idToken.tokenString, accessToken: accessToken.tokenString)
//                    
//                    // Use the credential to authenticate with Firebase
//                    
//                    
//                    Auth.auth().signIn(with: credential) { authResult, error in
//                        if let error = error {
//                            print("Firebase authentication error: \(error.localizedDescription)")
//                            // Optionally, handle the error, e.g., show an error message to the user
//                            return
//                        }
//                        // Check that the authentication result is not nil
//                        if authResult != nil {
//                            isSignIn = true
//                            UserDefaults.standard.set(true, forKey: "signIn")
//                            //                        print("Firebase authentication succeeded: User \(authResult?.user.email ?? "Unknown")")
//                            //                        print("authresult below")
//                            //                        print(authResult)
//                            //                        print("authresult above")
//                        } else {
//                            print("Firebase authentication failed: No authResult")
//                            // Optionally, handle the failure, e.g., reset UI or show a message
//                        }
//                    }
                    
                    //                Auth.auth().signIn(with: credential) { authResult, error in
                    //                    UserDefaults.standard.set(true, forKey: "signIn")
                    //                    print("Firebase authentication succeeded: User \(authResult?.user.email ?? "Unknown")")
                    //                    print("authresult below")
                    //                    print(authResult)
                    //                    print("authresult above")
                    //                }
//                }
                
//            }
            .frame(height: 50)
            //        .padding(.horizontal, 24)
            
            Spacer()
        }
        .padding()
    }
    private func performAppleSignIn() {
        let request = ASAuthorizationAppleIDProvider().createRequest()
        request.requestedScopes = [.fullName, .email]
        
        let controller = ASAuthorizationController(authorizationRequests: [request])
        controller.delegate = appleSignInDelegate
        controller.presentationContextProvider = appleSignInDelegate
        controller.performRequests()
    }
}
        


    
    
    
    struct SignUp_Previews: PreviewProvider {
        static var previews: some View {
            SignUp()
        }
        
        
    }
