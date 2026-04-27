//
//  ImageSearchSheet.swift
//  Upto
//
//  Created by Elliot Gilford on 19/02/2025.
//

import Foundation
import PhotosUI
import SwiftUI
import UIKit

enum ImageSearchSelectionMode {
    /// Tap toggles membership (Add composer — pick several, then Add / Done).
    case toggleMulti
    /// Tap replaces the whole selection with that one URL (e.g. note detail).
    case replaceSingle
}

struct ImageSearchSheet: View {
    let textEntry: String
    /// Keyboard accessory + bottom link label: `"Back"` when opened from the wand (or editor); `"Skip"` when nudged from Done without a note/image.
    let dismissWithoutImageTitle: String
    @StateObject private var viewModel = ImageSearchViewModel()
    @Binding var selectedImageUrls: [String]
    @Binding var showSheet: Bool
    var selectionMode: ImageSearchSelectionMode = .toggleMulti
    /// Max distinct image URLs in multi-select mode (Add composer). Ignored for `replaceSingle`.
    var maxMultiSelections: Int = NoteDraft.ComposerLimits.maxPhotos
    /// After a valid Add, run before `onConfirmImageSaveNote` (e.g. merge working URLs into the composer).
    var onCommitSearchSelection: (() -> Void)? = nil
    @State private var searchText: String = ""
    @State private var searchFieldFocused = false
    @State private var showImageSelectionWarning = false
    @State private var showPhotoLibraryPicker = false
    @State private var selectedLibraryPhotoItem: PhotosPickerItem?
    /// Add composer multi-pick: toggles here; parent binding updates only when user taps Done (keyboard or bottom).
    @State private var stagedMultiImageURLs: [String] = []

    /// Fixed height for the omnibox row so typing / autosuggest never shifts the search bar vertically.
    private let imageSearchOmniboxHeight: CGFloat = 44
    /// When title is `Skip` (Done flow), invoked before dismiss so the host can save without a manual image pick.
    let onSkipAutoSave: (() -> Void)?
    /// When title is `Skip` (Done flow), invoked after the user picks an image and taps Add — same save as tapping Done with text + image.
    let onConfirmImageSaveNote: (() -> Void)?
    /// Called when a local photo is picked from the Photos icon.
    let onLocalPhotoPicked: ((Data) -> Void)?

    init(
        textEntry: String,
        selectedImageUrls: Binding<[String]>,
        showSheet: Binding<Bool>,
        dismissWithoutImageTitle: String = "Back",
        selectionMode: ImageSearchSelectionMode = .toggleMulti,
        maxMultiSelections: Int = NoteDraft.ComposerLimits.maxPhotos,
        onCommitSearchSelection: (() -> Void)? = nil,
        onSkipAutoSave: (() -> Void)? = nil,
        onConfirmImageSaveNote: (() -> Void)? = nil,
        onLocalPhotoPicked: ((Data) -> Void)? = nil
    ) {
        self.textEntry = textEntry
        self.dismissWithoutImageTitle = dismissWithoutImageTitle
        self.selectionMode = selectionMode
        self.maxMultiSelections = max(0, maxMultiSelections)
        self.onCommitSearchSelection = onCommitSearchSelection
        self.onSkipAutoSave = onSkipAutoSave
        self.onConfirmImageSaveNote = onConfirmImageSaveNote
        self.onLocalPhotoPicked = onLocalPhotoPicked
        self._selectedImageUrls = selectedImageUrls
        self._showSheet = showSheet
        let initialQuery = Self.collapsedSearchInput(textEntry).trimmingCharacters(in: .whitespacesAndNewlines)
        self._searchText = State(initialValue: initialQuery)
    }

