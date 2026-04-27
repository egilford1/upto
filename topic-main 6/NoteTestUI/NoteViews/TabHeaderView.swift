//
//  TabHeaderView.swift
//  NoteTestUI
//
//  Created by Elliot on 2023-05-28.
//

import SwiftUI

extension Notification.Name {
    /// Fired when the save-to-View tab flight tucks the card in; the Add-screen header’s “View” label bounces.
    static let viewTabHeaderSaveFlightBounce = Notification.Name("viewTabHeaderSaveFlightBounce")
}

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
    @AppStorage(ViewNotesIncludeSharedPreference.appStorageKey) private var includeSharedNotesInView: Bool = true
    @AppStorage(ViewNotesIncludeCollectionsPreference.appStorageKey) private var groupCollectionsInView: Bool = true

    /// Add tab only: enables the header Done control (requires non-empty note text).
    var addComposerDoneEnabled: Bool = false
    var addComposerDoneTitle: String = "Done"
    var onAddComposerDone: () -> Void = {}
    @Environment(\.accessibilityReduceMotion) private var accessibilityReduceMotion

    @State private var viewTabLabelBounceOffset: CGFloat = 0

    private var isAddSelected: Bool {
        !isViewNotesScreen && selectedTab == .add
    }

    private var isViewSelected: Bool {
        isViewNotesScreen
    }

    private var isDraftsSelected: Bool {
        !isViewNotesScreen && selectedTab == .drafts
    }

    private var viewNotesMenuRowIconSize: CGFloat { 14 }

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
                                HStack(spacing: 10) {
                                    Image(systemName: option.menuIconName)
                                        .font(.system(size: viewNotesMenuRowIconSize, weight: .semibold))
                                        .frame(width: 20, alignment: .center)
                                    Text(option.menuLabel)
                                    Spacer(minLength: 8)
                                    if viewNotesSort == option {
                                        Image(systemName: "checkmark")
                                            .font(.system(size: 13, weight: .semibold))
                                    }
                                }
                            }
                        }
                        Divider()
                        Toggle(isOn: $includeSharedNotesInView) {
                            HStack(spacing: 10) {
                                Image(systemName: "link")
                                    .font(.system(size: viewNotesMenuRowIconSize, weight: .semibold))
                                    .frame(width: 20, alignment: .center)
                                Text("Inc. shared")
                            }
                        }
                        .controlSize(.small)
                        .accessibilityLabel("Include shared notes")
                        Toggle(isOn: $groupCollectionsInView) {
                            HStack(spacing: 10) {
                                Text("Inc. collections")
                                Spacer(minLength: 4)
                                CollectionStackCardsGlyph(symbolSize: 12, style: .layeredSurface)
                                    .frame(width: 20, alignment: .center)
                            }
                        }
                        .controlSize(.small)
                        .accessibilityLabel("Include collections")
                    } label: {
                        Image(systemName: "arrow.up.arrow.down")
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundColor(.black)
                            .frame(width: 44, height: 30, alignment: .center)
                    }
                } else if selectedTab == .add {
                    Button(action: onAddComposerDone) {
                        Text(addComposerDoneTitle)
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
                        NotificationCenter.default.post(name: .addComposerEngageRequested, object: nil)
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
                    .background {
                        if !isViewNotesScreen {
                            GeometryReader { g in
                                Color.clear.preference(
                                    key: ViewTabHeaderSegmentFrameKey.self,
                                    value: g.frame(in: .named(AddTabContentCoordinateSpace.name))
                                )
                            }
                        }
                    }
                    .offset(y: viewTabLabelBounceOffset)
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
        .onReceive(NotificationCenter.default.publisher(for: .viewTabHeaderSaveFlightBounce)) { _ in
            guard !isViewNotesScreen else { return }
            runViewTabSaveFlightBounce()
        }
        .animation(.easeInOut, value: selectedTab)
        .animation(.easeInOut, value: isViewNotesScreen)
    }

    private func runViewTabSaveFlightBounce() {
        if accessibilityReduceMotion {
            withAnimation(.easeOut(duration: 0.2)) { viewTabLabelBounceOffset = -3 }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) {
                withAnimation(.easeInOut(duration: 0.15)) { viewTabLabelBounceOffset = 0 }
            }
            return
        }
        viewTabLabelBounceOffset = 0
        withAnimation(.spring(response: 0.26, dampingFraction: 0.55)) {
            viewTabLabelBounceOffset = -5
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
            withAnimation(.spring(response: 0.22, dampingFraction: 0.65)) {
                viewTabLabelBounceOffset = 3
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.28) {
            withAnimation(.spring(response: 0.45, dampingFraction: 0.86)) {
                viewTabLabelBounceOffset = 0
            }
        }
    }
}
