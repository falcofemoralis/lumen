import { AppState } from 'react-native';
import { equalCloudSyncData } from 'Util/CloudSync/equality';
import { PLAYER_SCREEN } from 'Navigation/navigationRoutes';
import { navigationRef } from 'Util/Navigation';
import {
  createContext,
  ReactNode,
  useCallback,
  useContext,
  useEffect,
  useMemo,
  useRef,
  useState,
} from 'react';
import {
  GoogleOneTapSignIn,
  isErrorWithCode,
} from 'react-native-nitro-google-signin';

GoogleOneTapSignIn.configure({
  webClientId: '735472570565-j9cifmbous56ipdvc0b95v54d1hb23kb.apps.googleusercontent.com',
});

import { useNetworkContext } from './NetworkContext';
import {
  createLocalCloudBootstrapState,
  CloudSyncEnvelope,
  CloudSyncState,
  CloudSyncStatus,
  createEmptyCloudSyncState,
  getCloudSyncDeviceId,
  getCloudSyncReplicaFileName,
  getCloudSyncMetadata,
  loadCloudSyncState,
  mergeCloudSyncState,
  requestGoogleDriveScope,
  restoreCloudSyncState,
  saveCloudSyncState,
  subscribeCloudSync,
  updateCloudSyncMetadata,
  updateCloudFile,
  uploadCloudFile,
} from 'Util/CloudSync';
import {
  downloadCloudFile,
  findCloudSyncFiles,
} from 'Util/CloudSync/drive';
import {
  isValidCloudSyncEnvelope,
} from 'Util/CloudSync/validation';

const SYNC_DEBOUNCE_MS = 1500;
const REMOTE_SYNC_INTERVAL_MS = 30_000;

interface CloudSyncContextInterface extends CloudSyncStatus {
  connect: () => Promise<void>;
  disconnect: () => Promise<void>;
  syncNow: () => Promise<void>;
}

const CloudSyncContext = createContext<CloudSyncContextInterface>({
  connected: false,
  email: null,
  lastSyncAt: null,
  lastError: null,
  syncing: false,
  connect: async () => {},
  disconnect: async () => {},
  syncNow: async () => {},
});

const getCurrentGoogleUserEmail = (): string | null => {
  const user = GoogleOneTapSignIn.getCurrentUser();

  return user?.user?.email ?? null;
};

