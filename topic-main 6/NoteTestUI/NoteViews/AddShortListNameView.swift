//
//  AddShortListNameView.swift
//  Upto
//
//  Created by Macbook 5 on 10/5/24.
//

import SwiftUI

struct AddShortListNameView: View {

    enum Mode {
        case newCollectionAndPickExisting(existingNames: [String], onSelectExisting: (String) -> Void)
        case rename(initial: String)
    }

    let mode: Mode
    var onTapSave: (String) -> Void

    @State private var text: String = ""
    @State private var showError = false

    init(mode: Mode, onTapSave: @escaping (String) -> Void) {
        self.mode = mode
        self.onTapSave = onTapSave
        if case .rename(let initial) = mode {
            _text = State(initialValue: initial)
        }
    }

    /// View-tab sheet: create a new collection name or pick an existing one.
    init(
        existingCollectionNames: [String],
        onSelectExisting: @escaping (String) -> Void,
        onTapSave: @escaping (String) -> Void
    ) {
        self.init(mode: .newCollectionAndPickExisting(existingNames: existingCollectionNames, onSelectExisting: onSelectExisting), onTapSave: onTapSave)
    }

    /// Rename flow from note detail (shortlist tab).
    init(text initial: String, onTapSave: @escaping (String) -> Void) {
        self.init(mode: .rename(initial: initial), onTapSave: onTapSave)
    }

    private var sortedExistingNames: [String] {
        guard case .newCollectionAndPickExisting(let names, _) = mode else { return [] }
        return names.filter { !$0.isEmpty }.sorted {
            $0.localizedCaseInsensitiveCompare($1) == .orderedAscending
        }
    }

    var body: some View {
        Group {
            switch mode {
            case .rename:
                renameBody
            case .newCollectionAndPickExisting:
                manageCollectionsBody
            }
        }
        .presentationDetents([.medium, .large])
        .sheet(isPresented: $showError) {
            ErrorViewDetent(show: $showError)
        }
    }

    /// Rename flow (e.g. note detail): grey tonal field.
    private var renameNameField: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 24)
                .stroke(Color.gray, lineWidth: 1.0)
                .background(Color.gray.opacity(0.2).clipShape(.capsule))
            TextField("Type name...", text: $text)
                .padding(.horizontal)
        }
        .frame(height: 48)
    }

    /// View tab — new collection: white field.
    private var newCollectionNameField: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .fill(Color.white)
                .overlay(
                    RoundedRectangle(cornerRadius: 24, style: .continuous)
                        .stroke(Color.black.opacity(0.18), lineWidth: 1)
                )
            TextField("Create new collection...", text: $text)
                .padding(.horizontal)
        }
        .frame(height: 48)
    }

    private var saveButton: some View {
        Button {
            if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                showError = true
            } else {
                onTapSave(text.trimmingCharacters(in: .whitespacesAndNewlines))
            }
        } label: {
            ZStack {
                RoundedRectangle(cornerRadius: 24)
                    .foregroundStyle(Color.black)
                Text("Save")
                    .font(.headline)
                    .foregroundStyle(.white)
            }
            .frame(width: 180, height: 48)
        }
    }

    private var renameBody: some View {
        VStack(spacing: 14) {
            Text("Collection Name")
                .font(.title2)
                .fontWeight(.medium)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 8)
            renameNameField
            saveButton
            Spacer(minLength: 0)
        }
        .padding(.horizontal)
    }

    private var manageCollectionsBody: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                Text("Collection Name")
                    .font(.title2)
                    .fontWeight(.semibold)
                    .padding(.top, 4)

                newCollectionNameField
                    .padding(.top, 4)

                saveButton
                    .frame(maxWidth: .infinity)
                    .padding(.top, 4)

                if !sortedExistingNames.isEmpty {
                    Text("Add to existing collection")
                        .font(.headline)
                        .padding(.top, 14)

                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(sortedExistingNames, id: \.self) { collectionName in
                            Button {
                                if case .newCollectionAndPickExisting(_, let onPick) = mode {
                                    onPick(collectionName)
                                }
                            } label: {
                                HStack(spacing: 10) {
                                    CollectionIconBadge(size: 28)
                                    Text(collectionName)
                                        .foregroundColor(.primary)
                                        .multilineTextAlignment(.leading)
                                    Spacer()
                                    Image(systemName: "chevron.right")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(.tertiary)
                                }
                                .padding(.vertical, 12)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)

                            if collectionName != sortedExistingNames.last {
                                Divider()
                                    .padding(.leading, 38)
                            }
                        }
                    }
                    .padding(.top, 4)
                }
            }
            .padding(.horizontal)
            .padding(.bottom, 16)
        }
    }
}

struct ErrorViewDetent: View {

    @Binding var show: Bool


    var body: some View {
        VStack {
            HStack {
                Image(systemName: "xmark.circle.fill")
                    .resizable()
                    .frame(width: 30, height: 30)
                Text("Failed")
                    .font(.title)
                    .fontWeight(.semibold)
            }  .foregroundStyle(.red)
            .padding(.top)

            Text("Please type a name to save your collection")
                .multilineTextAlignment(.center)
                .padding(.top)
            Spacer()
            Button {
                show.toggle()
            } label: {
                Text("Ok")
                    .foregroundStyle(.white)
                    .padding(.vertical, 10)
                    .padding(.horizontal, 60)
                    .background {
                        Rectangle()
                            .fill(.black)
                            .clipShape(.capsule)

                    }
            }
            .padding(.bottom)


        }
        .presentationDetents([.height(200)])
    }
}
