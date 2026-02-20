import React, { useState, useEffect } from 'react';
import {
  View,
  Text,
  StyleSheet,
  TextInput,
  TouchableOpacity,
  SafeAreaView,
  ScrollView,
  KeyboardAvoidingView,
  Platform,
  Alert,
  ActivityIndicator,
} from 'react-native';
import { useNavigation, useRoute, RouteProp } from '@react-navigation/native';
import { NativeStackNavigationProp } from '@react-navigation/native-stack';
import { RootStackParamList } from '../types/navigation';
import { NoteCategory, TimeFrame } from '../types/models';
import { useAuth } from '../context/AuthContext';
import { createNote } from '../services/firebase/firestoreService';
import { uploadPhotoWithProgress } from '../services/firebase/storageService';
import CategorySelector from '../components/notes/CategorySelector';
import TimeFrameSelector from '../components/notes/TimeFrameSelector';
import PhotoPicker from '../components/notes/PhotoPicker';
import ImageSearchSheet from '../components/notes/ImageSearchSheet';

type AddNoteScreenNavigationProp = NativeStackNavigationProp<RootStackParamList, 'AddNote'>;
type AddNoteScreenRouteProp = RouteProp<RootStackParamList, 'AddNote'>;

const AddNoteScreen = () => {
  const navigation = useNavigation<AddNoteScreenNavigationProp>();
  const route = useRoute<AddNoteScreenRouteProp>();
  const { user } = useAuth();

  const [content, setContent] = useState('');
  const [selectedCategory, setSelectedCategory] = useState<NoteCategory>('Story');
  const [selectedTimeFrame, setSelectedTimeFrame] = useState<TimeFrame>('One week');
  const [localPhotoUri, setLocalPhotoUri] = useState<string | undefined>();
  const [uploadedPhotoUrl, setUploadedPhotoUrl] = useState<string | undefined>();
  const [isLoading, setIsLoading] = useState(false);
  const [uploadProgress, setUploadProgress] = useState(0);
  const [showImageSearch, setShowImageSearch] = useState(false);

  // Pre-fill from deep link if available
  useEffect(() => {
    if (route.params?.title) {
      setContent(route.params.title);
    }
    if (route.params?.imageUrl) {
      setUploadedPhotoUrl(route.params.imageUrl);
    }
  }, [route.params]);

  const handlePhotoSelected = (uri: string) => {
    setLocalPhotoUri(uri);
    setUploadedPhotoUrl(undefined); // Clear any URL from deep link
  };

  const handlePhotoRemoved = () => {
    setLocalPhotoUri(undefined);
    setUploadedPhotoUrl(undefined);
  };

  const handleImageSearchSelected = (imageUrl: string) => {
    setUploadedPhotoUrl(imageUrl);
    setLocalPhotoUri(undefined);
  };

  const handleSave = async () => {
    if (!content.trim()) {
      Alert.alert('Error', 'Please enter some content for your note');
      return;
    }

    if (!user) {
      Alert.alert('Error', 'You must be signed in to create notes');
      return;
    }

    try {
      setIsLoading(true);
      let photoURL = uploadedPhotoUrl;

      // Upload photo if user selected a local one
      if (localPhotoUri) {
        photoURL = await uploadPhotoWithProgress(
          user.uid,
          localPhotoUri,
          (progress) => setUploadProgress(progress)
        );
      }

      await createNote({
        field1: content.trim(),
        selectedButton: selectedCategory,
        timeFrame: selectedTimeFrame,
        photoURL,
        userId: user.uid,
      });

      Alert.alert('Success', 'Note created successfully', [
        {
          text: 'OK',
          onPress: () => navigation.navigate('MainTabs', { screen: 'Notes' }),
        },
      ]);
    } catch (error: any) {
      Alert.alert('Error', error.message || 'Failed to create note');
    } finally {
      setIsLoading(false);
      setUploadProgress(0);
    }
  };

  const handleCancel = () => {
    if (content.trim() || localPhotoUri) {
      Alert.alert(
        'Discard Changes?',
        'You have unsaved changes. Are you sure you want to cancel?',
        [
          { text: 'Keep Editing', style: 'cancel' },
          { text: 'Discard', style: 'destructive', onPress: () => navigation.goBack() },
        ]
      );
    } else {
      navigation.goBack();
    }
  };

  const photoUri = localPhotoUri || uploadedPhotoUrl;

  return (
    <SafeAreaView style={styles.container}>
      <KeyboardAvoidingView 
        behavior={Platform.OS === 'ios' ? 'padding' : 'height'}
        style={styles.keyboardAvoid}
      >
        <ScrollView style={styles.scrollView} keyboardShouldPersistTaps="handled">
          <View style={styles.header}>
            <Text style={styles.title}>New Note</Text>
          </View>

          <View style={styles.content}>
            <CategorySelector
              selectedCategory={selectedCategory}
              onSelectCategory={setSelectedCategory}
            />

            <TimeFrameSelector
              selectedTimeFrame={selectedTimeFrame}
              onSelectTimeFrame={setSelectedTimeFrame}
            />

            <PhotoPicker
              photoUri={photoUri}
              onPhotoSelected={handlePhotoSelected}
              onPhotoRemoved={handlePhotoRemoved}
            />

            <TouchableOpacity
              style={styles.imageSearchButton}
              onPress={() => setShowImageSearch(true)}
            >
              <Text style={styles.imageSearchButtonText}>
                Or search for an image online
              </Text>
            </TouchableOpacity>

            <Text style={styles.label}>Content</Text>
            <TextInput
              style={styles.textInput}
              placeholder="Enter your note here..."
              placeholderTextColor="#666666"
              value={content}
              onChangeText={setContent}
              multiline
              textAlignVertical="top"
            />

            {isLoading && localPhotoUri && (
              <View style={styles.progressContainer}>
                <Text style={styles.progressText}>
                  Uploading photo: {uploadProgress}%
                </Text>
              </View>
            )}

            <View style={styles.buttonContainer}>
              <TouchableOpacity
                style={[styles.button, styles.cancelButton]}
                onPress={handleCancel}
                disabled={isLoading}
              >
                <Text style={styles.cancelButtonText}>Cancel</Text>
              </TouchableOpacity>

              <TouchableOpacity
                style={[styles.button, styles.saveButton]}
                onPress={handleSave}
                disabled={isLoading}
              >
                {isLoading ? (
                  <ActivityIndicator color="#000000" />
                ) : (
                  <Text style={styles.saveButtonText}>Save</Text>
                )}
              </TouchableOpacity>
            </View>
          </View>
        </ScrollView>
      </KeyboardAvoidingView>

      <ImageSearchSheet
        visible={showImageSearch}
        onClose={() => setShowImageSearch(false)}
        onImageSelected={handleImageSearchSelected}
      />
    </SafeAreaView>
  );
};