export const CloudSyncProvider = ({
  children,
}: {
  children: ReactNode;
}) => {
  const { isInternetAvailable } = useNetworkContext();

  const initialMetadata = getCloudSyncMetadata();

  const [connected, setConnected] = useState(false);
  const [email, setEmail] = useState<string | null>(null);
  const [lastSyncAt, setLastSyncAt] = useState<number | null>(
    initialMetadata.lastSyncAt
  );
  const [lastError, setLastError] = useState<string | null>(
    initialMetadata.lastError
  );
  const [syncing, setSyncing] = useState(false);

  const [authChecked, setAuthChecked] = useState(false);

  const syncTimeoutRef = useRef<ReturnType<typeof setTimeout> | null>(null);
  const syncInProgressRef = useRef(false);
  const pendingSyncRef = useRef(false);
  const syncGenerationRef = useRef(0);
  const syncNowRef = useRef<(background?: boolean) => Promise<void>>(async () => {});

  useEffect(() => {
    const currentUser = GoogleOneTapSignIn.getCurrentUser();

    if (!currentUser) {
      updateCloudSyncMetadata({
        connectedAccountEmail: null,
        syncEnabled: false,
      });

      setConnected(false);
      setEmail(null);
      setAuthChecked(true);
      return;
    }

    const currentEmail = currentUser.user.email;

    updateCloudSyncMetadata({
      connectedAccountEmail: currentEmail,
      syncEnabled: true,
    });

    setConnected(true);
    setEmail(currentEmail);
    setAuthChecked(true);
  }, []);

  const syncNow = useCallback(async (background = false) => {
    if (
      !isInternetAvailable ||
      syncInProgressRef.current ||
      !connected
    ) {
      return;
    }

    if (navigationRef.getCurrentRoute()?.name === PLAYER_SCREEN) {
      pendingSyncRef.current = true;
      return;
    }

    pendingSyncRef.current = false;
    syncInProgressRef.current = true;
    const syncGeneration = syncGenerationRef.current;
    if (!background) setSyncing(true);
    setLastError(null);

    const isSyncGenerationCurrent = (): boolean => {
      if (navigationRef.getCurrentRoute()?.name === PLAYER_SCREEN) {
        pendingSyncRef.current = true;
        return false;
      }
      return syncGenerationRef.current === syncGeneration;
    };

    try {
      const metadata = getCloudSyncMetadata();

      let mergedState =
        loadCloudSyncState() ?? createEmptyCloudSyncState();

      if (!metadata.localStateBootstrapped) {
        const bootstrapState = createLocalCloudBootstrapState();

        mergedState = mergeCloudSyncState(
          mergedState,
          bootstrapState,
        );
      }

      const MAX_SYNC_ATTEMPTS = 3;

      for (
        let attempt = 0;
        attempt < MAX_SYNC_ATTEMPTS;
        attempt += 1
      ) {
        if (!isSyncGenerationCurrent()) {
          return;
        }

        const remoteFiles = await findCloudSyncFiles();

        if (!isSyncGenerationCurrent()) {
          return;
        }

        let remoteMergedState: CloudSyncState | null = null;
        const remoteStates = new Map<string, CloudSyncState>();

        for (const remoteFile of remoteFiles) {
          const remote =
            await downloadCloudFile<unknown>(remoteFile.id);

          if (!isValidCloudSyncEnvelope(remote)) {
            throw new Error(
              `Google Drive file "${remoteFile.name}" is invalid or uses an unsupported schema version.`
            );
          }

          remoteStates.set(remoteFile.id, remote.payload);
          remoteMergedState = remoteMergedState
            ? mergeCloudSyncState(
                remoteMergedState,
                remote.payload,
              )
            : remote.payload;
        }

        if (remoteMergedState) {
          mergedState = mergeCloudSyncState(
            mergedState,
            remoteMergedState,
          );
        }

        const latestLocalState =
          loadCloudSyncState() ?? createEmptyCloudSyncState();

        mergedState = mergeCloudSyncState(
          mergedState,
          latestLocalState,
        );

        if (!isSyncGenerationCurrent()) {
          return;
        }

        const shouldRestoreMergedState =
          !equalCloudSyncData(mergedState, latestLocalState);

        if (shouldRestoreMergedState) {
          saveCloudSyncState(mergedState);
          restoreCloudSyncState(mergedState);
        }

        updateCloudSyncMetadata({
          localStateBootstrapped: true,
        });

        if (!isSyncGenerationCurrent()) {
          return;
        }

        const envelope: CloudSyncEnvelope = {
          type: 'sync',
          payload: mergedState,
        };

        const deviceId = getCloudSyncDeviceId();
        const replicaFileName =
          getCloudSyncReplicaFileName(deviceId);

        const replicaFiles = remoteFiles.filter(
          file => file.name === replicaFileName
        );

        if (replicaFiles.length > 0 && replicaFiles.every(file =>
          equalCloudSyncData(remoteStates.get(file.id), mergedState))) break;

        if (replicaFiles.length === 0) {
          await uploadCloudFile(
            replicaFileName,
            envelope,
          );
        } else {
          for (const replicaFile of replicaFiles) {
            await updateCloudFile(
              replicaFile.id,
              envelope,
            );
          }
        }

        if (!isSyncGenerationCurrent()) {
          return;
        }

        const verifiedFiles = await findCloudSyncFiles();

        if (verifiedFiles.length === 0) {
          throw new Error(
            `Google Drive Cloud Sync files disappeared during synchronization.`
          );
        }

        let verifiedMergedState: CloudSyncState | null = null;

        for (const verifiedFile of verifiedFiles) {
          const verifiedRemote =
            await downloadCloudFile<unknown>(
              verifiedFile.id,
            );

          if (!isValidCloudSyncEnvelope(verifiedRemote)) {
            throw new Error(
              `Google Drive file "${verifiedFile.name}" became invalid during synchronization.`
            );
          }

          verifiedMergedState = verifiedMergedState
            ? mergeCloudSyncState(
                verifiedMergedState,
                verifiedRemote.payload,
              )
            : verifiedRemote.payload;
        }

        if (!verifiedMergedState) {
          throw new Error(
            'Google Drive Cloud Sync could not be verified.'
          );
        }

        const latestLocalStateAfterVerification =
          loadCloudSyncState() ?? createEmptyCloudSyncState();

        const convergedState = mergeCloudSyncState(
          mergeCloudSyncState(
            mergedState,
            verifiedMergedState,
          ),
          latestLocalStateAfterVerification,
        );

        if (
          equalCloudSyncData(convergedState, mergedState)
        ) {
          mergedState = convergedState;
          break;
        }

        mergedState = convergedState;

        // A local mutation may have happened while Drive verification
        // was awaiting network responses. The latest local state is
        // merged above before deciding whether synchronization converged,
        // so an in-flight mutation cannot be overwritten by stale data.

        const shouldRestoreConvergedState =
          !equalCloudSyncData(convergedState, latestLocalStateAfterVerification);

        saveCloudSyncState(mergedState);

        if (shouldRestoreConvergedState) {
          restoreCloudSyncState(mergedState);
        }

        if (attempt === MAX_SYNC_ATTEMPTS - 1) {
          throw new Error(
            'Google Drive Cloud Sync changed repeatedly during synchronization.'
          );
        }
      }

      if (!isSyncGenerationCurrent()) {
        return;
      }

      const syncedAt = Date.now();

      updateCloudSyncMetadata({
        lastSyncAt: syncedAt,
        lastError: null,
      });

      setLastSyncAt(syncedAt);
      setLastError(null);
    } catch (error) {
      const message =
        error instanceof Error ? error.message : String(error);

      updateCloudSyncMetadata({
        lastError: message,
      });

      setLastError(message);
    } finally {
      syncInProgressRef.current = false;
      setSyncing(false);

      if (pendingSyncRef.current) {
        if (syncTimeoutRef.current) {
          clearTimeout(syncTimeoutRef.current);
        }

        syncTimeoutRef.current = setTimeout(() => {
          syncTimeoutRef.current = null;
          void syncNowRef.current();
        }, SYNC_DEBOUNCE_MS);
      }
    }
  }, [connected, isInternetAvailable]);

  syncNowRef.current = syncNow;

  const scheduleSync = useCallback(() => {
    pendingSyncRef.current = true;

    if (syncTimeoutRef.current) {
      clearTimeout(syncTimeoutRef.current);
    }

    syncTimeoutRef.current = setTimeout(() => {
      syncTimeoutRef.current = null;
      void syncNowRef.current();
    }, SYNC_DEBOUNCE_MS);
  }, []);

  useEffect(() => navigationRef.addListener('state', () => {
    if (pendingSyncRef.current && navigationRef.getCurrentRoute()?.name !== PLAYER_SCREEN) scheduleSync();
  }), [scheduleSync]);

  useEffect(() => {
    return subscribeCloudSync(event => {
      if (event.type === 'mutation' || event.type === 'flush') {
        scheduleSync();
      }
    });
  }, [scheduleSync]);

  useEffect(() => {
    if (!authChecked || !connected || !isInternetAvailable) {
      return;
    }

    void syncNow();
  }, [authChecked, connected, isInternetAvailable, syncNow]);

  useEffect(() => {
    if (!authChecked || !connected || !isInternetAvailable) return;
    const checkRemote = () => {
      if (AppState.currentState === 'active') void syncNowRef.current(true);
    };
    const interval = setInterval(checkRemote, REMOTE_SYNC_INTERVAL_MS);
    const subscription = AppState.addEventListener('change', state => {
      if (state === 'active') checkRemote();
    });
    return () => {
      clearInterval(interval);
      subscription.remove();
    };
  }, [authChecked, connected, isInternetAvailable]);

  useEffect(() => {
    return () => {
      if (syncTimeoutRef.current) {
        clearTimeout(syncTimeoutRef.current);
      }
    };
  }, []);

  const connect = useCallback(async () => {
    syncGenerationRef.current += 1;
    setLastError(null);

    try {
      console.log('[CloudSync] connect: start');

      console.log('[CloudSync] connect: checkPlayServices');
      await GoogleOneTapSignIn.checkPlayServices();
      console.log('[CloudSync] connect: checkPlayServices OK');

      console.log('[CloudSync] connect: signIn start');

      let response = await GoogleOneTapSignIn.signIn();

      console.log(
        '[CloudSync] connect: signIn response',
        response.type
      );

      if (response.type === 'noSavedCredentialFound') {
        console.log('[CloudSync] connect: createAccount start');

        response = await GoogleOneTapSignIn.createAccount();

        console.log(
          '[CloudSync] connect: createAccount response',
          response.type
        );
      }

      if (response.type === 'cancelled') {
        throw new Error('Google account sign-in was cancelled.');
      }

      if (response.type !== 'success') {
        throw new Error(
          `Google account sign-in failed: ${response.type}`
        );
      }

      console.log('[CloudSync] connect: Google sign-in OK');

      if (!response.data) {
        throw new Error('Google account sign-in returned no user data.');
      }

      const user = response.data.user;

      console.log(
        '[CloudSync] connect: signed in user',
        user.email
      );

      console.log('[CloudSync] connect: request Drive scope start');
      await requestGoogleDriveScope();
      console.log('[CloudSync] connect: request Drive scope OK');

      console.log('[CloudSync] connect: get account email start');
      const accountEmail =
        user.email ?? await getCurrentGoogleUserEmail();

      console.log('[CloudSync] connect: account email OK');

      updateCloudSyncMetadata({
        connectedAccountEmail: accountEmail,
        syncEnabled: true,
        lastError: null,
      });

      setConnected(true);
      setEmail(accountEmail);
      setLastError(null);

      if (isInternetAvailable) {
        setTimeout(() => {
          void syncNowRef.current();
        }, 0);
      }
    } catch (error) {
      console.error('[CloudSync] connect FAILED', error);

      if (error instanceof Error) {
        console.error(
          '[CloudSync] connect error message:',
          error.message,
        );
        console.error(
          '[CloudSync] connect error stack:',
          error.stack,
        );
      }

      const message =
        error instanceof Error ? error.message : String(error);

      updateCloudSyncMetadata({
        lastError: message,
      });

      setLastError(message);

      throw error;
    }
  }, [isInternetAvailable]);

  const disconnect = useCallback(async () => {
    syncGenerationRef.current += 1;
    pendingSyncRef.current = false;

    if (syncTimeoutRef.current) {
      clearTimeout(syncTimeoutRef.current);
      syncTimeoutRef.current = null;
    }

    try {
      await GoogleOneTapSignIn.signOut();
    } catch (error) {
      if (!isErrorWithCode(error)) {
        throw error;
      }
    }

    updateCloudSyncMetadata({
      connectedAccountEmail: null,
      syncEnabled: false,
      lastError: null,
    });

    setConnected(false);
    setEmail(null);
    setLastError(null);
  }, []);

  const value = useMemo(
    () => ({
      connected,
      email,
      lastSyncAt,
      lastError,
      syncing,
      connect,
      disconnect,
      syncNow,
    }),
    [
      connected,
      email,
      lastSyncAt,
      lastError,
      syncing,
      connect,
      disconnect,
      syncNow,
    ]
  );

  return (
    <CloudSyncContext.Provider value={ value }>
      { children }
    </CloudSyncContext.Provider>
  );
};

export const useCloudSyncContext = () => useContext(CloudSyncContext);