    /// Legacy single-URL binding (note detail): tap replaces selection with one URL.
    init(
        textEntry: String,
        selectedImageUrl: Binding<String?>,
        showSheet: Binding<Bool>,
        dismissWithoutImageTitle: String = "Back",
        onSkipAutoSave: (() -> Void)? = nil,
        onConfirmImageSaveNote: (() -> Void)? = nil,
        onLocalPhotoPicked: ((Data) -> Void)? = nil
    ) {
        self.textEntry = textEntry
        self.dismissWithoutImageTitle = dismissWithoutImageTitle
        self.selectionMode = .replaceSingle
        self.maxMultiSelections = 1
        self.onCommitSearchSelection = nil
        self.onSkipAutoSave = onSkipAutoSave
        self.onConfirmImageSaveNote = onConfirmImageSaveNote
        self.onLocalPhotoPicked = onLocalPhotoPicked
        self._selectedImageUrls = Binding(
            get: {
                if let s = selectedImageUrl.wrappedValue?.trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty {
                    return [s]
                }
                return []
            },
            set: { urls in
                selectedImageUrl.wrappedValue = urls.first
            }
        )
        self._showSheet = showSheet
        let initialQuery = Self.collapsedSearchInput(textEntry).trimmingCharacters(in: .whitespacesAndNewlines)
        self._searchText = State(initialValue: initialQuery)
    }

    var body: some View {
        ZStack(alignment: .top) {
            Color(.systemBackground)
                .ignoresSafeArea()

            VStack(spacing: 0) {
                searchChromeHeader
                    .layoutPriority(2)
                    .zIndex(2)

                // Keep autocomplete out of the vertical flex chain: inserting rows here was shrinking
                // the ScrollView when suggestions arrived, which relayouted the sheet (often reads as
                // the omnibox “jumping”) and pushed the grid down. Overlay instead so geometry stays stable.
                ZStack(alignment: .top) {
                    imageResultsScroll
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)

                    if searchFieldFocused, !viewModel.autocompleteSuggestions.isEmpty {
                        imageSearchAutocompleteList
                            .zIndex(1)
                            .transaction { $0.animation = nil }
                    }
                }
                .layoutPriority(0)
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                if !searchFieldFocused {
                    keyboardDismissedBottomActions
                }
            }
            .padding(.top, 10)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
        .alert(isPresented: $showImageSelectionWarning) {
            Alert(
                title: Text("Select an Image"),
                message: Text("Please select an image before proceeding."),
                dismissButton: .default(Text("OK"))
            )
        }
        .onAppear {
            if selectionMode == .toggleMulti {
                stagedMultiImageURLs = []
            }
            let q = queryForSearchRequest
            if !q.isEmpty {
                viewModel.fetchImageData(query: q)
            }
            DispatchQueue.main.async {
                searchFieldFocused = true
            }
        }
        .onDisappear {
            viewModel.clearAutocompleteSuggestions()
        }
        .onChange(of: searchText) { newValue in
            viewModel.requestAutocompleteSuggestions(for: Self.collapsedSearchInput(newValue))
        }
        .onChange(of: searchFieldFocused) { isFocused in
            if !isFocused {
                viewModel.clearAutocompleteSuggestions()
            }
        }
        .onChange(of: selectedLibraryPhotoItem) { newItem in
            Task {
                guard let newItem else { return }
                guard let data = try? await newItem.loadTransferable(type: Data.self) else { return }
                await MainActor.run {
                    onLocalPhotoPicked?(data)
                    showSheet = false
                }
            }
        }
        .photosPicker(isPresented: $showPhotoLibraryPicker, selection: $selectedLibraryPhotoItem, matching: .images)
    }

