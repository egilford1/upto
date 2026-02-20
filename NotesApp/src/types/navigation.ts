import { NavigatorScreenParams } from '@react-navigation/native';
import { DeepLinkParams } from './models';

export type RootStackParamList = {
  Onboarding: undefined;
  SignIn: undefined;
  MainTabs: NavigatorScreenParams<MainTabParamList>;
  AddNote: DeepLinkParams | undefined;
  NoteDetail: { noteId: string };
  FolderDetail: { folderId: string; folderName: string };
};

export type MainTabParamList = {
  Notes: undefined;
  ShortList: undefined;
  Coaching: undefined;
};

declare global {
  namespace ReactNavigation {
    interface RootParamList extends RootStackParamList {}
  }
}
