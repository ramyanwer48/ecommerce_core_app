import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:local_auth/local_auth.dart';
import '../../../../core/routing/routes.dart';

class AuthGate extends StatefulWidget {
  const AuthGate({super.key});

  @override
  State<AuthGate> createState() => _AuthGateState();
}

class _AuthGateState extends State<AuthGate> {
  final LocalAuthentication _localAuth = LocalAuthentication();

  @override
  void initState() {
    super.initState();
    _checkGate();
  }

  Future<bool> _hasAvailableBiometrics() async {
    try {
      final canCheck = await _localAuth.canCheckBiometrics;
      final isSupported = await _localAuth.isDeviceSupported();
      if (!canCheck || !isSupported) return false;
      final available = await _localAuth.getAvailableBiometrics();
      return available.isNotEmpty;
    } catch (e) {
      debugPrint("Biometric Capability Error: $e");
      return false;
    }
  }

  Future<void> _showBiometricRetryDialog(SharedPreferences prefs) async {
    if (!mounted) return;
    const Color primaryNavy = Color(0xFF0D1B2A);
    final Color brandOrange = Colors.orange.shade600;

    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          backgroundColor: Colors.white,
          surfaceTintColor: Colors.white,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          title: Column(
            children: [
              Icon(Icons.fingerprint, size: 56, color: brandOrange),
              const SizedBox(height: 12),
              const Text(
                'تأكيد البصمة',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: primaryNavy,
                  fontWeight: FontWeight.bold,
                  fontSize: 20,
                  fontFamily: 'Cairo',
                ),
              ),
            ],
          ),
          content: const Text(
            'لم يتم التحقق من البصمة. يمكنك المحاولة مرة أخرى أو تسجيل الخروج للدخول بحساب آخر.',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: Colors.black87,
              height: 1.5,
              fontSize: 14,
              fontFamily: 'Cairo',
            ),
          ),
          actionsAlignment: MainAxisAlignment.spaceEvenly,
          actions: [
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: brandOrange,
                foregroundColor: Colors.white,
                elevation: 0,
                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
              ),
              onPressed: () {
                Navigator.pop(dialogContext);
                _checkGate();
              },
              child: const Text(
                'إعادة المحاولة',
                style: TextStyle(fontWeight: FontWeight.bold, fontFamily: 'Cairo'),
              ),
            ),
            TextButton(
              onPressed: () async {
                await prefs.setBool('isBiometricEnabled', false);
                await FirebaseAuth.instance.signOut();
                if (dialogContext.mounted) Navigator.pop(dialogContext);
                if (mounted) context.go(Routes.login);
              },
              child: const Text(
                'تسجيل الخروج',
                style: TextStyle(
                  color: Colors.redAccent,
                  fontWeight: FontWeight.bold,
                  fontFamily: 'Cairo',
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _checkGate() async {
    await Future.delayed(Duration.zero);

    // 1. هل المستخدم مسجل دخول؟ (مع انتظار استعادة الجلسة بأمان)
    final user = FirebaseAuth.instance.currentUser ??
        await FirebaseAuth.instance.authStateChanges().first;
    if (user == null) {
      if (mounted) context.go(Routes.login);
      return;
    }

    // 2. التحقق من إعدادات البصمة
    final prefs = await SharedPreferences.getInstance();
    final isBiometricEnabled = prefs.getBool('isBiometricEnabled') ?? false;

    if (isBiometricEnabled) {
      final hasBiometrics = await _hasAvailableBiometrics();

      if (!hasBiometrics) {
        // الجهاز لا يدعم البصمة أو لا توجد بصمة مسجلة: نلغي التفعيل تلقائياً وندخل مباشرة
        await prefs.setBool('isBiometricEnabled', false);
      } else {
        bool authenticated = false;
        try {
          authenticated = await _localAuth.authenticate(
            localizedReason: 'قم بتأكيد البصمة للدخول إلى النظام',
          );
        } catch (e) {
          debugPrint("Biometric Error: $e");
        }

        // لو لم تنجح البصمة، نتيح إعادة المحاولة بدون تسجيل خروج إجباري مفاجئ
        if (!authenticated) {
          await _showBiometricRetryDialog(prefs);
          return;
        }
      }
    }

    // 3. قراءة الصلاحية والتوجيه
    try {
      final doc = await FirebaseFirestore.instance.collection('users').doc(user.uid).get();
      if (mounted) {
        if (doc.exists) {
          final data = doc.data();
          final String role = data?['role'] ?? 'customer';

          // 👈 التعديل تم هنا: توجيه الجميع لـ mainLayout بدلاً من home
          if (role == 'admin') {
            context.go(Routes.mainLayout);
          } else if (role == 'accountant') {
            context.go(Routes.adminOrders);
          } else if (role == 'warehouse') {
            context.go(Routes.mainLayout);
          } else {
            context.go(Routes.mainLayout); // 👈 للعميل العادي أيضاً
          }
        } else {
          context.go(Routes.mainLayout); // 👈 في حالة عدم وجود دور محدد
        }
      }
    } catch (e) {
      debugPrint("Firestore Error: $e");
      if (mounted) context.go(Routes.mainLayout); // 👈 توجيه احتياطي عند حدوث خطأ
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      body: SizedBox(
        width: double.infinity,
        height: double.infinity,
        child: Image.asset(
          'assets/images/splash_screen.png',
          fit: BoxFit.cover,
        ),
      ),
    );
  }
}