const styles = StyleSheet.create({
  container: {
    flex: 1,
    backgroundColor: '#000000',
  },
  keyboardAvoid: {
    flex: 1,
  },
  scrollView: {
    flex: 1,
  },
  header: {
    paddingHorizontal: 20,
    paddingVertical: 16,
    borderBottomWidth: 1,
    borderBottomColor: '#333333',
  },
  title: {
    fontSize: 24,
    fontWeight: 'bold',
    color: '#FFFFFF',
  },
  content: {
    padding: 20,
  },
  label: {
    color: '#FFFFFF',
    fontSize: 16,
    fontWeight: '600',
    marginBottom: 12,
  },
  textInput: {
    backgroundColor: '#1A1A1A',
    borderRadius: 8,
    padding: 16,
    color: '#FFFFFF',
    fontSize: 16,
    minHeight: 200,
    marginBottom: 24,
    borderWidth: 1,
    borderColor: '#333333',
  },
  progressContainer: {
    backgroundColor: '#1A1A1A',
    padding: 12,
    borderRadius: 8,
    marginBottom: 16,
  },
  progressText: {
    color: '#FFFFFF',
    fontSize: 14,
    textAlign: 'center',
  },
  buttonContainer: {
    flexDirection: 'row',
    gap: 12,
  },
  button: {
    flex: 1,
    paddingVertical: 16,
    borderRadius: 8,
    alignItems: 'center',
    justifyContent: 'center',
  },
  cancelButton: {
    backgroundColor: '#1A1A1A',
    borderWidth: 1,
    borderColor: '#333333',
  },
  cancelButtonText: {
    color: '#FFFFFF',
    fontSize: 16,
    fontWeight: '600',
  },
  saveButton: {
    backgroundColor: '#FFFFFF',
  },
  saveButtonText: {
    color: '#000000',
    fontSize: 16,
    fontWeight: '600',
  },
  imageSearchButton: {
    padding: 12,
    alignItems: 'center',
    marginBottom: 20,
  },
  imageSearchButtonText: {
    color: '#4285F4',
    fontSize: 14,
    textDecorationLine: 'underline',
  },
});

export default AddNoteScreen;
