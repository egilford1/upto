# Firebase backend (Upto clustering)

This repository keeps Firebase backend config under `firebase/` so it can be developed/deployed independently of the iOS and React Native clients.

## Local emulators

From the repo root:

```bash
cd firebase
npm --prefix functions install
firebase emulators:start
```

## Deploy (when ready)

```bash
cd firebase
firebase deploy
```

