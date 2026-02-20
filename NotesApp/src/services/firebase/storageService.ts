import storage from '@react-native-firebase/storage';

/**
 * Upload a photo to Firebase Storage
 * @param userId - User ID for organizing photos
 * @param uri - Local file URI
 * @returns Download URL of the uploaded photo
 */
export const uploadPhoto = async (
  userId: string,
  uri: string
): Promise<string> => {
  try {
    // Generate unique filename
    const timestamp = Date.now();
    const filename = `${timestamp}.jpg`;
    const path = `users/${userId}/photos/${filename}`;

    // Create reference
    const reference = storage().ref(path);

    // Upload file
    await reference.putFile(uri);

    // Get download URL
    const downloadURL = await reference.getDownloadURL();

    return downloadURL;
  } catch (error) {
    console.error('Error uploading photo:', error);
    throw error;
  }
};

/**
 * Delete a photo from Firebase Storage
 * @param photoURL - Full download URL of the photo
 */
export const deletePhoto = async (photoURL: string): Promise<void> => {
  try {
    // Extract path from URL
    const reference = storage().refFromURL(photoURL);
    await reference.delete();
  } catch (error) {
    console.error('Error deleting photo:', error);
    // Don't throw - photo might already be deleted
  }
};

/**
 * Upload photo with progress tracking
 * @param userId - User ID for organizing photos
 * @param uri - Local file URI
 * @param onProgress - Progress callback (0-100)
 * @returns Download URL of the uploaded photo
 */
export const uploadPhotoWithProgress = async (
  userId: string,
  uri: string,
  onProgress?: (progress: number) => void
): Promise<string> => {
  try {
    const timestamp = Date.now();
    const filename = `${timestamp}.jpg`;
    const path = `users/${userId}/photos/${filename}`;

    const reference = storage().ref(path);
    const task = reference.putFile(uri);

    // Monitor progress
    if (onProgress) {
      task.on('state_changed', (snapshot) => {
        const progress = (snapshot.bytesTransferred / snapshot.totalBytes) * 100;
        onProgress(Math.round(progress));
      });
    }

    // Wait for completion
    await task;

    // Get download URL
    const downloadURL = await reference.getDownloadURL();

    return downloadURL;
  } catch (error) {
    console.error('Error uploading photo with progress:', error);
    throw error;
  }
};
