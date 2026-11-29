import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher/url_launcher.dart';
import '../localization/locale_cubit.dart';

class AppUpdateService {
  static bool _checkedThisSession = false;

  static const Color _brandNavy = Color(0xFF0B1E3F);
  static const Color _navyDeep = Color(0xFF0A1422);
  static const Color _brandOrange = Color(0xFFFF9F0A);
  static const Color _lightOrangeTop = Color(0xFFFFFBF5);
  static const Color _lightOrangeBottom = Color(0xFFFFF1DC);

  /// 1. الاشتراك في قناة إشعارات التحديثات
  static Future<void> initUpdateNotifications() async {
    try {
      final messaging = FirebaseMessaging.instance;
      await messaging.requestPermission(
        alert: true,
        badge: true,
        sound: true,
      );
      await messaging.subscribeToTopic('app_updates');
      debugPrint('✅ Subscribed to app_updates topic');
    } catch (e) {
      debugPrint('⚠️ FCM topic subscription error: $e');
    }
  }

  /// 2. فحص وجود تحديث جديد من Firestore
  static Future<void> checkForUpdate(BuildContext context) async {
    if (_checkedThisSession) return;
    _checkedThisSession = true;

    try {
      final info = await PackageInfo.fromPlatform();
      final currentBuild = int.tryParse(info.buildNumber) ?? 0;

      final doc = await FirebaseFirestore.instance
          .collection('app_config')
          .doc('android')
          .get();

      if (!doc.exists || doc.data() == null) return;

      final data = doc.data()!;
      final latestBuild = (data['latest_build'] as num?)?.toInt() ?? 0;
      final apkUrl = (data['apk_url'] as String?)?.trim() ?? '';
      final forceUpdate = data['force_update'] as bool? ?? false;
      final String defaultNotes = context.mounted
          ? context.trRead(
        'يتوفر إصدار جديد يحتوي على تحسينات وإضافات مهمة.',
        'A new version is available with important improvements and features.',
      )
          : 'يتوفر إصدار جديد يحتوي على تحسينات وإضافات مهمة.';
      final String notesEn = (data['release_notes_en'] as String?)?.trim() ?? '';
      final String notesAr = (data['release_notes'] as String?)?.trim() ?? '';
      final bool isArabic = context.mounted ? context.isArabicRead : true;
      final String notes = isArabic
          ? (notesAr.isNotEmpty ? notesAr : defaultNotes)
          : (notesEn.isNotEmpty ? notesEn : (notesAr.isNotEmpty ? notesAr : defaultNotes));

      if (latestBuild > currentBuild && apkUrl.isNotEmpty && context.mounted) {
        await _showUpdateDialog(
          context,
          latestBuild: latestBuild,
          apkUrl: apkUrl,
          forceUpdate: forceUpdate,
          notes: notes,
        );
      }
    } catch (e) {
      _checkedThisSession = false;
      debugPrint('⚠️ Update check error: $e');
    }
  }

  static Future<void> _showUpdateDialog(
      BuildContext context, {
        required int latestBuild,
        required String apkUrl,
        required bool forceUpdate,
        required String notes,
      }) async {
    final bool isArabic = context.isArabicRead;
    final String formattedBuild = context.fmtNum(latestBuild);

    await showDialog<void>(
      context: context,
      useRootNavigator: true,
      barrierDismissible: false,
      barrierColor: Colors.black.withValues(alpha: 0.72),
      builder: (dialogContext) => PopScope(
        canPop: !forceUpdate,
        child: Directionality(
          textDirection: isArabic ? TextDirection.rtl : TextDirection.ltr,
          child: Dialog(
            backgroundColor: Colors.transparent,
            elevation: 0,
            insetPadding: const EdgeInsets.symmetric(horizontal: 26),
            child: Container(
              padding: const EdgeInsets.fromLTRB(22, 26, 22, 20),
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [_lightOrangeTop, _lightOrangeBottom],
                ),
                borderRadius: BorderRadius.circular(24),
                border: Border.all(
                  color: _brandOrange,
                  width: 1.8,
                ),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.45),
                    blurRadius: 24,
                    offset: const Offset(0, 10),
                  ),
                ],
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 68,
                    height: 68,
                    decoration: BoxDecoration(
                      color: _brandOrange.withValues(alpha: 0.16),
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: _brandOrange,
                        width: 1.8,
                      ),
                    ),
                    child: const Icon(
                      Icons.system_update_rounded,
                      color: _brandNavy,
                      size: 36,
                    ),
                  ),
                  const SizedBox(height: 14),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: _brandNavy,
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(
                        color: _brandOrange.withValues(alpha: 0.7),
                      ),
                    ),
                    child: Text(
                      isArabic
                          ? 'إصدار جديد • Build $formattedBuild'
                          : 'New Release • Build $formattedBuild',
                      style: const TextStyle(
                        color: _brandOrange,
                        fontSize: 12.5,
                        fontWeight: FontWeight.bold,
                        fontFamily: 'Cairo',
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    forceUpdate
                        ? (isArabic
                        ? 'تحديث إجباري مطلوب'
                        : 'Mandatory Update Required')
                        : (isArabic
                        ? 'تحديث جديد متاح للتطبيق'
                        : 'A New Update is Available'),
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: _brandNavy,
                      fontSize: 19.5,
                      fontWeight: FontWeight.bold,
                      fontFamily: 'Cairo',
                    ),
                  ),
                  const SizedBox(height: 12),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 12,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.82),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: _brandOrange.withValues(alpha: 0.45),
                      ),
                    ),
                    child: Text(
                      notes,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: _navyDeep,
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        height: 1.55,
                        fontFamily: 'Cairo',
                      ),
                    ),
                  ),
                  const SizedBox(height: 22),
                  SizedBox(
                    width: double.infinity,
                    height: 48,
                    child: ElevatedButton.icon(
                      onPressed: () async {
                        final uri = Uri.parse(apkUrl);
                        if (await canLaunchUrl(uri)) {
                          await launchUrl(
                            uri,
                            mode: LaunchMode.externalApplication,
                          );
                        }
                      },
                      style: ElevatedButton.styleFrom(
                        backgroundColor: _brandNavy,
                        foregroundColor: _brandOrange,
                        elevation: 0,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                          side: const BorderSide(
                            color: _brandOrange,
                            width: 1.4,
                          ),
                        ),
                      ),
                      icon: const Icon(Icons.download_rounded, size: 22),
                      label: Text(
                        isArabic ? 'تحديث الآن' : 'Update Now',
                        style: const TextStyle(
                          fontSize: 15.5,
                          fontWeight: FontWeight.bold,
                          fontFamily: 'Cairo',
                        ),
                      ),
                    ),
                  ),
                  if (!forceUpdate) ...[
                    const SizedBox(height: 10),
                    SizedBox(
                      width: double.infinity,
                      height: 42,
                      child: OutlinedButton(
                        onPressed: () => Navigator.of(dialogContext).pop(),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: _brandNavy,
                          side: BorderSide(
                            color: _brandNavy.withValues(alpha: 0.28),
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        child: Text(
                          isArabic ? 'لاحقاً' : 'Later',
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.bold,
                            fontFamily: 'Cairo',
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}