import 'dart:async';
import 'dart:io';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import '../../../core/localization/locale_cubit.dart';
import '../../../core/routing/routes.dart';
import '../../on_demand/core/on_demand_ui.dart';
import '../../on_demand/data/models/on_demand_config_model.dart';
import '../../on_demand/data/models/on_demand_product_model.dart';
import 'widgets/ai_product_comparison_sheet.dart';
import 'widgets/google_image_picker_dialog.dart';
import 'widgets/product_intelligence_helpers.dart';

typedef StringList = List<String>;
typedef JsonMap = Map<String, dynamic>;

class ManageProductsScreen extends StatefulWidget {
  final bool embedded;

  const ManageProductsScreen({
    super.key,
    this.embedded = false,
  });

  @override
  State<ManageProductsScreen> createState() => _ManageProductsScreenState();
}

class _ManageProductsScreenState extends State<ManageProductsScreen> {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  final ImagePicker _picker = ImagePicker();

  final Color appPrimaryColor = const Color(0xFF0B1E3F);
  final Color appSecondaryColor = const Color(0xFFFF9F0A);

  String currentStatusFilter = 'all';
  String currentCategoryFilter = 'الكل';
  String searchQuery = '';

  final TextEditingController _searchController = TextEditingController();
  final FocusNode _searchFocus = FocusNode();

