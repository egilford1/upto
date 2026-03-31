//
//  TabHeaderView.swift
//  NoteTestUI
//
//  Created by Elliot on 2023-05-28.
//

import SwiftUI

enum Tab {
    case add
    case drafts
}

struct TabHeaderView: View {
    @AppStorage(ProfilePhotoStorageKey.url) private var profilePhotoURL: String = ""
    @Binding var selectedTab: Tab
    @Binding var notesAddedCount: Int
    var showDraftsTab: Bool = false
    /// When true (View notes screen), the "View" segment is emphasized and Add switches the root tab.
    var isViewNotesScreen: Bool = false
    var showsBack: Bool = false
    var onBack: () -> Void = {}
    var onSwitchToView: () -> Void = {}
    var onSwitchToAdd: () -> Void = {}
    /// From the notes (View) tab, jumps to the Add root tab and shows the Drafts surface.
    var onSwitchToDrafts: () -> Void = {}
    /// Sort order for View tab note carousels; the control is only shown when `isViewNotesScreen` is true.
    @Binding var viewNotesSort: ViewNotesSortOption

    /// Add tab only: enables the header Done control (requires non-empty note text).
    var addComposerDoneEnabled: Bool = false
    var onAddComposerDone: () -> Void = {}

    private var isAddSelected: Bool {
        !isViewNotesScreen && selectedTab == .add
    }

    private var isViewSelected: Bool {
        isViewNotesScreen
    }

    private var isDraftsSelected: Bool {
        !isViewNotesScreen && selectedTab == .drafts
    }

    var body: some View {
        ZStack {
            HStack {
                HStack(spacing: 0) {
                    if showsBack {
                        Button(action: onBack) {
                            Image(systemName: "chevron.left")
                                .font(.system(size: 20, weight: .semibold))
                                .foregroundColor(.black)
                                .padding(.leading, 4)
                                .frame(width: 44, height: 30, alignment: .leading)
                        }
                        .buttonStyle(.plain)
                    }

                    NavigationLink(destination: Profile()) {
                        ProfileCircleAvatar(urlString: profilePhotoURL, size: 30)
                    }
                    .buttonStyle(.plain)
                    .padding(.leading, showsBack ? 0 : 4)
                }

                Spacer()

                if isViewNotesScreen {
                    Menu {
                        ForEach(ViewNotesSortOption.allCases, id: \.self) { option in
                            Button {
                                viewNotesSort = option
                            } label: {
                                HStack {
                                    Text(option.menuLabel)
                                    if viewNotesSort == option {
                                        Image(systemName: "checkmark")
                                    }
                                }
                            }
                        }
                    } label: {
                        Image(systemName: "arrow.up.arrow.down")
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundColor(.black)
                            .frame(width: 44, height: 30, alignment: .center)
                    }
                    .buttonStyle(.plain)
                } else if selectedTab == .add {
                    Button(action: onAddComposerDone) {
                        Text("Done")
                            .font(.system(size: 15, weight: .semibold))
                            .padding(.horizontal, 14)
                            .padding(.vertical, 6)
                            .background(
                                Capsule()
                                    .fill(addComposerDoneEnabled ? Color.black : Color.clear)
                            )
                            .foregroundColor(addComposerDoneEnabled ? Color.white : Color.gray.opacity(0.38))
                    }
                    .buttonStyle(.plain)
                    .disabled(!addComposerDoneEnabled)
                    .accessibilityHint(addComposerDoneEnabled ? "Save note" : "Enter note text to finish")
                }
            }

            HStack(spacing: showDraftsTab ? 12 : 16) {
                Button(action: {
                    if isViewNotesScreen {
                        onSwitchToAdd()
                    } else {
                        selectedTab = .add
                    }
                }) {
                    Text("Add")
                        .font(isAddSelected ? .headline.bold() : .headline)
                        .foregroundColor(isAddSelected ? .black : .gray)
                        .underline(isAddSelected, color: .black)
                }
                .buttonStyle(.plain)

                Button(action: {
                    guard !isViewNotesScreen else { return }
                    notesAddedCount = 0
                    onSwitchToView()
                }) {
                    HStack(spacing: 4) {
                        Text("View")
                            .font(isViewSelected ? .headline.bold() : .headline)
                            .foregroundColor(isViewSelected ? .black : .gray)
                            .underline(isViewSelected, color: .black)
                        if notesAddedCount > 0 {
                            Text("\(notesAddedCount)")
                                .font(.caption)
                                .foregroundColor(.white)
                                .padding(5)
                                .background(Circle().fill(Color.black))
                        }
                    }
                }
                .buttonStyle(.plain)

                if showDraftsTab {
                    Button(action: {
                        if isViewNotesScreen {
                            onSwitchToDrafts()
                        } else {
                            NotificationCenter.default.post(name: .persistAddComposerDraftIfNeeded, object: nil)
                            selectedTab = .drafts
                        }
                    }) {
                        Text("Drafts")
                            .font(isDraftsSelected ? .headline.bold() : .headline)
                            .foregroundColor(isDraftsSelected ? .black : .gray)
                            .underline(isDraftsSelected, color: .black)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(.horizontal)
        .padding(.top, 20)
        .padding(.bottom, 10)
        .animation(.easeInOut, value: selectedTab)
        .animation(.easeInOut, value: isViewNotesScreen)
    }
}