    private var searchChromeHeader: some View {
        let hasText = !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        return HStack(alignment: .center, spacing: 8) {
            ChromeOmniboxSearchField(
                text: $searchText,
                isFocused: $searchFieldFocused,
                placeholder: "Search for images",
                onSubmit: submitImageSearch,
                isImageSearchLoading: viewModel.isImageSearchLoading,
                hasSelectedImage: hasSelectedImageForToolbar,
                commitButtonTitle: imageSearchCommitButtonTitle,
                dismissWithoutImageTitle: dismissWithoutImageTitle,
                onAdd: confirmAddImageTapped,
                onDismissWithoutConfirming: skipImageSearch,
                onOpenPhotos: {
                    searchFieldFocused = false
                    showPhotoLibraryPicker = true
                }
            )
            .frame(height: imageSearchOmniboxHeight)
            .frame(maxWidth: .infinity, alignment: .leading)

            HStack(alignment: .center, spacing: 6) {
                // Reserve width so the omnibox doesn’t reflow when the clear control appears on first character.
                Color.clear
                    .frame(width: 28, height: 28)
                    .overlay {
                        if hasText {
                            Button(action: clearSearchText) {
                                Image(systemName: "xmark.circle.fill")
                                    .font(.system(size: 17))
                                    .symbolRenderingMode(.hierarchical)
                                    .foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Clear search")
                        }
                    }

                Button(action: submitImageSearch) {
                    ZStack {
                        Circle()
                            .fill(Color.black)
                        Image(systemName: "arrow.up")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.white)
                    }
                    .frame(width: 28, height: 28)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Run image search")
            }
        }
        .padding(.leading, 12)
        .padding(.trailing, 10)
        .padding(.vertical, 8)
        .background(Color(.systemGray6))
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .padding(.horizontal, 16)
        .padding(.top, 8)
    }

    /// Full-width rows under the omnibox (Spotify-style); grouped background matches sheet chrome.
    private var imageSearchAutocompleteList: some View {
        let suggestions = viewModel.autocompleteSuggestions
        return VStack(spacing: 0) {
            ForEach(suggestions.indices, id: \.self) { index in
                let suggestion = suggestions[index]
                VStack(spacing: 0) {
                    Button {
                        applySuggestionAndSearch(suggestion)
                    } label: {
                        HStack(alignment: .center, spacing: 10) {
                            Image(systemName: "magnifyingglass")
                                .font(.system(size: 15, weight: .medium))
                                .foregroundStyle(.tertiary)
                                .frame(width: 22, alignment: .center)

                            suggestionLabel(suggestion: suggestion)
                                .font(.subheadline)
                                .foregroundStyle(.primary)
                                .multilineTextAlignment(.leading)
                                .lineLimit(2)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .padding(.vertical, 12)
                        .padding(.horizontal, 14)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)

                    if index < suggestions.count - 1 {
                        Divider()
                            .padding(.leading, 14 + 22 + 10)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .padding(.horizontal, 16)
        .padding(.top, 4)
        .transaction { $0.animation = nil }
    }

    private var imageResultsScroll: some View {
        ZStack {
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 100))], spacing: 10) {
                    ForEach(viewModel.imageResults, id: \.self) { imageUrl in
                        LocalCachedImage(url: URL(string: imageUrl)) { image in
                            image.resizable()
                                .scaledToFill()
                                .frame(width: 100, height: 100)
                                .clipShape(RoundedRectangle(cornerRadius: 10))
                                .overlay(
                                    Group {
                                        if isImageResultSelected(imageUrl) {
                                            Image(systemName: "checkmark.circle.fill")
                                                .font(.system(size: 22))
                                                .foregroundColor(.white)
                                                .shadow(color: .black.opacity(0.35), radius: 2, x: 0, y: 1)
                                                .padding(6)
                                        }
                                    },
                                    alignment: .topTrailing
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 10)
                                        .stroke(isImageResultSelected(imageUrl) ? Color.black : Color.clear, lineWidth: 3)
                                )
                                .onTapGesture {
                                    applyImageResultTap(imageUrl)
                                }
                        } placeholder: {
                            Color.gray
                                .frame(width: 100, height: 100)
                                .clipShape(RoundedRectangle(cornerRadius: 10))
                        }
                    }
                }
                .padding()
            }
            .disabled(viewModel.isImageSearchLoading)
            .opacity(viewModel.isImageSearchLoading ? 0.35 : 1)

            if !viewModel.isImageSearchLoading, viewModel.imageResults.isEmpty, queryForSearchRequest.isEmpty {
                Text("Search for an image to add to your note.")
                    .font(.title3)
                    .foregroundStyle(.black)
                    .multilineTextAlignment(.center)
                    .lineLimit(nil)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 32)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color(.systemBackground))
                    .allowsHitTesting(false)
            }

