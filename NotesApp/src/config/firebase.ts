import auth from '@react-native-firebase/auth';
import firestore from '@react-native-firebase/firestore';

// Initialize Firebase
const firebaseConfig = {
  apiKey: "AIzaSyBieXB4pV9yPQNEzhh10j5TdCGU1p14ORI",
  authDomain: "conversationnotes-e34b2.firebaseapp.com",
  projectId: "conversationnotes-e34b2",
  storageBucket: "conversationnotes-e34b2.appspot.com",
  messagingSenderId: "882462184744",
  appId: "1:882462184744:ios:6c1dc06e726f0412e16c1d"
};

// Initialize Google Sign In
const googleSignInConfig = {
  webClientId: '882462184744-ama41jtb10gh1vp5alq5rjlsisu01qtn.apps.googleusercontent.com',
};

export { auth, firestore, googleSignInConfig }; 