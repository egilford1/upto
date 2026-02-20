import SwiftUI
import Firebase
import FirebaseStorage
import PhotosUI

struct AddView: View {
    let buttons: [String] = ["Story", "To Do", "Idea", "Media", "Games"]
    let timeFrames: [String] = ["One week", "One month", "One year"]
    @State private var fetchedImageUrls: [String] = [] // Add this to store image URLs
    @Binding var selectedTab: Tab
    @Binding var hasCompletedOnboarding: Bool
    @Binding var showOnboarding: Bool
    @StateObject var viewModel = ImageSearchViewModel()
    
    @State private var selectedButton: String = "Story"
    @State private var textEntry: String = ""
    @State private var placeholderText: String = ""

    @State private var selectedTimeFrameIndex: Int = 0
    @State private var showPhotoPicker: Bool = false
    @State private var selectedPhotoItem: PhotosPickerItem?
    @State private var selectedImageUrl: String? // Add this to store selected image URL from search
    @State private var photoData: Data?
    
    @FocusState private var isTextEditorFocused: Bool
    //added1
    @State private var keyboardHeight: CGFloat = 0
    
    @State private var showingImageFetchInfo = false
    @State private var showingCustomAlert = false
    
    @State private var showFirstTimeInfo = false
    @AppStorage("firstTimeClicked") private var firstTimeClicked = true  // Assuming true until the button is clicked
    
//    @State private var showAlert = false
//    @State private var alertMessage = ""
    
    @State private var showInputWarningSheet = false
    @State private var inputWarningMessage = "Add a note with an image before saving."
    
//    @Binding var notesAddedCount: Int
    
    @Binding var notesAddedCount: Int  // <-- Add this binding
    
    @State private var showImageCarousel = false  // This will control the visibility of the image carousel
    
    
    @State private var isLoading = false
    @State private var uploadSuccess = false
    @State private var showError = false
    
    @State private var isRotating = false // State for rotation animation
    
    @State private var showPopAnimation = false
    
    @State private var showImageSearchSheet = false

