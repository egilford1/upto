import React from 'react';
import { View, Text, TouchableOpacity, StyleSheet } from 'react-native';
import { NoteCategory } from '../../types/models';

interface CategorySelectorProps {
  selectedCategory: NoteCategory;
  onSelectCategory: (category: NoteCategory) => void;
}

const CATEGORIES: NoteCategory[] = ['Story', 'To Do', 'Idea', 'Media', 'Games'];

const CategorySelector: React.FC<CategorySelectorProps> = ({ 
  selectedCategory, 
  onSelectCategory 
}) => {
  return (
    <View style={styles.container}>
      <Text style={styles.label}>Category</Text>
      <View style={styles.buttonContainer}>
        {CATEGORIES.map((category) => (
          <TouchableOpacity
            key={category}
            style={[
              styles.button,
              selectedCategory === category && styles.buttonSelected,
            ]}
            onPress={() => onSelectCategory(category)}
          >
            <Text
              style={[
                styles.buttonText,
                selectedCategory === category && styles.buttonTextSelected,
              ]}
            >
              {category}
            </Text>
          </TouchableOpacity>
        ))}
      </View>
    </View>
  );
};

const styles = StyleSheet.create({
  container: {
    marginBottom: 20,
  },
  label: {
    color: '#FFFFFF',
    fontSize: 16,
    fontWeight: '600',
    marginBottom: 12,
  },
  buttonContainer: {
    flexDirection: 'row',
    flexWrap: 'wrap',
    gap: 10,
  },
  button: {
    paddingHorizontal: 16,
    paddingVertical: 10,
    borderRadius: 20,
    backgroundColor: '#1A1A1A',
    borderWidth: 1,
    borderColor: '#333333',
  },
  buttonSelected: {
    backgroundColor: '#FFFFFF',
    borderColor: '#FFFFFF',
  },
  buttonText: {
    color: '#CCCCCC',
    fontSize: 14,
    fontWeight: '500',
  },
  buttonTextSelected: {
    color: '#000000',
    fontWeight: '600',
  },
});

export default CategorySelector;
