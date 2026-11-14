import 'package:core/core.dart';
import 'package:firebase_auth/firebase_auth.dart';

/// The slice of `FirebaseAuth` the repository needs. Lets the repository be
/// tested without initialising Firebase.
abstract interface class FirebaseAuthGateway {
  /// Emits the signed-in user, or null when signed out. The first event
  /// arrives once the persisted session has been restored.
  Stream<AuthUser?> authStateChanges();

  /// Signs in to Firebase with a Google ID token.
  Future<AuthUser> signInWithGoogleIdToken(String idToken);

  /// Web only: signs in with `signInWithPopup(GoogleAuthProvider())`.
  Future<AuthUser> signInWithGooglePopup();

  /// Signs out of Firebase.
  Future<void> signOut();

  /// Shares the Firebase session through a keychain access group
  /// (iOS and macOS only).
  Future<void> useUserAccessGroup(String accessGroup);
}

/// Maps a Firebase [User] to the app's [AuthUser].
AuthUser authUserFromFirebase(User user) =>
    AuthUser(uid: user.uid, email: user.email, displayName: user.displayName);

/// [FirebaseAuthGateway] backed by the real `FirebaseAuth`.
///
/// `FirebaseAuth.instance` is resolved lazily, so constructing this before
/// `Firebase.initializeApp` completes is safe.
class DefaultFirebaseAuthGateway implements FirebaseAuthGateway {
  /// Creates a gateway for [auth], or `FirebaseAuth.instance` when omitted.
  DefaultFirebaseAuthGateway({FirebaseAuth? auth}) : _auth = auth;

  final FirebaseAuth? _auth;

  FirebaseAuth get _firebase => _auth ?? FirebaseAuth.instance;

  @override
  Stream<AuthUser?> authStateChanges() => _firebase.authStateChanges().map(
    (user) => user == null ? null : authUserFromFirebase(user),
  );

  @override
  Future<AuthUser> signInWithGoogleIdToken(String idToken) async {
    final credential = await _firebase.signInWithCredential(
      GoogleAuthProvider.credential(idToken: idToken),
    );
    final user = credential.user;
    if (user == null) {
      throw StateError('Firebase returned no user for the Google credential');
    }
    return authUserFromFirebase(user);
  }

  @override
  Future<AuthUser> signInWithGooglePopup() async {
    final credential = await _firebase.signInWithPopup(GoogleAuthProvider());
    final user = credential.user;
    if (user == null) {
      throw StateError('Firebase returned no user for the Google popup');
    }
    return authUserFromFirebase(user);
  }

  @override
  Future<void> signOut() => _firebase.signOut();

  @override
  Future<void> useUserAccessGroup(String accessGroup) =>
      _firebase.setSettings(userAccessGroup: accessGroup);
}
