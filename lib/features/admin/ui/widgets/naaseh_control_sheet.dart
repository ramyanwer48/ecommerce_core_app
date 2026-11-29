// lib/features/admin/ui/widgets/naaseh_control_sheet.dart
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:audioplayers/audioplayers.dart';
import 'package:path_provider/path_provider.dart';
import '../../../../core/localization/locale_cubit.dart';

class NaasehControlBottomSheet extends StatefulWidget {
  const NaasehControlBottomSheet({super.key});

  @override
  State<NaasehControlBottomSheet> createState() =>
      _NaasehControlBottomSheetState();
}

class _NaasehControlBottomSheetState extends State<NaasehControlBottomSheet> {
  static const Color primaryNavy = Color(0xFF0D1B2A);
  static const Color brandOrange = Color(0xFFFF9F0A);
  static const double _previewVolume = 0.65;

  int _selectedTab = 0; // 0 = سياسات المتجر وصوت ناصح | 1 = ضمان المنتجات
  bool _isLoading = true;
  bool _isSaving = false;

  // الصوت الرجالي المختار لنطق ناصح عبر Gemini TTS
  String _selectedVoice = 'Charon';

  // 5 أصوات رجالية بفروق واضحة في الطبقة والأداء (مع speechMetadata.style على السيرفر)
  final Map<String, String> _maleVoices = const {
    'Charon': 'هادئ ومهني',
    'Puck': 'شبابي ونشيط',
    'Orus': 'واثق وحازم',
    'Algenib': 'رزين وعميق',
    'Enceladus': 'ناعم وودود',
  };
  final Map<String, String> _maleVoicesEn = const {
    'Charon': 'Calm & Professional',
    'Puck': 'Youthful & Energetic',
    'Orus': 'Confident & Firm',
    'Algenib': 'Composed & Deep',
    'Enceladus': 'Soft & Friendly',
  };

  String _voiceLabel(String key, bool isArabic) {
    if (isArabic) return _maleVoices[key] ?? 'هادئ ومهني';
    return _maleVoicesEn[key] ?? 'Calm & Professional';
  }

  // مشغّل وكاش تجربة الصوت المباشرة داخل شاشة الأدمن
  final AudioPlayer _previewPlayer = AudioPlayer();
  final Map<String, String> _previewAudioCache = {};
  bool _isLoadingPreview = false;
  bool _isPlayingPreview = false;
  int _previewRequestId = 0;

  // خيارات جاهزة لسياسات المتجر (تختار منها بضغطة وتقدر تعدلها يدوياً)
  final List<String> _returnPolicyPresets = const [
    'الاسترجاع والاستبدال متاح خلال 14 يوم من تاريخ الاستلام، بشرط المنتج يكون بحالته الأصلية ومعاه الكرتونة وكامل مشتملاته.',
    'الاسترجاع أو الاستبدال خلال 7 أيام من تاريخ الاستلام في حالة عيوب الصناعة أو عدم فتح العبوة الأصلية.',
    'متاح الاستبدال فقط خلال 14 يوم ضد عيوب الصناعة مع وجود أصل الفاتورة والكرتونة وكامل المشتملات.',
    'المنتجات المفتوحة أو المستخدمة لا تُسترجع إلا في حالة وجود عيب صناعة مؤكد خلال 14 يوم.',
  ];

  final List<String> _warrantyPolicyPresets = const [
    'الضمان بيختلف حسب نوع المنتج: فيه منتجات بضمان الوكيل، ومنتجات بضمان المتجر، ومنتجات بضمان تشغيل لعدد أيام محدد، وبعض الإكسسوارات بدون ضمان.',
    'جميع الأجهزة بضمان ضد عيوب الصناعة فقط، والضمان لا يشمل سوء الاستخدام أو الكسر أو السوائل أو القطع.',
    'الضمان ساري بوجود الفاتورة والكرتونة، وتفاصيل مدة الضمان بتكون محددة على كل منتج حسب نوعه.',
  ];

  final List<String> _shippingDurationPresets = const [
    'الشحن خلال يومين إلى 3 أيام عمل لجميع محافظات مصر.',
    'القاهرة والجيزة والشرقية خلال 24 إلى 48 ساعة عمل، وباقي المحافظات خلال 2 إلى 4 أيام عمل.',
    'مدة التوصيل من 3 إلى 5 أيام عمل حسب المحافظة والمنطقة.',
    'التوصيل خلال 24 ساعة داخل المحافظة، ومن يومين إلى 3 أيام لباقي المحافظات.',
  ];

  final List<String> _freeShippingPresets = const [
    'لا يوجد شحن مجاني حالياً، وتكلفة الشحن بتظهر تلقائياً في سلة المشتريات حسب المحافظة.',
    'الشحن مجاني لأي طلب إجماليه أكثر من 2000 ج.م.',
    'الشحن مجاني لأي طلب إجماليه أكثر من 3000 ج.م.',
    'الشحن مجاني للطلبات المدفوعة مسبقاً (أونلاين أو محفظة إلكترونية أو إنستا باي).',
  ];

  final List<String> _paymentPolicyPresets = const [
    'متاح الدفع عند الاستلام، والدفع الإلكتروني بالفيزا والبطاقات البنكية، والمحافظ الإلكترونية، وإنستا باي.',
    'متاح الدفع عند الاستلام، والمحافظ الإلكترونية، وإنستا باي.',
    'متاح الدفع المسبق (محفظة إلكترونية / إنستا باي / فيزا) أو الدفع عند الاستلام بعد تأكيد الطلب.',
  ];

