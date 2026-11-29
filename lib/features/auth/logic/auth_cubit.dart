import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import '../../../core/localization/locale_cubit.dart';
import '../data/repos/auth_repo.dart';
import 'auth_state.dart';

class AuthCubit extends Cubit<AuthState> {
  final AuthRepo _authRepo;

  AuthCubit(this._authRepo) : super(AuthInitial());

  // الدومين المعتمد لتحويل رقم موبايل العميل إلى بريد مصادقة تلقائي
  static const String phoneEmailDomain = '@ramystoreerp.com';

  // متحكمات النصوص (Controllers)
  TextEditingController nameController = TextEditingController();
  TextEditingController emailController = TextEditingController();
  TextEditingController passwordController = TextEditingController();

  // نموذج للتحقق من صحة الإدخالات (Form Key)
  final formKey = GlobalKey<FormState>();

  // تنظيف رقم الموبايل وتحويل الأرقام العربية لإنجليزية ومعالجة كود مصر (+20)
  static String cleanEgyptianPhone(String input) {
    const arabicDigits = ['٠', '١', '٢', '٣', '٤', '٥', '٦', '٧', '٨', '٩'];
    const persianDigits = ['۰', '۱', '۲', '۳', '۴', '۵', '۶', '۷', '۸', '۹'];

    String cleaned = input.trim();
    for (int i = 0; i < 10; i++) {
      cleaned = cleaned.replaceAll(arabicDigits[i], '$i');
      cleaned = cleaned.replaceAll(persianDigits[i], '$i');
    }

    cleaned = cleaned.replaceAll(RegExp(r'[\s\-\(\)]'), '');

    if (cleaned.startsWith('+20') && cleaned.length == 13) {
      cleaned = '0${cleaned.substring(3)}';
    } else if (cleaned.startsWith('0020') && cleaned.length == 14) {
      cleaned = '0${cleaned.substring(4)}';
    } else if (cleaned.startsWith('20') && cleaned.length == 12) {
      cleaned = '0${cleaned.substring(2)}';
    }

    return cleaned;
  }

  // التحقق الصارم من أن الرقم موبايل مصري صحيح 100% (11 رقم يبدأ بـ 010/011/012/015)
  static bool isValidEgyptianPhone(String input) {
    final cleaned = cleanEgyptianPhone(input);
    return RegExp(r'^01[0125][0-9]{8}$').hasMatch(cleaned);
  }

  // التحقق من صحة صيغة البريد الإلكتروني في حال اختار المستخدم التسجيل بإيميل كامل
  static bool isValidEmail(String input) {
    return RegExp(r'^[\w\.\-]+@([\w\-]+\.)+[a-zA-Z]{2,}$').hasMatch(input.trim());
  }

  // تجهيز المعرف للدخول: إذا كان إيميل يمر كما هو، وإلا يضاف له الدومين تلقائياً
  static String formatLoginIdentifierToEmail(String input) {
    final trimmed = input.trim();
    if (trimmed.contains('@')) {
      return trimmed;
    }
    final cleanPhone = cleanEgyptianPhone(trimmed);
    return '$cleanPhone$phoneEmailDomain';
  }

