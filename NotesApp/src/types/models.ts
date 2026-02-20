import { FirebaseFirestoreTypes } from '@react-native-firebase/firestore';

/**
 * Note category types matching Swift app's selectedButton field
 * Corresponds to: Story, To Do, Idea, Media, Games
 */
export type NoteCategory = 'Story' | 'To Do' | 'Idea' | 'Media' | 'Games';

/**
 * Time frame types matching Swift app's timeFrame field
 * Corresponds to: One week, One month, One year
 */
export type TimeFrame = 'One week' | 'One month' | 'One year';

/**
 * Note entry interface matching Swift NoteEntry struct
 * From FirestoreManager.swift lines 172-179
 */
export interface Note {
  id: string;
  field1: string;                    // Content/text of the note
  selectedButton: NoteCategory;      // Category button selection
  timeFrame: TimeFrame;              // Time frame selection
  photoURL?: string;                 // Optional Firebase Storage URL
  createdAt: FirebaseFirestoreTypes.Timestamp;
  userId: string;
}

/**
 * Input type for creating a new note (excludes auto-generated fields)
 */
export interface CreateNoteInput {
  field1: string;
  selectedButton: NoteCategory;
  timeFrame: TimeFrame;
  photoURL?: string;
  userId: string;
}

/**
 * Input type for updating an existing note
 */
export interface UpdateNoteInput {
  field1?: string;
  selectedButton?: NoteCategory;
  timeFrame?: TimeFrame;
  photoURL?: string;
}

/**
 * ShortList folder interface matching Swift ShortListItem struct
 * From FirestoreManager.swift lines 182-187
 * 
 * Firestore structure: 
 * /ShortList/{userId}/Name/{folderName}
 */
export interface ShortlistFolder {
  id: string;                        // Folder name (document ID)
  noteIds: string[];                 // Array of note IDs in this folder
  createdAt: FirebaseFirestoreTypes.Timestamp;
}

/**
 * Extended ShortList folder with populated note entries
 * Used in UI after fetching notes
 */
export interface ShortlistFolderWithNotes extends ShortlistFolder {
  entries: Note[];                   // Populated note objects
}

/**
 * Input type for creating a new shortlist folder
 */
export interface CreateShortlistInput {
  name: string;                      // Folder name
  noteIds: string[];
  userId: string;
}

/**
 * Input type for updating a shortlist folder
 */
export interface UpdateShortlistInput {
  noteIds?: string[];
  newName?: string;                  // For renaming
}

/**
 * Filter options for notes list screen
 * Matches the tab filters in Swift ViewTab
 */
export type NoteTimeFilter = 'Today' | 'Week' | 'Month' | 'Year' | 'More';

/**
 * User authentication state
 */
export interface AuthUser {
  uid: string;
  email: string | null;
  displayName: string | null;
  photoURL: string | null;
  providerId: string;
}

/**
 * Onboarding state
 */
export interface OnboardingState {
  hasCompletedOnboarding: boolean;
  completedAt?: Date;
}

/**
 * Image search result from Serper API
 * Matches Swift ImageResult struct from ImageSearch.swift
 */
export interface ImageSearchResult {
  imageUrl: string;
  title?: string;
  source?: string;
}

/**
 * Deep link parameters
 * Matches Swift handleUniversalLink function
 */
export interface DeepLinkParams {
  title?: string;
  imageUrl?: string;
  id?: string;
}

/**
 * Push notification payload
 */
export interface NotificationPayload {
  title: string;
  body: string;
  data?: Record<string, any>;
}

/**
 * Utility type for Firestore document with ID
 */
export type WithId<T> = T & { id: string };

/**
 * Utility type for timestamp conversion
 */
export type TimestampInput = FirebaseFirestoreTypes.Timestamp | Date;