  // حقول سياسات المتجر
  final TextEditingController _returnPolicyController = TextEditingController(
    text:
    'الاسترجاع والاستبدال متاح خلال 14 يوم من تاريخ الاستلام، بشرط المنتج يكون بحالته الأصلية ومعاه الكرتونة وكامل مشتملاته.',
  );
  final TextEditingController _warrantyPolicyController = TextEditingController(
    text:
    'الضمان بيختلف حسب نوع المنتج: فيه منتجات بضمان الوكيل، ومنتجات بضمان المتجر، ومنتجات بضمان تشغيل لعدد أيام محدد، وبعض الإكسسوارات بدون ضمان.',
  );
  final TextEditingController _shippingDurationController =
  TextEditingController(
    text: 'الشحن خلال يومين إلى 3 أيام عمل لجميع محافظات مصر.',
  );
  final TextEditingController _freeShippingController = TextEditingController(
    text:
    'لا يوجد شحن مجاني حالياً، وتكلفة الشحن بتظهر تلقائياً في سلة المشتريات حسب المحافظة.',
  );
  final TextEditingController _paymentPolicyController = TextEditingController(
    text:
    'متاح الدفع عند الاستلام، والدفع الإلكتروني بالفيزا والبطاقات البنكية، والمحافظ الإلكترونية، وإنستا باي.',
  );
  final TextEditingController _contactInfoController = TextEditingController();
  final TextEditingController _extraFaqController = TextEditingController();

  // بحث وفلترة تبويب ضمان المنتجات
  final TextEditingController _productSearchController =
  TextEditingController();
  String _warrantyFilter = 'all'; // all | missing | assigned

  final List<String> _warrantyPresets = const [
    'ضمان الوكيل لمدة سنة',
    'ضمان الوكيل لمدة سنتين',
    'ضمان المتجر لمدة 6 شهور',
    'ضمان المتجر لمدة شهر',
    'ضمان استبدال 14 يوم',
    'ضمان تشغيل 7 أيام',
    'ضمان تجربة 3 أيام',
    'بدون ضمان',
  ];

  @override
  void initState() {
    super.initState();
    _initPreviewPlayer();
    _loadSettings();
  }

  Future<void> _initPreviewPlayer() async {
    try {
      await _previewPlayer.setVolume(_previewVolume);
      _previewPlayer.onPlayerComplete.listen((_) {
        if (mounted) {
          setState(() {
            _isPlayingPreview = false;
            _isLoadingPreview = false;
          });
        }
      });
    } catch (e) {
      debugPrint('Preview Player Init Error: $e');
    }
  }

  @override
  void dispose() {
    _previewRequestId++;
    _previewPlayer.dispose();
    _returnPolicyController.dispose();
    _warrantyPolicyController.dispose();
    _shippingDurationController.dispose();
    _freeShippingController.dispose();
    _paymentPolicyController.dispose();
    _contactInfoController.dispose();
    _extraFaqController.dispose();
    _productSearchController.dispose();
    super.dispose();
  }

  Future<void> _stopVoicePreview() async {
    _previewRequestId++;
    try {
      await _previewPlayer.stop();
    } catch (_) {}
    if (mounted && (_isPlayingPreview || _isLoadingPreview)) {
      setState(() {
        _isPlayingPreview = false;
        _isLoadingPreview = false;
      });
    }
  }

  Future<void> _toggleVoicePreview() async {
    if (_isPlayingPreview || _isLoadingPreview) {
      await _stopVoicePreview();
      return;
    }

    HapticFeedback.lightImpact();
    final String voiceToTest = _selectedVoice;
    final int reqId = ++_previewRequestId;

    try {
      // تشغيل فوري من الكاش لو نفس النبرة اتجرّبت في الجلسة دي للمقارنة السريعة
      final String? cachedPath = _previewAudioCache[voiceToTest];
      if (cachedPath != null && await File(cachedPath).exists()) {
        if (!mounted || reqId != _previewRequestId) return;
        setState(() {
          _isLoadingPreview = false;
          _isPlayingPreview = true;
        });
        await _previewPlayer.play(
          DeviceFileSource(cachedPath),
          volume: _previewVolume,
        );
        return;
      }

      if (!mounted || reqId != _previewRequestId) return;
      setState(() => _isLoadingPreview = true);

      const String sampleText =
          'أهلاً بحضرتك في رامي ستور! أنا ناصح، مستشارك الذكي للمبيعات والدعم الفني، وتحت أمرك في أي وقت.';

      final res = await FirebaseFunctions.instance
          .httpsCallable('synthesizeNaasehSpeech')
          .call({
        'text': sampleText,
        'voiceOverride': voiceToTest,
      });

      if (!mounted || reqId != _previewRequestId) return;

      final String? audioBase64 = res.data?['audioBase64']?.toString();
      if (audioBase64 == null || audioBase64.isEmpty) {
        throw Exception('لم يتم استلام صوت التجربة من السيرفر');
      }

      final bytes = base64Decode(audioBase64);
      final tempDir = await getTemporaryDirectory();
      final filePath =
          '${tempDir.path}/naaseh_preview_${voiceToTest}_${DateTime.now().millisecondsSinceEpoch}.wav';
      final file = File(filePath);
      await file.writeAsBytes(bytes, flush: true);
      _previewAudioCache[voiceToTest] = filePath;

      if (!mounted || reqId != _previewRequestId) return;
      setState(() {
        _isLoadingPreview = false;
        _isPlayingPreview = true;
      });
      await _previewPlayer.play(
        DeviceFileSource(filePath),
        volume: _previewVolume,
      );
    } catch (e) {
      debugPrint('Voice Preview Error: $e');
      if (!mounted || reqId != _previewRequestId) return;
      setState(() {
        _isLoadingPreview = false;
        _isPlayingPreview = false;
      });
      _showErrorCenterDialog(
        context.trRead(
          'تعذر تشغيل تجربة الصوت حالياً، تأكد من الإنترنت ومن رفع دالة الصوت على السيرفر.',
          'Unable to play voice preview right now. Please check your internet connection and server function.',
        ),
      );
    }
  }

