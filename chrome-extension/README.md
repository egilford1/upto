# Upto Notes Chrome Extension

This extension lets you sign in and add notes to Firestore so they show up in your existing Upto views.

## Setup
- Ensure Firebase Auth (Google) is enabled in the `conversationnotes-e34b2` project.
- Confirm Firestore + Storage rules allow authenticated users to write to `yourCollection` and `photos/*`.
- If you have a Web App config in Firebase, replace the `firebaseConfig` in `popup.js` with the Web App values.
- Install dependencies inside the extension folder:
  - `npm install`

## Load in Chrome
1. Open `chrome://extensions`.
2. Enable **Developer mode**.
3. Click **Load unpacked**.
4. Select the `chrome-extension` folder.

## Notes
- The popup mirrors the iOS validation: text + image required.
- Recent notes are fetched from Firestore to confirm sync.
- Firebase is loaded from local `node_modules` to satisfy MV3 CSP.
