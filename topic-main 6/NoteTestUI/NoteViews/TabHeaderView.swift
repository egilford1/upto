//
//  TabHeaderView.swift
//  NoteTestUI
//
//  Created by Elliot on 2023-05-28.
//

import SwiftUI

enum Tab {
    case add
    case view
}

struct TabHeaderView: View {
    @Binding var selectedTab: Tab
    @Binding var notesAddedCount: Int  // <-- Add this line to accept the count
    @State private var showProfile = false
    
    

    var body: some View {
        HStack() {
            Spacer()
            Button(action: {
                selectedTab = .add
            }) {
                Text("Add")
                    .font(selectedTab == .add ? .headline.bold() : .headline) // Use bold font for the selected tab
                    .foregroundColor(selectedTab == .add ? .black : .gray) // Change selected tab text color to black
                    .underline(selectedTab == .add, color: .black) // Underline the selected tab with black color
            }

            Button(action: {
                selectedTab = .view
                notesAddedCount = 0
            }) {
                Text("View")
                    .font(selectedTab == .view ? .headline.bold() : .headline) // Use bold font for the selected tab
                    .foregroundColor(selectedTab == .view ? .black : .gray) // Change selected tab text color to black
                    .underline(selectedTab == .view, color: .black) // Underline the selected tab with black color
                if notesAddedCount > 0 {
                    Text("\(notesAddedCount)")
                        .font(.caption)
                        .foregroundColor(.white)
                        .padding(5)
                        .background(Circle().fill(Color.black))
                }
            }
            
            Spacer() // Pushes everything to the left

                       // Login Head Icon Button
                       Button(action: {
                            // Action for when the profile icon is tapped
                          showProfile = true
                           
                       }) {
                           Image(systemName: "person.crop.circle") // Using a system icon for the profile
                               .font(.system(size: 30)) // Change the size as needed
                               .foregroundColor(.black) // Set the color you prefer
                       }
            
            
            NavigationLink(destination: Profile(), isActive: $showProfile) {
                            EmptyView()
                        }
                        .hidden()
            
        }
        .padding(.horizontal)
        .padding(.top, 20)
        .padding(.bottom, 10) // Increase bottom padding to add more space between tab selection and buttons
        .animation(.easeInOut)
    }
}