  // رسالة النجاح في منتصف الشاشة بهوية المتجر (الكحلي والبرتقالي)
  void _showSuccessCenterDialog(
      String message, {
        bool closeParentSheet = false,
      }) {
    if (!mounted) return;
    final bool isArabic = context.isArabicRead;
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (dialogCtx) => Directionality(
        textDirection: isArabic ? TextDirection.rtl : TextDirection.ltr,
        child: Dialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
          backgroundColor: Colors.white,
          child: Padding(
            padding: const EdgeInsets.all(24.0),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: brandOrange.withAlpha(38),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    Icons.check_circle_rounded,
                    color: brandOrange,
                    size: 58,
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  isArabic ? 'تم بنجاح' : 'Success',
                  style: const TextStyle(
                    fontFamily: 'Cairo',
                    fontWeight: FontWeight.bold,
                    fontSize: 21,
                    color: primaryNavy,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  message,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontFamily: 'Cairo',
                    fontSize: 14.5,
                    fontWeight: FontWeight.bold,
                    color: primaryNavy.withAlpha(210),
                    height: 1.5,
                  ),
                ),
                const SizedBox(height: 22),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: primaryNavy,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      elevation: 0,
                    ),
                    onPressed: () {
                      Navigator.pop(dialogCtx);
                      if (closeParentSheet &&
                          mounted &&
                          Navigator.canPop(context)) {
                        Navigator.pop(context);
                      }
                    },
                    child: Text(
                      isArabic ? 'حسناً' : 'OK',
                      style: const TextStyle(
                        fontFamily: 'Cairo',
                        fontSize: 15.5,
                        fontWeight: FontWeight.bold,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _showErrorCenterDialog(String message) {
    if (!mounted) return;
    final bool isArabic = context.isArabicRead;
    showDialog(
      context: context,
      barrierDismissible: true,
      builder: (dialogCtx) => Directionality(
        textDirection: isArabic ? TextDirection.rtl : TextDirection.ltr,
        child: Dialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
          backgroundColor: Colors.white,
          child: Padding(
            padding: const EdgeInsets.all(24.0),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: Colors.red.withAlpha(26),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    Icons.error_outline_rounded,
                    color: Colors.red,
                    size: 58,
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  isArabic ? 'تنبيه' : 'Notice',
                  style: const TextStyle(
                    fontFamily: 'Cairo',
                    fontWeight: FontWeight.bold,
                    fontSize: 21,
                    color: primaryNavy,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  message,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontFamily: 'Cairo',
                    fontSize: 14,
                    fontWeight: FontWeight.bold,
                    color: Colors.black87,
                    height: 1.5,
                  ),
                ),
                const SizedBox(height: 22),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.grey.shade200,
                      foregroundColor: primaryNavy,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      elevation: 0,
                    ),
                    onPressed: () => Navigator.pop(dialogCtx),
                    child: Text(
                      isArabic ? 'إغلاق' : 'Close',
                      style: const TextStyle(
                        fontFamily: 'Cairo',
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
      ),
    );
  }

  // نافذة اختيار صياغة جاهزة لأي سياسة (Modal بدون Dropdown)
  void _showPolicyPresetsSheet({
    required String title,
    required List<String> presets,
    required TextEditingController controller,
  }) {
    FocusManager.instance.primaryFocus?.unfocus();
    final String currentText = controller.text.trim();
    final bool isArabic = context.isArabicRead;
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (ctx) => Directionality(
        textDirection: isArabic ? TextDirection.rtl : TextDirection.ltr,
        child: Container(
          padding: const EdgeInsets.fromLTRB(18, 14, 18, 24),
          decoration: const BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 5,
                  decoration: BoxDecoration(
                    color: Colors.grey.shade300,
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Text(
                      isArabic ? 'اختيار جاهز: $title' : 'Quick Select: $title',
                      style: const TextStyle(
                        fontFamily: 'Cairo',
                        fontSize: 15.5,
                        fontWeight: FontWeight.bold,
                        color: primaryNavy,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  InkWell(
                    onTap: () => Navigator.pop(ctx),
                    child: Container(
                      height: 30,
                      width: 30,
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: Colors.black, width: 1.8),
                      ),
                      child: const Icon(
                        Icons.close,
                        color: Colors.black,
                        size: 18,
                      ),
                    ),
                  ),
                ],
              ),
              const Divider(height: 22),
              ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: MediaQuery.of(context).size.height * 0.5,
                ),
                child: ListView.separated(
                  shrinkWrap: true,
                  itemCount: presets.length,
                  separatorBuilder: (context, index) =>
                  const SizedBox(height: 10),
                  itemBuilder: (context, index) {
                    final item = presets[index];
                    final bool isSelected = item == currentText;
                    return InkWell(
                      onTap: () {
                        HapticFeedback.selectionClick();
                        setState(() {
                          controller.text = item;
                        });
                        Navigator.pop(ctx);
                      },
                      borderRadius: BorderRadius.circular(12),
                      child: Container(
                        padding: const EdgeInsets.all(13),
                        decoration: BoxDecoration(
                          color: isSelected
                              ? brandOrange.withAlpha(26)
                              : const Color(0xFFF8FAFC),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: isSelected
                                ? brandOrange
                                : Colors.grey.shade300,
                            width: isSelected ? 1.5 : 1,
                          ),
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: Text(
                                item,
                                style: TextStyle(
                                  fontFamily: 'Cairo',
                                  fontSize: 13,
                                  fontWeight: isSelected
                                      ? FontWeight.bold
                                      : FontWeight.w600,
                                  color: primaryNavy,
                                  height: 1.5,
                                ),
                              ),
                            ),
                            if (isSelected) ...[
                              const SizedBox(width: 8),
                              const Icon(
                                Icons.check_circle_rounded,
                                color: brandOrange,
                                size: 20,
                              ),
                            ],
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _loadSettings() async {
    try {
      final doc = await FirebaseFirestore.instance
          .collection('settings')
          .doc('naaseh_settings')
          .get();
      if (doc.exists && doc.data() != null && mounted) {
        final d = doc.data()!;
        final String savedVoice = (d['voiceName'] ?? 'Charon').toString();
        setState(() {
          if (_maleVoices.containsKey(savedVoice)) {
            _selectedVoice = savedVoice;
          } else if (savedVoice == 'Fenrir') {
            _selectedVoice = 'Algenib';
          } else {
            _selectedVoice = 'Charon';
          }
          if ((d['returnPolicy'] ?? '').toString().isNotEmpty) {
            _returnPolicyController.text = d['returnPolicy'].toString();
          }
          if ((d['warrantyPolicy'] ?? '').toString().isNotEmpty) {
            _warrantyPolicyController.text = d['warrantyPolicy'].toString();
          }
          if ((d['shippingDuration'] ?? '').toString().isNotEmpty) {
            _shippingDurationController.text = d['shippingDuration'].toString();
          }
          if ((d['freeShippingPolicy'] ?? '').toString().isNotEmpty) {
            _freeShippingController.text = d['freeShippingPolicy'].toString();
          }
          if ((d['paymentPolicy'] ?? '').toString().isNotEmpty) {
            _paymentPolicyController.text = d['paymentPolicy'].toString();
          }
          _contactInfoController.text = (d['contactInfo'] ?? '').toString();
          _extraFaqController.text = (d['extraFaq'] ?? '').toString();
        });
      }
    } catch (e) {
      debugPrint('Error loading naaseh_settings: $e');
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _saveSettings() async {
    FocusManager.instance.primaryFocus?.unfocus();
    await _stopVoicePreview();
    setState(() => _isSaving = true);
    try {
      await FirebaseFirestore.instance
          .collection('settings')
          .doc('naaseh_settings')
          .set({
        'voiceName': _selectedVoice,
        'returnPolicy': _returnPolicyController.text.trim(),
        'warrantyPolicy': _warrantyPolicyController.text.trim(),
        'shippingDuration': _shippingDurationController.text.trim(),
        'freeShippingPolicy': _freeShippingController.text.trim(),
        'paymentPolicy': _paymentPolicyController.text.trim(),
        'contactInfo': _contactInfoController.text.trim(),
        'extraFaq': _extraFaqController.text.trim(),
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));

      if (!mounted) return;
      HapticFeedback.mediumImpact();
      setState(() => _isSaving = false);
      _showSuccessCenterDialog(
        context.trRead(
          'تم حفظ ونشر إعدادات وسياسات ناصح بنجاح، وسمّعت في المساعد الذكي فوراً.',
          'Naaseh settings and policies saved and published immediately.',
        ),
        closeParentSheet: true,
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _isSaving = false);
      _showErrorCenterDialog(
        context.isArabicRead
            ? 'حدث خطأ أثناء الحفظ:\n$e'
            : 'Error while saving:\n$e',
      );
    }
  }

  Future<void> _openProductWarrantyEditor({
    required String productId,
    required String productName,
    required String currentWarranty,
  }) async {
    final result = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetCtx) => _ProductWarrantyEditorSheet(
        productId: productId,
        productName: productName,
        currentWarranty: currentWarranty,
        presets: _warrantyPresets,
      ),
    );

    if (result != null && mounted) {
      if (result.startsWith('ERROR:')) {
        _showErrorCenterDialog(result.replaceFirst('ERROR:', ''));
      } else {
        _showSuccessCenterDialog(result, closeParentSheet: false);
      }
    }
  }

  Widget _buildPolicyField({
    required String label,
    required String hint,
    required TextEditingController controller,
    required IconData icon,
    int maxLines = 2,
    List<String>? presets,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Row(
                  children: [
                    Icon(icon, color: primaryNavy, size: 18),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontFamily: 'Cairo',
                          fontSize: 13,
                          fontWeight: FontWeight.bold,
                          color: primaryNavy,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              if (presets != null && presets.isNotEmpty) ...[
                const SizedBox(width: 8),
                InkWell(
                  onTap: () => _showPolicyPresetsSheet(
                    title: label,
                    presets: presets,
                    controller: controller,
                  ),
                  borderRadius: BorderRadius.circular(8),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 9,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: brandOrange.withAlpha(30),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: brandOrange.withAlpha(180),
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Icons.list_alt_rounded,
                          size: 14,
                          color: primaryNavy,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          context.tr('اختيار جاهز', 'Quick Select'),
                          style: const TextStyle(
                            fontFamily: 'Cairo',
                            fontSize: 11,
                            fontWeight: FontWeight.bold,
                            color: primaryNavy,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 6),
          TextFormField(
            controller: controller,
            maxLines: maxLines,
            style: const TextStyle(fontFamily: 'Cairo', fontSize: 13),
            decoration: InputDecoration(
              hintText: hint,
              hintStyle: const TextStyle(
                fontFamily: 'Cairo',
                fontSize: 11.5,
                color: Colors.grey,
              ),
              filled: true,
              fillColor: const Color(0xFFF8FAFC),
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 12,
                vertical: 11,
              ),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide(color: Colors.grey.shade300),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide(color: Colors.grey.shade300),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: const BorderSide(color: brandOrange, width: 1.5),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPoliciesTab() {
    if (_isLoading) {
      return const Center(
        child: CircularProgressIndicator(color: brandOrange),
      );
    }

    final bool isArabic = context.isArabic;
    final String currentVoiceLabel = _voiceLabel(_selectedVoice, isArabic);

    return Column(
      children: [
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.only(bottom: 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // اختيار صوت الشاب لناصح + زر تجربة الصوت المباشر
                Container(
                  padding: const EdgeInsets.all(12),
                  margin: const EdgeInsets.only(bottom: 16),
                  decoration: BoxDecoration(
                    color: primaryNavy.withAlpha(12),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: primaryNavy.withAlpha(45)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          const Icon(
                            Icons.record_voice_over_rounded,
                            color: brandOrange,
                            size: 20,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              context.tr(
                                'نبرة صوت الشاب لناصح (Gemini TTS):',
                                'Naaseh Male Voice Tone (Gemini TTS):',
                              ),
                              style: const TextStyle(
                                fontFamily: 'Cairo',
                                fontSize: 13.5,
                                fontWeight: FontWeight.bold,
                                color: primaryNavy,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: _maleVoices.entries.map((entry) {
                          final bool isSelected = _selectedVoice == entry.key;
                          return ChoiceChip(
                            label: Text(
                              _voiceLabel(entry.key, isArabic),
                              style: TextStyle(
                                fontFamily: 'Cairo',
                                fontSize: 12,
                                fontWeight: FontWeight.bold,
                                color: isSelected ? Colors.white : primaryNavy,
                              ),
                            ),
                            selected: isSelected,
                            selectedColor: primaryNavy,
                            backgroundColor: Colors.white,
                            side: BorderSide(
                              color: isSelected
                                  ? brandOrange
                                  : Colors.grey.shade300,
                              width: isSelected ? 1.5 : 1,
                            ),
                            onSelected: (_) async {
                              HapticFeedback.selectionClick();
                              if (_selectedVoice != entry.key) {
                                await _stopVoicePreview();
                                if (mounted) {
                                  setState(() => _selectedVoice = entry.key);
                                }
                              }
                            },
                          );
                        }).toList(),
                      ),
                      const SizedBox(height: 12),
                      InkWell(
                        onTap: _toggleVoicePreview,
                        borderRadius: BorderRadius.circular(12),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            vertical: 10,
                            horizontal: 14,
                          ),
                          decoration: BoxDecoration(
                            color: (_isPlayingPreview || _isLoadingPreview)
                                ? brandOrange.withAlpha(35)
                                : primaryNavy,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: brandOrange,
                              width: 1.4,
                            ),
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              if (_isLoadingPreview)
                                const SizedBox(
                                  width: 17,
                                  height: 17,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: primaryNavy,
                                  ),
                                )
                              else
                                Icon(
                                  _isPlayingPreview
                                      ? Icons.stop_circle_rounded
                                      : Icons.volume_up_rounded,
                                  color: _isPlayingPreview
                                      ? primaryNavy
                                      : brandOrange,
                                  size: 20,
                                ),
                              const SizedBox(width: 8),
                              Flexible(
                                child: Text(
                                  _isLoadingPreview
                                      ? context.tr('جاري تجهيز تجربة الصوت...', 'Preparing voice preview...')
                                      : (_isPlayingPreview
                                      ? (isArabic
                                      ? 'إيقاف تجربة الصوت ($currentVoiceLabel)'
                                      : 'Stop Preview ($currentVoiceLabel)')
                                      : (isArabic
                                      ? 'تجربة الصوت المختار ($currentVoiceLabel)'
                                      : 'Preview Voice ($currentVoiceLabel)')),
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontFamily: 'Cairo',
                                    fontSize: 13,
                                    fontWeight: FontWeight.bold,
                                    color: (_isPlayingPreview ||
                                        _isLoadingPreview)
                                        ? primaryNavy
                                        : Colors.white,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),

                _buildPolicyField(
                  label: context.tr('سياسة الاسترجاع والاستبدال', 'Return & Exchange Policy'),
                  hint: context.tr('اختر من القائمة الجاهزة أو اكتب سياستك هنا...', 'Choose a preset or write your policy here...'),
                  controller: _returnPolicyController,
                  icon: Icons.assignment_return_rounded,
                  maxLines: 3,
                  presets: _returnPolicyPresets,
                ),
                _buildPolicyField(
                  label: context.tr('القواعد العامة للضمان', 'General Warranty Policy'),
                  hint: context.tr(
                    'الضمان العام للمتجر (والمنتجات المحددة بضمان بتاخد الأولوية)',
                    'General store warranty (product-specific warranties take priority)',
                  ),
                  controller: _warrantyPolicyController,
                  icon: Icons.verified_user_rounded,
                  maxLines: 3,
                  presets: _warrantyPolicyPresets,
                ),
                _buildPolicyField(
                  label: context.tr('مدة الشحن والتوصيل', 'Shipping & Delivery Time'),
                  hint: context.tr('مثال: من يومين إلى 3 أيام عمل لكل المحافظات', 'e.g., 2 to 3 business days across Egypt'),
                  controller: _shippingDurationController,
                  icon: Icons.local_shipping_rounded,
                  maxLines: 2,
                  presets: _shippingDurationPresets,
                ),
                _buildPolicyField(
                  label: context.tr('عروض وشروط الشحن المجاني', 'Free Shipping Offers & Rules'),
                  hint: context.tr('مثال: شحن مجاني للطلبات فوق 2000 ج.م أو لا يوجد حالياً', 'e.g., Free shipping over 2000 EGP or none currently'),
                  controller: _freeShippingController,
                  icon: Icons.card_giftcard_rounded,
                  maxLines: 2,
                  presets: _freeShippingPresets,
                ),
                _buildPolicyField(
                  label: context.tr('ملخص طرق الدفع المتاحة', 'Available Payment Methods Summary'),
                  hint: context.tr('دفع عند الاستلام، فيزا، محافظ إلكترونية، إنستا باي...', 'Cash on delivery, Visa, e-wallets, InstaPay...'),
                  controller: _paymentPolicyController,
                  icon: Icons.payments_rounded,
                  maxLines: 2,
                  presets: _paymentPolicyPresets,
                ),
                _buildPolicyField(
                  label: context.tr('بيانات التواصل مع الإدارة (اختياري)', 'Support & Contact Info (Optional)'),
                  hint: context.tr('رقم واتساب / تليفون خدمة العملاء / مواعيد العمل', 'WhatsApp / Support phone / Working hours'),
                  controller: _contactInfoController,
                  icon: Icons.support_agent_rounded,
                  maxLines: 2,
                ),
                _buildPolicyField(
                  label: context.tr('أسئلة شائعة وتعليمات إضافية لناصح (اختياري)', 'FAQ & Extra Instructions for Naaseh (Optional)'),
                  hint: context.tr(
                    'اكتب أي معلومة، عرض حالي، أو إجابة سؤال متكرر عايز ناصح يلتزم بيها...',
                    'Add any offer, store info, or FAQ answer you want Naaseh to follow...',
                  ),
                  controller: _extraFaqController,
                  icon: Icons.quiz_rounded,
                  maxLines: 4,
                ),

                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: Colors.blue.shade50,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: Colors.blue.shade200),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Icons.info_outline_rounded,
                        color: Colors.blue.shade800,
                        size: 18,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          context.tr(
                            'ناصح بيقرأ تلقائياً كل منتجات المتجر، وإعدادات الكاش باك، والمحافظ النشطة لحظياً من غير ما تكتبهم هنا.',
                            'Naaseh automatically reads all store products, cashback settings, and active wallets in real time.',
                          ),
                          style: TextStyle(
                            fontFamily: 'Cairo',
                            fontSize: 11.5,
                            fontWeight: FontWeight.bold,
                            color: Colors.blue.shade900,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 10),
        SizedBox(
          width: double.infinity,
          child: ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: brandOrange,
              padding: const EdgeInsets.symmetric(vertical: 14),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            onPressed: _isSaving ? null : _saveSettings,
            child: _isSaving
                ? const SizedBox(
              width: 22,
              height: 22,
              child: CircularProgressIndicator(
                color: Colors.white,
                strokeWidth: 2,
              ),
            )
                : Text(
              context.tr('حفظ ونشر الإعدادات لناصح فوراً 🚀', 'Save & Publish to Naaseh Now 🚀'),
              style: const TextStyle(
                fontFamily: 'Cairo',
                fontWeight: FontWeight.bold,
                fontSize: 15,
                color: primaryNavy,
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildProductWarrantiesTab() {
    final bool isArabic = context.isArabic;
    final String query = _productSearchController.text.trim().toLowerCase();

    return Column(
      children: [
        TextField(
          controller: _productSearchController,
          onChanged: (_) => setState(() {}),
          style: const TextStyle(fontFamily: 'Cairo', fontSize: 13.5),
          decoration: InputDecoration(
            hintText: context.tr('ابحث باسم المنتج أو القسم...', 'Search by product or category...'),
            hintStyle: const TextStyle(
              fontFamily: 'Cairo',
              fontSize: 12.5,
              color: Colors.grey,
            ),
            prefixIcon: const Icon(Icons.search_rounded, color: primaryNavy),
            suffixIcon: query.isNotEmpty
                ? IconButton(
              icon: const Icon(Icons.clear, size: 18),
              onPressed: () {
                _productSearchController.clear();
                setState(() {});
              },
            )
                : null,
            filled: true,
            fillColor: const Color(0xFFF5F7FA),
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 14,
              vertical: 10,
            ),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: BorderSide(color: Colors.grey.shade300),
            ),
          ),
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            _buildFilterChip(context.tr('الكل', 'All'), 'all'),
            const SizedBox(width: 8),
            _buildFilterChip(context.tr('بدون ضمان محدد', 'Unassigned'), 'missing'),
            const SizedBox(width: 8),
            _buildFilterChip(context.tr('له ضمان', 'Assigned'), 'assigned'),
          ],
        ),
        const SizedBox(height: 10),
        Expanded(
          child: StreamBuilder<QuerySnapshot>(
            stream:
            FirebaseFirestore.instance.collection('products').snapshots(),
            builder: (context, snap) {
              if (snap.connectionState == ConnectionState.waiting) {
                return const Center(
                  child: CircularProgressIndicator(color: brandOrange),
                );
              }
              final allDocs = snap.data?.docs ?? [];
              final filtered = allDocs.where((doc) {
                final data = doc.data() as Map<String, dynamic>;
                final name = (data['name'] ?? '').toString().toLowerCase();
                final nameEn = (data['nameEn'] ?? '').toString().toLowerCase();
                final category =
                (data['category'] ?? '').toString().toLowerCase();
                final warranty = (data['warranty'] ?? '').toString().trim();

                if (query.isNotEmpty &&
                    !name.contains(query) &&
                    !nameEn.contains(query) &&
                    !category.contains(query)) {
                  return false;
                }
                if (_warrantyFilter == 'missing' && warranty.isNotEmpty) {
                  return false;
                }
                if (_warrantyFilter == 'assigned' && warranty.isEmpty) {
                  return false;
                }
                return true;
              }).toList();

              if (filtered.isEmpty) {
                return Center(
                  child: Text(
                    context.tr('لا توجد منتجات مطابقة للبحث', 'No matching products found'),
                    style: const TextStyle(
                      fontFamily: 'Cairo',
                      fontSize: 14,
                      color: Colors.grey,
                    ),
                  ),
                );
              }

              return ListView.separated(
                itemCount: filtered.length,
                separatorBuilder: (context, index) => const SizedBox(height: 8),
                itemBuilder: (context, index) {
                  final doc = filtered[index];
                  final data = doc.data() as Map<String, dynamic>;
                  final String nameAr = (data['name'] ?? '').toString().trim();
                  final String nameEn = (data['nameEn'] ?? '').toString().trim();
                  final String name = isArabic
                      ? (nameAr.isNotEmpty ? nameAr : 'منتج')
                      : (nameEn.isNotEmpty
                      ? nameEn
                      : (nameAr.isNotEmpty ? nameAr : 'Product'));
                  final double price =
                      (data['price'] as num?)?.toDouble() ?? 0.0;
                  final String warranty =
                  (data['warranty'] ?? '').toString().trim();
                  final bool hasWarranty = warranty.isNotEmpty;

                  return InkWell(
                    onTap: () => _openProductWarrantyEditor(
                      productId: doc.id,
                      productName: name,
                      currentWarranty: warranty,
                    ),
                    borderRadius: BorderRadius.circular(12),
                    child: Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: hasWarranty
                            ? Colors.green.shade50.withAlpha(120)
                            : Colors.white,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: hasWarranty
                              ? Colors.green.shade400
                              : Colors.grey.shade300,
                        ),
                      ),
                      child: Row(
                        children: [
                          CircleAvatar(
                            radius: 18,
                            backgroundColor: hasWarranty
                                ? Colors.green.shade100
                                : Colors.orange.shade50,
                            child: Icon(
                              hasWarranty
                                  ? Icons.verified_user_rounded
                                  : Icons.shield_outlined,
                              color: hasWarranty
                                  ? Colors.green.shade800
                                  : brandOrange,
                              size: 19,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontFamily: 'Cairo',
                                    fontWeight: FontWeight.bold,
                                    fontSize: 13.5,
                                    color: primaryNavy,
                                  ),
                                ),
                                const SizedBox(height: 3),
                                Row(
                                  children: [
                                    Text(
                                      '${context.fmtNum(price.toStringAsFixed(0))} ${isArabic ? 'ج.م' : 'EGP'}',
                                      style: TextStyle(
                                        fontFamily: 'Cairo',
                                        fontSize: 11.5,
                                        color: Colors.grey.shade700,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        hasWarranty
                                            ? '• $warranty'
                                            : context.tr('• لم يُحدد ضمان بعد', '• No warranty set yet'),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontFamily: 'Cairo',
                                          fontSize: 11.5,
                                          fontWeight: FontWeight.bold,
                                          color: hasWarranty
                                              ? Colors.green.shade800
                                              : Colors.orange.shade800,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 5,
                            ),
                            decoration: BoxDecoration(
                              color: primaryNavy,
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              context.tr('تعديل', 'Edit'),
                              style: const TextStyle(
                                fontFamily: 'Cairo',
                                fontSize: 11,
                                fontWeight: FontWeight.bold,
                                color: Colors.white,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildFilterChip(String label, String value) {
    final bool selected = _warrantyFilter == value;
    return Expanded(
      child: InkWell(
        onTap: () => setState(() => _warrantyFilter = value),
        borderRadius: BorderRadius.circular(10),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 7),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: selected ? primaryNavy : const Color(0xFFF5F7FA),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: selected ? brandOrange : Colors.grey.shade300,
            ),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontFamily: 'Cairo',
              fontSize: 11.5,
              fontWeight: FontWeight.bold,
              color: selected ? Colors.white : primaryNavy,
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: context.appDirection,
      child: Container(
        height: MediaQuery.of(context).size.height * 0.92,
        padding: EdgeInsets.only(
          bottom: MediaQuery.of(context).viewInsets.bottom + 14,
          top: 14,
          left: 18,
          right: 18,
        ),
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 5,
                decoration: BoxDecoration(
                  color: Colors.grey.shade300,
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
            ),
            const SizedBox(height: 14),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Row(
                    children: [
                      const Icon(
                        Icons.auto_awesome_rounded,
                        color: brandOrange,
                        size: 25,
                      ),
                      const SizedBox(width: 8),
                      Flexible(
                        child: Text(
                          context.tr('إعدادات ناصح وسياسات المتجر', 'Naaseh & Store Policies'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontFamily: 'Cairo',
                            fontSize: 16.5,
                            fontWeight: FontWeight.bold,
                            color: primaryNavy,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                InkWell(
                  onTap: () {
                    _stopVoicePreview();
                    Navigator.pop(context);
                  },
                  child: Container(
                    height: 32,
                    width: 32,
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: Colors.black, width: 2),
                    ),
                    child: const Icon(
                      Icons.close,
                      color: Colors.black,
                      size: 20,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),

            // مفتاح التبديل بين التبويبين
            Container(
              padding: const EdgeInsets.all(4),
              decoration: BoxDecoration(
                color: const Color(0xFFF1F5F9),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: InkWell(
                      onTap: () => setState(() => _selectedTab = 0),
                      borderRadius: BorderRadius.circular(10),
                      child: Container(
                        padding: const EdgeInsets.symmetric(vertical: 9),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: _selectedTab == 0
                              ? primaryNavy
                              : Colors.transparent,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          context.tr('سياسات المتجر والصوت', 'Policies & Voice'),
                          style: TextStyle(
                            fontFamily: 'Cairo',
                            fontSize: 12.5,
                            fontWeight: FontWeight.bold,
                            color: _selectedTab == 0
                                ? brandOrange
                                : primaryNavy,
                          ),
                        ),
                      ),
                    ),
                  ),
                  Expanded(
                    child: InkWell(
                      onTap: () {
                        _stopVoicePreview();
                        setState(() => _selectedTab = 1);
                      },
                      borderRadius: BorderRadius.circular(10),
                      child: Container(
                        padding: const EdgeInsets.symmetric(vertical: 9),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: _selectedTab == 1
                              ? primaryNavy
                              : Colors.transparent,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          context.tr('ضمان المنتجات', 'Product Warranties'),
                          style: TextStyle(
                            fontFamily: 'Cairo',
                            fontSize: 12.5,
                            fontWeight: FontWeight.bold,
                            color: _selectedTab == 1
                                ? brandOrange
                                : primaryNavy,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),

            Expanded(
              child: _selectedTab == 0
                  ? _buildPoliciesTab()
                  : _buildProductWarrantiesTab(),
            ),
          ],
        ),
      ),
    );
  }
}

// ============================================================================
// نافذة فرعية لتحديد ضمان كل منتج بشكل مستقل وآمن لدورة حياة الـ Controller
// ============================================================================
class _ProductWarrantyEditorSheet extends StatefulWidget {
  final String productId;
  final String productName;
  final String currentWarranty;
  final List<String> presets;

  const _ProductWarrantyEditorSheet({
    required this.productId,
    required this.productName,
    required this.currentWarranty,
    required this.presets,
  });

  @override
  State<_ProductWarrantyEditorSheet> createState() =>
      _ProductWarrantyEditorSheetState();
}

class _ProductWarrantyEditorSheetState
    extends State<_ProductWarrantyEditorSheet> {
  static const Color primaryNavy = Color(0xFF0D1B2A);
  static const Color brandOrange = Color(0xFFFF9F0A);

  late final TextEditingController _customController;
  bool _savingWarranty = false;

  @override
  void initState() {
    super.initState();
    _customController = TextEditingController(text: widget.currentWarranty);
  }

  @override
  void dispose() {
    _customController.dispose();
    super.dispose();
  }

  Future<void> _saveWarranty(String value) async {
    final bool isArabic = context.isArabicRead;
    setState(() => _savingWarranty = true);
    try {
      await FirebaseFirestore.instance
          .collection('products')
          .doc(widget.productId)
          .update({'warranty': value.trim()});
      if (!mounted) return;
      Navigator.pop(
        context,
        value.trim().isEmpty
            ? (isArabic ? 'تم مسح الضمان المخصص للمنتج' : 'Custom product warranty cleared')
            : (isArabic
            ? 'تم حفظ ضمان "${widget.productName}" بنجاح وتحديثه لناصح.'
            : 'Warranty for "${widget.productName}" saved and synced with Naaseh.'),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _savingWarranty = false);
      Navigator.pop(
        context,
        isArabic ? 'ERROR:خطأ في حفظ الضمان: $e' : 'ERROR:Error saving warranty: $e',
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: context.appDirection,
      child: Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.of(context).viewInsets.bottom,
        ),
        child: Container(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
          decoration: const BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Container(
                    width: 40,
                    height: 5,
                    decoration: BoxDecoration(
                      color: Colors.grey.shade300,
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    const Icon(
                      Icons.verified_user_rounded,
                      color: brandOrange,
                      size: 24,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        context.tr('تحديد ضمان المنتج', 'Set Product Warranty'),
                        style: const TextStyle(
                          fontFamily: 'Cairo',
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                          color: primaryNavy,
                        ),
                      ),
                    ),
                    InkWell(
                      onTap: () => Navigator.pop(context),
                      child: Container(
                        height: 30,
                        width: 30,
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: Colors.black, width: 1.8),
                        ),
                        child: const Icon(
                          Icons.close,
                          color: Colors.black,
                          size: 18,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  widget.productName,
                  style: TextStyle(
                    fontFamily: 'Cairo',
                    fontSize: 13,
                    fontWeight: FontWeight.bold,
                    color: Colors.grey.shade700,
                  ),
                ),
                const Divider(height: 22),
                Text(
                  context.tr('اختيار سريع:', 'Quick Select:'),
                  style: const TextStyle(
                    fontFamily: 'Cairo',
                    fontSize: 13,
                    fontWeight: FontWeight.bold,
                    color: primaryNavy,
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: widget.presets.map((preset) {
                    final bool isSelected =
                        _customController.text.trim() == preset;
                    return ChoiceChip(
                      label: Text(
                        preset,
                        style: TextStyle(
                          fontFamily: 'Cairo',
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                          color: isSelected ? Colors.white : primaryNavy,
                        ),
                      ),
                      selected: isSelected,
                      selectedColor: primaryNavy,
                      backgroundColor: const Color(0xFFF5F7FA),
                      side: BorderSide(
                        color: isSelected ? brandOrange : Colors.grey.shade300,
                      ),
                      onSelected: (_) {
                        setState(() {
                          _customController.text = preset;
                        });
                      },
                    );
                  }).toList(),
                ),
                const SizedBox(height: 16),
                TextFormField(
                  controller: _customController,
                  style: const TextStyle(
                    fontFamily: 'Cairo',
                    fontSize: 13.5,
                  ),
                  decoration: InputDecoration(
                    labelText: context.tr('أو اكتب تفاصيل الضمان المخصص للمنتج', 'Or enter custom warranty details'),
                    labelStyle: const TextStyle(
                      fontFamily: 'Cairo',
                      fontSize: 12.5,
                    ),
                    hintText: context.tr('مثال: ضمان المتجر 3 شهور ضد عيوب الصناعة', 'e.g., 3-month store warranty against defects'),
                    hintStyle: const TextStyle(
                      fontFamily: 'Cairo',
                      fontSize: 12,
                      color: Colors.grey,
                    ),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: const BorderSide(
                        color: brandOrange,
                        width: 1.5,
                      ),
                    ),
                    suffixIcon: IconButton(
                      icon: const Icon(Icons.clear, size: 18),
                      onPressed: () =>
                          setState(() => _customController.clear()),
                    ),
                  ),
                ),
                const SizedBox(height: 18),
                Row(
                  children: [
                    if (widget.currentWarranty.isNotEmpty) ...[
                      Expanded(
                        child: OutlinedButton(
                          style: OutlinedButton.styleFrom(
                            foregroundColor: Colors.red.shade700,
                            side: BorderSide(color: Colors.red.shade300),
                            padding: const EdgeInsets.symmetric(vertical: 13),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                          onPressed: _savingWarranty
                              ? null
                              : () => _saveWarranty(''),
                          child: Text(
                            context.tr('إزالة الضمان', 'Remove Warranty'),
                            style: const TextStyle(
                              fontFamily: 'Cairo',
                              fontWeight: FontWeight.bold,
                              fontSize: 13,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                    ],
                    Expanded(
                      flex: 2,
                      child: ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: brandOrange,
                          padding: const EdgeInsets.symmetric(vertical: 13),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        onPressed: _savingWarranty
                            ? null
                            : () => _saveWarranty(_customController.text),
                        child: _savingWarranty
                            ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(
                            color: Colors.white,
                            strokeWidth: 2,
                          ),
                        )
                            : Text(
                          context.tr('حفظ الضمان للمنتج ✅', 'Save Product Warranty ✅'),
                          style: const TextStyle(
                            fontFamily: 'Cairo',
                            fontWeight: FontWeight.bold,
                            fontSize: 14,
                            color: primaryNavy,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}