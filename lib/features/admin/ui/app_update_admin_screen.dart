import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:package_info_plus/package_info_plus.dart';
import '../../../core/localization/locale_cubit.dart';

class AppUpdateAdminScreen extends StatefulWidget {
  const AppUpdateAdminScreen({super.key});

  @override
  State<AppUpdateAdminScreen> createState() => _AppUpdateAdminScreenState();
}

class _AppUpdateAdminScreenState extends State<AppUpdateAdminScreen> {
  static const String _defaultApkUrl =
      'https://github.com/ramyanwer48/ramy-store-downloads/releases/latest/download/RamyStoreERP.apk';

  static const Color _navyBg = Color(0xFF0A1422);
  static const Color _cardPetrol = Color(0xFF13283F);
  static const Color _petrolMid = Color(0xFF173652);
  static const Color _petrolLight = Color(0xFF214A6E);
  static const Color _borderPetrol = Color(0xFF2B5278);
  static const Color _brandOrange = Color(0xFFFF9F0A);

  final _buildController = TextEditingController();
  final _notesController = TextEditingController();
  final _urlController = TextEditingController();

  bool _isLoading = true;
  bool _isSaving = false;
  bool _isSendingNotification = false;
  bool _forceUpdate = false;
  bool _isUrlEditable = false;

  String _currentAppVersion = '...';
  int _currentDeviceBuild = 0;
  int? _publishedBuild;

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  @override
  void dispose() {
    _buildController.dispose();
    _notesController.dispose();
    _urlController.dispose();
    super.dispose();
  }

