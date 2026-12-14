import 'package:flutter/foundation.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:google_sign_in/google_sign_in.dart';
import '../models/user_model.dart';

class AuthRepo {
  final FirebaseAuth _firebaseAuth;
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;

  static bool _isGoogleSignInInitialized = false;

  AuthRepo(this._firebaseAuth);

  static Future<void> ensureGoogleSignInInitialized() async {
    if (!_isGoogleSignInInitialized) {
      await GoogleSignIn.instance.initialize();
      _isGoogleSignInInitialized = true;
    }
  }

  static Future<void> signOutGoogle() async {
    try {
      await ensureGoogleSignInInitialized();
      await GoogleSignIn.instance.signOut();
    } catch (e) {
      debugPrint('Google SignOut Warning: $e');
    }
  }

  /// مزامنة بيانات الهوية الأساسية (email/name/uid/fcmToken) بدون لمس role أو isAdmin
  Future<void> _syncUserBasicProfile({
    required User user,
    String? fallbackEmail,
    String? fallbackName,
    String? fcmToken,
  }) async {
    final docRef = _firestore.collection('users').doc(user.uid);
    final docSnap = await docRef.get();
    final Map<String, dynamic> existing =
    (docSnap.exists && docSnap.data() != null) ? docSnap.data()! : {};

    final String resolvedEmail = (user.email ?? fallbackEmail ?? '').trim();
    final Map<String, dynamic> payload = {
      'uid': user.uid,
      'updatedAt': FieldValue.serverTimestamp(),
    };

    if (resolvedEmail.isNotEmpty) {
      payload['email'] = resolvedEmail;
    }

    final String existingName = (existing['name'] ?? '').toString().trim();
    if (existingName.isEmpty) {
      final String candidateName = (fallbackName != null &&
          fallbackName.trim().isNotEmpty)
          ? fallbackName.trim()
          : (user.displayName != null && user.displayName!.trim().isNotEmpty)
          ? user.displayName!.trim()
          : (resolvedEmail.contains('@')
          ? resolvedEmail.split('@').first
          : 'عميل جديد');
      payload['name'] = candidateName;
    }

    if (!docSnap.exists) {
      payload['phone'] = (existing['phone'] ?? '').toString();
      payload['role'] = 'customer';
      payload['createdAt'] = FieldValue.serverTimestamp();
    }

    if (fcmToken != null && fcmToken.trim().isNotEmpty) {
      payload['fcmToken'] = fcmToken.trim();
    }

    await docRef.set(payload, SetOptions(merge: true));
  }

  Future<UserCredential?> login({
    required String email,
    required String password,
    String? fcmToken,
  }) async {
    try {
      final userCredential = await _firebaseAuth.signInWithEmailAndPassword(
        email: email,
        password: password,
      );

      if (userCredential.user != null) {
        await _syncUserBasicProfile(
          user: userCredential.user!,
          fallbackEmail: email,
          fcmToken: fcmToken,
        );
      }

      return userCredential;
    } catch (e) {
      debugPrint('Login Error: $e');
      throw Exception(e.toString());
    }
  }

  Future<UserCredential?> signInWithGoogle({String? fcmToken}) async {
    try {
      await ensureGoogleSignInInitialized();

      final GoogleSignInAccount googleUser =
      await GoogleSignIn.instance.authenticate();
      final String? idToken = googleUser.authentication.idToken;

      if (idToken == null || idToken.isEmpty) {
        throw Exception('google-id-token-missing');
      }

      final OAuthCredential credential = GoogleAuthProvider.credential(
        idToken: idToken,
      );

      final UserCredential userCredential =
      await _firebaseAuth.signInWithCredential(credential);
      final User? user = userCredential.user;

      if (user != null) {
        await _syncUserBasicProfile(
          user: user,
          fcmToken: fcmToken,
        );
      }

      return userCredential;
    } on GoogleSignInException catch (e) {
      if (e.code == GoogleSignInExceptionCode.canceled) {
        return null;
      }
      debugPrint(
        'Google SignIn Exception: code=${e.code}, description=${e.description}',
      );
      throw Exception(e.toString());
    } catch (e) {
      debugPrint('Google SignIn Error: $e');
      throw Exception(e.toString());
    }
  }

  Future<UserCredential?> signUp({
    required String name,
    required String email,
    required String password,
    String phone = '',
    String? fcmToken,
  }) async {
    try {
      final userCredential = await _firebaseAuth.createUserWithEmailAndPassword(
        email: email,
        password: password,
      );

      if (userCredential.user != null) {
        final userModel = UserModel(
          uid: userCredential.user!.uid,
          name: name.isNotEmpty ? name : 'عميل جديد',
          email: email,
          phone: phone,
        );

        final Map<String, dynamic> userData = userModel.toMap();
        if (fcmToken != null && fcmToken.trim().isNotEmpty) {
          userData['fcmToken'] = fcmToken.trim();
        }

        await _firestore
            .collection('users')
            .doc(userCredential.user!.uid)
            .set(userData);
      }

      return userCredential;
    } catch (e) {
      debugPrint('SignUp Error: $e');
      throw Exception(e.toString());
    }
  }

  Future<UserModel?> getUserData(String uid) async {
    try {
      final doc = await _firestore.collection('users').doc(uid).get();
      if (doc.exists && doc.data() != null) {
        return UserModel.fromMap(doc.data()!, doc.id);
      }
      return null;
    } catch (e) {
      debugPrint('Get User Data Error: $e');
      return null;
    }
  }
}