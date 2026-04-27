//
//  DraftsTabView.swift
//  NoteTestUI
//

import SwiftUI
import UIKit

struct DraftsTabView: View {
    @EnvironmentObject private var draftStore: NoteDraftStore
    @Binding var selectedTab: Tab
    @Binding var openDraftRequestId: UUID?
    var onSwitchToViewNotes: () -> Void = {}

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 15) {
                Text("| Drafts")
                    .font(.headline)
                    .padding([.leading, .top])

                if draftStore.drafts.isEmpty {
                    Text("No drafts. Unsaved notes from Add are saved here when you leave the app.")
                        .font(.subheadline)
                        .foregroundColor(.gray)
                        .padding(.horizontal)
                } else {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 10) {
                            ForEach(draftStore.drafts) { draft in
                                DraftStoryCard(
                                    draft: draft,
                                    onOpen: {
                                        openDraftRequestId = draft.id
                                        selectedTab = .add
                                    },
                                    onDelete: {
                                        draftStore.remove(id: draft.id)
                                    }
                                )
                            }
                        }
                        .padding(.top, 4)
                        .padding(.bottom, 4)
                        .padding([.leading, .top, .bottom])
                    }
                }
            }
            .padding(.bottom, 8)
        }
        .gesture(
            DragGesture().onEnded { value in
                if value.translation.width > 100 {
                    selectedTab = .add
                } else                 if value.translation.width < -100 {
                    onSwitchToViewNotes()
                }
            }
        )
    }
}

struct DraftStoryCard: View {
    let draft: NoteDraft
    var onOpen: () -> Void
    var onDelete: () -> Void

    private var previewTitle: String {
        let t = draft.textEntry.trimmingCharacters(in: .whitespacesAndNewlines)
        if !t.isEmpty { return t }
        if !(draft.manualLinks.isEmpty && draft.detectedLinks.isEmpty) { return "Link" }
        return "Draft"
    }

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Button(action: onOpen) {
                VStack(spacing: 10) {
                    imageBlock

                    Text(previewTitle)
                        .font(Font.custom("Urbanist", size: 14).weight(.bold))
                        .lineLimit(2)
                        .foregroundColor(.black)
                        .padding(.horizontal)
                        .multilineTextAlignment(.leading)
                        .frame(width: 134, height: 40, alignment: .leading)

                    HStack {
                        Text("Draft")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundColor(.gray)
                            .padding(.leading, 8)
                        Spacer()
                    }
                    .padding(.bottom, 5)
                    .frame(width: 134)
                }
            }
            .buttonStyle(.plain)

            Button(action: onDelete) {
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundColor(.black.opacity(0.8))
                    .background(
                        Circle()
                            .fill(Color.white.opacity(0.9))
                    )
                    .shadow(color: .black.opacity(0.25), radius: 1, x: 0, y: 1)
                    .padding(6)
            }
            .buttonStyle(.plain)
        }
        .background(Color.white)
        .cornerRadius(15)
        .shadow(color: Color(red: 0, green: 0, blue: 0, opacity: 0.15), radius: 4, x: 2, y: 2)
        .frame(width: 134, height: StoryCard.carouselLayoutHeight)
        .contentShape(Rectangle())
    }

    private var draftContactNames: [String] {
        NoteDraft.normalizedContactNames(draft.contactNames)
    }

    private var draftCollectionTitles: [String] {
        NoteDraft.normalizedCollectionTitles(draft.collectionNames)
    }

    @ViewBuilder
    private var draftMetaBadges: some View {
        if !draftContactNames.isEmpty || !draftCollectionTitles.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                if !draftContactNames.isEmpty {
                    HStack(spacing: -6) {
                        ForEach(Array(draftContactNames.prefix(3)), id: \.self) { name in
                            ContactInitialsBadge(name: name, size: 26)
                        }
                    }
                }
                if !draftCollectionTitles.isEmpty {
                    CollectionIconBadge(size: 26, variant: draftCollectionTitles.count > 1 ? .multipleCards : .singleCard)
                }
            }
            .padding(6)
            .shadow(color: Color.black.opacity(0.12), radius: 2, x: 0, y: 1)
        }
    }

    @ViewBuilder
    private var imageBlock: some View {
        if let b64 = draft.localPhotoDataBase64List.first, let data = Data(base64Encoded: b64), let ui = UIImage(data: data) {
            ZStack(alignment: .topLeading) {
                Image(uiImage: ui)
                    .resizable()
                    .scaledToFill()
                    .frame(width: 135, height: 80)
                    .clipped()
                    .cornerRadius(15)
                draftMetaBadges
            }
        } else if let urlString = draft.remoteImageUrls.first, let url = URL(string: urlString) {
            ZStack(alignment: .topLeading) {
                LocalCachedImage(url: url) { image in
                    image.resizable()
                } placeholder: {
                    Color.gray
                }
                .aspectRatio(contentMode: .fill)
                .frame(width: 135, height: 80)
                .clipped()
                .cornerRadius(15)

                draftMetaBadges
            }
        } else {
            ZStack(alignment: .topLeading) {
                Color.gray.opacity(0.35)
                    .frame(width: 135, height: 80)
                    .cornerRadius(15)

                draftMetaBadges
            }
        }
    }
}
