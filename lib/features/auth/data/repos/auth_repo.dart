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

  // تهيئة مكتبة Google Sign-In (v7) مرة واحدة فقط بأمان
  static Future<void> ensureGoogleSignInInitialized() async {
    if (!_isGoogleSignInInitialized) {
      await GoogleSignIn.instance.initialize();
      _isGoogleSignInInitialized = true;
    }
  }

  // تسجيل الخروج من حساب جوجل ليتمكن المستخدم من اختيار حساب آخر لاحقاً
  static Future<void> signOutGoogle() async {
    try {
      await ensureGoogleSignInInitialized();
      await GoogleSignIn.instance.signOut();
    } catch (e) {
      debugPrint('Google SignOut Warning: $e');
    }
  }

  // دالة تسجيل الدخول (مع تحديث توكن الإشعارات)
  Future<UserCredential?> login({required String email, required String password, String? fcmToken}) async {
    try {
      final userCredential = await _firebaseAuth.signInWithEmailAndPassword(
        email: email,
        password: password,
      );

      // تحديث توكن الإشعارات فقط لو العميل سجل دخول من جهاز جديد
      if (userCredential.user != null && fcmToken != null) {
        await _firestore.collection('users').doc(userCredential.user!.uid).set(
          {'fcmToken': fcmToken},
          SetOptions(merge: true),
        );
      }

      return userCredential;
    } catch (e) {
      debugPrint('Login Error: $e');
      throw Exception(e.toString());
    }
  }

  // دالة الدخول بحساب جوجل (Google Sign-In v7 + Firebase Auth)
  Future<UserCredential?> signInWithGoogle({String? fcmToken}) async {
    try {
      await ensureGoogleSignInInitialized();

      final GoogleSignInAccount googleUser = await GoogleSignIn.instance.authenticate();
      final String? idToken = googleUser.authentication.idToken;

      if (idToken == null || idToken.isEmpty) {
        throw Exception('google-id-token-missing');
      }

      final OAuthCredential credential = GoogleAuthProvider.credential(
        idToken: idToken,
      );

      final UserCredential userCredential = await _firebaseAuth.signInWithCredential(credential);
      final User? user = userCredential.user;

      if (user != null) {
        final docRef = _firestore.collection('users').doc(user.uid);
        final docSnapshot = await docRef.get();

        if (!docSnapshot.exists) {
          // مستخدم جديد: إنشاء مستند العميل بالصلاحية الافتراضية (customer)
          final userModel = UserModel(
            uid: user.uid,
            name: (user.displayName != null && user.displayName!.trim().isNotEmpty)
                ? user.displayName!.trim()
                : 'عميل جديد',
            email: user.email ?? '',
            phone: '',
          );

          final Map<String, dynamic> userData = userModel.toMap();
          if (fcmToken != null) userData['fcmToken'] = fcmToken;

          await docRef.set(userData);
        } else if (fcmToken != null) {
          // مستخدم موجود مسبقاً (أدمن / موظف / عميل): تحديث التوكن فقط بدون المساس بصلاحياته
          await docRef.set(
            {'fcmToken': fcmToken},
            SetOptions(merge: true),
          );
        }
      }

      return userCredential;
    } on GoogleSignInException catch (e) {
      if (e.code == GoogleSignInExceptionCode.canceled) {
        // المستخدم أغلق نافذة اختيار الحساب بنفسه (ليس خطأ)
        return null;
      }
      debugPrint('Google SignIn Exception: code=${e.code}, description=${e.description}');
      throw Exception(e.toString());
    } catch (e) {
      debugPrint('Google SignIn Error: $e');
      throw Exception(e.toString());
    }
  }

  // دالة إنشاء حساب جديد (مدمج فيها شغل الفايرستور والتوكن)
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
          // role: 'customer' // الصلاحية الافتراضية بتتضاف أوتوماتيك من الموديل
        );

        // إنشاء مستند المستخدم وحفظ التوكن
        Map<String, dynamic> userData = userModel.toMap();
        if (fcmToken != null) userData['fcmToken'] = fcmToken;

        await _firestore.collection('users').doc(userCredential.user!.uid).set(userData);
      }

      return userCredential;
    } catch (e) {
      debugPrint('SignUp Error: $e');
      throw Exception(e.toString());
    }
  }

  // دالة لجلب بيانات المستخدم لمعرفة صلاحيته (Role)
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