import React, { useState, useEffect } from 'react';
import {
  View,
  Text,
  StyleSheet,
  ScrollView,
  TouchableOpacity,
  SafeAreaView,
  Alert,
  ActivityIndicator,
  Image,
} from 'react-native';
import { useNavigation, useRoute, RouteProp } from '@react-navigation/native';
import { NativeStackNavigationProp } from '@react-navigation/native-stack';
import { RootStackParamList } from '../types/navigation';
import { Note } from '../types/models';
import { getNote, deleteNote } from '../services/firebase/firestoreService';
import { deletePhoto } from '../services/firebase/storageService';
import Icon from 'react-native-vector-icons/MaterialCommunityIcons';
import LoadingSpinner from '../components/LoadingSpinner';
import ErrorMessage from '../components/ErrorMessage';

type NoteDetailScreenNavigationProp = NativeStackNavigationProp<RootStackParamList, 'NoteDetail'>;
type NoteDetailScreenRouteProp = RouteProp<RootStackParamList, 'NoteDetail'>;

const NoteDetailScreen = () => {
  const navigation = useNavigation<NoteDetailScreenNavigationProp>();
  const route = useRoute<NoteDetailScreenRouteProp>();
  const { noteId } = route.params;

  const [note, setNote] = useState<Note | null>(null);
  const [isLoading, setIsLoading] = useState(true);
  const [error, setError] = useState<string | null>(null);
  const [isDeleting, setIsDeleting] = useState(false);

  useEffect(() => {
    loadNote();
  }, [noteId]);

  const loadNote = async () => {
    try {
      setIsLoading(true);
      setError(null);
      const fetchedNote = await getNote(noteId);
      
      if (!fetchedNote) {
        setError('Note not found');
        return;
      }
      
      setNote(fetchedNote);
    } catch (err: any) {
      setError(err.message || 'Failed to load note');
    } finally {
      setIsLoading(false);
    }
  };

  const handleDelete = () => {
    Alert.alert(
      'Delete Note',
      'Are you sure you want to delete this note? This action cannot be undone.',
      [
        {
          text: 'Cancel',
          style: 'cancel',
        },
        {
          text: 'Delete',
          style: 'destructive',
          onPress: confirmDelete,
        },
      ]
    );
  };

  const confirmDelete = async () => {
    if (!note) return;

    try {
      setIsDeleting(true);

      // Delete photo from storage if it exists
      if (note.photoURL) {
        try {
          await deletePhoto(note.photoURL);
        } catch (photoError) {
          console.error('Error deleting photo:', photoError);
          // Continue with note deletion even if photo deletion fails
        }
      }

      // Delete note from Firestore
      await deleteNote(noteId);

      Alert.alert('Success', 'Note deleted successfully', [
        {
          text: 'OK',
          onPress: () => navigation.goBack(),
        },
      ]);
    } catch (err: any) {
      Alert.alert('Error', err.message || 'Failed to delete note');
      setIsDeleting(false);
    }
  };

  const handleEdit = () => {
    // TODO: Implement edit functionality in a future update
    Alert.alert('Coming Soon', 'Edit functionality will be available in a future update');
  };

  if (isLoading) {
    return <LoadingSpinner />;
  }

  if (error || !note) {
    return (
      <SafeAreaView style={styles.container}>
        <ErrorMessage
          message={error || 'Note not found'}
          onRetry={loadNote}
        />
      </SafeAreaView>
    );
  }

  return (
    <SafeAreaView style={styles.container}>
      <View style={styles.header}>
        <TouchableOpacity onPress={() => navigation.goBack()} style={styles.backButton}>
          <Icon name="close" size={24} color="#FFFFFF" />
        </TouchableOpacity>
        <View style={styles.headerActions}>
          <TouchableOpacity
            onPress={handleEdit}
            style={styles.actionButton}
            disabled={isDeleting}
          >
            <Icon name="pencil" size={24} color="#FFFFFF" />
          </TouchableOpacity>
          <TouchableOpacity
            onPress={handleDelete}
            style={styles.actionButton}
            disabled={isDeleting}
          >
            {isDeleting ? (
              <ActivityIndicator color="#FF0000" size="small" />
            ) : (
              <Icon name="delete" size={24} color="#FF0000" />
            )}
          </TouchableOpacity>
        </View>
      </View>

      <ScrollView style={styles.content}>
        <View style={styles.metadataContainer}>
          <View style={styles.badge}>
            <Text style={styles.badgeText}>{note.selectedButton}</Text>
          </View>
          <View style={styles.badge}>
            <Text style={styles.badgeText}>{note.timeFrame}</Text>
          </View>
        </View>

        {note.photoURL && (
          <Image
            source={{ uri: note.photoURL }}
            style={styles.image}
            resizeMode="cover"
          />
        )}

        <Text style={styles.noteText}>{note.field1}</Text>

        <View style={styles.footer}>
          <Icon name="calendar" size={16} color="#666666" />
          <Text style={styles.dateText}>
            Created {note.createdAt.toDate().toLocaleDateString('en-US', {
              year: 'numeric',
              month: 'long',
              day: 'numeric',
            })}
          </Text>
        </View>
      </ScrollView>
    </SafeAreaView>
  );
};

const styles = StyleSheet.create({
  container: {
    flex: 1,
    backgroundColor: '#000000',
  },
  header: {
    flexDirection: 'row',
    justifyContent: 'space-between',
    alignItems: 'center',
    paddingHorizontal: 16,
    paddingVertical: 12,
    borderBottomWidth: 1,
    borderBottomColor: '#333333',
  },
  backButton: {
    padding: 4,
  },
  headerActions: {
    flexDirection: 'row',
    gap: 16,
  },
  actionButton: {
    padding: 4,
  },
  content: {
    flex: 1,
    padding: 20,
  },
  metadataContainer: {
    flexDirection: 'row',
    gap: 8,
    marginBottom: 20,
  },
  badge: {
    backgroundColor: '#333333',
    paddingHorizontal: 12,
    paddingVertical: 6,
    borderRadius: 16,
  },
  badgeText: {
    color: '#FFFFFF',
    fontSize: 14,
    fontWeight: '600',
  },
  image: {
    width: '100%',
    height: 300,
    borderRadius: 12,
    marginBottom: 20,
    backgroundColor: '#1A1A1A',
  },
  noteText: {
    color: '#FFFFFF',
    fontSize: 18,
    lineHeight: 28,
    marginBottom: 32,
  },
  footer: {
    flexDirection: 'row',
    alignItems: 'center',
    gap: 8,
    paddingTop: 16,
    borderTopWidth: 1,
    borderTopColor: '#333333',
  },
  dateText: {
    color: '#666666',
    fontSize: 14,
  },
});

export default NoteDetailScreen;
