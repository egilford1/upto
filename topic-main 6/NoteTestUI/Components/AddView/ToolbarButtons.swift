import SwiftUI
import PhotosUI

struct ToolbarButtons: View {
    @FocusState var isTextEditorFocused: Bool
    @Binding var showPhotoPicker: Bool
    @Binding var selectedPhotoItem: PhotosPickerItem?
    @Binding var showFirstTimeInfo: Bool
    @Binding var firstTimeClicked: Bool
    @Binding var textEntry: String
    @Binding var showImageCarousel: Bool
    var viewModel: ImageSearchViewModel
    @Binding var inputWarningMessage: String
    @Binding var showInputWarningSheet: Bool
    @Binding var photoData: Data?
    @Binding var selectedImageUrl: String?
    var addDataToFirestore: () -> Void

    var body: some View {
        HStack {
            Button(action: {
                isTextEditorFocused = false
                showPhotoPicker = true
            }) {
                Image(systemName: "photo")
                    .font(.system(size: 20))
                    .foregroundColor(.black)
                    .font(.title)
            }
            .sheet(isPresented: $showPhotoPicker, onDismiss: {
                isTextEditorFocused = true
            }) {
                PhotosPicker(selection: $selectedPhotoItem, matching: .images, photoLibrary: .shared()) {
                    Text("Open Photos")
                        .foregroundColor(.white)
                        .padding()
                        .background(Color.black)
                        .cornerRadius(30)
                        .shadow(radius: 5)
                        .padding(3)
                }
            }
            .onChange(of: selectedPhotoItem) { newItem in
                Task {
                    guard let newItem = newItem else { return }
                    photoData = try? await newItem.loadTransferable(type: Data.self)
                    isTextEditorFocused = true
                    showPhotoPicker = false
                }
            }
            fetchImageButton
            onboardingInfoButton
            Spacer()
            doneButton
        }
    }
    
    private var fetchImageButton: some View {
        Button(action: {
            if firstTimeClicked && !textEntry.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                isTextEditorFocused = false
                showFirstTimeInfo = true
                firstTimeClicked = false
            } else {
                if firstTimeClicked {
                    firstTimeClicked = false
                }
                let q = textEntry.trimmingCharacters(in: .whitespacesAndNewlines)
                if !q.isEmpty {
                    viewModel.fetchImageData(query: textEntry)
                }
                showImageCarousel = true
            }
        }) {
            Image(systemName: "wand.and.stars")
                .font(.system(size: 20))
                .foregroundColor(.black)
        }
        .sheet(isPresented: $showFirstTimeInfo, onDismiss: { isTextEditorFocused = true }) {
            OnboardingInfoSheet(showFirstTimeInfo: $showFirstTimeInfo)
        }
    }
    
    private var onboardingInfoButton: some View {
        Button(action: {
            // Show onboarding information
        }) {
            Image(systemName: "info.circle")
                .font(.system(size: 20))
                .foregroundColor(.gray)
        }
    }
    
    private var doneButton: some View {
        Button(action: {
            if textEntry.isEmpty || (photoData == nil && selectedImageUrl == nil) {
                inputWarningMessage = textEntry.isEmpty ? "Please add some text to your note." : "Please select an image for your note."
                showInputWarningSheet = true
            } else {
                addDataToFirestore()
            }
        }) {
            Text("Done")
                .padding(.vertical, 8)
                .padding(.horizontal, 12)
                .foregroundColor(.black)
                .background(Color.yellow)
                .clipShape(RoundedRectangle(cornerRadius: 14))
        }
        .sheet(isPresented: $showInputWarningSheet) {
            InputWarningSheet(message: inputWarningMessage, isPresented: $showInputWarningSheet)
        }
    }
}