    @State private var fullPlaceholderText: [String] = [
        "Enter a new conversation topic.   ",
        "Something you’ve recently:    ",
        "Done.       ",
        "Heard.      ",
        "Read.       ",
        "Want to do.      "
    ]
    @State private var currentPart = 0
    @State private var typingInterval = 0.075 // Typing speed
    @State private var typingTimer: Timer?
    

    
var body: some View {
    GeometryReader { geometry in
        ScrollViewReader { scrollView in // Use ScrollViewReader
            ScrollView {
                ZStack {
                    VStack(spacing: 0) {
                        
                        // Overlay TextEditor with a Text view for placeholder
                        ZStack(alignment: .topLeading) {
                            
                            
                            
                            if textEntry.isEmpty {
                                Text(placeholderText)
                                    .frame(minHeight: 194, maxHeight: .infinity, alignment: .topLeading)
                                    .foregroundColor(.gray) // Placeholder text color
                                    .padding(.horizontal, 34)
                                    .padding(.vertical, 20)
                                    .padding(.top, 8) // Align with the top of the text editor
                                    .transition(.opacity)
                                    .onAppear {
                                        startTyping()
                                    }
//                                    .zIndex(1)
                                // Simulated cursor
                                Rectangle()
                                    .fill(Color.black)
//                                    .zIndex(2)
                                    .frame(width: 2, height: 22)
                                    .padding(.horizontal, 30)
                                    .padding(.vertical, 24)
                                    .opacity(isTextEditorFocused ? 1 : 0)
                                    .animation(Animation.linear(duration: 0.5).repeatForever(autoreverses: true), value: isTextEditorFocused)
//                                    .onAppear {
//                                        self.isTextEditorFocused = false // Start with the assumption the user will begin typing
//                                    }
                            }
                            
                        
                            TextEditor(text: $textEntry)
//                                .zIndex(3)
                                .onTapGesture {
                                    print("clicked text editor")
                                    self.textEntry = " "
                                    self.isTextEditorFocused = true
                                    print("textentry")
                                    print(self.textEntry)
                                    print("texteditor is focused")
                                    print(self.isTextEditorFocused)

//                                    if textEntry.isEmpty {
//                                        // Ensures the placeholder disappears when the text editor is tapped
//                                        self.textEntry = " "
//                                        self.isTextEditorFocused = true
//                                    }
                                }
                                .disableAutocorrection(true)
                                .frame(minHeight: 200, maxHeight: .infinity) // Adjust based on your content's needs
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                                .padding()
                                .background(Color.white)
                                .foregroundColor(.black)
                                .border(Color.clear, width: 0)
                                .cornerRadius(8)
                                .opacity(textEntry.isEmpty ? 0.01 : 1) // Adjust the opacity to make the text editor slightly transparent when empty
//
//                                .onChange(of: textEntry) { newValue in
//                                    if newValue == " " { // Check for the first space as an indication of focus without input
//                                        self.textEntry = "" // Reset to empty if the user hasn't started typing
//                                    }
//                                }
                                .focused($isTextEditorFocused)
                            Spacer()
                        }
                        // Display the image or data here
                        //                        Button("Fetch Image") {
                        //                            viewModel.fetchImageData(query: "apple inc")
                        //                        }
                        //
                        if let photoData = photoData, let uiImage = UIImage(data: photoData) {
                            Spacer() // Use a spacer to push all content to the bottom
                                .frame(height:2) // Adjust the frame height to control the space above the image
                            
                            Image(uiImage: uiImage)
                                .resizable()
                                .scaledToFill() // This will fill the frame and may crop the image
                                .frame(width: 100, height: 100) // Set your desired frame dimensions
                                .clipped() // This will clip the overflow of the image
                                .cornerRadius(10) // Apply corner radius if you want rounded corners
                                .padding(2)
                            
                        }
                        
                        
                        // Display Selected Image (If Available)
                        if let imageUrl = selectedImageUrl, let url = URL(string: imageUrl) {
                            ZStack(alignment: .topTrailing) { // Aligns "X" button to top-right
                                AsyncImage(url: url) { phase in
                                    switch phase {
                                    case .empty:
                                        Color.gray
                                            .frame(width: 80, height: 80)
                                            .clipShape(RoundedRectangle(cornerRadius: 10))
                                    case .success(let image):
                                        image.resizable()
                                            .scaledToFill()
                                            .frame(width: 80, height: 80)
                                            .clipShape(RoundedRectangle(cornerRadius: 10))
                                            .overlay(
                                                RoundedRectangle(cornerRadius: 10)
                                                    .stroke(Color.gray.opacity(0.5), lineWidth: 2) // Optional subtle border
                                            )
                                    case .failure:
                                        Image(systemName: "exclamationmark.triangle.fill")
                                            .resizable()
                                            .scaledToFit()
                                            .frame(width: 80, height: 80)
                                            .foregroundColor(.red)
                                    @unknown default:
                                        EmptyView()
                                    }
                                }
                                
                                // "X" Button to Remove Image
                                Button(action: {
                                    selectedImageUrl = nil // Remove the image
                                }) {
                                    Image(systemName: "xmark.circle.fill")
                                        .resizable()
                                        .scaledToFit()
                                        .frame(width: 24, height: 24)
                                        .background(Color.white) // Ensures visibility
                                        .clipShape(Circle())
                                        .foregroundColor(.black)
                                        .shadow(radius: 2)
                                }
                                .offset(x: 10, y: -10) // Position slightly outside top-right
                            }
                            .padding()
                        }
                        
                        
                        
                        
                        
                        
                        // Image Carousel
                        if showImageCarousel {
                            VStack(alignment: .trailing) {
                                Button(action: {
                                    showImageCarousel = false  // Hide the carousel
                                }) {
                                    Image(systemName: "xmark.circle.fill")
                                        .foregroundColor(.gray)
                                        .font(.title)
                                        .padding(.trailing, 20)
                                        .padding(.top, 5)
                                }
                                
                                ScrollView(.horizontal, showsIndicators: false) {
                                    HStack(spacing: 10) {
                                        ForEach(viewModel.imageResults, id: \.self) { imageUrl in
                                            AsyncImage(url: URL(string: imageUrl)) { image in
                                                image.resizable()
                                            } placeholder: {
                                                Color.gray
                                            }
                                            .frame(width: 100, height: 100)
                                            .cornerRadius(10)
                                            .overlay(
                                                // Conditionally show a tick mark if this image is selected
                                                ZStack {
                                                    if selectedImageUrl == imageUrl {
                                                        // Overlay a tick mark icon
                                                        Image(systemName: "checkmark.circle.fill")
                                                            .foregroundColor(.black) // You can adjust the color
                                                            .font(.system(size: 25)) // Adjust the size as needed
                                                            .background(Color.white.opacity(1))
                                                            .clipShape(Circle())
                                                            .padding(5)
                                                    }
                                                },
                                                alignment: .bottomTrailing // Position the tick mark at the bottom-right corner of the image
                                            )
                                            .onTapGesture {
                                                self.selectedImageUrl = imageUrl
                                            }
                                        }
                                    }
                                }
                            }
                            .zIndex(1)  // Ensure it is above other content
                        }
                        
                        
                        
                        
                        VStack (alignment: .leading) {
                            /////////////
                            //                Text("**Pick your category**") // This is your title/label
                            //                    .font(.system(size: 12)) // Optional: Adjust the font as needed
                            //                    .padding(.leading)
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 10) {
                                    ForEach(buttons, id: \.self) { buttonTitle in
                                        Button(action: {
                                            selectedButton = buttonTitle
                                        }) {
                                            Text(buttonTitle)
                                                .font(.system(size: 10))
                                                .foregroundColor(selectedButton == buttonTitle ? .white : .black)
                                                .padding(.vertical, 10) // Reduced padding
                                                .padding(.horizontal, 18)
                                                .background(selectedButton == buttonTitle ? Color.black : Color.white)
                                                .clipShape(Capsule())
                                                .overlay(Capsule().stroke(Color.black, lineWidth: 2))
                                        }
                                        .padding(2)
                                        . padding(.top, 8)
                                    }
                                }
                                .padding(.vertical, 4)
                            }
                            .padding(.horizontal)
                            
                            //best before / expiry date /good for /keep showing for
                            Text("**Interesting for:**") // This is your title/label
                                .font(.system(size: 18)) // Optional: Adjust the font as needed
                                .padding(.leading)
                            Picker("Select Time Frame", selection: $selectedTimeFrameIndex) {
                                ForEach(0..<timeFrames.count, id: \.self) { index in
                                    Text(timeFrames[index])
                                        .font(.system(size: 10)) // Change the size as per your requirement
                                        .tag(index)
                                }
                                .font(.system(size: 10))
                                .background(Color.white) // Background color of the picker
                            }
                            .pickerStyle(SegmentedPickerStyle())
                            .cornerRadius(8)
                            .padding(.horizontal)
                            
                            Color.clear // Invisible view to mark the bottom
                                .frame(height: 0)
                                .id("bottom") // Assign an ID to this view
                            
                        }
                        
                        .gesture(
                            DragGesture().onEnded { value in
                                if value.translation.width < -100 {
                                    selectedTab = .view // Switch to the view tab
                                }
                            }
                        )
                    }
                    .frame(minHeight: geometry.size.height)
                    if isLoading || uploadSuccess || showError {
                        Color.black.opacity(0) // Add a semi-transparent background to highlight the overlay
                            .edgesIgnoringSafeArea(.all)
                        overlayView()
                    }
                }
            }
            .padding(.bottom, -20)
//            .onAppear {
//                DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
//                    self.isTextEditorFocused = false
//                }
//                NotificationCenter.default.addObserver(forName: UIResponder.keyboardWillShowNotification, object: nil, queue: .main) { notification in
//                    if let keyboardSize = (notification.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? NSValue)?.cgRectValue {
//                        withAnimation {
//                            keyboardHeight = keyboardSize.height
//                        }
//                    }
//                }
//                NotificationCenter.default.addObserver(forName: UIResponder.keyboardWillHideNotification, object: nil, queue: .main) { _ in
//                    withAnimation {
//                        keyboardHeight = 0
//                    }
//                }
//            }
            .toolbar {
                ToolbarItemGroup(placement: .keyboard) {
                    HStack {
                        Button(action: {
                            
                            isTextEditorFocused = false // Remove focus from the text editor
                            showPhotoPicker = true
                            
                        }) {
                            Image(systemName: "photo")
                                .font(.system(size: 20))
                                .foregroundColor(.black)
                                .font(.title)
                        }
                        .sheet(isPresented: $showPhotoPicker, onDismiss: {
                            isTextEditorFocused = true // Refocus the text editor when the sheet is dismissed
                            print("texteditortrue1")
                        }) {
                            PhotosPicker(selection: $selectedPhotoItem, matching: .images, photoLibrary: .shared()) {
                                Text("Open Photos")
                                    .foregroundColor(.white) // Text color
                                    .padding() // Adds padding inside the button
                                    .background(Color.black) // Background color of the button
                                    .cornerRadius(30) // Rounded corners for the button
                                    .shadow(radius: 5) // Optional: Adds a shadow effect
                                    .padding(3) // Optional: Additional external padding for shadow effect
                            }
                        }
                        .onChange(of: selectedPhotoItem) { newItem in
                            Task {
                                guard let newItem = newItem else { return }
                                photoData = try? await newItem.loadTransferable(type: Data.self)
                                isTextEditorFocused = true // Refocus the text editor when the sheet is dismissed
                                showPhotoPicker = false  // Add this line to dismiss the sheet
                            }
                        }
            
                        Button(action: {
                            if firstTimeClicked {
                                isTextEditorFocused = false
                                showFirstTimeInfo = true
                                firstTimeClicked = false
                            } else if textEntry.isEmpty {
                                showFirstTimeInfo = true
                            } else {
                                showImageSearchSheet = true  // Open the search sheet
                            }
                        }) {
                            Image(systemName: "wand.and.stars")
                                .font(.system(size: 20))
                                .foregroundColor(.black)
                        }
                        .sheet(isPresented: $showImageSearchSheet) {
                            ImageSearchSheet(
                                textEntry: textEntry,
                                selectedImageUrl: $selectedImageUrl,
                                showSheet: $showImageSearchSheet
                            )
                        }
                        
                        
                        
                        
                        
                        
                        
                        
//                        // Fetch Image Button -- OLD
//                        Button(action: {
//                            print("firstTimeClickedIs")
//                            print(firstTimeClicked)
//                            if firstTimeClicked == true {
//                                isTextEditorFocused = false // Remove focus from the text editor
//                                showFirstTimeInfo = true
//                                firstTimeClicked = false  // Update so it doesn't show again
//                            } else if textEntry.isEmpty == true {
//                                print("no text entered")
//                                isTextEditorFocused = false // Remove focus from the text editor
//                                showFirstTimeInfo = true
//                            } else {
//                                // Regular action if not the first time
//                                scrollView.scrollTo("bottom", anchor: .bottom)
//                                showingImageFetchInfo = true
//                                print("try to search")
//                                print("search term: \(textEntry)")
//                                viewModel.fetchImageData(query: textEntry)
//                                showImageCarousel = true  // Show the carousel
//                                print("texteditortrue2")
//                            }
//                        }) {
//                            Image(systemName: "wand.and.stars")
//                                .font(.system(size: 20))
//                                .foregroundColor(.black)
//                        }
//                        
//                        
//                        .sheet(isPresented: $showFirstTimeInfo, onDismiss: {
//                            isTextEditorFocused = true // Refocus the text editor when the sheet is dismissed
//                        }) {
//                            Spacer()
//                            Text("Click the wand to search images based on your note.")
//                                .font(.system(size: 28))
//                                .padding()
//                            Spacer()
//                            Image("wand") // Replace "yourImageName" with your actual image name in the assets
//                                .resizable()
//                                .scaledToFit()
//                                .frame(height: 400) // Set the frame as needed
//                            Spacer()
//                            Button("Got it!") {
//                                showFirstTimeInfo = false // This dismisses the sheet
//                            }
//                            .padding(.vertical, 20) // Adds vertical padding
//                            .padding(.horizontal, 100) // Adds more horizontal padding to increase width
//                            .foregroundColor(.white)
//                            .background(Color.black)
//                            .clipShape(Capsule())
//                            Spacer()
//                        }

                        
                        
                        
                        // Info Button for re-triggering Onboarding
                        Button(action: {
                            // This will set the state to show the onboarding again
                            print("before onboarding info updates are set to hascompletedonboarding, false and showonboarding true")
                            print("hasCompletedOnboarding")
                            print(self.hasCompletedOnboarding)
                            print("showOnboarding")
                            print(self.showOnboarding)
                            self.showOnboarding.toggle()
                            self.hasCompletedOnboarding = false
                            print("onboarding info pressed")
                            print("hasCompletedOnboarding")
                            print(self.hasCompletedOnboarding)
                            print("showOnboarding")
                            print(self.showOnboarding)
                        }) {
                            Image(systemName: "info.circle")
                                .font(.system(size: 20))
                                .foregroundColor(.gray)
                        }
                        
                        Spacer()
                        
                        Button(action: {
                            if textEntry.isEmpty || (photoData == nil && selectedImageUrl == nil) {
                                inputWarningMessage = textEntry.isEmpty ? "Please add some text to your note." : "Please select an image for your note."
                                showInputWarningSheet = true
                                print("did not pass done conditions")
                            } else {
                                // Proceed with saving the note
                                addDataToFirestore()
                                print("adding note entry")
                            }
                        }) {
                            Text("Done")
                                .padding(.vertical, 8)
                                .padding(.horizontal, 12)
                                .foregroundColor(.black)
                                .background(Color.yellow)
                                .clipShape(RoundedRectangle(cornerRadius: 14)) // Rounded corners
                            
                                .cornerRadius(8)
                        }
                        .sheet(isPresented: $showInputWarningSheet) {
                            InputWarningSheet(message: inputWarningMessage, isPresented: $showInputWarningSheet)
                        }
                    }
                }
            }
            .padding(0)
        }
    }
    }
    struct InputWarningSheet: View {
        let message: String
        @Binding var isPresented: Bool

        var body: some View {
                Text(message)
                    .padding()
                    .font(.system(size:28))
                        .padding()

                    Spacer()
        
            Image("wand") // Replace "yourImageName" with your actual image name in the assets
                .resizable()
                .scaledToFit()
                .frame(height: 400) // Set the frame as needed
//                            Text("Here's how to use this powerful tool to enhance your workflows.")
//                                .padding()
            Spacer()
            
                Button("OK") {
                    isPresented = false
                }
                .padding(.vertical, 20) // Adds vertical padding
                .padding(.horizontal, 100) // Adds more horizontal padding to increase width
                .foregroundColor(.white)
                .background(Color.black)
                .clipShape(Capsule())
         
                Spacer()
        }
    }
    
    
    
    
    
    
    
    
    
    
    
    
    
    func uploadPhoto(_ photoData: Data, completion: @escaping (Result<URL, Error>) -> Void) {
        print("upload started")
        isLoading = true
         showError = false
         uploadSuccess = false

         let timeoutInterval = 15.0  // Set the timeout interval to 5 seconds

         DispatchQueue.main.asyncAfter(deadline: .now() + timeoutInterval) {
             if !uploadSuccess {
//                 isLoading = false
//                 showError = true
             }
         }
        
        
        
        let storageRef = Storage.storage().reference()
        let photoRef = storageRef.child("photos/\(UUID().uuidString).jpg")
        
        photoRef.putData(photoData, metadata: nil) { metadata, error in
            if let error = error {
//                isLoading = false
//                showError = true
                completion(.failure(error))
                return
            }
            
            photoRef.downloadURL { url, error in
                if let error = error {
//                    isLoading = false
//                    showError = true
                    completion(.failure(error))
                } else if let url = url {
                    print("upload success)")
                    uploadSuccess = true
                    isLoading = false
                    completion(.success(url))
                }
            }
        }
    }
            
    struct CustomAlertView: View {
        var title: String
        var message: String
        var onDismiss: () -> Void

        var body: some View {
            VStack(spacing: 20) {
                Text(title)
                    .font(.headline)
                Text(message)
                    .font(.subheadline)
                Button("OK") {
                    onDismiss()
                }
                .padding()
                .background(Color.blue)
                .foregroundColor(.white)
                .clipShape(Capsule())
            }
            .padding()
            .frame(width: 300, height: 200)
            .background(Color.white)
            .cornerRadius(15)
            .shadow(radius: 10)
        }
    }
    
    func addDataToFirestore() {
        guard let user = Auth.auth().currentUser else {
            print("No authenticated user found")
            return
        }

        // Check if an image URL from the search is selected
               if let selectedImageUrl = selectedImageUrl {
                   saveDataToFirestore(photoURL: selectedImageUrl, user: user)
               } else if let photoData = photoData {
            uploadPhoto(photoData) { result in
                switch result {
                case .success(let url):
                    saveDataToFirestore(photoURL: url.absoluteString, user: user)
                    print("Success adding photo")
                    self.isTextEditorFocused = true

                case .failure(let error):
                    print("Error uploading photo: \(error)")
                }
            }
        } else {
            saveDataToFirestore(photoURL: nil, user: user)
        }
        // Clear the image results to hide the carousel
        viewModel.imageResults = []
    }
    
    func extractKeywords(from text: String) -> [String] {
        let words = text.split { !$0.isLetter } // Split by non-letter characters
        let stopwords = ["and", "the", "is", "in", "at", "which"] // Example stopwords
        let filteredWords = words.filter { !stopwords.contains($0.lowercased()) }
        return filteredWords.map { String($0) }
    }
    
    func overlayView() -> some View {
        Group {
            if isLoading {
                VStack(spacing: 20) { // Adjust spacing between circle and text
                    ZStack {
                        Circle()
                            .stroke(Color.black, lineWidth: 20) // Make the circle thicker and black
                            .frame(width: 50, height: 50) // Adjust the size of the circle
                            .overlay(
                                                          Circle()
                                                              .trim(from: 0, to: 1)
                                                              .stroke(
                                                                  LinearGradient(
                                                                      gradient: Gradient(colors: [Color.black, Color.white]),
                                                                      startPoint: .leading,
                                                                      endPoint: .trailing
                                                                  ),
                                                                  style: StrokeStyle(lineWidth: 20)
                                                              )
                                                      )
                            .rotationEffect(.degrees(isRotating ? 360 : 0)) // Add rotation effect
                             .animation(Animation.linear(duration: 1).repeatForever(autoreverses: false), value: isRotating) // Continuous rotation
                             .onAppear {
                                 self.isRotating = true
                             }
                    }
                    .padding(.top, 30) // Add padding to the top to ensure even spacing

//                    Text("Uploading...")
//                        .foregroundColor(.black)
//                        .fontWeight(.bold) // Make the text bold
//                        .padding(.bottom, 10) // Add padding to the bottom to ensure even spacing
                }
                .frame(width: 150, height: 150)
            } else if uploadSuccess {
                VStack {
                    Image(systemName: "checkmark.circle.fill")
                        .resizable()
                        .scaledToFit()
                        .frame(width: 50, height: 50)
                        .foregroundColor(.black)
                        .scaleEffect(showPopAnimation ? 2 : 1)
                        .animation(.easeIn(duration: 0.4), value: showPopAnimation)
                        .onAppear {
                            showPopAnimation = true
                            AudioServicesPlaySystemSound(1057) // Play completion sound
                            let generator = UINotificationFeedbackGenerator()
                            generator.notificationOccurred(.success) // Haptic feedback
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
                            showPopAnimation = false
                                    }
                                }
//                    Text("Success!")
//                        .foregroundColor(.black)
//                        .fontWeight(.bold) // Make the text bold

                }
                .padding()
                .onAppear {
                    // Automatically hide the success message after 3 seconds
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                        uploadSuccess = false
                    }
                }
            } else if showError {
                VStack {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .resizable()
                        .scaledToFit()
                        .frame(width: 50, height: 50)
                        .foregroundColor(.red)
                    Text("Failed to upload.")
                }
                .padding()
                .onAppear {
                    // Automatically hide the error message after 3 seconds
                    DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
                        showError = false
                    }
                }
            }
        }
        .frame(width: 150, height: 150)
        .background(Color.clear)
        .cornerRadius(20)
        .shadow(radius: 10)
    }

    func startTyping() {
        typingTimer?.invalidate()
        typingTimer = Timer.scheduledTimer(withTimeInterval: typingInterval, repeats: true) { timer in
            if currentPart < fullPlaceholderText.count {
                let part = fullPlaceholderText[currentPart]
                if placeholderText.count < part.count {
                    let nextIndex = part.index(part.startIndex, offsetBy: placeholderText.count + 1)
                    placeholderText = String(part[..<nextIndex])
                } else {
                    placeholderText = ""
                    currentPart += 1
                }
            } else {
                currentPart = 0
                placeholderText = ""
            }
        }
    }


    func saveDataToFirestore(photoURL: String? = nil, user: User) {
        
        let db = Firestore.firestore()
        
        // Convert the user-visible time frame to the storage time frame
        let storageTimeFrames = ["Week", "Month", "Year"] // This corresponds to your timeFrames
        let selectedTimeFrameForStorage = storageTimeFrames[selectedTimeFrameIndex] // Convert to the storage format
        
        var data: [String: Any] = [
            "userId": user.uid,
            "field1": textEntry,
            "selectedButton": selectedButton ?? "None",
            "timeFrame": selectedTimeFrameForStorage,
            "createdAt": FieldValue.serverTimestamp()  // Set server timestamp

        ]
      
        
        isLoading = true
         showError = false
         uploadSuccess = false
        
        let timeoutInterval = 15.0  // Set the timeout interval to 5 seconds

        
        DispatchQueue.main.asyncAfter(deadline: .now() + timeoutInterval) {
            if !uploadSuccess {
//                 isLoading = false
//                 showError = true
            }
        }
        
        // Set the photo URL if available
        if let photoURL = photoURL {
            data["photoURL"] = photoURL
        }
        
        
        

        db.collection("yourCollection").addDocument(data: data) { error in
            if let error = error {
                print("Error adding document: \(error)")
                isLoading = false
                showError = true
                isRotating = false
                
            } else {
                print("Document added successfully")
                textEntry = ""
                photoData = nil
                selectedImageUrl = nil
                notesAddedCount += 1  // <-- Increment counter here
                uploadSuccess = true
                isLoading = false
                
                isRotating = false
            }
        }
    }
   
}

