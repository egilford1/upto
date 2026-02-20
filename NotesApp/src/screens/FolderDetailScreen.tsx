import React, { useState, useEffect } from 'react';
import {
  View,
  Text,
  StyleSheet,
  ScrollView,
  TouchableOpacity,
  SafeAreaView,
} from 'react-native';
import { useNavigation, useRoute, RouteProp } from '@react-navigation/native';
import { NativeStackNavigationProp } from '@react-navigation/native-stack';
import { RootStackParamList } from '../types/navigation';
import { Note } from '../types/models';
import { getNote } from '../services/firebase/firestoreService';
import Icon from 'react-native-vector-icons/MaterialCommunityIcons';
import LoadingSpinner from '../components/LoadingSpinner';
import ErrorMessage from '../components/ErrorMessage';

type FolderDetailScreenNavigationProp = NativeStackNavigationProp<RootStackParamList, 'FolderDetail'>;
type FolderDetailScreenRouteProp = RouteProp<RootStackParamList, 'FolderDetail'>;

const FolderDetailScreen = () => {
  const navigation = useNavigation<FolderDetailScreenNavigationProp>();
  const route = useRoute<FolderDetailScreenRouteProp>();
  const { folderId, folderName } = route.params;

  const [notes, setNotes] = useState<Note[]>([]);
  const [isLoading, setIsLoading] = useState(true);
  const [error, setError] = useState<string | null>(null);

  useEffect(() => {
    // TODO: Implement loading notes from folder
    // For now, show empty state
    setIsLoading(false);
  }, [folderId]);

  if (isLoading) {
    return <LoadingSpinner />;
  }

  if (error) {
    return (
      <SafeAreaView style={styles.container}>
        <ErrorMessage message={error} onRetry={() => setIsLoading(true)} />
      </SafeAreaView>
    );
  }

  return (
    <SafeAreaView style={styles.container}>
      <View style={styles.header}>
        <TouchableOpacity onPress={() => navigation.goBack()}>
          <Icon name="arrow-left" size={24} color="#FFFFFF" />
        </TouchableOpacity>
        <Text style={styles.title}>{folderName}</Text>
        <View style={{ width: 24 }} />
      </View>

      {notes.length === 0 ? (
        <View style={styles.emptyContainer}>
          <Icon name="note-outline" size={64} color="#666666" />
          <Text style={styles.emptyText}>No notes in this folder</Text>
          <Text style={styles.emptySubtext}>
            Add notes from the Notes tab
          </Text>
        </View>
      ) : (
        <ScrollView style={styles.notesList}>
          {notes.map((note) => (
            <TouchableOpacity
              key={note.id}
              style={styles.noteCard}
              onPress={() => navigation.navigate('NoteDetail', { noteId: note.id })}
            >
              <Text style={styles.noteText}>{note.field1}</Text>
            </TouchableOpacity>
          ))}
        </ScrollView>
      )}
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
    paddingHorizontal: 20,
    paddingVertical: 16,
    borderBottomWidth: 1,
    borderBottomColor: '#333333',
  },
  title: {
    fontSize: 20,
    fontWeight: 'bold',
    color: '#FFFFFF',
  },
  notesList: {
    flex: 1,
    padding: 16,
  },
  noteCard: {
    backgroundColor: '#1A1A1A',
    borderRadius: 12,
    padding: 16,
    marginBottom: 12,
    borderWidth: 1,
    borderColor: '#333333',
  },
  noteText: {
    color: '#FFFFFF',
    fontSize: 16,
  },
  emptyContainer: {
    flex: 1,
    alignItems: 'center',
    justifyContent: 'center',
    padding: 32,
  },
  emptyText: {
    color: '#FFFFFF',
    fontSize: 18,
    fontWeight: '600',
    marginTop: 16,
    marginBottom: 8,
  },
  emptySubtext: {
    color: '#666666',
    fontSize: 14,
    textAlign: 'center',
  },
});

export default FolderDetailScreen;
