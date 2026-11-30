import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:image_cropper/image_cropper.dart';
import 'package:go_router/go_router.dart';
import '../../../core/localization/locale_cubit.dart';
import '../../../core/routing/routes.dart';
import '../services/ai_invoice_service.dart';

class AiPurchaseScreen extends StatefulWidget {
  const AiPurchaseScreen({super.key});

  @override
  State<AiPurchaseScreen> createState() => _AiPurchaseScreenState();
}

class _AiPurchaseScreenState extends State<AiPurchaseScreen> with SingleTickerProviderStateMixin {
  // 🚀 الألوان الثابتة للهوية
  final Color primaryNavy = const Color(0xFF0D1B2A);
  final Color brandOrange = Colors.orange.shade600;
  final Color bgSoftColor = const Color(0xFFF4F7FB);

  bool _isAnalyzing = false;
  File? _selectedFile;
  late AnimationController _pulseController;

  @override
  void initState() {
    super.initState();
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1200),
    )..repeat(reverse: true);
  }

  @override
  void dispose() {
    _pulseController.dispose();
    super.dispose();
  }

  Future<void> _cropImage(String sourcePath) async {
    final bool isArabic = context.isArabicRead;
    final String cropTitle = isArabic ? 'تحديد حدود الفاتورة' : 'Crop Invoice Bounds';

    final croppedFile = await ImageCropper().cropImage(
      sourcePath: sourcePath,
      compressQuality: 90,
      uiSettings: [
        AndroidUiSettings(
          toolbarTitle: cropTitle,
          toolbarColor: primaryNavy,
          toolbarWidgetColor: Colors.white,
          activeControlsWidgetColor: brandOrange,
          initAspectRatio: CropAspectRatioPreset.original,
          lockAspectRatio: false,
          hideBottomControls: false,
        ),
        IOSUiSettings(
          title: cropTitle,
        ),
      ],
    );

    if (croppedFile != null) {
      setState(() {
        _selectedFile = File(croppedFile.path);
      });
      _simulateAiParsing();
    }
  }

  Future<void> _captureFromCamera() async {
    final ImagePicker picker = ImagePicker();
    final XFile? photo = await picker.pickImage(source: ImageSource.camera);
    if (photo != null) {
      await _cropImage(photo.path);
    }
  }

  Future<void> _pickFromGallery() async {
    final ImagePicker picker = ImagePicker();
    final XFile? photo = await picker.pickImage(source: ImageSource.gallery);
    if (photo != null) {
      await _cropImage(photo.path);
    }
  }

  Future<void> _simulateAiParsing() async {
    if (_selectedFile == null) return;
    final bool isArabic = context.isArabicRead;
    setState(() => _isAnalyzing = true);
    HapticFeedback.heavyImpact();

    try {
      final extractedData = await AiInvoiceService.analyzeInvoice(_selectedFile!);
      if (!mounted) return;
      setState(() => _isAnalyzing = false);

      if (extractedData != null) {
        context.push(Routes.invoiceReview, extra: extractedData);
      } else {
        _showErrorDialog(
          isArabic
              ? '⚠️ الخدمة نجحت ولكنها أعادت بيانات فارغة (Null).'
              : '⚠️ The service succeeded but returned empty data (Null).',
        );
      }
    } catch (e, stackTrace) {
      if (!mounted) return;
      setState(() => _isAnalyzing = false);
      debugPrint('❌ AI Parsing Error StackTrace: $stackTrace');
      _showErrorDialog(
        isArabic
            ? '❌ خطأ تقني صريح:\n${e.toString()}'
            : '❌ Technical Error:\n${e.toString()}',
      );
    }
  }

  void _showErrorDialog(String errorMsg) {
    final bool isArabic = context.isArabicRead;
    showDialog(
      context: context,
      builder: (dialogContext) => Directionality(
        textDirection: isArabic ? TextDirection.rtl : TextDirection.ltr,
        child: AlertDialog(
          backgroundColor: Colors.white,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          title: Row(
            children: [
              const Icon(Icons.error_outline_rounded, color: Colors.red),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  isArabic ? 'عذراً، حدث خطأ' : 'Sorry, an error occurred',
                  style: const TextStyle(
                    fontFamily: 'Cairo',
                    fontWeight: FontWeight.bold,
                    fontSize: 16,
                    color: Colors.red,
                  ),
                ),
              ),
            ],
          ),
          content: SingleChildScrollView(
            child: Text(
              errorMsg,
              style: TextStyle(
                fontFamily: 'Cairo',
                fontSize: 13,
                height: 1.5,
                color: Colors.grey.shade700,
              ),
            ),
          ),
          actions: [
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: primaryNavy,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                elevation: 0,
              ),
              onPressed: () => Navigator.pop(dialogContext),
              child: Text(
                isArabic ? 'حسناً' : 'OK',
                style: const TextStyle(
                  color: Colors.white,
                  fontFamily: 'Cairo',
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: context.appDirection,
      child: Scaffold(
        backgroundColor: bgSoftColor,
        appBar: AppBar(
          automaticallyImplyLeading: false,
          title: Text(
            context.tr('الفاتورة الذكية', 'Smart Invoice'),
            style: TextStyle(
              fontFamily: 'Cairo',
              fontWeight: FontWeight.bold,
              fontSize: 18,
              color: primaryNavy,
            ),
          ),
          centerTitle: true,
          backgroundColor: Colors.transparent,
          elevation: 0,
          actions: [
            Padding(
              padding: const EdgeInsetsDirectional.only(end: 16.0, top: 8, bottom: 8),
              child: InkWell(
                onTap: () {
                  HapticFeedback.lightImpact();
                  if (Navigator.canPop(context)) {
                    Navigator.pop(context);
                  } else {
                    context.go(Routes.home);
                  }
                },
                borderRadius: BorderRadius.circular(8),
                child: Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: Colors.black, width: 1.5),
                  ),
                  child: const Icon(Icons.close_rounded, color: Colors.black, size: 20),
                ),
              ),
            ),
          ],
        ),
        body: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 24.0, vertical: 20),
            child: _isAnalyzing ? _buildAnalyzingState(context) : _buildUploadState(context),
          ),
        ),
      ),
    );
  }

  // 🚀 واجهة الرفع بهوية التطبيق (كارت كحلي، إطار برتقالي)
  Widget _buildUploadState(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(32),
      decoration: BoxDecoration(
        color: primaryNavy,
        borderRadius: BorderRadius.circular(32),
        border: Border.all(color: brandOrange, width: 2),
        boxShadow: [
          BoxShadow(color: brandOrange.withValues(alpha: 0.15), blurRadius: 24, offset: const Offset(0, 10)),
        ],
      ),
      child: Column(
        children: [
          Stack(
            alignment: Alignment.center,
            children: [
              Container(
                width: 90,
                height: 90,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: brandOrange.withValues(alpha: 0.15),
                ),
              ),
              Container(
                width: 70,
                height: 70,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: brandOrange,
                  boxShadow: [BoxShadow(color: brandOrange.withValues(alpha: 0.5), blurRadius: 15, offset: const Offset(0, 5))],
                ),
                child: const Icon(Icons.document_scanner_rounded, size: 35, color: Colors.white),
              ),
            ],
          ),
          const SizedBox(height: 32),

          Text(
            context.tr('مسح البيان الذكي', 'Smart Invoice Scan'),
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold, fontFamily: 'Cairo', color: Colors.white),
          ),
          const SizedBox(height: 12),

          Text(
            context.tr(
              'صور الفاتورة وسيقوم الذكاء الاصطناعي\nباستخراج الأصناف والأسعار في ثوانٍ.',
              'Capture the invoice and AI will\nextract items and prices in seconds.',
            ),
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 14, color: Colors.white70, fontFamily: 'Cairo', height: 1.6),
          ),
          const SizedBox(height: 40),

          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              onPressed: () {
                HapticFeedback.selectionClick();
                _captureFromCamera();
              },
              style: ElevatedButton.styleFrom(
                backgroundColor: brandOrange,
                padding: const EdgeInsets.symmetric(vertical: 18),
                elevation: 0,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
              ),
              icon: const Icon(Icons.camera_alt_rounded, size: 24, color: Colors.white),
              label: Text(
                context.tr('التقاط بالكاميرا', 'Capture with Camera'),
                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold, fontFamily: 'Cairo', color: Colors.white),
              ),
            ),
          ),

          const SizedBox(height: 16),

          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              onPressed: () {
                HapticFeedback.selectionClick();
                _pickFromGallery();
              },
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 18),
                elevation: 0,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
              ),
              icon: Icon(Icons.photo_library_rounded, size: 24, color: primaryNavy),
              label: Text(
                context.tr('اختيار من الاستوديو', 'Choose from Gallery'),
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, fontFamily: 'Cairo', color: primaryNavy),
              ),
            ),
          ),
        ],
      ),
    );
  }

  // 🚀 واجهة التحميل بنفس الستايل (كارت كحلي بإطار برتقالي)
  Widget _buildAnalyzingState(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 50, horizontal: 20),
      decoration: BoxDecoration(
        color: primaryNavy,
        borderRadius: BorderRadius.circular(32),
        border: Border.all(color: brandOrange, width: 2),
        boxShadow: [
          BoxShadow(color: brandOrange.withValues(alpha: 0.15), blurRadius: 24, offset: const Offset(0, 10)),
        ],
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          AnimatedBuilder(
            animation: _pulseController,
            builder: (context, child) {
              return Stack(
                alignment: Alignment.center,
                children: [
                  Transform.scale(
                    scale: 1.0 + (_pulseController.value * 0.5),
                    child: Container(
                      width: 100,
                      height: 100,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: brandOrange.withValues(alpha: (1.0 - _pulseController.value) * 0.3),
                      ),
                    ),
                  ),
                  Container(
                    width: 90,
                    height: 90,
                    decoration: BoxDecoration(
                      color: brandOrange,
                      shape: BoxShape.circle,
                      boxShadow: [BoxShadow(color: brandOrange.withValues(alpha: 0.5), blurRadius: 20)],
                    ),
                    child: const Icon(Icons.auto_awesome, size: 40, color: Colors.white),
                  ),
                ],
              );
            },
          ),
          const SizedBox(height: 40),

          Text(
            context.tr('جاري المعالجة الذكية...', 'Smart Processing...'),
            style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold, fontFamily: 'Cairo', color: Colors.white),
          ),
          const SizedBox(height: 12),

          Text(
            context.tr(
              'الذكاء الاصطناعي يقرأ فاتورتك الآن\nويستخرج البيانات بدقة.',
              'AI is reading your invoice now\nand extracting data accurately.',
            ),
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 14, color: Colors.white70, fontFamily: 'Cairo', fontWeight: FontWeight.w600, height: 1.5),
          ),
          const SizedBox(height: 30),

          SizedBox(
            width: 150,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: LinearProgressIndicator(
                backgroundColor: Colors.white.withValues(alpha: 0.1),
                valueColor: AlwaysStoppedAnimation<Color>(brandOrange),
                minHeight: 4,
              ),
            ),
          ),
        ],
      ),
    );
  }
}