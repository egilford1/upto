import React, { useState, useEffect } from 'react';
import {
  View,
  Text,
  StyleSheet,
  ScrollView,
  TouchableOpacity,
  SafeAreaView,
  Alert,
} from 'react-native';
import { useAuth } from '../context/AuthContext';
import { useNavigation } from '@react-navigation/native';
import { NativeStackNavigationProp } from '@react-navigation/native-stack';
import { RootStackParamList } from '../types/navigation';
import { ShortlistFolder } from '../types/models';
import {
  fetchShortlistsRealtime,
  createShortlist,
  updateShortlist,
  deleteShortlist,
} from '../services/firebase/firestoreService';
import LoadingSpinner from '../components/LoadingSpinner';
import ErrorMessage from '../components/ErrorMessage';
import Icon from 'react-native-vector-icons/MaterialCommunityIcons';
import ShortlistFolderCard from '../components/shortlist/ShortlistFolderCard';
import CreateFolderSheet from '../components/shortlist/CreateFolderSheet';

type ShortListScreenNavigationProp = NativeStackNavigationProp<RootStackParamList, 'MainTabs'>;

const ShortListScreen = () => {
  const { user } = useAuth();
  const navigation = useNavigation<ShortListScreenNavigationProp>();
  
  const [folders, setFolders] = useState<ShortlistFolder[]>([]);
  const [isLoading, setIsLoading] = useState(true);
  const [error, setError] = useState<string | null>(null);
  const [showCreateSheet, setShowCreateSheet] = useState(false);
  const [editingFolder, setEditingFolder] = useState<ShortlistFolder | null>(null);

  useEffect(() => {
    if (!user) return;

    setIsLoading(true);
    setError(null);

    const unsubscribe = fetchShortlistsRealtime(
      user.uid,
      (fetchedFolders) => {
        setFolders(fetchedFolders);
        setIsLoading(false);
      },
      (err) => {
        setError(err.message || 'Failed to load folders');
        setIsLoading(false);
      }
    );

    return () => unsubscribe();
  }, [user]);

  const handleCreateFolder = async (name: string) => {
    if (!user) return;

    await createShortlist({
      userId: user.uid,
      name,
      noteIds: [],
    });
  };

  const handleRenameFolder = async (newName: string) => {
    if (!user || !editingFolder) return;

    await updateShortlist(user.uid, editingFolder.id, { newName });
    setEditingFolder(null);
  };

  const handleDeleteFolder = (folder: ShortlistFolder) => {
    Alert.alert(
      'Delete Folder',
      `Are you sure you want to delete "${folder.id}"? This will not delete the notes.`,
      [
        { text: 'Cancel', style: 'cancel' },
        {
          text: 'Delete',
          style: 'destructive',
          onPress: async () => {
            if (!user) return;
            try {
              await deleteShortlist(user.uid, folder.id);
            } catch (err: any) {
              Alert.alert('Error', err.message || 'Failed to delete folder');
            }
          },
        },
      ]
    );
  };

  const handleFolderPress = (folder: ShortlistFolder) => {
    navigation.navigate('FolderDetail', {
      folderId: folder.id,
      folderName: folder.id,
    });
  };

  const handleEditFolder = (folder: ShortlistFolder) => {
    setEditingFolder(folder);
    setShowCreateSheet(true);
  };

  if (isLoading) {
    return <LoadingSpinner />;
  }

  if (error) {
    return (
      <SafeAreaView style={styles.container}>
        <ErrorMessage
          message={error}
          onRetry={() => {
            setError(null);
            setIsLoading(true);
          }}
        />
      </SafeAreaView>
    );
  }

  return (
    <SafeAreaView style={styles.container}>
      <View style={styles.header}>
        <Text style={styles.title}>ShortList</Text>
        <TouchableOpacity
          style={styles.addButton}
          onPress={() => {
            setEditingFolder(null);
            setShowCreateSheet(true);
          }}
        >
          <Icon name="folder-plus" size={24} color="#FFFFFF" />
        </TouchableOpacity>
      </View>

      {folders.length === 0 ? (
        <View style={styles.emptyContainer}>
          <Icon name="folder-outline" size={64} color="#666666" />
          <Text style={styles.emptyText}>No folders yet</Text>
          <Text style={styles.emptySubtext}>
            Create folders to organize your favorite notes
          </Text>
          <TouchableOpacity
            style={styles.createButton}
            onPress={() => setShowCreateSheet(true)}
          >
            <Text style={styles.createButtonText}>+ Create Folder</Text>
          </TouchableOpacity>
        </View>
      ) : (
        <ScrollView style={styles.foldersList}>
          {folders.map((folder) => (
            <ShortlistFolderCard
              key={folder.id}
              folder={folder}
              onPress={() => handleFolderPress(folder)}
              onEdit={() => handleEditFolder(folder)}
              onDelete={() => handleDeleteFolder(folder)}
            />
          ))}
        </ScrollView>
      )}

      <CreateFolderSheet
        visible={showCreateSheet}
        existingFolderNames={folders.map((f) => f.id)}
        onClose={() => {
          setShowCreateSheet(false);
          setEditingFolder(null);
        }}
        onCreateFolder={editingFolder ? handleRenameFolder : handleCreateFolder}
        initialName={editingFolder?.id || ''}
        isEditing={!!editingFolder}
      />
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
    fontSize: 24,
    fontWeight: 'bold',
    color: '#FFFFFF',
  },
  addButton: {
    padding: 4,
  },
  foldersList: {
    flex: 1,
    padding: 16,
  },
  emptyContainer: {
    flex: 1,
    alignItems: 'center',
    justifyContent: 'center',
    padding: 32,
  },
  emptyText: {
    color: '#FFFFFF',
    fontSize: 20,
    fontWeight: '600',
    marginTop: 16,
    marginBottom: 8,
  },
  emptySubtext: {
    color: '#666666',
    fontSize: 16,
    textAlign: 'center',
    marginBottom: 32,
  },
  createButton: {
    backgroundColor: '#FFFFFF',
    paddingHorizontal: 24,
    paddingVertical: 12,
    borderRadius: 24,
  },
  createButtonText: {
    color: '#000000',
    fontSize: 16,
    fontWeight: '600',
  },
});

export default ShortListScreen;
