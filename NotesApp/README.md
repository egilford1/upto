# Upto Notes - React Native App

A cross-platform note-taking app with categories, time frames, photos, and folder organization. Built with React Native for iOS and Android.

## Features

### ✅ Implemented
- **Authentication**: Google Sign-In (iOS/Android) + Apple Sign-In (iOS)
- **Notes**: Create, view, edit, and delete notes
- **Categories**: Story, To Do, Idea, Media, Games
- **Time Frames**: One week, One month, One year
- **Photos**: Take photos or choose from library, upload to Firebase Storage
- **Image Search**: Search and add images using Serper API
- **Time Filtering**: View notes by Today, Week, Month, Year, or More
- **ShortList Folders**: Create named folders to organize favorite notes
- **Real-time Sync**: All data syncs in real-time via Firestore

### 🚧 Coming Soon
- **Onboarding**: 6-screen tutorial for new users
- **Push Notifications**: Stay updated on important notes
- **Deep Linking**: Open app from web links
- **Animations**: Smooth transitions and interactions
- **Edit Notes**: Full inline editing capabilities
- **Add to Folders**: UI for adding existing notes to folders

## Tech Stack

- **Framework**: React Native 0.73.4
- **Language**: TypeScript
- **Navigation**: React Navigation 6.x
- **Backend**: Firebase (Auth, Firestore, Storage, Messaging)
- **Authentication**: Google Sign-In, Apple Sign-In
- **Image Search**: Serper API
- **State Management**: React Context API
- **UI**: Custom components with Material Community Icons

## Prerequisites

- Node.js >= 18
- npm or yarn
- For iOS: Xcode, CocoaPods
- For Android: Android Studio, Android SDK
- Firebase project with enabled services

## Installation

### 1. Clone and Install Dependencies

```bash
cd NotesApp
npm install
```

### 2. Firebase Configuration

**iOS**:
- GoogleService-Info.plist is already copied to `ios/NotesApp/`
- Verify it matches your Firebase project

**Android**:
- Download `google-services.json` from Firebase Console
- Place it in `android/app/google-services.json`
- ⚠️ Current file has placeholders - must be replaced!

### 3. iOS Setup

```bash
# Set up environment
export LANG=en_US.UTF-8

# Ensure Xcode is properly configured
sudo xcode-select --switch /Applications/Xcode.app/Contents/Developer

# Install pods
cd ios
bundle install
bundle exec pod install
cd ..
```

### 4. Run the App

**iOS**:
```bash
npm run ios
# Or for specific simulator:
npm run ios -- --simulator="iPhone 15 Pro"
```

**Android**:
```bash
npm run android
```

## Project Structure

```
src/
├── components/
│   ├── auth/              # Sign-in buttons
│   ├── notes/             # Note-related components
│   └── shortlist/         # Folder management components
├── config/
│   └── firebase.ts        # Firebase configuration
├── context/
│   └── AuthContext.tsx    # Authentication state
├── navigation/
│   └── AppNavigator.tsx   # Navigation configuration
├── screens/
│   ├── SignInScreen.tsx
│   ├── NotesScreen.tsx
│   ├── AddNoteScreen.tsx
│   ├── NoteDetailScreen.tsx
│   ├── ShortListScreen.tsx
│   ├── FolderDetailScreen.tsx
│   └── CoachingScreen.tsx
├── services/
│   ├── api/
│   │   └── imageSearchService.ts
│   └── firebase/
│       ├── firestoreService.ts
│       └── storageService.ts
└── types/
    ├── models.ts
    └── navigation.ts
```

## Data Model

### Note
```typescript
{
  id: string;
  field1: string;              // Content
  selectedButton: Category;     // Story | To Do | Idea | Media | Games
  timeFrame: TimeFrame;         // One week | One month | One year
  photoURL?: string;            // Firebase Storage URL
  createdAt: Timestamp;
  userId: string;
}
```

### Folder
```typescript
{
  id: string;                  // Folder name
  noteIds: string[];           // Array of note IDs
  createdAt: Timestamp;
}
```

## Firestore Structure

```
/yourCollection/{noteId}              # Notes
/ShortList/{userId}/Name/{folderName} # Folders
```

## Development

```bash
# Start Metro bundler
npm start

# Run linter
npm run lint

# Run tests
npm test

# Type check
npx tsc --noEmit

# Clear cache (if needed)
npm start -- --reset-cache
```

## Building for Production

### iOS
```bash
cd ios
bundle exec fastlane beta  # Requires Fastlane setup
```

### Android
```bash
cd android
./gradlew assembleRelease  # APK
./gradlew bundleRelease    # AAB for Play Store
```

## Troubleshooting

### iOS Pods Installation Fails
- Ensure Xcode is installed (not just Command Line Tools)
- Run: `sudo xcode-select --switch /Applications/Xcode.app/Contents/Developer`
- Set encoding: `export LANG=en_US.UTF-8`

### Android Build Fails
- Ensure `google-services.json` is properly configured
- Clean build: `cd android && ./gradlew clean`

### Metro Bundler Issues
- Clear cache: `npm start -- --reset-cache`
- Delete `node_modules` and reinstall: `rm -rf node_modules && npm install`

## Security Notes

⚠️ **Important**: The Serper API key is currently embedded in the client code. For production, move this to a secure backend (e.g., Firebase Functions) to prevent abuse.

## Known Issues

1. Edit Note functionality shows "Coming Soon" - full edit to be implemented
2. FolderDetailScreen needs note loading implementation
3. Add to Folder UI needs to be built
4. iOS pods require manual Xcode setup before installation

## Contributing

This is a port of the Swift iOS app to React Native for cross-platform support. When adding features, ensure they match the Swift app's functionality where applicable.

## License

Private - All rights reserved

## Support

For issues or questions, refer to `IMPLEMENTATION_STATUS.md` for detailed implementation progress and `SETUP_NOTES.md` for manual configuration steps.

---

**Version**: 0.0.1  
**Last Updated**: January 2026  
**Platform Support**: iOS 14+, Android 10+
