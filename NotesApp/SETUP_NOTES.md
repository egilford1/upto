# Setup Notes for NotesApp React Native

## ✅ Completed
- Android folder generated and configured
- Package name updated to `com.notesapp`
- All new dependencies installed
- Firebase plugins added to build.gradle
- GoogleService-Info.plist copied to iOS
- Permissions added to AndroidManifest.xml

## ⚠️ Manual Steps Required

### 1. Firebase Configuration for Android
The current `android/app/google-services.json` file contains placeholders. You need to:
1. Go to Firebase Console (https://console.firebase.google.com/)
2. Select project: `conversationnotes-e34b2`
3. Add or select the Android app with package name: `com.notesapp`
4. Download the real `google-services.json`
5. Replace `/android/app/google-services.json` with the downloaded file

### 2. iOS CocoaPods Installation
iOS pods installation failed due to Xcode configuration. To fix:
1. Ensure Xcode is installed (not just Command Line Tools)
2. Run: `sudo xcode-select --switch /Applications/Xcode.app/Contents/Developer`
3. Set encoding in `~/.zshrc` or `~/.bash_profile`: `export LANG=en_US.UTF-8`
4. Then run: `cd ios && bundle exec pod install`

### 3. Google Sign-In Configuration
Update the Firebase config with your actual Google Sign-In web client IDs for both iOS and Android.

## Next Steps
After completing the manual steps above, you should be able to run:
- iOS: `npm run ios` (after pod install)
- Android: `npm run android` (after updating google-services.json)
