import React, { useState, useEffect } from 'react';
import {
  View,
  Text,
  StyleSheet,
  ScrollView,
  TouchableOpacity,
  SafeAreaView,
} from 'react-native';
import { createMaterialTopTabNavigator } from '@react-navigation/material-top-tabs';
import { useAuth } from '../context/AuthContext';
import { fetchNotesRealtime } from '../services/firebase/firestoreService';
import { useNavigation } from '@react-navigation/native';
import { NativeStackNavigationProp } from '@react-navigation/native-stack';
import { RootStackParamList } from '../types/navigation';
import { Note, NoteTimeFilter } from '../types/models';
import LoadingSpinner from '../components/LoadingSpinner';
import ErrorMessage from '../components/ErrorMessage';
import Icon from 'react-native-vector-icons/MaterialCommunityIcons';

const Tab = createMaterialTopTabNavigator();
type NotesScreenNavigationProp = NativeStackNavigationProp<RootStackParamList, 'MainTabs'>;

interface NotesListProps {
  timeFilter: NoteTimeFilter;
}

const NotesList: React.FC<NotesListProps> = ({ timeFilter }) => {
  const { user } = useAuth();
  const navigation = useNavigation<NotesScreenNavigationProp>();
  const [notes, setNotes] = useState<Note[]>([]);
  const [isLoading, setIsLoading] = useState(true);
  const [error, setError] = useState<string | null>(null);

  useEffect(() => {
    if (!user) return;

    setIsLoading(true);
    setError(null);

    // Calculate time filter
    const getFilterDate = () => {
      const now = new Date();
      switch (timeFilter) {
        case 'Today':
          return new Date(now.setHours(0, 0, 0, 0));
        case 'Week':
          return new Date(now.setDate(now.getDate() - 7));
        case 'Month':
          return new Date(now.setMonth(now.getMonth() - 1));
        case 'Year':
          return new Date(now.setFullYear(now.getFullYear() - 1));
        case 'More':
          return new Date(0); // Beginning of time
        default:
          return new Date(0);
      }
    };

    const filterDate = getFilterDate();

    // Set up real-time listener
    const unsubscribe = fetchNotesRealtime(
      user.uid,
      undefined, // We'll filter client-side for more flexibility
      (fetchedNotes) => {
        // Filter notes based on time filter
        const filtered = fetchedNotes.filter((note) => {
          const noteDate = note.createdAt.toDate();
          return noteDate >= filterDate;
        });
        setNotes(filtered);
        setIsLoading(false);
      },
      (err) => {
        setError(err.message || 'Failed to load notes');
        setIsLoading(false);
      }
    );

    return () => unsubscribe();
  }, [user, timeFilter]);

  const handleNotePress = (noteId: string) => {
    navigation.navigate('NoteDetail', { noteId });
  };

  const handleAddNote = () => {
    navigation.navigate('AddNote');
  };

  if (isLoading) {
    return <LoadingSpinner />;
  }

  if (error) {
    return (
      <ErrorMessage
        message={error}
        onRetry={() => {
          setError(null);
          setIsLoading(true);
        }}
      />
    );
  }

  return (
    <View style={styles.listContainer}>
      {notes.length === 0 ? (
        <View style={styles.emptyContainer}>
          <Icon name="note-text-outline" size={64} color="#666666" />
          <Text style={styles.emptyText}>No notes for this time period</Text>
          <TouchableOpacity style={styles.addButton} onPress={handleAddNote}>
            <Text style={styles.addButtonText}>+ Add Your First Note</Text>
          </TouchableOpacity>
        </View>
      ) : (
        <>
          <ScrollView style={styles.notesList}>
            {notes.map((note) => (
              <TouchableOpacity
                key={note.id}
                style={styles.noteCard}
                onPress={() => handleNotePress(note.id)}
              >
                {note.photoURL && (
                  <View style={styles.noteImageContainer}>
                    <Icon name="image" size={20} color="#808080" />
                  </View>
                )}
                <View style={styles.noteContent}>
                  <View style={styles.noteHeader}>
                    <Text style={styles.noteCategory}>{note.selectedButton}</Text>
                    <Text style={styles.noteTimeFrame}>{note.timeFrame}</Text>
                  </View>
                  <Text style={styles.noteText} numberOfLines={3}>
                    {note.field1}
                  </Text>
                  <Text style={styles.noteDate}>
                    {note.createdAt.toDate().toLocaleDateString()}
                  </Text>
                </View>
              </TouchableOpacity>
            ))}
          </ScrollView>
          <TouchableOpacity style={styles.fabButton} onPress={handleAddNote}>
            <Icon name="plus" size={24} color="#000000" />
          </TouchableOpacity>
        </>
      )}
    </View>
  );
};

