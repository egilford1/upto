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
    var showsBack: Bool = false
    var onBack: () -> Void = {}
    
    

    var body: some View {
        ZStack {
            HStack {
                if showsBack {
                    Button(action: onBack) {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 20, weight: .semibold))
                            .foregroundColor(.black)
                            .padding(.leading, 4)
                            .frame(width: 44, height: 30, alignment: .leading)
                    }
                } else {
                    Color.clear
                        .frame(width: 44, height: 30)
                }
                
                Spacer()
                
                // Login Head Icon Button
                NavigationLink(destination: Profile()) {
                    Image(systemName: "person.crop.circle") // Using a system icon for the profile
                        .font(.system(size: 30)) // Change the size as needed
                        .foregroundColor(.black) // Set the color you prefer
                }
            }
            
            HStack(spacing: 16) {
                Button(action: {
                    selectedTab = .add
                }) {
                    Text("Add")
                        .font(selectedTab == .add ? .headline.bold() : .headline)
                        .foregroundColor(selectedTab == .add ? .black : .gray)
                        .underline(selectedTab == .add, color: .black)
                }

                Button(action: {
                    selectedTab = .view
                    notesAddedCount = 0
                }) {
                    Text("View")
                        .font(selectedTab == .view ? .headline.bold() : .headline)
                        .foregroundColor(selectedTab == .view ? .black : .gray)
                        .underline(selectedTab == .view, color: .black)
                    if notesAddedCount > 0 {
                        Text("\(notesAddedCount)")
                            .font(.caption)
                            .foregroundColor(.white)
                            .padding(5)
                            .background(Circle().fill(Color.black))
                    }
                }
            }
        }
        .padding(.horizontal)
        .padding(.top, 20)
        .padding(.bottom, 10) // Increase bottom padding to add more space between tab selection and buttons
        .animation(.easeInOut, value: selectedTab)
    }
}