  // 🌟 دالة لترجمة أخطاء الفاير بيز لرسائل شيك ومفهومة للعميل باللغتين بدون إظهار أي تفاصيل تقنية
  String _getFriendlyErrorMessage(String error) {
    final bool isArabic = LocaleCubit.currentIsArabic;
    final lowerError = error.toLowerCase();

    if (lowerError.contains('network-request-failed') ||
        lowerError.contains('host lookup') ||
        lowerError.contains('socket') ||
        lowerError.contains('network_error')) {
      return isArabic
          ? 'يبدو أنك غير متصل بالإنترنت. تأكد من جودة الشبكة والمحاولة مرة أخرى.'
          : 'It looks like you are not connected to the internet. Please check your connection and try again.';
    } else if (lowerError.contains('invalid-credential') ||
        lowerError.contains('wrong-password') ||
        lowerError.contains('user-not-found')) {
      return isArabic
          ? 'رقم الموبايل أو البريد الإلكتروني أو كلمة المرور غير صحيحة، يرجى التأكد والمحاولة مجدداً.'
          : 'Incorrect phone number, email, or password. Please check your details and try again.';
    } else if (lowerError.contains('email-already-in-use') ||
        lowerError.contains('account-exists-with-different-credential')) {
      return isArabic
          ? 'رقم الموبايل أو البريد الإلكتروني مسجل لدينا بالفعل، يرجى تسجيل الدخول.'
          : 'This phone number or email is already registered. Please sign in instead.';
    } else if (lowerError.contains('weak-password')) {
      return isArabic
          ? 'كلمة المرور ضعيفة، يرجى اختيار كلمة مرور أقوى لا تقل عن 6 أحرف أو أرقام.'
          : 'Password is too weak. Please choose a stronger password of at least 6 characters.';
    } else if (lowerError.contains('invalid-email')) {
      return isArabic
          ? 'صيغة رقم الموبايل أو البريد الإلكتروني غير صحيحة، يرجى التأكد والمحاولة مجدداً.'
          : 'Invalid phone number or email format. Please check and try again.';
    } else if (lowerError.contains('user-disabled')) {
      return isArabic
          ? 'تم إيقاف هذا الحساب، يرجى التواصل مع خدمة العملاء للمساعدة.'
          : 'This account has been disabled. Please contact customer support for help.';
    } else if (lowerError.contains('too-many-requests')) {
      return isArabic
          ? 'تم إيقاف المحاولات مؤقتاً بسبب كثرة المحاولات الخاطئة. يرجى المحاولة لاحقاً.'
          : 'Too many failed attempts. Please wait a while and try again later.';
    }
    // أي خطأ تقني آخر من السيرفر لا يظهر نصه للعميل أبداً
    return isArabic
        ? 'عذراً، حدثت مشكلة مؤقتة أثناء تنفيذ طلبك. يرجى المحاولة مرة أخرى بعد قليل.'
        : 'Sorry, a temporary issue occurred while processing your request. Please try again shortly.';
  }

  // جلب توكن الإشعارات بشكل آمن دون تعطيل المصادقة إذا فشل
  Future<String?> _safeGetFcmToken() async {
    try {
      return await FirebaseMessaging.instance.getToken();
    } catch (e) {
      debugPrint('FCM Token Warning: $e');
      return null;
    }
  }

  Future<void> emitLoginStates() async {
    emit(AuthLoading());
    try {
      final String? fcmToken = await _safeGetFcmToken();
      final String formattedEmail = formatLoginIdentifierToEmail(emailController.text);

      final response = await _authRepo.login(
        email: formattedEmail,
        password: passwordController.text,
        fcmToken: fcmToken,
      );

      if (response != null) {
        emit(AuthSuccess());
      }
    } catch (e) {
      debugPrint('Login Error: $e');
      emit(AuthFailure(_getFriendlyErrorMessage(e.toString())));
    }
  }

  Future<void> emitGoogleLoginStates() async {
    emit(AuthLoading());
    try {
      final String? fcmToken = await _safeGetFcmToken();
      final response = await _authRepo.signInWithGoogle(fcmToken: fcmToken);

      if (response != null) {
        emit(AuthSuccess());
      } else {
        // في حالة إلغاء المستخدم لنافذة اختيار حساب جوجل
        emit(AuthInitial());
      }
    } catch (e) {
      debugPrint('Google Login Error: $e');
      emit(AuthFailure(_getFriendlyErrorMessage(e.toString())));
    }
  }

  Future<void> emitSignUpStates() async {
    emit(AuthLoading());
    try {
      final String? fcmToken = await _safeGetFcmToken();
      final String rawInput = emailController.text.trim();

      final String finalEmail;
      final String finalPhone;

      if (rawInput.contains('@')) {
        finalEmail = rawInput;
        finalPhone = '';
      } else {
        finalPhone = cleanEgyptianPhone(rawInput);
        finalEmail = '$finalPhone$phoneEmailDomain';
      }

      final response = await _authRepo.signUp(
        name: nameController.text.trim(),
        email: finalEmail,
        phone: finalPhone,
        password: passwordController.text,
        fcmToken: fcmToken,
      );

      if (response != null) {
        emit(AuthSuccess());
      }
    } catch (e) {
      debugPrint('SignUp Error: $e');
      emit(AuthFailure(_getFriendlyErrorMessage(e.toString())));
    }
  }

  @override
  Future<void> close() {
    nameController.dispose();
    emailController.dispose();
    passwordController.dispose();
    return super.close();
  }
}