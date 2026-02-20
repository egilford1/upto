import React from 'react';
import { View, Text, TouchableOpacity, StyleSheet } from 'react-native';
import Icon from 'react-native-vector-icons/MaterialCommunityIcons';
import { ShortlistFolder } from '../../types/models';

interface ShortlistFolderCardProps {
  folder: ShortlistFolder;
  onPress: () => void;
  onEdit: () => void;
  onDelete: () => void;
}

const ShortlistFolderCard: React.FC<ShortlistFolderCardProps> = ({
  folder,
  onPress,
  onEdit,
  onDelete,
}) => {
  return (
    <TouchableOpacity style={styles.card} onPress={onPress}>
      <View style={styles.iconContainer}>
        <Icon name="folder" size={32} color="#FFD700" />
      </View>
      
      <View style={styles.content}>
        <Text style={styles.folderName}>{folder.id}</Text>
        <Text style={styles.noteCount}>
          {folder.noteIds.length} {folder.noteIds.length === 1 ? 'note' : 'notes'}
        </Text>
      </View>

      <View style={styles.actions}>
        <TouchableOpacity onPress={onEdit} style={styles.actionButton}>
          <Icon name="pencil" size={20} color="#FFFFFF" />
        </TouchableOpacity>
        <TouchableOpacity onPress={onDelete} style={styles.actionButton}>
          <Icon name="delete" size={20} color="#FF0000" />
        </TouchableOpacity>
      </View>
    </TouchableOpacity>
  );
};

const styles = StyleSheet.create({
  card: {
    flexDirection: 'row',
    alignItems: 'center',
    backgroundColor: '#1A1A1A',
    borderRadius: 12,
    padding: 16,
    marginBottom: 12,
    borderWidth: 1,
    borderColor: '#333333',
  },
  iconContainer: {
    marginRight: 16,
  },
  content: {
    flex: 1,
  },
  folderName: {
    color: '#FFFFFF',
    fontSize: 18,
    fontWeight: '600',
    marginBottom: 4,
  },
  noteCount: {
    color: '#808080',
    fontSize: 14,
  },
  actions: {
    flexDirection: 'row',
    gap: 12,
  },
  actionButton: {
    padding: 4,
  },
});

export default ShortlistFolderCard;