            if viewModel.isImageSearchLoading {
                VStack(spacing: 18) {
                    LoadingView()
                    Text("Searching for images...")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color(.systemBackground).opacity(0.94))
            }
        }
        .frame(maxWidth: .infinity)
        .frame(minHeight: 260)
    }

    private var imageSearchCommitButtonTitle: String {
        selectionMode == .toggleMulti ? "Done" : "Add"
    }

    private var hasSelectedImageForToolbar: Bool {
        switch selectionMode {
        case .toggleMulti:
            return stagedMultiImageURLs.contains { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        case .replaceSingle:
            return selectedImageUrls.contains { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        }
    }

    private func applyImageResultTap(_ imageUrl: String) {
        let trimmed = imageUrl.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        switch selectionMode {
        case .toggleMulti:
            let key = NoteEntry.normalizedPhotoURLKey(trimmed)
            if let idx = stagedMultiImageURLs.firstIndex(where: { NoteEntry.normalizedPhotoURLKey($0) == key }) {
                stagedMultiImageURLs.remove(at: idx)
            } else {
                let current = NoteDraft.normalizedPhotoURLs(stagedMultiImageURLs).count
                guard current < maxMultiSelections else { return }
                stagedMultiImageURLs.append(trimmed)
            }
        case .replaceSingle:
            selectedImageUrls = [trimmed]
        }
    }

    private func isImageResultSelected(_ imageUrl: String) -> Bool {
        let key = NoteEntry.normalizedPhotoURLKey(imageUrl)
        switch selectionMode {
        case .toggleMulti:
            return stagedMultiImageURLs.contains { NoteEntry.normalizedPhotoURLKey($0) == key }
        case .replaceSingle:
            return selectedImageUrls.contains { NoteEntry.normalizedPhotoURLKey($0) == key }
        }
    }

    /// Shown when the keyboard is dismissed; keyboard accessory still has Add + Back/Skip while typing.
    private var keyboardDismissedBottomActions: some View {
        VStack(spacing: 12) {
            if !viewModel.isImageSearchLoading, hasSelectedImageForToolbar {
                addCapsuleButton
            }
            Button(action: skipImageSearch) {
                Text(dismissWithoutImageTitle)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .underline()
            }
            .buttonStyle(.plain)
            .accessibilityLabel(
                dismissWithoutImageTitle == "Skip"
                    ? "Skip adding an image"
                    : "Go back without adding an image"
            )
        }
        .padding(.top, 8)
        .padding(.bottom, 20)
    }

    private var addCapsuleButton: some View {
        let hasSelection = hasSelectedImageForToolbar
        return Button(action: confirmAddImageTapped) {
            Text(imageSearchCommitButtonTitle)
                .font(.system(size: 16, weight: .semibold))
                .frame(maxWidth: UIScreen.main.bounds.width * 0.4)
                .padding(.vertical, 11)
                .padding(.horizontal, 28)
                .background(
                    Group {
                        if hasSelection {
                            Color.black
                        } else {
                            Color(.systemGray5)
                        }
                    }
                )
                .foregroundStyle(hasSelection ? Color.white : Color(.secondaryLabel))
                .clipShape(Capsule())
                .overlay {
                    if !hasSelection {
                        Capsule()
                            .strokeBorder(Color(.separator).opacity(0.4), lineWidth: 0.5)
                    }
                }
        }
        .buttonStyle(.plain)
        .animation(.easeInOut(duration: 0.2), value: hasSelection)
    }

    private func skipImageSearch() {
        if dismissWithoutImageTitle == "Skip" {
            onSkipAutoSave?()
        }
        stagedMultiImageURLs = []
        selectedImageUrls = []
        showSheet = false
    }

    private func confirmAddImageTapped() {
        if !hasSelectedImageForToolbar {
            showImageSelectionWarning = true
        } else {
            if selectionMode == .toggleMulti {
                let merged = NoteDraft.normalizedPhotoURLs(stagedMultiImageURLs)
                selectedImageUrls = Array(merged.prefix(maxMultiSelections))
            }
            onCommitSearchSelection?()
            onConfirmImageSaveNote?()
            stagedMultiImageURLs = []
            showSheet = false
        }
    }

    private func suggestionLabel(suggestion: String) -> Text {
        let q = queryForSearchRequest.lowercased()
        guard !q.isEmpty else {
            return Text(suggestion)
        }
        let n = Self.matchingPrefixLength(suggestion: suggestion, query: q)
        guard n > 0,
              let splitIdx = suggestion.index(suggestion.startIndex, offsetBy: n, limitedBy: suggestion.endIndex) else {
            return Text(suggestion)
        }
        let head = String(suggestion[..<splitIdx])
        let tail = String(suggestion[splitIdx...])
        return Text(head).fontWeight(.semibold) + Text(tail)
    }

    private static func matchingPrefixLength(suggestion: String, query: String) -> Int {
        let s = Array(suggestion.lowercased())
        let qu = Array(query.lowercased())
        var n = 0
        while n < s.count && n < qu.count && s[n] == qu[n] {
            n += 1
        }
        return n
    }

    private func clearSearchText() {
        searchText = ""
        viewModel.clearAutocompleteSuggestions()
    }

    private func applySuggestionAndSearch(_ suggestion: String) {
        searchText = suggestion
        viewModel.clearAutocompleteSuggestions()
        searchFieldFocused = false
        viewModel.fetchImageData(query: suggestion)
    }

    /// Single-line query for APIs (newlines → spaces).
    private static func collapsedSearchInput(_ raw: String) -> String {
        raw
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .replacingOccurrences(of: "\n", with: " ")
    }

    private var queryForSearchRequest: String {
        Self.collapsedSearchInput(searchText).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func submitImageSearch() {
        viewModel.clearAutocompleteSuggestions()
        searchFieldFocused = false
        viewModel.fetchImageData(query: queryForSearchRequest)
    }
}

// MARK: - Single-line omnibox (fixed height); Return runs search. Keyboard toolbar: Add / Back or Skip.

private struct ChromeOmniboxSearchField: UIViewRepresentable {
    @Binding var text: String
    @Binding var isFocused: Bool
    var placeholder: String
    var onSubmit: () -> Void
    var isImageSearchLoading: Bool
    var hasSelectedImage: Bool
    /// Toolbar confirmation title (e.g. **Done** for multi-select, **Add** for single).
    var commitButtonTitle: String = "Add"
    var dismissWithoutImageTitle: String
    var onAdd: () -> Void
    var onDismissWithoutConfirming: () -> Void
    var onOpenPhotos: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeUIView(context: Context) -> UITextView {
        let tv = UITextView()
        tv.delegate = context.coordinator
        tv.font = UIFont.preferredFont(forTextStyle: .subheadline)
        tv.textColor = .label
        tv.backgroundColor = .clear
        tv.textContainer.lineFragmentPadding = 0
        tv.textContainerInset = UIEdgeInsets(top: 10, left: 4, bottom: 10, right: 2)
        tv.textContainer.maximumNumberOfLines = 1
        tv.textContainer.lineBreakMode = .byTruncatingTail
        tv.textContainer.widthTracksTextView = true
        tv.isScrollEnabled = false
        tv.returnKeyType = .search
        tv.autocorrectionType = .yes
        tv.autocapitalizationType = .sentences
        tv.keyboardDismissMode = .none
        tv.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        tv.setContentHuggingPriority(.defaultLow, for: .vertical)
        tv.text = text

        let ph = UILabel()
        ph.text = placeholder
        ph.textColor = .secondaryLabel
        ph.font = tv.font
        ph.numberOfLines = 1
        ph.translatesAutoresizingMaskIntoConstraints = false
        tv.addSubview(ph)
        NSLayoutConstraint.activate([
            ph.centerYAnchor.constraint(equalTo: tv.centerYAnchor),
            ph.leadingAnchor.constraint(equalTo: tv.leadingAnchor, constant: 4)
        ])
        context.coordinator.placeholderLabel = ph
        ph.isHidden = !text.isEmpty

        tv.inputAccessoryView = context.coordinator.buildKeyboardToolbar()
        context.coordinator.lastToolbarState = (isImageSearchLoading, hasSelectedImage, dismissWithoutImageTitle, commitButtonTitle)

        return tv
    }

    func updateUIView(_ uiView: UITextView, context: Context) {
        context.coordinator.parent = self
        if uiView.text != text {
            uiView.text = text
        }
        context.coordinator.placeholderLabel?.isHidden = !text.isEmpty

        let newToolbarState = (isImageSearchLoading, hasSelectedImage, dismissWithoutImageTitle, commitButtonTitle)
        if context.coordinator.lastToolbarState.map({ $0 != newToolbarState }) ?? true {
            context.coordinator.lastToolbarState = newToolbarState
            uiView.inputAccessoryView = context.coordinator.buildKeyboardToolbar()
            uiView.reloadInputViews()
        }

        if context.coordinator.appliedSwiftUIFocus != isFocused {
            context.coordinator.appliedSwiftUIFocus = isFocused
            if !isFocused, uiView.isFirstResponder {
                uiView.resignFirstResponder()
            } else if isFocused, !uiView.isFirstResponder {
                DispatchQueue.main.async {
                    uiView.becomeFirstResponder()
                }
            }
        }
    }

    final class Coordinator: NSObject, UITextViewDelegate {
        var parent: ChromeOmniboxSearchField
        weak var placeholderLabel: UILabel?
        var appliedSwiftUIFocus = false
        /// (isLoading, hasSelectedImage, dismissTitle, commitTitle) — rebuild accessory when any changes.
        var lastToolbarState: (Bool, Bool, String, String)?

        init(parent: ChromeOmniboxSearchField) {
            self.parent = parent
        }

        /// Same pattern as `BulletTextView` — `UIToolbar` above the keyboard.
        func buildKeyboardToolbar() -> UIToolbar {
            let toolbar = UIToolbar()
            toolbar.sizeToFit()
            let spacer = UIBarButtonItem(barButtonSystemItem: .flexibleSpace, target: nil, action: nil)

            let dismissTitle = parent.dismissWithoutImageTitle
            let photo = UIBarButtonItem(
                image: UIImage(systemName: "photo"),
                style: .plain,
                target: self,
                action: #selector(openPhotosTapped)
            )
            photo.tintColor = .label
            if parent.isImageSearchLoading {
                let dismiss = UIBarButtonItem(title: dismissTitle, style: .done, target: self, action: #selector(dismissWithoutConfirmingTapped))
                toolbar.items = [photo, spacer, dismiss]
            } else if parent.hasSelectedImage {
                let dismiss = UIBarButtonItem(title: dismissTitle, style: .plain, target: self, action: #selector(dismissWithoutConfirmingTapped))
                let add = UIBarButtonItem(title: parent.commitButtonTitle, style: .done, target: self, action: #selector(addTapped))
                toolbar.items = [photo, spacer, dismiss, add]
            } else {
                let dismiss = UIBarButtonItem(title: dismissTitle, style: .done, target: self, action: #selector(dismissWithoutConfirmingTapped))
                toolbar.items = [photo, spacer, dismiss]
            }
            return toolbar
        }

        @objc private func openPhotosTapped() {
            parent.onOpenPhotos()
        }

        @objc private func dismissWithoutConfirmingTapped() {
            parent.onDismissWithoutConfirming()
        }

        @objc private func addTapped() {
            parent.onAdd()
        }

        func textViewDidChange(_ textView: UITextView) {
            let normalized = Self.stripNewlines(textView.text ?? "")
            if textView.text != normalized {
                textView.text = normalized
                textView.selectedRange = NSRange(location: (normalized as NSString).length, length: 0)
            }
            parent.text = normalized
            placeholderLabel?.isHidden = !normalized.isEmpty
        }

        func textView(_ textView: UITextView, shouldChangeTextIn range: NSRange, replacementText text: String) -> Bool {
            if text == "\n" || text == "\r\n" || text == "\r" {
                parent.onSubmit()
                return false
            }
            if text.rangeOfCharacter(from: .newlines) != nil {
                let cleaned = Self.stripNewlines(text)
                let nsText = (textView.text ?? "") as NSString
                let newString = nsText.replacingCharacters(in: range, with: cleaned)
                textView.text = newString
                parent.text = newString
                let caret = (newString as NSString).length
                textView.selectedRange = NSRange(location: caret, length: 0)
                placeholderLabel?.isHidden = newString.isEmpty
                return false
            }
            return true
        }

        func textViewDidBeginEditing(_ textView: UITextView) {
            parent.isFocused = true
        }

        func textViewDidEndEditing(_ textView: UITextView) {
            parent.isFocused = false
        }

        private static func stripNewlines(_ s: String) -> String {
            s.replacingOccurrences(of: "\r\n", with: " ")
                .replacingOccurrences(of: "\r", with: " ")
                .replacingOccurrences(of: "\n", with: " ")
        }
    }
}