  OnDemandConfigModel _config = OnDemandConfigModel.defaults();
  List<OnDemandProductModel> _onDemandProducts = const [];
  StreamSubscription<OnDemandConfigModel>? _configSub;
  StreamSubscription<QuerySnapshot>? _onDemandSub;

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
    _configSub = ProductIntelligenceHelpers.watchConfig().listen((cfg) {
      if (mounted) setState(() => _config = cfg);
    });
    _onDemandSub = _firestore
        .collection('on_demand_products')
        .where('isArchived', isEqualTo: false)
        .snapshots()
        .listen((snap) {
      final parsed = <OnDemandProductModel>[];
      for (final d in snap.docs) {
        try {
          final data = JsonMap.from((d.data() as Map?) ?? const {});
          parsed.add(OnDemandProductModel.fromJson(data, d.id));
        } catch (_) {}
      }
      if (mounted) setState(() => _onDemandProducts = parsed);
    });
  }

  double _toDouble(dynamic value) {
    if (value == null) return 0.0;
    if (value is num) return value.toDouble();
    return double.tryParse(value.toString()) ?? 0.0;
  }

  int _toInt(dynamic value, {int defaultValue = 0}) {
    if (value == null) return defaultValue;
    if (value is num) return value.toInt();
    return int.tryParse(value.toString()) ?? defaultValue;
  }

  @override
  void dispose() {
    _configSub?.cancel();
    _onDemandSub?.cancel();
    _searchController.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  void _showSuccessCenterDialog(String message) {
    if (!mounted) return;
    final bool isArabic = context.isArabicRead;
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => Directionality(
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
                    color: appSecondaryColor.withValues(alpha: 0.15),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    Icons.check_circle_rounded,
                    color: appSecondaryColor,
                    size: 60,
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  isArabic ? 'تم بنجاح' : 'Success',
                  style: TextStyle(
                    fontFamily: 'Cairo',
                    fontWeight: FontWeight.bold,
                    fontSize: 22,
                    color: appPrimaryColor,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  message,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontFamily: 'Cairo',
                    fontSize: 15,
                    fontWeight: FontWeight.bold,
                    color: appPrimaryColor.withValues(alpha: 0.8),
                  ),
                ),
                const SizedBox(height: 24),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: appPrimaryColor,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      elevation: 0,
                    ),
                    onPressed: () => Navigator.pop(ctx),
                    child: Text(
                      isArabic ? 'حسناً' : 'OK',
                      style: const TextStyle(
                        fontFamily: 'Cairo',
                        fontSize: 16,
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
      builder: (ctx) => Directionality(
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
                    color: Colors.red.withValues(alpha: 0.1),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    Icons.error_outline_rounded,
                    color: Colors.red,
                    size: 60,
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  isArabic ? 'تنبيه' : 'Notice',
                  style: TextStyle(
                    fontFamily: 'Cairo',
                    fontWeight: FontWeight.bold,
                    fontSize: 22,
                    color: appPrimaryColor,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  message,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontFamily: 'Cairo',
                    fontSize: 15,
                    fontWeight: FontWeight.bold,
                    color: Colors.black87,
                  ),
                ),
                const SizedBox(height: 24),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.grey.shade200,
                      foregroundColor: appPrimaryColor,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      elevation: 0,
                    ),
                    onPressed: () => Navigator.pop(ctx),
                    child: Text(
                      isArabic ? 'إغلاق' : 'Close',
                      style: const TextStyle(
                        fontFamily: 'Cairo',
                        fontSize: 16,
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

  void _showDescriptionSheet({
    required String productName,
    required String description,
    String? docId,
    bool isGeneratedDraft = false,
  }) {
    final bool isArabic = context.isArabicRead;
    final TextEditingController descController =
    TextEditingController(text: description);

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Directionality(
        textDirection: isArabic ? TextDirection.rtl : TextDirection.ltr,
        child: Padding(
          padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
          child: Container(
            decoration: const BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.vertical(top: Radius.circular(25)),
            ),
            padding: const EdgeInsets.fromLTRB(22, 14, 22, 24),
            child: SingleChildScrollView(
              physics: const BouncingScrollPhysics(),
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
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Icon(
                        isGeneratedDraft
                            ? Icons.auto_awesome
                            : Icons.description_rounded,
                        color: isGeneratedDraft ? Colors.purple : appSecondaryColor,
                        size: 22,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          isGeneratedDraft
                              ? (isArabic
                              ? 'اعتماد وصف AI: $productName'
                              : 'Approve AI Description: $productName')
                              : (isArabic
                              ? 'وصف المنتج: $productName'
                              : 'Product Description: $productName'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontFamily: 'Cairo',
                            fontWeight: FontWeight.bold,
                            fontSize: 16,
                            color: appPrimaryColor,
                          ),
                        ),
                      ),
                      IconButton(
                        icon: const Icon(
                          Icons.close_rounded,
                          color: Colors.grey,
                          size: 26,
                        ),
                        onPressed: () => Navigator.pop(ctx),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  if (isGeneratedDraft && docId != null)
                    TextField(
                      controller: descController,
                      maxLines: 5,
                      style: TextStyle(
                        fontFamily: 'Cairo',
                        fontSize: 13.5,
                        height: 1.55,
                        fontWeight: FontWeight.w600,
                        color: appPrimaryColor,
                      ),
                      decoration: InputDecoration(
                        filled: true,
                        fillColor: const Color(0xFFF5F7FA),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(14),
                          borderSide: BorderSide(color: Colors.grey.shade300),
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(14),
                          borderSide: BorderSide(
                            color: appSecondaryColor,
                            width: 1.5,
                          ),
                        ),
                      ),
                    )
                  else
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF5F7FA),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: Colors.grey.shade200),
                      ),
                      child: Text(
                        description.isNotEmpty
                            ? description
                            : (isArabic
                            ? 'لا يوجد وصف مسجل لهذا المنتج بعد.'
                            : 'No description recorded for this product yet.'),
                        style: TextStyle(
                          fontFamily: 'Cairo',
                          fontSize: 13.5,
                          height: 1.6,
                          fontWeight: FontWeight.w600,
                          color: description.isNotEmpty
                              ? appPrimaryColor
                              : Colors.grey.shade600,
                        ),
                      ),
                    ),
                  const SizedBox(height: 18),
                  if (isGeneratedDraft && docId != null)
                    ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: appSecondaryColor,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 13),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                        elevation: 0,
                      ),
                      onPressed: () async {
                        final String finalText = descController.text.trim();
                        if (finalText.isEmpty) {
                          _showErrorCenterDialog(
                            isArabic
                                ? 'لا يمكن اعتماد وصف فارغ.'
                                : 'Cannot approve an empty description.',
                          );
                          return;
                        }
                        Navigator.pop(ctx);
                        _showLoadingDialog(
                          isArabic
                              ? 'جاري اعتماد الوصف...'
                              : 'Saving description...',
                        );
                        try {
                          await _firestore
                              .collection('products')
                              .doc(docId)
                              .update({'description': finalText});
                          if (!mounted) return;
                          Navigator.of(context, rootNavigator: true).pop();
                          _showSuccessCenterDialog(
                            isArabic
                                ? 'تم الوصف بنجاح'
                                : 'Description saved successfully',
                          );
                        } catch (e) {
                          if (!mounted) return;
                          Navigator.of(context, rootNavigator: true).pop();
                          _showErrorCenterDialog(
                            isArabic
                                ? 'تعذر حفظ الوصف: $e'
                                : 'Failed to save description: $e',
                          );
                        }
                      },
                      icon: const Icon(Icons.check_circle_rounded, size: 18),
                      label: Text(
                        isArabic ? 'اعتماد الوصف' : 'Approve Description',
                        style: const TextStyle(
                          fontFamily: 'Cairo',
                          fontWeight: FontWeight.bold,
                          fontSize: 15,
                        ),
                      ),
                    )
                  else
                    ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: appPrimaryColor,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 13),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                        elevation: 0,
                      ),
                      onPressed: () => Navigator.pop(ctx),
                      child: Text(
                        isArabic ? 'إغلاق' : 'Close',
                        style: const TextStyle(
                          fontFamily: 'Cairo',
                          fontWeight: FontWeight.bold,
                          fontSize: 15,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _generateAIDescription(String docId, String productName) async {
    final bool isArabic = context.isArabicRead;
    _showLoadingDialog(
      isArabic ? 'جاري توليد الوصف...' : 'Generating description...',
    );

    try {
      final HttpsCallable callable = FirebaseFunctions.instance.httpsCallable(
        'generateProductDescription',
        options: HttpsCallableOptions(
          timeout: const Duration(seconds: 60),
        ),
      );

      final result = await callable.call({
        'productName': productName,
        'prompt':
        'اكتب وصف تسويقي احترافي وجذاب باللغة العربية لمنتج اسمه "$productName". الوصف يكون في حدود 3 سطور، يبرز مميزات المنتج ويقنع العميل بالشراء، بدون ذكر أي أسعار أو أسماء موردين أو أرقام فواتير.',
      });

      final String generatedDescription = result.data is Map
          ? (result.data['description'] ?? result.data['result'] ?? '')
          .toString()
          .trim()
          : result.data.toString().trim();

      if (!mounted) return;
      Navigator.of(context, rootNavigator: true).pop();

      if (generatedDescription.isNotEmpty) {
        _showDescriptionSheet(
          productName: productName,
          description: generatedDescription,
          docId: docId,
          isGeneratedDraft: true,
        );
      } else {
        throw Exception(
          isArabic
              ? 'الرد الوارد من السيرفر فارغ.'
              : 'Empty response from server.',
        );
      }
    } catch (e) {
      if (!mounted) return;
      Navigator.of(context, rootNavigator: true).pop();
      _showErrorCenterDialog(
        isArabic
            ? 'فشل الاتصال بالخدمة السحابية:\n$e'
            : 'Cloud service connection failed:\n$e',
      );
    }
  }

  Future<void> _checkMarketPriceForStock({
    required String docId,
    required String productName,
    required String brand,
    required String modelNumber,
    required double currentSellingPrice,
    required double baseCost,
  }) async {
    final bool isArabic = context.isArabicRead;
    final newPrice = await ProductIntelligenceHelpers.showMarketPriceCheckModal(
      context: context,
      config: _config,
      productName: productName,
      brand: brand,
      modelNumber: modelNumber,
      currentSellingPrice: currentSellingPrice,
      baseCost: baseCost,
    );

    if (newPrice == null || newPrice <= 0 || !mounted) return;

    _showLoadingDialog(
      isArabic ? 'جاري تحديث سعر البيع...' : 'Updating selling price...',
    );
    try {
      await _firestore.collection('products').doc(docId).update({
        'price': odRoundMoney(newPrice),
        'updatedAt': FieldValue.serverTimestamp(),
      });
      if (!mounted) return;
      Navigator.of(context, rootNavigator: true).pop();
      _showSuccessCenterDialog(
        isArabic
            ? 'تم تحديث سعر البيع إلى ${OnDemandUI.formatMoney(context, newPrice)} بنجاح'
            : 'Selling price updated to ${OnDemandUI.formatMoney(context, newPrice)}',
      );
    } catch (e) {
      if (!mounted) return;
      Navigator.of(context, rootNavigator: true).pop();
      _showErrorCenterDialog(
        isArabic ? 'تعذر تحديث السعر: $e' : 'Failed to update price: $e',
      );
    }
  }

  Future<void> _toggleProductActiveWithGuard({
    required String docId,
    required String displayName,
    required bool nextActive,
    required double sellingPrice,
    required double baseCost,
    required bool hasImages,
    required bool hasDescription,
  }) async {
    HapticFeedback.lightImpact();
    if (nextActive) {
      final allowed = await ProductIntelligenceHelpers.confirmPublishWithGuards(
        context: context,
        config: _config,
        productName: displayName,
        sellingPrice: sellingPrice,
        baseCost: baseCost,
        hasImages: hasImages,
        hasDescription: hasDescription,
      );
      if (!allowed || !mounted) return;
    }

    await _firestore.collection('products').doc(docId).update({
      'isActive': nextActive,
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }

  Future<void> _bulkDeleteImages(
      String docId,
      List<String> imagesToDelete,
      ) async {
    final bool isArabic = context.isArabicRead;
    _showLoadingDialog(isArabic ? 'جاري الحذف...' : 'Deleting...');
    try {
      await _firestore.collection('products').doc(docId).update({
        'imageUrls': FieldValue.arrayRemove(imagesToDelete),
      });
      final docSnap = await _firestore.collection('products').doc(docId).get();
      if (docSnap.exists &&
          imagesToDelete.contains(docSnap.data()?['imageUrl'])) {
        await _firestore
            .collection('products')
            .doc(docId)
            .update({'imageUrl': FieldValue.delete()});
      }
      if (!mounted) return;
      Navigator.of(context, rootNavigator: true).pop();
      _showSuccessCenterDialog(
        isArabic ? 'تم حذف الصور بنجاح' : 'Images deleted successfully',
      );
    } catch (e) {
      if (!mounted) return;
      Navigator.of(context, rootNavigator: true).pop();
      _showErrorCenterDialog(
        isArabic ? 'خطأ أثناء الحذف: $e' : 'Error while deleting: $e',
      );
    }
  }

  void _openFullGalleryAndManage(
      String docId,
      String productName,
      List<String> currentImages,
      ) {
    final bool isArabic = context.isArabicRead;
    final Set<String> selectedForDeletion = {};
    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (dialogContext, setStateSB) {
          return Directionality(
            textDirection: isArabic ? TextDirection.rtl : TextDirection.ltr,
            child: AlertDialog(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(20),
              ),
              title: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Text(
                      isArabic
                          ? 'معرض صور:\n$productName'
                          : 'Image Gallery:\n$productName',
                      style: const TextStyle(
                        fontFamily: 'Cairo',
                        fontSize: 14,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  if (selectedForDeletion.isNotEmpty)
                    IconButton(
                      icon: const Icon(Icons.delete, color: Colors.red),
                      onPressed: () async {
                        Navigator.pop(ctx);
                        await _bulkDeleteImages(
                          docId,
                          selectedForDeletion.toList(),
                        );
                      },
                    ),
                ],
              ),
              content: SizedBox(
                width: double.maxFinite,
                height: 400,
                child: currentImages.isEmpty
                    ? Center(
                  child: Text(
                    isArabic
                        ? 'لا توجد صور لهذا المنتج'
                        : 'No images for this product',
                    style: const TextStyle(fontFamily: 'Cairo'),
                  ),
                )
                    : GridView.builder(
                  gridDelegate:
                  const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 2,
                    crossAxisSpacing: 10,
                    mainAxisSpacing: 10,
                  ),
                  itemCount: currentImages.length,
                  itemBuilder: (gridContext, index) {
                    final img = currentImages[index];
                    final isSelected = selectedForDeletion.contains(img);
                    return GestureDetector(
                      onTap: () {
                        if (selectedForDeletion.isNotEmpty) {
                          setStateSB(() {
                            if (isSelected) {
                              selectedForDeletion.remove(img);
                            } else {
                              selectedForDeletion.add(img);
                            }
                          });
                        }
                      },
                      onLongPress: () {
                        setStateSB(() {
                          if (isSelected) {
                            selectedForDeletion.remove(img);
                          } else {
                            selectedForDeletion.add(img);
                          }
                        });
                      },
                      child: Container(
                        decoration: BoxDecoration(
                          border: Border.all(
                            color: isSelected
                                ? Colors.red
                                : Colors.grey.shade300,
                            width: isSelected ? 3 : 1,
                          ),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            ClipRRect(
                              borderRadius: BorderRadius.circular(10),
                              child: Image.network(img, fit: BoxFit.cover),
                            ),
                            if (isSelected)
                              Container(
                                decoration: BoxDecoration(
                                  color:
                                  Colors.red.withValues(alpha: 0.4),
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: const Icon(
                                  Icons.delete_outline,
                                  color: Colors.white,
                                  size: 40,
                                ),
                              ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: Text(
                    isArabic ? 'إغلاق' : 'Close',
                    style: const TextStyle(
                      fontFamily: 'Cairo',
                      color: Colors.grey,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: appSecondaryColor,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                    elevation: 0,
                  ),
                  onPressed: () {
                    Navigator.pop(ctx);
                    _showImageUpdateOptions(docId, productName);
                  },
                  icon: const Icon(Icons.add, color: Colors.white, size: 18),
                  label: Text(
                    isArabic ? 'أضف المزيد' : 'Add More',
                    style: const TextStyle(
                      fontFamily: 'Cairo',
                      color: Colors.white,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Future<void> _pickAndUploadImages(ImageSource source, String docId) async {
    final bool isArabic = context.isArabicRead;
    List<XFile> pickedFiles = [];
    if (source == ImageSource.gallery) {
      pickedFiles = await _picker.pickMultiImage(imageQuality: 80);
    } else {
      final XFile? singleFile =
      await _picker.pickImage(source: source, imageQuality: 80);
      if (singleFile != null) pickedFiles.add(singleFile);
    }
    if (pickedFiles.isEmpty || !mounted) return;

    _showLoadingDialog(isArabic ? 'جاري رفع الصور...' : 'Uploading images...');

    try {
      final List<String> uploadedUrls = [];
      for (final pickedFile in pickedFiles) {
        final String fileName =
            'products_images/${docId}_${DateTime.now().millisecondsSinceEpoch}.jpg';
        final TaskSnapshot snapshot = await FirebaseStorage.instance
            .ref()
            .child(fileName)
            .putFile(File(pickedFile.path));
        uploadedUrls.add(await snapshot.ref.getDownloadURL());
      }
      await _firestore
          .collection('products')
          .doc(docId)
          .update({'imageUrls': FieldValue.arrayUnion(uploadedUrls)});

      if (!mounted) return;
      Navigator.of(context, rootNavigator: true).pop();
      _showSuccessCenterDialog(
        isArabic ? 'تم إضافة الصور بنجاح' : 'Images added successfully',
      );
    } catch (e) {
      if (!mounted) return;
      Navigator.of(context, rootNavigator: true).pop();
      _showErrorCenterDialog(
        isArabic ? 'فشل الرفع: $e' : 'Upload failed: $e',
      );
    }
  }

  Future<void> _pickFromGoogleSearch(String docId, String productName) async {
    final bool isArabic = context.isArabicRead;
    final StringList? selectedImageUrls = await showDialog<StringList>(
      context: context,
      barrierDismissible: false,
      useRootNavigator: true,
      builder: (dialogContext) =>
          GoogleImagePickerDialog(productName: productName),
    );

    if (!mounted) return;

    if (selectedImageUrls != null && selectedImageUrls.isNotEmpty) {
      _showLoadingDialog(isArabic ? 'جاري الربط...' : 'Linking images...');

      try {
        await _firestore
            .collection('products')
            .doc(docId)
            .update({'imageUrls': FieldValue.arrayUnion(selectedImageUrls)});
        if (!mounted) return;
        Navigator.of(context, rootNavigator: true).pop();
        _showSuccessCenterDialog(
          isArabic
              ? 'تم إضافة صور جوجل بنجاح'
              : 'Google images added successfully',
        );
      } catch (e) {
        if (!mounted) return;
        Navigator.of(context, rootNavigator: true).pop();
        _showErrorCenterDialog(
          isArabic ? 'فشل ربط الصور: $e' : 'Failed to link images: $e',
        );
      }
    }
  }

  void _showLoadingDialog(String msg) {
    if (!mounted) return;
    final bool isArabic = context.isArabicRead;
    showDialog(
      context: context,
      barrierDismissible: false,
      useRootNavigator: true,
      builder: (dialogContext) => Directionality(
        textDirection: isArabic ? TextDirection.rtl : TextDirection.ltr,
        child: AlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              CircularProgressIndicator(color: appSecondaryColor),
              const SizedBox(height: 16),
              Text(
                msg,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontFamily: 'Cairo',
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _showImageUpdateOptions(String docId, String productName) {
    final bool isArabic = context.isArabicRead;
    showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(25)),
      ),
      builder: (ctx) => Directionality(
        textDirection: isArabic ? TextDirection.rtl : TextDirection.ltr,
        child: Padding(
          padding: const EdgeInsets.all(24.0),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 40,
                height: 5,
                decoration: BoxDecoration(
                  color: Colors.grey.shade300,
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              const SizedBox(height: 20),
              Text(
                isArabic
                    ? 'إضافة صور لـ:\n$productName'
                    : 'Add images for:\n$productName',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontFamily: 'Cairo',
                  fontWeight: FontWeight.bold,
                  fontSize: 16,
                  color: appPrimaryColor,
                ),
              ),
              const Divider(thickness: 1, height: 30),
              ListTile(
                leading: Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: appSecondaryColor.withValues(alpha: 0.1),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    Icons.travel_explore,
                    color: appSecondaryColor,
                    size: 24,
                  ),
                ),
                title: Text(
                  isArabic ? 'بحث من جوجل 🌐' : 'Search Google 🌐',
                  style: const TextStyle(
                    fontFamily: 'Cairo',
                    fontWeight: FontWeight.bold,
                  ),
                ),
                onTap: () {
                  Navigator.pop(ctx);
                  _pickFromGoogleSearch(docId, productName);
                },
              ),
              ListTile(
                leading: Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: Colors.blue.withValues(alpha: 0.1),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    Icons.photo_library,
                    color: Colors.blue,
                    size: 24,
                  ),
                ),
                title: Text(
                  isArabic ? 'اختيار من المعرض 🖼️' : 'Choose from Gallery 🖼️',
                  style: const TextStyle(
                    fontFamily: 'Cairo',
                    fontWeight: FontWeight.bold,
                  ),
                ),
                onTap: () {
                  Navigator.pop(ctx);
                  _pickAndUploadImages(ImageSource.gallery, docId);
                },
              ),
              ListTile(
                leading: Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: Colors.teal.withValues(alpha: 0.1),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    Icons.camera_alt,
                    color: Colors.teal,
                    size: 24,
                  ),
                ),
                title: Text(
                  isArabic ? 'التقاط كاميرا 📸' : 'Take a Photo 📸',
                  style: const TextStyle(
                    fontFamily: 'Cairo',
                    fontWeight: FontWeight.bold,
                  ),
                ),
                onTap: () {
                  Navigator.pop(ctx);
                  _pickAndUploadImages(ImageSource.camera, docId);
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _navigateToEditProduct(String docId, JsonMap productData) {
    final JsonMap extraData = {'id': docId, ...productData};
    context.push(Routes.addProduct, extra: extraData);
  }

  void _showWarrantyModal(
      String docId,
      String productName,
      String currentWarranty,
      ) {
    final bool isArabic = context.isArabicRead;
    final TextEditingController warrantyController =
    TextEditingController(text: currentWarranty);

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => StatefulBuilder(
        builder: (sheetContext, setStateSB) {
          Future<void> saveWarrantyValue(String value) async {
            FocusManager.instance.primaryFocus?.unfocus();
            Navigator.pop(ctx);
            _showLoadingDialog(
              isArabic ? 'جاري حفظ الضمان...' : 'Saving warranty...',
            );
            try {
              await _firestore.collection('products').doc(docId).update({
                'warranty': value.trim(),
              });
              if (!mounted) return;
              Navigator.of(context, rootNavigator: true).pop();
              _showSuccessCenterDialog(
                value.trim().isEmpty
                    ? (isArabic
                    ? 'تم إزالة الضمان المخصص للمنتج'
                    : 'Custom product warranty removed')
                    : (isArabic
                    ? 'تم حفظ ضمان المنتج بنجاح وتحديثه لناصح'
                    : 'Product warranty saved and synced with Naaseh'),
              );
            } catch (e) {
              if (!mounted) return;
              Navigator.of(context, rootNavigator: true).pop();
              _showErrorCenterDialog(
                isArabic
                    ? 'حدث خطأ أثناء حفظ الضمان: $e'
                    : 'Error while saving warranty: $e',
              );
            }
          }

          return Directionality(
            textDirection: isArabic ? TextDirection.rtl : TextDirection.ltr,
            child: GestureDetector(
              onTap: () => FocusManager.instance.primaryFocus?.unfocus(),
              child: Padding(
                padding: EdgeInsets.only(
                  bottom: MediaQuery.of(ctx).viewInsets.bottom,
                ),
                child: SingleChildScrollView(
                  physics: const BouncingScrollPhysics(),
                  child: Container(
                    decoration: const BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.vertical(
                        top: Radius.circular(25),
                      ),
                    ),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 24,
                      vertical: 16,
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
                        const SizedBox(height: 12),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            const SizedBox(width: 20),
                            Expanded(
                              child: Padding(
                                padding: const EdgeInsets.only(top: 8.0),
                                child: Text(
                                  isArabic
                                      ? 'ضمان المنتج: $productName'
                                      : 'Product Warranty: $productName',
                                  style: TextStyle(
                                    fontFamily: 'Cairo',
                                    fontSize: 16,
                                    fontWeight: FontWeight.bold,
                                    color: appPrimaryColor,
                                  ),
                                  textAlign: TextAlign.center,
                                ),
                              ),
                            ),
                            IconButton(
                              icon: const Icon(
                                Icons.close_rounded,
                                color: Colors.grey,
                                size: 28,
                              ),
                              onPressed: () => Navigator.pop(ctx),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        Text(
                          isArabic
                              ? 'اختر مدة ونوع الضمان:'
                              : 'Select warranty duration & type:',
                          style: TextStyle(
                            fontFamily: 'Cairo',
                            fontSize: 13,
                            fontWeight: FontWeight.bold,
                            color: appPrimaryColor,
                          ),
                        ),
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: _warrantyPresets.map((preset) {
                            final bool isSelected =
                                warrantyController.text.trim() == preset;
                            return ChoiceChip(
                              label: Text(
                                preset,
                                style: TextStyle(
                                  fontFamily: 'Cairo',
                                  fontSize: 12,
                                  fontWeight: FontWeight.bold,
                                  color: isSelected
                                      ? Colors.white
                                      : appPrimaryColor,
                                ),
                              ),
                              selected: isSelected,
                              selectedColor: appPrimaryColor,
                              backgroundColor: Colors.grey.shade100,
                              side: BorderSide(
                                color: isSelected
                                    ? appSecondaryColor
                                    : Colors.grey.shade300,
                              ),
                              onSelected: (_) {
                                HapticFeedback.selectionClick();
                                setStateSB(() {
                                  warrantyController.text = preset;
                                });
                              },
                            );
                          }).toList(),
                        ),
                        const SizedBox(height: 16),
                        TextField(
                          controller: warrantyController,
                          keyboardType: TextInputType.text,
                          textInputAction: TextInputAction.done,
                          style: const TextStyle(
                            fontFamily: 'Cairo',
                            fontWeight: FontWeight.bold,
                            fontSize: 14,
                          ),
                          decoration: InputDecoration(
                            labelText: isArabic
                                ? 'أو اكتب الضمان يدوياً'
                                : 'Or enter warranty manually',
                            labelStyle: const TextStyle(
                              fontFamily: 'Cairo',
                              fontSize: 13,
                              color: Colors.grey,
                            ),
                            filled: true,
                            fillColor: Colors.grey.shade50,
                            prefixIcon: Icon(
                              Icons.verified_user_rounded,
                              color: appSecondaryColor,
                            ),
                            suffixIcon: IconButton(
                              icon: const Icon(
                                Icons.clear,
                                color: Colors.grey,
                                size: 18,
                              ),
                              onPressed: () =>
                                  setStateSB(() => warrantyController.clear()),
                            ),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(12),
                              borderSide: BorderSide.none,
                            ),
                          ),
                        ),
                        const SizedBox(height: 20),
                        Row(
                          children: [
                            if (currentWarranty.isNotEmpty) ...[
                              Expanded(
                                child: OutlinedButton(
                                  style: OutlinedButton.styleFrom(
                                    foregroundColor: Colors.red.shade700,
                                    side:
                                    BorderSide(color: Colors.red.shade300),
                                    padding: const EdgeInsets.symmetric(
                                      vertical: 14,
                                    ),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(12),
                                    ),
                                  ),
                                  onPressed: () => saveWarrantyValue(''),
                                  child: Text(
                                    isArabic ? 'إزالة' : 'Remove',
                                    style: const TextStyle(
                                      fontFamily: 'Cairo',
                                      fontWeight: FontWeight.bold,
                                      fontSize: 14,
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
                                  backgroundColor: appSecondaryColor,
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 14,
                                  ),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  elevation: 0,
                                ),
                                onPressed: () =>
                                    saveWarrantyValue(warrantyController.text),
                                child: Text(
                                  isArabic ? 'حفظ الضمان' : 'Save Warranty',
                                  style: const TextStyle(
                                    fontFamily: 'Cairo',
                                    color: Colors.white,
                                    fontSize: 16,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  /// نافذة إضافة دفعة كمية مع إلزام السبب المحاسبي وتوليد القيد المقابل تلقائياً داخل WriteBatch
  void _showAddBatchModal({
    required String docId,
    required String productName,
    required double currentSellingPrice,
    required StockCostSnapshot existingCost,
  }) {
    final bool isArabic = context.isArabicRead;
    final TextEditingController quantityController = TextEditingController();
    final TextEditingController costPriceController = TextEditingController(
      text: existingCost.latestCost > 0
          ? existingCost.latestCost.toStringAsFixed(0)
          : '',
    );
    final TextEditingController supplierController = TextEditingController(
      text: existingCost.lastSupplier,
    );

    final FocusNode qtyFocus = FocusNode();
    final FocusNode costFocus = FocusNode();
    final FocusNode supplierFocus = FocusNode();

    String selectedReason = 'opening_balance';
    final List<({String id, String ar, String en})> reasonOptions = [
      (id: 'opening_balance', ar: 'بضاعة أول المدة', en: 'Opening Stock'),
      (id: 'audit_adjustment', ar: 'تسوية جرد (+)', en: 'Audit Surplus'),
      (id: 'supplier_gift', ar: 'هدية / بونص مورد', en: 'Supplier Bonus'),
      (id: 'manual_cash_buy', ar: 'شراء نقدي (خزينة)', en: 'Cash Purchase'),
    ];

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => StatefulBuilder(
        builder: (sheetCtx, setModalState) {
          final enteredCost = odParseDouble(costPriceController.text);
          final bool isPriceAnomaly = existingCost.latestCost > 0 &&
              enteredCost > 0 &&
              _config.isPriceAnomaly(existingCost.latestCost, enteredCost);
          final bool costExceedsSelling =
              enteredCost > 0 && currentSellingPrice > 0 && enteredCost >= currentSellingPrice;

          return Directionality(
            textDirection: isArabic ? TextDirection.rtl : TextDirection.ltr,
            child: GestureDetector(
              onTap: () => FocusManager.instance.primaryFocus?.unfocus(),
              child: Padding(
                padding: EdgeInsets.only(
                  bottom: MediaQuery.of(ctx).viewInsets.bottom,
                ),
                child: SingleChildScrollView(
                  physics: const BouncingScrollPhysics(),
                  child: Container(
                    decoration: const BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.vertical(
                        top: Radius.circular(25),
                      ),
                    ),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 22,
                      vertical: 16,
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
                        const SizedBox(height: 10),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            const SizedBox(width: 24),
                            Expanded(
                              child: Padding(
                                padding: const EdgeInsets.only(top: 6),
                                child: Text(
                                  isArabic
                                      ? 'إضافة دفعة مخزون: $productName'
                                      : 'Add Stock Batch: $productName',
                                  style: TextStyle(
                                    fontFamily: 'Cairo',
                                    fontSize: 15.5,
                                    fontWeight: FontWeight.bold,
                                    color: appPrimaryColor,
                                  ),
                                  textAlign: TextAlign.center,
                                ),
                              ),
                            ),
                            IconButton(
                              icon: const Icon(
                                Icons.close_rounded,
                                color: Colors.grey,
                                size: 26,
                              ),
                              onPressed: () => Navigator.pop(ctx),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Text(
                          isArabic
                              ? 'سبب الإضافة المحاسبي (إلزامي لحفظ التوازن الصفرى):'
                              : 'Accounting Reason (Required for Zero-Gap):',
                          style: TextStyle(
                            fontFamily: 'Cairo',
                            fontSize: 12.5,
                            fontWeight: FontWeight.bold,
                            color: appPrimaryColor,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: reasonOptions.map((opt) {
                            final active = selectedReason == opt.id;
                            return ChoiceChip(
                              label: Text(
                                isArabic ? opt.ar : opt.en,
                                style: TextStyle(
                                  fontFamily: 'Cairo',
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.bold,
                                  color: active ? Colors.white : appPrimaryColor,
                                ),
                              ),
                              selected: active,
                              selectedColor: appPrimaryColor,
                              backgroundColor: Colors.grey.shade100,
                              side: BorderSide(
                                color: active
                                    ? appSecondaryColor
                                    : Colors.grey.shade300,
                              ),
                              onSelected: (_) {
                                HapticFeedback.selectionClick();
                                setModalState(() {
                                  selectedReason = opt.id;
                                  if (opt.id == 'supplier_gift' &&
                                      costPriceController.text.trim().isEmpty) {
                                    costPriceController.text = '0';
                                  }
                                });
                              },
                            );
                          }).toList(),
                        ),
                        const SizedBox(height: 12),
                        TextField(
                          controller: quantityController,
                          focusNode: qtyFocus,
                          keyboardType: TextInputType.number,
                          inputFormatters: [
                            FilteringTextInputFormatter.digitsOnly,
                          ],
                          textInputAction: TextInputAction.next,
                          style: const TextStyle(
                            fontFamily: 'Cairo',
                            fontWeight: FontWeight.bold,
                          ),
                          decoration: InputDecoration(
                            labelText:
                            isArabic ? 'الكمية المضافة' : 'Added Quantity',
                            labelStyle: const TextStyle(
                              fontFamily: 'Cairo',
                              fontSize: 13,
                              color: Colors.grey,
                            ),
                            filled: true,
                            fillColor: Colors.grey.shade50,
                            prefixIcon: const Icon(
                              Icons.add_shopping_cart,
                              color: Colors.teal,
                            ),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(12),
                              borderSide: BorderSide.none,
                            ),
                          ),
                          onSubmitted: (_) =>
                              FocusScope.of(ctx).requestFocus(costFocus),
                        ),
                        const SizedBox(height: 10),
                        TextField(
                          controller: costPriceController,
                          focusNode: costFocus,
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          textInputAction: TextInputAction.next,
                          onChanged: (_) => setModalState(() {}),
                          style: const TextStyle(
                            fontFamily: 'Cairo',
                            fontWeight: FontWeight.bold,
                          ),
                          decoration: InputDecoration(
                            labelText: isArabic
                                ? 'تكلفة الشراء (للقطعة الواحدة)'
                                : 'Unit Cost Price',
                            labelStyle: const TextStyle(
                              fontFamily: 'Cairo',
                              fontSize: 13,
                              color: Colors.grey,
                            ),
                            filled: true,
                            fillColor: Colors.grey.shade50,
                            prefixIcon: const Icon(
                              Icons.attach_money,
                              color: Colors.orange,
                            ),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(12),
                              borderSide: BorderSide.none,
                            ),
                          ),
                          onSubmitted: (_) =>
                              FocusScope.of(ctx).requestFocus(supplierFocus),
                        ),
                        if (isPriceAnomaly || costExceedsSelling) ...[
                          const SizedBox(height: 8),
                          Container(
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              color: Colors.red.withValues(alpha: 0.08),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: Colors.red.withValues(alpha: 0.45),
                              ),
                            ),
                            child: Text(
                              [
                                if (costExceedsSelling)
                                  (isArabic
                                      ? '⚠️ التكلفة الجديدة (${enteredCost.toStringAsFixed(0)} ج) أعلى من سعر بيعك الحالي (${currentSellingPrice.toStringAsFixed(0)} ج) — ستبيع بخسارة ما لم تعدّل سعر البيع!'
                                      : '⚠️ New cost exceeds current selling price!'),
                                if (isPriceAnomaly)
                                  (isArabic
                                      ? '⚠️ شذوذ سعر: التكلفة تفرق بأكثر من ${_config.priceSanityMaxChangePercent.toStringAsFixed(0)}% عن آخر شراء (${existingCost.latestCost.toStringAsFixed(0)} ج) — تأكد إنه سعر القطعة وليس الدستة.'
                                      : '⚠️ Price anomaly vs last purchase cost — verify unit vs box price.'),
                              ].join('\n'),
                              style: TextStyle(
                                fontFamily: 'Cairo',
                                fontSize: 11.5,
                                fontWeight: FontWeight.bold,
                                color: Colors.red.shade800,
                                height: 1.45,
                              ),
                            ),
                          ),
                        ],
                        const SizedBox(height: 10),
                        TextField(
                          controller: supplierController,
                          focusNode: supplierFocus,
                          keyboardType: TextInputType.text,
                          textInputAction: TextInputAction.done,
                          style: const TextStyle(
                            fontFamily: 'Cairo',
                            fontWeight: FontWeight.bold,
                          ),
                          decoration: InputDecoration(
                            labelText: isArabic
                                ? 'اسم المورد (اختياري)'
                                : 'Supplier Name (Optional)',
                            labelStyle: const TextStyle(
                              fontFamily: 'Cairo',
                              fontSize: 13,
                              color: Colors.grey,
                            ),
                            filled: true,
                            fillColor: Colors.grey.shade50,
                            prefixIcon: const Icon(
                              Icons.local_shipping_outlined,
                              color: Colors.blueAccent,
                            ),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(12),
                              borderSide: BorderSide.none,
                            ),
                          ),
                          onSubmitted: (_) =>
                              FocusManager.instance.primaryFocus?.unfocus(),
                        ),
                        const SizedBox(height: 20),
                        ElevatedButton(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: appSecondaryColor,
                            padding: const EdgeInsets.symmetric(vertical: 14),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                            elevation: 0,
                          ),
                          onPressed: () async {
                            FocusManager.instance.primaryFocus?.unfocus();
                            final int? addedQty =
                            int.tryParse(quantityController.text.trim());
                            final double? costPrice = double.tryParse(
                              costPriceController.text.trim(),
                            );
                            final String supplierName =
                            supplierController.text.trim();

                            if (addedQty == null ||
                                addedQty <= 0 ||
                                costPrice == null ||
                                costPrice < 0) {
                              _showErrorCenterDialog(
                                isArabic
                                    ? 'يرجى إدخال الكمية والتكلفة بشكل صحيح'
                                    : 'Please enter valid quantity and cost',
                              );
                              return;
                            }

                            Navigator.pop(ctx);
                            _showLoadingDialog(
                              isArabic
                                  ? 'جاري تسجيل الدفعة والقيد المحاسبي...'
                                  : 'Recording batch & ledger entry...',
                            );

                            try {
                              final now = Timestamp.now();
                              final batchId =
                                  'batch_manual_${DateTime.now().millisecondsSinceEpoch}';
                              final totalValue =
                              odRoundMoney(addedQty * costPrice);
                              final adminEmail =
                                  FirebaseAuth.instance.currentUser?.email ??
                                      'admin';

                              final newBatch = {
                                'batchId': batchId,
                                'costPrice': odRoundMoney(costPrice),
                                'quantity': addedQty,
                                'supplier': supplierName.isNotEmpty
                                    ? supplierName
                                    : 'غير محدد',
                                'reason': selectedReason,
                                'addedBy': adminEmail,
                                'dateAdded': now,
                              };

                              final writeBatch = _firestore.batch();
                              final prodRef =
                              _firestore.collection('products').doc(docId);
                              writeBatch.update(prodRef, {
                                'stockQuantity': FieldValue.increment(addedQty),
                                'inStock': true,
                                'batches': FieldValue.arrayUnion([newBatch]),
                                'updatedAt': FieldValue.serverTimestamp(),
                              });

                              final ledgerRef =
                              _firestore.collection('ledger_entries').doc();
                              final reasonLabel = reasonOptions
                                  .firstWhere((r) => r.id == selectedReason)
                                  .ar;
                              writeBatch.set(ledgerRef, {
                                'type': selectedReason == 'manual_cash_buy'
                                    ? 'purchase_cash'
                                    : 'stock_adjustment_in',
                                'reason': selectedReason,
                                'sourceTrack': 'owned_stock',
                                'treasuryAccount':
                                selectedReason == 'manual_cash_buy'
                                    ? 'cash_drawer'
                                    : 'inventory_equity',
                                'productId': docId,
                                'productName': productName,
                                'batchId': batchId,
                                'quantity': addedQty,
                                'unitCost': odRoundMoney(costPrice),
                                'amount': selectedReason == 'manual_cash_buy'
                                    ? -totalValue
                                    : totalValue,
                                'affectsCash':
                                selectedReason == 'manual_cash_buy',
                                'description':
                                '$reasonLabel — $productName (عدد $addedQty × ${costPrice.toStringAsFixed(0)} ج)',
                                'createdBy': adminEmail,
                                'createdAt': now,
                              });

                              await writeBatch.commit();

                              if (!mounted) return;
                              Navigator.of(context, rootNavigator: true).pop();
                              _showSuccessCenterDialog(
                                isArabic
                                    ? 'تم تسجيل الدفعة وتوليد القيد المحاسبي ($reasonLabel) بنجاح'
                                    : 'Batch & accounting entry saved successfully',
                              );
                            } catch (e) {
                              if (!mounted) return;
                              Navigator.of(context, rootNavigator: true).pop();
                              _showErrorCenterDialog(
                                isArabic
                                    ? 'حدث خطأ أثناء التسجيل: $e'
                                    : 'Error while recording batch: $e',
                              );
                            }
                          },
                          child: Text(
                            isArabic
                                ? 'حفظ الدفعة والقيد'
                                : 'Save Batch & Entry',
                            style: const TextStyle(
                              fontFamily: 'Cairo',
                              color: Colors.white,
                              fontSize: 16,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                        const SizedBox(height: 12),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildModernFilterTab(String label, String value, bool isStatus) {
    final bool isSelected = isStatus
        ? currentStatusFilter == value
        : currentCategoryFilter == value;
    return GestureDetector(
      onTap: () {
        HapticFeedback.selectionClick();
        setState(() {
          if (isStatus) {
            currentStatusFilter = value;
          } else {
            currentCategoryFilter = value;
          }
        });
      },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        margin: const EdgeInsets.symmetric(horizontal: 4),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        decoration: BoxDecoration(
          color: isSelected
              ? (isStatus
              ? appPrimaryColor
              : appSecondaryColor.withValues(alpha: 0.15))
              : Colors.transparent,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: isSelected
                ? (isStatus ? appPrimaryColor : appSecondaryColor)
                : Colors.grey.shade300,
            width: 1.5,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontFamily: 'Cairo',
            fontSize: 13,
            fontWeight: isSelected ? FontWeight.bold : FontWeight.w600,
            color: isSelected
                ? (isStatus ? Colors.white : appSecondaryColor)
                : Colors.grey.shade600,
          ),
        ),
      ),
    );
  }

  void _handleBackNavigation() {
    if (Navigator.canPop(context)) {
      Navigator.pop(context);
    } else {
      try {
        Navigator.pushReplacementNamed(context, '/admin');
      } catch (_) {}
    }
  }

  @override
  Widget build(BuildContext context) {
    final bool isArabic = context.isArabic;

    final bodyContent = GestureDetector(
      onTap: () => FocusManager.instance.primaryFocus?.unfocus(),
      child: Column(
        children: [
          Container(
            color: appPrimaryColor,
            padding: EdgeInsets.fromLTRB(
              16,
              widget.embedded ? 10 : 0,
              16,
              14,
            ),
            child: Container(
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(12),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.1),
                    blurRadius: 10,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
              child: TextField(
                controller: _searchController,
                focusNode: _searchFocus,
                onChanged: (val) =>
                    setState(() => searchQuery = val.toLowerCase()),
                style: const TextStyle(
                  fontFamily: 'Cairo',
                  fontWeight: FontWeight.bold,
                ),
                decoration: InputDecoration(
                  hintText: context.tr(
                    'ابحث عن منتج بالمخزون...',
                    'Search stock products...',
                  ),
                  hintStyle: TextStyle(
                    color: Colors.grey.shade400,
                    fontSize: 14,
                  ),
                  prefixIcon: Icon(
                    Icons.search_rounded,
                    color: appSecondaryColor,
                  ),
                  suffixIcon: searchQuery.isNotEmpty
                      ? IconButton(
                    icon: const Icon(
                      Icons.clear_rounded,
                      color: Colors.grey,
                    ),
                    onPressed: () {
                      _searchController.clear();
                      setState(() => searchQuery = '');
                    },
                  )
                      : null,
                  contentPadding: const EdgeInsets.symmetric(vertical: 12),
                  border: InputBorder.none,
                ),
              ),
            ),
          ),

          Container(
            width: double.infinity,
            padding: const EdgeInsets.only(top: 10, bottom: 8),
            decoration: BoxDecoration(
              color: Colors.white,
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.03),
                  blurRadius: 8,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Center(
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        _buildModernFilterTab(
                          context.tr('الكل', 'All'),
                          'all',
                          true,
                        ),
                        _buildModernFilterTab(
                          context.tr('متاح', 'Active'),
                          'active',
                          true,
                        ),
                        _buildModernFilterTab(
                          context.tr('مخفي', 'Hidden'),
                          'archived',
                          true,
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                StreamBuilder<QuerySnapshot>(
                  stream: _firestore.collection('categories').snapshots(),
                  builder: (streamContext, snapshot) {
                    if (!snapshot.hasData) return const SizedBox(height: 35);
                    final categoryTabs = <Widget>[
                      _buildModernFilterTab(
                        context.tr('الكل', 'All'),
                        'الكل',
                        false,
                      ),
                      ...snapshot.data!.docs.map((doc) {
                        final catData = doc.data() as JsonMap?;
                        final String nameEn =
                        (catData?['nameEn'] ?? '').toString().trim();
                        final String label = isArabic
                            ? doc.id
                            : (nameEn.isNotEmpty ? nameEn : doc.id);
                        return _buildModernFilterTab(label, doc.id, false);
                      }),
                    ];
                    return Center(
                      child: SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: categoryTabs,
                        ),
                      ),
                    );
                  },
                ),
                const SizedBox(height: 6),
              ],
            ),
          ),

          Expanded(
            child: StreamBuilder<QuerySnapshot>(
              stream: _firestore.collection('products').snapshots(),
              builder: (streamContext, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting) {
                  return Center(
                    child: CircularProgressIndicator(color: appSecondaryColor),
                  );
                }
                if (!snapshot.hasData || snapshot.data!.docs.isEmpty) {
                  return _buildEmptyState();
                }

                final filteredDocs = snapshot.data!.docs.where((doc) {
                  final data = JsonMap.from((doc.data() as Map?) ?? const {});
                  final String name =
                  (data['name'] ?? '').toString().toLowerCase();
                  final String nameEn =
                  (data['nameEn'] ?? '').toString().toLowerCase();
                  final String category = (data['category'] ?? '').toString();
                  final bool isActive = data['isActive'] != false;
                  if (searchQuery.isNotEmpty &&
                      !name.contains(searchQuery) &&
                      !nameEn.contains(searchQuery)) {
                    return false;
                  }
                  if (currentCategoryFilter != 'الكل' &&
                      category != currentCategoryFilter) {
                    return false;
                  }
                  if (currentStatusFilter == 'active' && !isActive) {
                    return false;
                  }
                  if (currentStatusFilter == 'archived' && isActive) {
                    return false;
                  }
                  return true;
                }).toList();

                if (filteredDocs.isEmpty) return _buildEmptyState();

                return ListView.builder(
                  physics: const BouncingScrollPhysics(),
                  padding: const EdgeInsets.only(
                    top: 14,
                    right: 16,
                    left: 16,
                    bottom: 90,
                  ),
                  itemCount: filteredDocs.length,
                  itemBuilder: (listContext, index) {
                    final doc = filteredDocs[index];
                    final data = JsonMap.from((doc.data() as Map?) ?? const {});
                    final bool isActive = data['isActive'] != false;
                    final String rawName = (data['name'] ??
                        (isArabic ? 'بدون اسم' : 'Untitled'))
                        .toString();
                    final String rawNameEn =
                    (data['nameEn'] ?? '').toString().trim();
                    final String displayName = isArabic
                        ? rawName
                        : (rawNameEn.isNotEmpty ? rawNameEn : rawName);
                    final String category =
                    (data['category'] ?? (isArabic ? 'عام' : 'General'))
                        .toString();
                    final String brand =
                    (data['brand'] ?? '').toString().trim();
                    final String modelNumber =
                    (data['modelNumber'] ?? data['model'] ?? '')
                        .toString()
                        .trim();
                    final String barcode =
                    (data['barcode'] ?? data['sku'] ?? '').toString().trim();
                    final String description =
                    (data['description'] ?? '').toString().trim();
                    final String warranty =
                    (data['warranty'] ?? '').toString().trim();

                    final double rawPrice = _toDouble(data['price']);
                    final String formattedPrice = (rawPrice % 1 == 0)
                        ? rawPrice.toInt().toString()
                        : rawPrice.toStringAsFixed(2);

                    final int stock = _toInt(data['stockQuantity']);
                    final int lowStockThreshold = _toInt(
                      data['lowStockThreshold'],
                      defaultValue: 5,
                    );
                    final bool isLowStock = stock <= lowStockThreshold;
                    final StockCostSnapshot costSnap =
                    ProductIntelligenceHelpers.extractStockCost(data);

                    final List<String> productImages = [];
                    final String mainImg =
                    (data['imageUrl'] ?? '').toString().trim();
                    if (mainImg.isNotEmpty) productImages.add(mainImg);
                    if (data['imageUrls'] is List) {
                      for (final img in (data['imageUrls'] as List)) {
                        final String imgStr = img?.toString().trim() ?? '';
                        if (imgStr.isNotEmpty &&
                            !productImages.contains(imgStr)) {
                          productImages.add(imgStr);
                        }
                      }
                    }

                    final matchedOnDemand =
                    ProductIntelligenceHelpers.findMatchingOnDemand(
                      name: rawName,
                      brand: brand,
                      modelNumber: modelNumber,
                      barcode: barcode,
                      onDemandProducts: _onDemandProducts,
                    );
                    final bestOdOffer = matchedOnDemand?.bestOffer(_config);

                    return Card(
                      color: isActive ? Colors.white : const Color(0xFFFAFAFA),
                      margin: const EdgeInsets.only(bottom: 14),
                      elevation: isActive ? 2 : 0,
                      shadowColor: Colors.black.withValues(alpha: 0.08),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                        side: BorderSide(
                          color: isActive
                              ? Colors.transparent
                              : Colors.grey.shade300,
                        ),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(14.0),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                GestureDetector(
                                  onTap: () => _openFullGalleryAndManage(
                                    doc.id,
                                    displayName,
                                    productImages,
                                  ),
                                  child: Stack(
                                    alignment: Alignment.bottomRight,
                                    children: [
                                      Container(
                                        width: 84,
                                        height: 84,
                                        decoration: BoxDecoration(
                                          border: Border.all(
                                            color: Colors.grey.shade200,
                                          ),
                                          borderRadius:
                                          BorderRadius.circular(12),
                                        ),
                                        child: ClipRRect(
                                          borderRadius:
                                          BorderRadius.circular(12),
                                          child: productImages.isNotEmpty
                                              ? Image.network(
                                            productImages.first,
                                            fit: BoxFit.cover,
                                            errorBuilder: (c, e, s) =>
                                                Icon(
                                                  Icons.broken_image,
                                                  color: Colors.grey.shade400,
                                                ),
                                          )
                                              : Icon(
                                            Icons.add_a_photo,
                                            color: Colors.grey.shade300,
                                            size: 36,
                                          ),
                                        ),
                                      ),
                                      if (productImages.length > 1)
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 6,
                                            vertical: 2,
                                          ),
                                          decoration: const BoxDecoration(
                                            color: Colors.black87,
                                            borderRadius: BorderRadius.only(
                                              topLeft: Radius.circular(10),
                                              bottomRight: Radius.circular(10),
                                            ),
                                          ),
                                          child: Text(
                                            '+${context.fmtNum(productImages.length - 1)}',
                                            style: const TextStyle(
                                              color: Colors.white,
                                              fontSize: 11,
                                              fontWeight: FontWeight.bold,
                                            ),
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                    CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                        children: [
                                          Expanded(
                                            child: Text(
                                              displayName,
                                              style: TextStyle(
                                                fontWeight: FontWeight.bold,
                                                fontSize: 13.8,
                                                fontFamily: 'Cairo',
                                                color: isActive
                                                    ? appPrimaryColor
                                                    : Colors.grey.shade600,
                                                height: 1.35,
                                              ),
                                            ),
                                          ),
                                          const SizedBox(width: 6),
                                          SizedBox(
                                            height: 24,
                                            child: Switch(
                                              value: isActive,
                                              activeThumbColor: Colors.green,
                                              materialTapTargetSize:
                                              MaterialTapTargetSize
                                                  .shrinkWrap,
                                              onChanged: (val) =>
                                                  _toggleProductActiveWithGuard(
                                                    docId: doc.id,
                                                    displayName: displayName,
                                                    nextActive: val,
                                                    sellingPrice: rawPrice,
                                                    baseCost:
                                                    costSnap.effectiveCost,
                                                    hasImages:
                                                    productImages.isNotEmpty,
                                                    hasDescription:
                                                    description.isNotEmpty,
                                                  ),
                                            ),
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 4),
                                      Text(
                                        [
                                          category,
                                          if (costSnap.lastSupplier.isNotEmpty)
                                            costSnap.lastSupplier,
                                        ].join(' • '),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 11.5,
                                          color: Colors.grey.shade600,
                                          fontFamily: 'Cairo',
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                      const SizedBox(height: 8),
                                      Row(
                                        children: [
                                          Expanded(
                                            child: Container(
                                              padding:
                                              const EdgeInsets.symmetric(
                                                vertical: 5,
                                                horizontal: 4,
                                              ),
                                              decoration: BoxDecoration(
                                                color: appSecondaryColor
                                                    .withValues(alpha: 0.1),
                                                borderRadius:
                                                BorderRadius.circular(8),
                                              ),
                                              child: FittedBox(
                                                fit: BoxFit.scaleDown,
                                                child: Text(
                                                  isArabic
                                                      ? 'البيع: ${context.fmtNum(formattedPrice)} ج.م'
                                                      : 'Price: $formattedPrice EGP',
                                                  style: TextStyle(
                                                    color: appSecondaryColor,
                                                    fontWeight: FontWeight.bold,
                                                    fontSize: 12,
                                                    fontFamily: 'Cairo',
                                                  ),
                                                ),
                                              ),
                                            ),
                                          ),
                                          const SizedBox(width: 6),
                                          Expanded(
                                            child: Container(
                                              padding:
                                              const EdgeInsets.symmetric(
                                                vertical: 5,
                                                horizontal: 4,
                                              ),
                                              decoration: BoxDecoration(
                                                color: isLowStock
                                                    ? Colors.red.withValues(
                                                  alpha: 0.1,
                                                )
                                                    : Colors.green.withValues(
                                                  alpha: 0.1,
                                                ),
                                                borderRadius:
                                                BorderRadius.circular(8),
                                                border: Border.all(
                                                  color: isLowStock
                                                      ? Colors.red.withValues(
                                                    alpha: 0.5,
                                                  )
                                                      : Colors.transparent,
                                                ),
                                              ),
                                              child: FittedBox(
                                                fit: BoxFit.scaleDown,
                                                child: Row(
                                                  mainAxisAlignment:
                                                  MainAxisAlignment.center,
                                                  children: [
                                                    if (isLowStock) ...[
                                                      const Icon(
                                                        Icons
                                                            .warning_amber_rounded,
                                                        color: Colors.red,
                                                        size: 13,
                                                      ),
                                                      const SizedBox(width: 3),
                                                    ],
                                                    Text(
                                                      isArabic
                                                          ? 'المخزون: ${context.fmtNum(stock)}'
                                                          : 'Stock: $stock',
                                                      style: TextStyle(
                                                        color: isLowStock
                                                            ? Colors
                                                            .red.shade700
                                                            : Colors
                                                            .green.shade700,
                                                        fontWeight:
                                                        FontWeight.bold,
                                                        fontSize: 12,
                                                        fontFamily: 'Cairo',
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),

                            const SizedBox(height: 8),
                            ProductIntelligenceHelpers.buildTrueNetProfitChip(
                              context: context,
                              config: _config,
                              sellingPrice: rawPrice,
                              baseCost: costSnap.effectiveCost,
                            ),

                            if (matchedOnDemand != null)
                              ProductIntelligenceHelpers.buildOverlapBanner(
                                context: context,
                                stockDocId: doc.id,
                                stockQty: stock,
                                stockCost: costSnap.effectiveCost,
                                stockSellPrice: rawPrice,
                                stockIsActive: isActive,
                                onDemandDocId: matchedOnDemand.id,
                                supplierName: bestOdOffer?.supplierName ??
                                    context.tr('مورد توريد', 'Supplier'),
                                supplierWholesale:
                                bestOdOffer?.wholesalePrice ?? 0.0,
                                onDemandSellPrice: matchedOnDemand
                                    .effectiveSellingPrice(_config),
                                onDemandIsFrozen: matchedOnDemand.isFrozen,
                              ),

                            const SizedBox(height: 8),
                            InkWell(
                              onTap: isActive
                                  ? () => _showWarrantyModal(
                                doc.id,
                                displayName,
                                warranty,
                              )
                                  : null,
                              borderRadius: BorderRadius.circular(8),
                              child: Container(
                                width: double.infinity,
                                padding: const EdgeInsets.symmetric(
                                  vertical: 5,
                                  horizontal: 8,
                                ),
                                decoration: BoxDecoration(
                                  color: warranty.isNotEmpty
                                      ? Colors.indigo.withValues(alpha: 0.08)
                                      : Colors.grey.shade100,
                                  borderRadius: BorderRadius.circular(8),
                                  border: Border.all(
                                    color: warranty.isNotEmpty
                                        ? Colors.indigo.withValues(alpha: 0.35)
                                        : Colors.grey.shade300,
                                  ),
                                ),
                                child: Row(
                                  children: [
                                    Icon(
                                      warranty.isNotEmpty
                                          ? Icons.verified_user_rounded
                                          : Icons.shield_outlined,
                                      size: 14,
                                      color: warranty.isNotEmpty
                                          ? Colors.indigo.shade700
                                          : Colors.grey.shade600,
                                    ),
                                    const SizedBox(width: 6),
                                    Expanded(
                                      child: Text(
                                        warranty.isNotEmpty
                                            ? (isArabic
                                            ? 'الضمان: $warranty'
                                            : 'Warranty: $warranty')
                                            : context.tr(
                                          'الضمان: غير محدد (اضغط للتحديد)',
                                          'Warranty: Not set (tap to set)',
                                        ),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontFamily: 'Cairo',
                                          fontSize: 11.2,
                                          fontWeight: FontWeight.bold,
                                          color: warranty.isNotEmpty
                                              ? Colors.indigo.shade700
                                              : Colors.grey.shade600,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),

                            const SizedBox(height: 6),
                            InkWell(
                              onTap: () => _showDescriptionSheet(
                                productName: displayName,
                                description: description,
                              ),
                              borderRadius: BorderRadius.circular(8),
                              child: Container(
                                width: double.infinity,
                                padding: const EdgeInsets.symmetric(
                                  vertical: 5,
                                  horizontal: 8,
                                ),
                                decoration: BoxDecoration(
                                  color: description.isNotEmpty
                                      ? Colors.purple.withValues(alpha: 0.06)
                                      : Colors.grey.shade100,
                                  borderRadius: BorderRadius.circular(8),
                                  border: Border.all(
                                    color: description.isNotEmpty
                                        ? Colors.purple.withValues(alpha: 0.28)
                                        : Colors.grey.shade300,
                                  ),
                                ),
                                child: Row(
                                  children: [
                                    Icon(
                                      Icons.description_outlined,
                                      size: 14,
                                      color: description.isNotEmpty
                                          ? Colors.purple.shade700
                                          : Colors.grey.shade600,
                                    ),
                                    const SizedBox(width: 6),
                                    Expanded(
                                      child: Text(
                                        description.isNotEmpty
                                            ? (isArabic
                                            ? 'الوصف: $description'
                                            : 'Description: $description')
                                            : context.tr(
                                          'الوصف: غير مضاف بعد (اضغط للمعاينة)',
                                          'Description: Not set (tap to view)',
                                        ),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontFamily: 'Cairo',
                                          fontSize: 11.2,
                                          fontWeight: FontWeight.w600,
                                          color: description.isNotEmpty
                                              ? Colors.purple.shade800
                                              : Colors.grey.shade600,
                                        ),
                                      ),
                                    ),
                                    Icon(
                                      Icons.open_in_new_rounded,
                                      size: 13,
                                      color: Colors.grey.shade600,
                                    ),
                                  ],
                                ),
                              ),
                            ),

                            const Padding(
                              padding: EdgeInsets.symmetric(vertical: 10),
                              child: Divider(height: 1),
                            ),

                            Row(
                              children: [
                                Expanded(
                                  child: _actionBtn(
                                    bg: Colors.teal.withValues(alpha: 0.1),
                                    fg: Colors.teal.shade700,
                                    icon: Icons.add_box_rounded,
                                    label: context.tr('كمية', 'Stock'),
                                    onPressed: () => _showAddBatchModal(
                                      docId: doc.id,
                                      productName: displayName,
                                      currentSellingPrice: rawPrice,
                                      existingCost: costSnap,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: _actionBtn(
                                    bg: appPrimaryColor.withValues(alpha: 0.08),
                                    fg: appPrimaryColor,
                                    icon: Icons.edit_rounded,
                                    label: context.tr('تعديل', 'Edit'),
                                    onPressed: () =>
                                        _navigateToEditProduct(doc.id, data),
                                  ),
                                ),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: _actionBtn(
                                    bg: Colors.indigo.withValues(alpha: 0.1),
                                    fg: Colors.indigo.shade700,
                                    icon: Icons.verified_user_rounded,
                                    label: context.tr('ضمان', 'Warranty'),
                                    onPressed: () => _showWarrantyModal(
                                      doc.id,
                                      displayName,
                                      warranty,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            Row(
                              children: [
                                Expanded(
                                  child: _actionBtn(
                                    bg: appSecondaryColor.withValues(
                                      alpha: 0.16,
                                    ),
                                    fg: appPrimaryColor,
                                    icon: Icons.travel_explore_rounded,
                                    label: context.tr(
                                      'أسعار السوق 🔍',
                                      'Market Prices 🔍',
                                    ),
                                    onPressed: () => _checkMarketPriceForStock(
                                      docId: doc.id,
                                      productName: rawName,
                                      brand: brand,
                                      modelNumber: modelNumber,
                                      currentSellingPrice: rawPrice,
                                      baseCost: costSnap.effectiveCost,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: _actionBtn(
                                    bg: Colors.purple.withValues(alpha: 0.1),
                                    fg: Colors.purple.shade700,
                                    icon: Icons.auto_awesome,
                                    label: context.tr('وصف AI ✨', 'AI Desc ✨'),
                                    onPressed: () =>
                                        _generateAIDescription(doc.id, rawName),
                                  ),
                                ),
                              ],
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
      ),
    );

    return Directionality(
      textDirection: context.appDirection,
      child: Scaffold(
        backgroundColor: const Color(0xFFF5F7FA),
        appBar: widget.embedded
            ? null
            : AppBar(
          automaticallyImplyLeading: false,
          leading: !isArabic
              ? IconButton(
            icon: const Icon(
              Icons.arrow_back_ios_new_rounded,
              color: Colors.white,
              size: 20,
            ),
            onPressed: _handleBackNavigation,
          )
              : IconButton(
            tooltip: 'مقارنة AI',
            icon: Icon(
              Icons.balance_rounded,
              color: appSecondaryColor,
              size: 22,
            ),
            onPressed: () => AiProductComparisonSheet.show(context),
          ),
          title: Text(
            context.tr('إدارة منتجات المخزون', 'Manage Stock Products'),
            style: const TextStyle(
              fontWeight: FontWeight.bold,
              fontFamily: 'Cairo',
              fontSize: 18,
            ),
          ),
          backgroundColor: appPrimaryColor,
          foregroundColor: Colors.white,
          centerTitle: true,
          elevation: 0,
          actions: isArabic
              ? [
            IconButton(
              icon: const Icon(
                Icons.arrow_forward_ios_rounded,
                color: Colors.white,
                size: 20,
              ),
              onPressed: _handleBackNavigation,
            ),
            const SizedBox(width: 6),
          ]
              : [
            IconButton(
              tooltip: 'AI Compare',
              icon: Icon(
                Icons.balance_rounded,
                color: appSecondaryColor,
                size: 22,
              ),
              onPressed: () =>
                  AiProductComparisonSheet.show(context),
            ),
          ],
        ),
        body: bodyContent,
        floatingActionButtonLocation: FloatingActionButtonLocation.startFloat,
        floatingActionButton: FloatingActionButton.extended(
          heroTag: 'manage_stock_fab',
          onPressed: () => context.push(Routes.addProduct),
          backgroundColor: appPrimaryColor,
          foregroundColor: Colors.white,
          icon: const Icon(Icons.add_rounded),
          label: Text(
            context.tr('منتج مخزون جديد', 'Add Stock Product'),
            style: const TextStyle(
              fontFamily: 'Cairo',
              fontWeight: FontWeight.bold,
              fontSize: 14,
            ),
          ),
        ),
      ),
    );
  }

  Widget _actionBtn({
    required Color bg,
    required Color fg,
    required IconData icon,
    required String label,
    required VoidCallback? onPressed,
  }) {
    return SizedBox(
      height: 36,
      child: ElevatedButton(
        style: ElevatedButton.styleFrom(
          backgroundColor: bg,
          foregroundColor: fg,
          elevation: 0,
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        ),
        onPressed: onPressed,
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 14),
              const SizedBox(width: 4),
              Text(
                label,
                style: const TextStyle(
                  fontFamily: 'Cairo',
                  fontWeight: FontWeight.bold,
                  fontSize: 12,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildEmptyState() => Center(
    child: Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Icon(
          Icons.inventory_2_outlined,
          size: 80,
          color: Colors.grey.shade300,
        ),
        const SizedBox(height: 16),
        Text(
          context.tr(
            'لا توجد منتجات مطابقة للبحث',
            'No matching products found',
          ),
          style: const TextStyle(
            fontSize: 16,
            color: Colors.grey,
            fontFamily: 'Cairo',
            fontWeight: FontWeight.bold,
          ),
        ),
      ],
    ),
  );
}