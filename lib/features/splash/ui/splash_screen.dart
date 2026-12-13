import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen> {
  static const Color _primaryNavy = Color(0xFF0D1B2A);
  static const Color _brandOrange = Color(0xFFFF9F0A);

  // قيمة فورية من أول مللي ثانية عشان الكبسولة تفضل ظاهرة طول فترة السبلاش
  String _versionLabel = 'v7';

  @override
  void initState() {
    super.initState();
    _loadLatestVersionFromFirebase();
    Future.delayed(const Duration(seconds: 3), () {
      if (mounted) {
        context.go('/auth-gate');
      }
    });
  }

  Future<void> _loadLatestVersionFromFirebase() async {
    try {
      final DocumentSnapshot doc = await FirebaseFirestore.instance
          .collection('app_config')
          .doc('android')
          .get();
      if (!mounted || !doc.exists || doc.data() is! Map) return;

      final Map data = doc.data() as Map;
      final String? versionName = data['version_name']?.toString().trim();
      final dynamic latestBuild = data['latest_build'];

      String resolved = '';
      if (versionName != null && versionName.isNotEmpty) {
        resolved = versionName.startsWith('v') || versionName.startsWith('V')
            ? versionName
            : 'v$versionName';
      } else if (latestBuild != null &&
          latestBuild.toString().trim().isNotEmpty) {
        resolved = 'v${latestBuild.toString().trim()}';
      }

      if (resolved.isNotEmpty && mounted && resolved != _versionLabel) {
        setState(() => _versionLabel = resolved);
      }
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      body: Stack(
        children: [
          // 1. صورة الخلفية الكاملة بالهوية البصرية
          SizedBox(
            width: double.infinity,
            height: double.infinity,
            child: Image.asset(
              'assets/images/splash_screen.png',
              fit: BoxFit.cover,
            ),
          ),

          // 2. خط التحميل البرتقالي الصافي (حركة من اليسار لليمين LTR)
          Align(
            alignment: const Alignment(0, 0.38),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 100),
              child: Directionality(
                textDirection: TextDirection.ltr,
                child: SizedBox(
                  height: 4,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: const LinearProgressIndicator(
                      backgroundColor: Colors.transparent,
                      valueColor: AlwaysStoppedAnimation<Color>(_brandOrange),
                    ),
                  ),
                ),
              ),
            ),
          ),

          // 3. كبسولة الفيرجن ثابتة من أول لحظة تحت RAMY ANWER
          Positioned(
            left: 0,
            right: 0,
            bottom: 112,
            child: Center(
              child: Directionality(
                textDirection: TextDirection.ltr,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(
                      color: _brandOrange.withValues(alpha: 0.85),
                      width: 1.2,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: _primaryNavy.withValues(alpha: 0.08),
                        blurRadius: 8,
                        offset: const Offset(0, 3),
                      ),
                    ],
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 7,
                        height: 7,
                        decoration: const BoxDecoration(
                          color: _brandOrange,
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 7),
                      Text(
                        'Version $_versionLabel',
                        style: const TextStyle(
                          color: _primaryNavy,
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.4,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}