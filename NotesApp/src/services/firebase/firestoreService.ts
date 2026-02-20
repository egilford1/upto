import firestore from '@react-native-firebase/firestore';
import { 
  Note, 
  CreateNoteInput, 
  UpdateNoteInput, 
  ShortlistFolder, 
  CreateShortlistInput,
  UpdateShortlistInput,
  TimeFrame 
} from '../../types/models';

const NOTES_COLLECTION = 'yourCollection'; // Matches Swift app
const SHORTLIST_COLLECTION = 'ShortList';

// ============ NOTES CRUD ============

export const createNote = async (input: CreateNoteInput): Promise<string> => {
  try {
    const docRef = await firestore()
      .collection(NOTES_COLLECTION)
      .add({
        field1: input.field1,
        selectedButton: input.selectedButton,
        timeFrame: input.timeFrame,
        photoURL: input.photoURL || null,
        userId: input.userId,
        createdAt: firestore.FieldValue.serverTimestamp(),
      });
    
    return docRef.id;
  } catch (error) {
    console.error('Error creating note:', error);
    throw error;
  }
};

export const fetchNotesRealtime = (
  userId: string,
  timeFrame?: TimeFrame,
  onSnapshot: (notes: Note[]) => void,
  onError: (error: Error) => void
) => {
  try {
    let query = firestore()
      .collection(NOTES_COLLECTION)
      .where('userId', '==', userId)
      .orderBy('createdAt', 'desc');

    // Add time filter if specified
    if (timeFrame) {
      const now = new Date();
      let startDate = new Date();

      switch (timeFrame) {
        case 'One week':
          startDate.setDate(now.getDate() - 7);
          break;
        case 'One month':
          startDate.setMonth(now.getMonth() - 1);
          break;
        case 'One year':
          startDate.setFullYear(now.getFullYear() - 1);
          break;
      }

      query = query.where('createdAt', '>=', startDate);
    }

    const unsubscribe = query.onSnapshot(
      (snapshot) => {
        const notes: Note[] = snapshot.docs.map((doc) => ({
          id: doc.id,
          ...doc.data(),
        })) as Note[];
        onSnapshot(notes);
      },
      (error) => {
        console.error('Error fetching notes:', error);
        onError(error);
      }
    );

    return unsubscribe;
  } catch (error) {
    console.error('Error setting up notes listener:', error);
    throw error;
  }
};

export const updateNote = async (
  noteId: string,
  updates: UpdateNoteInput
): Promise<void> => {
  try {
    await firestore()
      .collection(NOTES_COLLECTION)
      .doc(noteId)
      .update(updates);
  } catch (error) {
    console.error('Error updating note:', error);
    throw error;
  }
};

export const deleteNote = async (noteId: string): Promise<void> => {
  try {
    await firestore()
      .collection(NOTES_COLLECTION)
      .doc(noteId)
      .delete();
  } catch (error) {
    console.error('Error deleting note:', error);
    throw error;
  }
};

export const getNote = async (noteId: string): Promise<Note | null> => {
  try {
    const doc = await firestore()
      .collection(NOTES_COLLECTION)
      .doc(noteId)
      .get();

    if (!doc.exists) {
      return null;
    }

    return {
      id: doc.id,
      ...doc.data(),
    } as Note;
  } catch (error) {
    console.error('Error getting note:', error);
    throw error;
  }
};

// ============ SHORTLIST CRUD ============

export const createShortlist = async (
  input: CreateShortlistInput
): Promise<void> => {
  try {
    const { userId, name, noteIds } = input;
    
    await firestore()
      .collection(SHORTLIST_COLLECTION)
      .doc(userId)
      .collection('Name')
      .doc(name)
      .set({
        noteIds,
        createdAt: firestore.FieldValue.serverTimestamp(),
      });
  } catch (error) {
    console.error('Error creating shortlist:', error);
    throw error;
  }
};

export const fetchShortlistsRealtime = (
  userId: string,
  onSnapshot: (folders: ShortlistFolder[]) => void,
  onError: (error: Error) => void
) => {
  try {
    const unsubscribe = firestore()
      .collection(SHORTLIST_COLLECTION)
      .doc(userId)
      .collection('Name')
      .onSnapshot(
        (snapshot) => {
          const folders: ShortlistFolder[] = snapshot.docs.map((doc) => ({
            id: doc.id,
            ...doc.data(),
          })) as ShortlistFolder[];
          onSnapshot(folders);
        },
        (error) => {
          console.error('Error fetching shortlists:', error);
          onError(error);
        }
      );

    return unsubscribe;
  } catch (error) {
    console.error('Error setting up shortlists listener:', error);
    throw error;
  }
};

export const updateShortlist = async (
  userId: string,
  folderName: string,
  updates: UpdateShortlistInput
): Promise<void> => {
  try {
    const docRef = firestore()
      .collection(SHORTLIST_COLLECTION)
      .doc(userId)
      .collection('Name')
      .doc(folderName);

    if (updates.newName) {
      // Rename: create new document and delete old one
      const oldDoc = await docRef.get();
      if (oldDoc.exists) {
        await firestore()
          .collection(SHORTLIST_COLLECTION)
          .doc(userId)
          .collection('Name')
          .doc(updates.newName)
          .set(oldDoc.data()!);
        await docRef.delete();
      }
    } else if (updates.noteIds) {
      // Update note IDs
      await docRef.update({ noteIds: updates.noteIds });
    }
  } catch (error) {
    console.error('Error updating shortlist:', error);
    throw error;
  }
};

export const deleteShortlist = async (
  userId: string,
  folderName: string
): Promise<void> => {
  try {
    await firestore()
      .collection(SHORTLIST_COLLECTION)
      .doc(userId)
      .collection('Name')
      .doc(folderName)
      .delete();
  } catch (error) {
    console.error('Error deleting shortlist:', error);
    throw error;
  }
};
