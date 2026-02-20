import React from 'react';
import { createBottomTabNavigator } from '@react-navigation/bottom-tabs';
import { createNativeStackNavigator } from '@react-navigation/native-stack';
import { NavigationContainer } from '@react-navigation/native';
import Icon from 'react-native-vector-icons/MaterialCommunityIcons';
import { useAuth } from '../context/AuthContext';
import { RootStackParamList, MainTabParamList } from '../types/navigation';

// Import screens
import NotesScreen from '../screens/NotesScreen';
import ShortListScreen from '../screens/ShortListScreen';
import CoachingScreen from '../screens/CoachingScreen';
import SignInScreen from '../screens/SignInScreen';
import NoteDetailScreen from '../screens/NoteDetailScreen';
import AddNoteScreen from '../screens/AddNoteScreen';
import FolderDetailScreen from '../screens/FolderDetailScreen';

const Tab = createBottomTabNavigator<MainTabParamList>();
const Stack = createNativeStackNavigator<RootStackParamList>();

const MainTabs = () => {
  return (
    <Tab.Navigator
      screenOptions={{
        tabBarActiveTintColor: '#FFFFFF',
        tabBarInactiveTintColor: '#808080',
        tabBarStyle: {
          backgroundColor: '#000000',
        },
        headerStyle: {
          backgroundColor: '#000000',
        },
        headerTintColor: '#FFFFFF',
        headerTitleStyle: {
          fontWeight: 'bold',
        },
      }}
    >
      <Tab.Screen
        name="Notes"
        component={NotesScreen}
        options={{
          tabBarIcon: ({ color, size }) => (
            <Icon name="note-text" size={size} color={color} />
          ),
        }}
      />
      <Tab.Screen
        name="ShortList"
        component={ShortListScreen}
        options={{
          tabBarIcon: ({ color, size }) => (
            <Icon name="heart" size={size} color={color} />
          ),
        }}
      />
      <Tab.Screen
        name="Coaching"
        component={CoachingScreen}
        options={{
          tabBarIcon: ({ color, size }) => (
            <Icon name="message" size={size} color={color} />
          ),
        }}
      />
    </Tab.Navigator>
  );
};

const AppNavigator = () => {
  const { user } = useAuth();

  return (
    <NavigationContainer>
      <Stack.Navigator
        screenOptions={{
          headerShown: false,
          animation: 'slide_from_right',
          animationDuration: 200,
        }}
      >
        {user ? (
          <>
            <Stack.Screen name="MainTabs" component={MainTabs} />
            <Stack.Screen
              name="AddNote"
              component={AddNoteScreen}
              options={{
                headerShown: true,
                headerStyle: {
                  backgroundColor: '#000000',
                },
                headerTintColor: '#FFFFFF',
                headerTitle: '',
                presentation: 'modal',
                animation: 'slide_from_bottom',
                animationDuration: 300,
              }}
            />
            <Stack.Screen
              name="NoteDetail"
              component={NoteDetailScreen}
              options={{
                headerShown: true,
                headerStyle: {
                  backgroundColor: '#000000',
                },
                headerTintColor: '#FFFFFF',
                headerTitle: '',
                presentation: 'modal',
                animation: 'slide_from_bottom',
                animationDuration: 300,
              }}
            />
            <Stack.Screen
              name="FolderDetail"
              component={FolderDetailScreen}
              options={{
                headerShown: false,
                animation: 'slide_from_right',
                animationDuration: 200,
              }}
            />
          </>
        ) : (
          <Stack.Screen 
            name="SignIn" 
            component={SignInScreen}
            options={{
              animation: 'fade',
              animationDuration: 200,
            }}
          />
        )}
      </Stack.Navigator>
    </NavigationContainer>
  );
};

export default AppNavigator;