  Future<void> _loadData() async {
    try {
      final info = await PackageInfo.fromPlatform();
      _currentAppVersion = '${info.version}+${info.buildNumber}';
      _currentDeviceBuild = int.tryParse(info.buildNumber) ?? 4;

      final doc = await FirebaseFirestore.instance
          .collection('app_config')
          .doc('android')
          .get();

      if (doc.exists && doc.data() != null) {
        final data = doc.data()!;
        final latest =
            (data['latest_build'] as num?)?.toInt() ?? _currentDeviceBuild;
        _publishedBuild = latest;
        _buildController.text = latest.toString();
        _notesController.text = (data['release_notes'] as String?) ??
            'تحديث جديد يحتوي على تحسينات وإضافات مهمة.';
        _urlController.text = (data['apk_url'] as String?) ?? _defaultApkUrl;
        _forceUpdate = data['force_update'] as bool? ?? false;
      } else {
        _publishedBuild = null;
        _buildController.text = _currentDeviceBuild.toString();
        _notesController.text = 'تحديث جديد يحتوي على تحسينات وإضافات مهمة.';
        _urlController.text = _defaultApkUrl;
        _forceUpdate = false;
      }
    } catch (e) {
      if (mounted) {
        final bool isArabic = context.isArabicRead;
        _showStatusDialog(
          title: isArabic ? 'تعذر التحميل' : 'Load Failed',
          message: isArabic
              ? 'تعذر تحميل الإعدادات: $e'
              : 'Failed to load settings: $e',
          isError: true,
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  Future<void> _saveUpdateConfig() async {
    FocusScope.of(context).unfocus();
    final bool isArabic = context.isArabicRead;

    final buildNum = int.tryParse(_buildController.text.trim());
    final apkUrl = _urlController.text.trim();
    final notes = _notesController.text.trim();

    if (buildNum == null || buildNum <= 0) {
      await _showStatusDialog(
        title: isArabic ? 'تنبيه' : 'Notice',
        message: isArabic
            ? 'أدخل رقم بناء صحيح (مثل 4 أو 5)'
            : 'Enter a valid build number (e.g., 4 or 5)',
        isError: true,
      );
      return;
    }
    if (apkUrl.isEmpty || !apkUrl.startsWith('http')) {
      await _showStatusDialog(
        title: isArabic ? 'تنبيه' : 'Notice',
        message: isArabic
            ? 'تأكد من صحة رابط التحميل'
            : 'Please enter a valid download URL',
        isError: true,
      );
      return;
    }

    setState(() => _isSaving = true);

    try {
      await FirebaseFirestore.instance
          .collection('app_config')
          .doc('android')
          .set({
        'latest_build': buildNum,
        'apk_url': apkUrl,
        'force_update': _forceUpdate,
        'release_notes':
        notes.isEmpty ? 'يتوفر إصدار جديد من التطبيق.' : notes,
        'updated_at': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));

      if (mounted) {
        setState(() {
          _publishedBuild = buildNum;
          _isSaving = false;
        });
        await _showStatusDialog(
          title: isArabic
              ? 'تم الحفظ والنشر بنجاح'
              : 'Saved & Published Successfully',
          popScreenOnClose: false,
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isSaving = false);
        await _showStatusDialog(
          title: isArabic ? 'فشل الحفظ' : 'Save Failed',
          message: isArabic
              ? 'فشل الحفظ (تأكد إنك مسجل كأدمن): $e'
              : 'Save failed (make sure you are signed in as admin): $e',
          isError: true,
        );
      }
    } finally {
      if (mounted && _isSaving) {
        setState(() => _isSaving = false);
      }
    }
  }

  Future<void> _sendUpdateNotification() async {
    FocusScope.of(context).unfocus();
    final bool isArabic = context.isArabicRead;
    final notes = _notesController.text.trim();

    setState(() => _isSendingNotification = true);

    try {
      final callable = FirebaseFunctions.instance
          .httpsCallable('sendAppUpdateNotification');

      await callable.call({
        'title': 'تحديث جديد متاح لتطبيق RAMY STORE 🚀',
        'body': notes.isEmpty
            ? 'افتح التطبيق الآن لتحميل أحدث إصدار.'
            : notes,
      });

      if (mounted) {
        setState(() => _isSendingNotification = false);
        await _showStatusDialog(
          title: isArabic
              ? 'تم إرسال الإشعار بنجاح'
              : 'Notification Sent Successfully',
          popScreenOnClose: true,
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isSendingNotification = false);
        await _showStatusDialog(
          title: isArabic ? 'فشل الإرسال' : 'Send Failed',
          message: isArabic
              ? 'فشل إرسال الإشعار: $e'
              : 'Failed to send notification: $e',
          isError: true,
        );
      }
    } finally {
      if (mounted && _isSendingNotification) {
        setState(() => _isSendingNotification = false);
      }
    }
  }

  void _stepBuildNumber(int delta) {
    final current =
        int.tryParse(_buildController.text.trim()) ?? _currentDeviceBuild;
    final next = (current + delta).clamp(1, 9999);
    setState(() => _buildController.text = next.toString());
  }

  Future<void> _showStatusDialog({
    required String title,
    String? message,
    bool isError = false,
    bool popScreenOnClose = false,
  }) async {
    if (!mounted) return;
    final bool isArabic = context.isArabicRead;
    final hasMessage = message != null && message.trim().isNotEmpty;

    const brandNavy = Color(0xFF0B1E3F);
    final bgColors = isError
        ? const [Color(0xFFFFFAFA), Color(0xFFFFECEC)]
        : const [Color(0xFFFFFFFF), Color(0xFFEEF3F9)];
    final accentColor = isError ? const Color(0xFFD32F2F) : _brandOrange;
    final titleColor = isError ? const Color(0xFFB71C1C) : brandNavy;

    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      barrierColor: Colors.black.withValues(alpha: 0.72),
      builder: (dialogContext) {
        return Directionality(
          textDirection: isArabic ? TextDirection.rtl : TextDirection.ltr,
          child: Dialog(
            backgroundColor: Colors.transparent,
            elevation: 0,
            insetPadding: const EdgeInsets.symmetric(horizontal: 28),
            child: Container(
              padding: const EdgeInsets.fromLTRB(22, 26, 22, 20),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: bgColors,
                ),
                borderRadius: BorderRadius.circular(22),
                border: Border.all(
                  color: accentColor,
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
                    width: 64,
                    height: 64,
                    decoration: BoxDecoration(
                      color: accentColor.withValues(alpha: 0.14),
                      shape: BoxShape.circle,
                      border: Border.all(color: accentColor, width: 1.8),
                    ),
                    child: Icon(
                      isError
                          ? Icons.error_outline_rounded
                          : Icons.check_circle_rounded,
                      color: accentColor,
                      size: 38,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    title,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: titleColor,
                      fontSize: 19,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  if (hasMessage) ...[
                    const SizedBox(height: 12),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 12,
                      ),
                      decoration: BoxDecoration(
                        color: titleColor.withValues(alpha: 0.06),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: titleColor.withValues(alpha: 0.15),
                        ),
                      ),
                      child: Text(
                        message,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: titleColor,
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          height: 1.55,
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(height: 22),
                  SizedBox(
                    width: double.infinity,
                    height: 46,
                    child: ElevatedButton(
                      onPressed: () => Navigator.of(dialogContext).pop(),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: isError ? accentColor : brandNavy,
                        foregroundColor: isError ? Colors.white : _brandOrange,
                        elevation: 0,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      child: Text(
                        isArabic ? 'حسناً' : 'OK',
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );

    if (popScreenOnClose && mounted) {
      Navigator.of(context).pop();
    }
  }

  InputDecoration _fieldDecoration(
      String label, {
        Widget? suffixIcon,
        IconData? prefixIcon,
      }) {
    return InputDecoration(
      labelText: label,
      labelStyle: const TextStyle(color: Colors.white70, fontSize: 13),
      floatingLabelStyle: const TextStyle(
        color: _brandOrange,
        fontSize: 13,
        fontWeight: FontWeight.w600,
      ),
      filled: true,
      fillColor: _cardPetrol,
      prefixIcon: prefixIcon != null
          ? Icon(prefixIcon,
          color: _brandOrange.withValues(alpha: 0.85), size: 20)
          : null,
      suffixIcon: suffixIcon,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: _borderPetrol),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: _borderPetrol),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: _brandOrange, width: 1.6),
      ),
    );
  }

  Widget _buildBackButton(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      child: IconButton(
        onPressed: () => Navigator.of(context).pop(),
        style: IconButton.styleFrom(
          backgroundColor: _cardPetrol,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
            side: BorderSide(
              color: _brandOrange.withValues(alpha: 0.4),
            ),
          ),
        ),
        icon: const Icon(
          Icons.chevron_left,
          color: _brandOrange,
          size: 26,
          textDirection: TextDirection.ltr,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bool isArabic = context.isArabic;

    return Directionality(
      textDirection: context.appDirection,
      child: Scaffold(
        backgroundColor: _navyBg,
        appBar: AppBar(
          backgroundColor: _navyBg,
          elevation: 0,
          scrolledUnderElevation: 0,
          automaticallyImplyLeading: false,
          centerTitle: true,
          leadingWidth: !isArabic ? 64 : null,
          leading: !isArabic ? _buildBackButton(context) : null,
          title: Text(
            context.tr('إدارة تحديثات التطبيق', 'App Updates Management'),
            style: const TextStyle(
              color: Colors.white,
              fontSize: 18,
              fontWeight: FontWeight.bold,
            ),
          ),
          actions: isArabic ? [_buildBackButton(context)] : null,
          bottom: PreferredSize(
            preferredSize: const Size.fromHeight(1),
            child: Container(
              height: 1,
              color: _brandOrange.withValues(alpha: 0.25),
            ),
          ),
        ),
        body: _isLoading
            ? const Center(
          child: CircularProgressIndicator(color: _brandOrange),
        )
            : LayoutBuilder(
          builder: (context, constraints) {
            return SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 18),
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  minHeight: (constraints.maxHeight - 32)
                      .clamp(0.0, double.infinity),
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 14,
                          ),
                          decoration: BoxDecoration(
                            gradient: const LinearGradient(
                              begin: Alignment.topRight,
                              end: Alignment.bottomLeft,
                              colors: [_petrolMid, _cardPetrol],
                            ),
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(
                              color: _brandOrange.withValues(alpha: 0.45),
                              width: 1.2,
                            ),
                          ),
                          child: Row(
                            mainAxisAlignment:
                            MainAxisAlignment.spaceAround,
                            children: [
                              _statusItem(
                                context.tr('نسخة موبايلك', 'Your App Version'),
                                _currentAppVersion,
                                icon: Icons.phone_android_rounded,
                              ),
                              Container(
                                width: 1,
                                height: 36,
                                color:
                                _brandOrange.withValues(alpha: 0.3),
                              ),
                              _statusItem(
                                context.tr('المنشور على السيرفر', 'Published on Server'),
                                _publishedBuild == null
                                    ? context.tr('غير مفعّل بعد', 'Not Set Yet')
                                    : 'Build $_publishedBuild',
                                icon: Icons.cloud_done_rounded,
                                highlight: true,
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 16),
                        Row(
                          children: [
                            Expanded(
                              child: TextField(
                                controller: _buildController,
                                textAlign: TextAlign.center,
                                keyboardType: TextInputType.number,
                                inputFormatters: [
                                  FilteringTextInputFormatter.digitsOnly,
                                ],
                                style: const TextStyle(
                                  color: _brandOrange,
                                  fontSize: 18,
                                  fontWeight: FontWeight.bold,
                                ),
                                decoration: _fieldDecoration(
                                  context.tr(
                                    'رقم الإصدار الجديد (Build Number)',
                                    'New Build Number',
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            _stepButton(
                                Icons.remove, () => _stepBuildNumber(-1)),
                            const SizedBox(width: 6),
                            _stepButton(
                                Icons.add, () => _stepBuildNumber(1)),
                          ],
                        ),
                        const SizedBox(height: 14),
                        TextField(
                          controller: _notesController,
                          maxLines: 2,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 14,
                            height: 1.4,
                          ),
                          decoration: _fieldDecoration(
                            context.tr(
                              'رسالة التحديث التي تظهر للعملاء',
                              'Update Message Shown to Customers',
                            ),
                            prefixIcon: Icons.campaign_rounded,
                          ),
                        ),
                        const SizedBox(height: 14),
                        TextField(
                          controller: _urlController,
                          readOnly: !_isUrlEditable,
                          textDirection: TextDirection.ltr,
                          style: TextStyle(
                            color: _isUrlEditable
                                ? Colors.white
                                : Colors.white60,
                            fontSize: 12,
                          ),
                          decoration: _fieldDecoration(
                            context.tr(
                              'رابط التحميل المباشر (GitHub الدائم)',
                              'Direct Download URL (Permanent GitHub)',
                            ),
                            suffixIcon: IconButton(
                              icon: Icon(
                                _isUrlEditable
                                    ? Icons.lock_open_rounded
                                    : Icons.lock_rounded,
                                color: _isUrlEditable
                                    ? _brandOrange
                                    : Colors.white60,
                                size: 20,
                              ),
                              onPressed: () => setState(
                                      () => _isUrlEditable = !_isUrlEditable),
                            ),
                          ),
                        ),
                        const SizedBox(height: 14),
                        AnimatedContainer(
                          duration: const Duration(milliseconds: 200),
                          decoration: BoxDecoration(
                            color: _cardPetrol,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: _forceUpdate
                                  ? _brandOrange
                                  : _borderPetrol,
                              width: _forceUpdate ? 1.4 : 1,
                            ),
                          ),
                          child: SwitchListTile(
                            dense: true,
                            title: Text(
                              context.tr('تحديث إجباري', 'Force Update'),
                              style: const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.bold,
                                fontSize: 14,
                              ),
                            ),
                            subtitle: Text(
                              context.tr(
                                'يمنع العميل من إغلاق الرسالة قبل التحديث',
                                'Prevents customers from closing the prompt before updating',
                              ),
                              style: const TextStyle(
                                  color: Colors.white60, fontSize: 11),
                            ),
                            value: _forceUpdate,
                            activeThumbColor: _brandOrange,
                            activeTrackColor:
                            _brandOrange.withValues(alpha: 0.35),
                            onChanged: (val) =>
                                setState(() => _forceUpdate = val),
                          ),
                        ),
                      ],
                    ),
                    Padding(
                      padding: const EdgeInsets.only(top: 22),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          SizedBox(
                            width: double.infinity,
                            height: 50,
                            child: ElevatedButton.icon(
                              onPressed:
                              _isSaving ? null : _saveUpdateConfig,
                              style: ElevatedButton.styleFrom(
                                backgroundColor: _brandOrange,
                                foregroundColor: _navyBg,
                                disabledBackgroundColor:
                                _brandOrange.withValues(alpha: 0.5),
                                elevation: 0,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(14),
                                ),
                              ),
                              icon: _isSaving
                                  ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2.2,
                                  color: _navyBg,
                                ),
                              )
                                  : const Icon(
                                  Icons.cloud_upload_rounded),
                              label: Text(
                                _isSaving
                                    ? context.tr('جاري الحفظ...', 'Saving...')
                                    : context.tr(
                                  'حفظ ونشر إعدادات التحديث',
                                  'Save & Publish Update Settings',
                                ),
                                style: const TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: 12),
                          SizedBox(
                            width: double.infinity,
                            height: 50,
                            child: ElevatedButton.icon(
                              onPressed: _isSendingNotification
                                  ? null
                                  : _sendUpdateNotification,
                              style: ElevatedButton.styleFrom(
                                backgroundColor: _petrolLight,
                                foregroundColor: Colors.white,
                                disabledBackgroundColor:
                                _petrolMid.withValues(alpha: 0.6),
                                elevation: 0,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(14),
                                  side: const BorderSide(
                                    color: _brandOrange,
                                    width: 1.4,
                                  ),
                                ),
                              ),
                              icon: _isSendingNotification
                                  ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2.2,
                                  color: _brandOrange,
                                ),
                              )
                                  : const Icon(
                                Icons.notifications_active_rounded,
                                color: _brandOrange,
                              ),
                              label: Text(
                                _isSendingNotification
                                    ? context.tr(
                                  'جاري إرسال الإشعار...',
                                  'Sending Notification...',
                                )
                                    : context.tr(
                                  'إرسال إشعار للعملاء بوجود تحديث',
                                  'Notify Customers About Update',
                                ),
                                style: const TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _statusItem(
      String title,
      String value, {
        required IconData icon,
        bool highlight = false,
      }) {
    return Column(
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, color: _brandOrange, size: 15),
            const SizedBox(width: 5),
            Text(
              title,
              style: const TextStyle(color: Colors.white70, fontSize: 11),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          decoration: BoxDecoration(
            color: highlight
                ? _brandOrange.withValues(alpha: 0.16)
                : Colors.white.withValues(alpha: 0.06),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: highlight
                  ? _brandOrange.withValues(alpha: 0.6)
                  : Colors.white12,
            ),
          ),
          child: Text(
            value,
            style: TextStyle(
              color: highlight ? _brandOrange : Colors.white,
              fontSize: 14,
              fontWeight: FontWeight.bold,
            ),
          ),
        ),
      ],
    );
  }

  Widget _stepButton(IconData icon, VoidCallback onTap) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        width: 46,
        height: 48,
        decoration: BoxDecoration(
          color: _petrolLight,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: _brandOrange.withValues(alpha: 0.55),
          ),
        ),
        child: Icon(icon, color: _brandOrange, size: 22),
      ),
    );
  }
}