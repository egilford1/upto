# Upto Notes - Product Requirements (Reverse Engineered)

Last updated: 2026-02-23

This PRD is derived from the current iOS codebase and a launch screenshot. It describes how the app appears to work today and flags areas that need confirmation.

## Overview
Upto is a note-taking app designed to help users capture conversation topics quickly, enrich notes with images, and review them later using filters and shortlists. A future capture surface would allow users to add ideas directly from common apps on their phone (e.g., Spotify, YouTube, Instagram, X) via a share flow.

## Goals
- Capture a note with text + image quickly.
- Encourage categorization and time relevance at capture time.
- Provide a review experience with filtering and relevance-based ordering.
- Allow users to build and save shortlists of notes.
- Enable lightweight capture from other mobile apps via a share action.

## Non-goals (current scope)
- Collaboration or sharing.
- Rich editing beyond the initial note creation.
- Detailed settings or personalization beyond sign-in state.
- Deep, first-party integrations with third-party platforms (initially out of scope).

## Primary User Flows

### 1) Authentication
Entry point uses a sign-in gate.
- If `signIn` is false, show Sign Up screen.
- Apple Sign-In and Google Sign-In are available.
- On success, `signIn` is stored in `UserDefaults` and app proceeds to main UI.

### 2) Add Note (default tab)
User creates a note with:
- Text (required).
- Category: Story, To Do, Idea, Media, Games.
- "Interesting for" time frame: One week, One month, One year.
- Image (required): from Photos or image search results.

Additional behavior:
- On first launch, onboarding may appear before note creation.
- A wand icon opens an image search sheet (with a first-time tip).
- An info icon retriggers onboarding.
- "Done" validates text + image, then saves to Firestore/Storage.

### 2b) Add Note from Other Apps (future)
From supported apps on mobile, users can invoke a share flow to add an item to Upto. The shared payload can include a link and optional metadata (title, image thumbnail, source app). The user then completes or confirms note details before saving.

### 3) View Notes
Users can review notes by:
- Time frame filters: All, Day, Week, Month, Year.
- Category sections (Story, To Do, Idea, Media, Games, Other).
- Relevance sorting (calculated score) or chronological.

Users can add/remove notes to a temporary shortlist from this view.

### 4) Shortlist Creation
When a shortlist is populated:
- Users can name and save the shortlist.
- Saved shortlists persist in Firestore under the user.

### 5) Shortlist Tab
A separate tab shows saved shortlists as horizontal carousels.

### 6) Profile
Profile screen includes:
- Sign out
- Delete account (with confirmation)

## Screen Inventory (Current)
- Sign Up (Apple/Google sign-in)
- Main Tab View
  - Notes tab:
    - Add tab
    - View tab
  - ShortList tab
- Profile
- Onboarding (Add flow)
- Onboarding (View tab)

## Data Model (Firestore)
**NoteEntry**
- `id` (DocumentID)
- `field1` (String) - note text
- `selectedButton` (String) - category
- `timeFrame` (String)
- `photoURL` (String?)
- `createdAt` (Timestamp)

**ShortListItem**
- `id` (DocumentID, shortlist name)
- `noteIds` ([String]?)
- `createdAt` (Timestamp)
- `entries` ([NoteEntry]?) - populated client-side

**Collections**
- `yourCollection` (notes) filtered by `userId`
- `ShortList/{userId}/Name/{shortlistName}`

## External Services & Dependencies
- Firebase Auth (Apple/Google sign-in)
- Firestore (notes + shortlists)
- Firebase Storage (photo uploads)
- Serper image search API (image search results)
- iOS Universal Link handler to open Add flow from URL params

## Local State / Flags
- `signIn`
- `hasCompletedOnboarding`
- `viewOnboardingCompleted`
- `firstTimeClicked`

## Error/Empty States
- Add note requires text + image (inline warning sheet).
- Shortlist name conflicts return an error message.
- Image search has a first-time info prompt.

## Screenshots
- `docs/PRD/screenshots/01-launch.png` - initial launch screen

## Open Questions / Gaps
- What is the intended scoring algorithm for relevance?
- Desired empty state messaging for View and ShortList tabs?
- Should notes require an image, or is this a temporary constraint?
- Is “Other” category intentional or a fallback?
- Should time frame options align between Add and View tabs?
- Confirm final tab structure (coaching tab appears planned but disabled).
- Which apps are priority for the first share flow (Spotify, YouTube, Instagram, X)?
- What metadata should be captured from shared content (title, creator, thumbnail, URL)?

## Next Steps
- Capture additional screenshots for each major screen/flow.
- Validate intended user journeys and requirements.
- Convert this PRD into user stories + acceptance criteria.
