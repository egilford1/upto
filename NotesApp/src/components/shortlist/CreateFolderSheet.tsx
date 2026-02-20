import React, { useState } from 'react';
import {
  View,
  Text,
  TextInput,
  TouchableOpacity,
  StyleSheet,
  Modal,
  Alert,
  ActivityIndicator,
} from 'react-native';
import Icon from 'react-native-vector-icons/MaterialCommunityIcons';

interface CreateFolderSheetProps {
  visible: boolean;
  existingFolderNames: string[];
  onClose: () => void;
  onCreateFolder: (name: string) => Promise<void>;
  initialName?: string;
  isEditing?: boolean;
}

const CreateFolderSheet: React.FC<CreateFolderSheetProps> = ({
  visible,
  existingFolderNames,
  onClose,
  onCreateFolder,
  initialName = '',
  isEditing = false,
}) => {
  const [folderName, setFolderName] = useState(initialName);
  const [isLoading, setIsLoading] = useState(false);

  const handleCreate = async () => {
    const trimmedName = folderName.trim();

    if (!trimmedName) {
      Alert.alert('Error', 'Please enter a folder name');
      return;
    }

    if (!isEditing && existingFolderNames.includes(trimmedName)) {
      Alert.alert('Error', 'A folder with this name already exists');
      return;
    }

    try {
      setIsLoading(true);
      await onCreateFolder(trimmedName);
      setFolderName('');
      onClose();
    } catch (error: any) {
      Alert.alert('Error', error.message || 'Failed to create folder');
    } finally {
      setIsLoading(false);
    }
  };

  const handleClose = () => {
    setFolderName(initialName);
    onClose();
  };

  return (
    <Modal
      visible={visible}
      animationType="fade"
      transparent={true}
      onRequestClose={handleClose}
    >
      <View style={styles.overlay}>
        <View style={styles.container}>
          <View style={styles.header}>
            <Text style={styles.title}>
              {isEditing ? 'Rename Folder' : 'New Folder'}
            </Text>
            <TouchableOpacity onPress={handleClose}>
              <Icon name="close" size={24} color="#FFFFFF" />
            </TouchableOpacity>
          </View>

          <TextInput
            style={styles.input}
            placeholder="Folder name"
            placeholderTextColor="#666666"
            value={folderName}
            onChangeText={setFolderName}
            autoFocus
          />

          <View style={styles.buttonContainer}>
            <TouchableOpacity
              style={[styles.button, styles.cancelButton]}
              onPress={handleClose}
              disabled={isLoading}
            >
              <Text style={styles.cancelButtonText}>Cancel</Text>
            </TouchableOpacity>

            <TouchableOpacity
              style={[styles.button, styles.createButton]}
              onPress={handleCreate}
              disabled={isLoading}
            >
              {isLoading ? (
                <ActivityIndicator color="#000000" />
              ) : (
                <Text style={styles.createButtonText}>
                  {isEditing ? 'Rename' : 'Create'}
                </Text>
              )}
            </TouchableOpacity>
          </View>
        </View>
      </View>
    </Modal>
  );
};

const styles = StyleSheet.create({
  overlay: {
    flex: 1,
    backgroundColor: 'rgba(0, 0, 0, 0.8)',
    justifyContent: 'center',
    alignItems: 'center',
    padding: 20,
  },
  container: {
    backgroundColor: '#1A1A1A',
    borderRadius: 16,
    padding: 20,
    width: '100%',
    maxWidth: 400,
  },
  header: {
    flexDirection: 'row',
    justifyContent: 'space-between',
    alignItems: 'center',
    marginBottom: 20,
  },
  title: {
    color: '#FFFFFF',
    fontSize: 20,
    fontWeight: 'bold',
  },
  input: {
    backgroundColor: '#000000',
    borderRadius: 8,
    padding: 16,
    color: '#FFFFFF',
    fontSize: 16,
    marginBottom: 20,
    borderWidth: 1,
    borderColor: '#333333',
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
  },
  cancelButton: {
    backgroundColor: '#000000',
    borderWidth: 1,
    borderColor: '#333333',
  },
  cancelButtonText: {
    color: '#FFFFFF',
    fontSize: 16,
    fontWeight: '600',
  },
  createButton: {
    backgroundColor: '#FFFFFF',
  },
  createButtonText: {
    color: '#000000',
    fontSize: 16,
    fontWeight: '600',
  },
});

export default CreateFolderSheet;
