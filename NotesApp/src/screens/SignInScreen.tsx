import React, { useState } from 'react';
import {
  View,
  Text,
  StyleSheet,
  SafeAreaView,
  Alert,
  Platform,
  ActivityIndicator,
  TouchableOpacity,
} from 'react-native';
import { useAuth } from '../context/AuthContext';
import GoogleSignInButton from '../components/auth/GoogleSignInButton';
import AppleSignInButton from '../components/auth/AppleSignInButton';

const SignInScreen = () => {
  const { signInWithGoogle, signInWithApple, signInDemo } = useAuth();
  const [loading, setLoading] = useState(false);

  const handleGoogleSignIn = async () => {
    try {
      setLoading(true);
      await signInWithGoogle();
    } catch (error: any) {
      Alert.alert('Sign In Error', error.message || 'Failed to sign in with Google');
    } finally {
      setLoading(false);
    }
  };

  const handleAppleSignIn = async () => {
    try {
      setLoading(true);
      await signInWithApple();
    } catch (error: any) {
      Alert.alert('Sign In Error', error.message || 'Failed to sign in with Apple');
    } finally {
      setLoading(false);
    }
  };

  return (
    <SafeAreaView style={styles.container}>
      <View style={styles.content}>
        <Text style={styles.title}>Welcome to Upto</Text>
        <Text style={styles.subtitle}>Your personal note-taking companion</Text>
        
        {loading ? (
          <ActivityIndicator size="large" color="#FFFFFF" style={styles.loader} />
        ) : (
          <View style={styles.buttonContainer}>
            {Platform.OS === 'ios' && (
              <AppleSignInButton 
                onPress={handleAppleSignIn} 
                disabled={loading}
              />
            )}
            <GoogleSignInButton 
              onPress={handleGoogleSignIn} 
              disabled={loading}
            />
            
            <TouchableOpacity 
              style={styles.demoButton}
              onPress={signInDemo}
            >
              <Text style={styles.demoButtonText}>Continue in Demo Mode</Text>
            </TouchableOpacity>
          </View>
        )}
        
        <Text style={styles.footerText}>
          Sign in to sync your notes across devices
        </Text>
      </View>
    </SafeAreaView>
  );
};

const styles = StyleSheet.create({
  container: {
    flex: 1,
    backgroundColor: '#000000',
  },
  content: {
    flex: 1,
    justifyContent: 'center',
    alignItems: 'center',
    padding: 20,
  },
  title: {
    fontSize: 32,
    fontWeight: 'bold',
    color: '#FFFFFF',
    marginBottom: 10,
  },
  subtitle: {
    fontSize: 18,
    color: '#808080',
    marginBottom: 60,
    textAlign: 'center',
  },
  buttonContainer: {
    width: '100%',
    maxWidth: 300,
  },
  loader: {
    marginVertical: 40,
  },
  demoButton: {
    backgroundColor: '#333333',
    padding: 15,
    borderRadius: 8,
    marginTop: 20,
    borderWidth: 1,
    borderColor: '#555555',
  },
  demoButtonText: {
    color: '#FFFFFF',
    fontSize: 16,
    fontWeight: '600',
    textAlign: 'center',
  },
  footerText: {
    color: '#666666',
    fontSize: 14,
    marginTop: 40,
    textAlign: 'center',
  },
});

export default SignInScreen;