const NotesScreen = () => {
  const timeFrames: NoteTimeFilter[] = ['Today', 'Week', 'Month', 'Year', 'More'];

  return (
    <SafeAreaView style={styles.container}>
      <Tab.Navigator
        screenOptions={{
          tabBarStyle: styles.tabBar,
          tabBarIndicatorStyle: styles.tabIndicator,
          tabBarLabelStyle: styles.tabLabel,
          tabBarActiveTintColor: '#FFFFFF',
          tabBarInactiveTintColor: '#808080',
          tabBarPressColor: 'transparent',
          tabBarScrollEnabled: true,
        }}
      >
        {timeFrames.map((timeFrame) => (
          <Tab.Screen
            key={timeFrame}
            name={timeFrame}
            options={{
              tabBarLabel: timeFrame,
            }}
          >
            {() => <NotesList timeFilter={timeFrame} />}
          </Tab.Screen>
        ))}
      </Tab.Navigator>
    </SafeAreaView>
  );
};

const styles = StyleSheet.create({
  container: {
    flex: 1,
    backgroundColor: '#000000',
  },
  tabBar: {
    backgroundColor: '#000000',
    elevation: 0,
    shadowOpacity: 0,
  },
  tabIndicator: {
    backgroundColor: '#FFFFFF',
    height: 2,
  },
  tabLabel: {
    textTransform: 'none',
    fontSize: 16,
    fontWeight: '600',
  },
  listContainer: {
    flex: 1,
    backgroundColor: '#000000',
  },
  notesList: {
    flex: 1,
    padding: 16,
  },
  noteCard: {
    backgroundColor: '#1A1A1A',
    borderRadius: 12,
    padding: 16,
    marginBottom: 16,
    borderWidth: 1,
    borderColor: '#333333',
  },
  noteImageContainer: {
    marginBottom: 8,
  },
  noteContent: {
    flex: 1,
  },
  noteHeader: {
    flexDirection: 'row',
    justifyContent: 'space-between',
    marginBottom: 8,
  },
  noteCategory: {
    color: '#FFFFFF',
    fontSize: 14,
    fontWeight: '600',
    backgroundColor: '#333333',
    paddingHorizontal: 12,
    paddingVertical: 4,
    borderRadius: 12,
  },
  noteTimeFrame: {
    color: '#808080',
    fontSize: 12,
  },
  noteText: {
    color: '#CCCCCC',
    fontSize: 16,
    marginBottom: 8,
    lineHeight: 24,
  },
  noteDate: {
    color: '#666666',
    fontSize: 12,
  },
  emptyContainer: {
    flex: 1,
    alignItems: 'center',
    justifyContent: 'center',
    padding: 32,
  },
  emptyText: {
    color: '#666666',
    fontSize: 16,
    textAlign: 'center',
    marginTop: 16,
    marginBottom: 24,
  },
  addButton: {
    backgroundColor: '#FFFFFF',
    paddingHorizontal: 24,
    paddingVertical: 12,
    borderRadius: 24,
  },
  addButtonText: {
    color: '#000000',
    fontSize: 16,
    fontWeight: '600',
  },
  fabButton: {
    position: 'absolute',
    bottom: 20,
    right: 20,
    backgroundColor: '#FFFFFF',
    width: 56,
    height: 56,
    borderRadius: 28,
    alignItems: 'center',
    justifyContent: 'center',
    elevation: 4,
    shadowColor: '#000',
    shadowOffset: {
      width: 0,
      height: 2,
    },
    shadowOpacity: 0.25,
    shadowRadius: 3.84,
  },
});

export default NotesScreen;
