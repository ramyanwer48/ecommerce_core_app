import 'dart:io';
import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/services.dart';
import '../../../core/routing/routes.dart';
import '../../../core/localization/locale_cubit.dart';
import 'widgets/google_image_picker_dialog.dart';

typedef StringList = List<String>;

class ManageProductsScreen extends StatefulWidget {
  const ManageProductsScreen({super.key});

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
    _searchController.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  // 🌟 رسالة النجاح في منتصف الشاشة بهوية التطبيق
  void _showSuccessCenterDialog(String message) {
    if (!mounted) return;
    final bool isArabic = context.isArabicRead;
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => Directionality(
        textDirection: isArabic ? TextDirection.rtl : TextDirection.ltr,
        child: Dialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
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
                    fontSize: 16,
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

  // 🌟 رسالة الخطأ في منتصف الشاشة
  void _showErrorCenterDialog(String message) {
    if (!mounted) return;
    final bool isArabic = context.isArabicRead;
    showDialog(
      context: context,
      barrierDismissible: true,
      builder: (ctx) => Directionality(
        textDirection: isArabic ? TextDirection.rtl : TextDirection.ltr,
        child: Dialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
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

  Future<void> _generateAIDescription(String docId, String productName) async {
    final bool isArabic = context.isArabicRead;
    _showLoadingDialog(
      isArabic ? 'جاري توليد الوصف الذكي ✨...' : 'Generating AI description ✨...',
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
          ? (result.data['description'] ?? result.data['result'] ?? '').toString()
          : result.data.toString();

      if (generatedDescription.isNotEmpty) {
        await _firestore.collection('products').doc(docId).update({
          'description': generatedDescription.trim(),
        });

        if (!mounted) return;
        Navigator.of(context, rootNavigator: true).pop();
        _showSuccessCenterDialog(
          isArabic
              ? 'تم توليد الوصف الذكي للمنتج وإضافته لقاعدة البيانات بنجاح'
              : 'AI description generated and saved to database successfully',
        );
      } else {
        throw Exception(
          isArabic ? 'الرد الوارد من السيرفر فارغ.' : 'Empty response from server.',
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

  Future<void> _bulkDeleteImages(String docId, List<String> imagesToDelete) async {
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
                                  color: Colors.red.withValues(alpha: 0.4),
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
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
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

  void _navigateToEditProduct(String docId, Map<String, dynamic> productData) {
    final Map<String, dynamic> extraData = {'id': docId, ...productData};
    context.push(Routes.addProduct, extra: extraData);
  }

  // 🌟 نافذة تحديد ضمان المنتج بنفس أسلوب القوائم والـ Modal في الشاشة (بدون Dropdown)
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
                      borderRadius:
                      BorderRadius.vertical(top: Radius.circular(25)),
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
                            hintText: isArabic
                                ? 'مثال: ضمان المتجر 3 شهور ضد عيوب الصناعة'
                                : 'e.g., 3-month store warranty against defects',
                            hintStyle: const TextStyle(
                              fontFamily: 'Cairo',
                              fontSize: 12,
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
                                  padding:
                                  const EdgeInsets.symmetric(vertical: 14),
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

  // 🌟 ديالوج إضافة الكمية (Modal)
  void _showAddBatchModal(String docId, String productName) {
    final bool isArabic = context.isArabicRead;
    final TextEditingController quantityController = TextEditingController();
    final TextEditingController costPriceController = TextEditingController();
    final TextEditingController supplierController = TextEditingController();

    final FocusNode qtyFocus = FocusNode();
    final FocusNode costFocus = FocusNode();
    final FocusNode supplierFocus = FocusNode();

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Directionality(
        textDirection: isArabic ? TextDirection.rtl : TextDirection.ltr,
        child: GestureDetector(
          onTap: () => FocusManager.instance.primaryFocus?.unfocus(),
          child: Padding(
            padding:
            EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
            child: SingleChildScrollView(
              physics: const BouncingScrollPhysics(),
              child: Container(
                decoration: const BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.vertical(top: Radius.circular(25)),
                ),
                padding:
                const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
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
                                  ? 'إضافة دفعة: $productName'
                                  : 'Add Batch: $productName',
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
                    const SizedBox(height: 16),

                    TextField(
                      controller: quantityController,
                      focusNode: qtyFocus,
                      keyboardType: TextInputType.number,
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
                    const SizedBox(height: 12),
                    TextField(
                      controller: costPriceController,
                      focusNode: costFocus,
                      keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                      textInputAction: TextInputAction.next,
                      style: const TextStyle(
                        fontFamily: 'Cairo',
                        fontWeight: FontWeight.bold,
                      ),
                      decoration: InputDecoration(
                        labelText: isArabic
                            ? 'سعر الشراء (للقطعة)'
                            : 'Purchase Cost (per unit)',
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
                    const SizedBox(height: 12),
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
                    const SizedBox(height: 24),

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
                        final double? costPrice =
                        double.tryParse(costPriceController.text.trim());
                        final String supplierName =
                        supplierController.text.trim();

                        if (addedQty != null &&
                            addedQty > 0 &&
                            costPrice != null &&
                            costPrice >= 0) {
                          Navigator.pop(ctx);

                          _showLoadingDialog(
                            isArabic
                                ? 'جاري تسجيل الدفعة...'
                                : 'Recording batch...',
                          );

                          try {
                            final newBatch = {
                              'batchId':
                              'batch_manual_${DateTime.now().millisecondsSinceEpoch}',
                              'costPrice': costPrice,
                              'quantity': addedQty,
                              'supplier': supplierName.isNotEmpty
                                  ? supplierName
                                  : 'غير محدد',
                              'dateAdded': Timestamp.now(),
                            };
                            await _firestore
                                .collection('products')
                                .doc(docId)
                                .update({
                              'stockQuantity': FieldValue.increment(addedQty),
                              'inStock': true,
                              'batches': FieldValue.arrayUnion([newBatch]),
                            });

                            if (!mounted) return;
                            Navigator.of(context, rootNavigator: true).pop();
                            _showSuccessCenterDialog(
                              isArabic
                                  ? 'تم تسجيل الدفعة وإضافة الكمية بنجاح'
                                  : 'Batch recorded and quantity added successfully',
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
                        } else {
                          _showErrorCenterDialog(
                            isArabic
                                ? 'يرجى إدخال الكمية والسعر بشكل صحيح'
                                : 'Please enter valid quantity and cost price',
                          );
                        }
                      },
                      child: Text(
                        isArabic ? 'حفظ الدفعة' : 'Save Batch',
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

    return Directionality(
      textDirection: context.appDirection,
      child: Scaffold(
        backgroundColor: const Color(0xFFF5F7FA),
        appBar: AppBar(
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
              : null,
          title: Text(
            context.tr('إدارة المنتجات', 'Manage Products'),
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
            const SizedBox(width: 8),
          ]
              : null,
        ),
        body: GestureDetector(
          onTap: () => FocusManager.instance.primaryFocus?.unfocus(),
          child: Column(
            children: [
              Container(
                color: appPrimaryColor,
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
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
                      hintText:
                      context.tr('ابحث عن منتج...', 'Search for a product...'),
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
                      contentPadding: const EdgeInsets.symmetric(vertical: 14),
                      border: InputBorder.none,
                    ),
                  ),
                ),
              ),

              Container(
                width: double.infinity,
                padding: const EdgeInsets.only(top: 12, bottom: 8),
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
                    const SizedBox(height: 12),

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
                            final catData = doc.data() as Map<String, dynamic>?;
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
                    const SizedBox(height: 8),
                  ],
                ),
              ),

              Expanded(
                child: StreamBuilder<QuerySnapshot>(
                  stream: _firestore.collection('products').snapshots(),
                  builder: (streamContext, snapshot) {
                    if (snapshot.connectionState == ConnectionState.waiting) {
                      return Center(
                        child: CircularProgressIndicator(
                          color: appSecondaryColor,
                        ),
                      );
                    }
                    if (!snapshot.hasData || snapshot.data!.docs.isEmpty) {
                      return _buildEmptyState();
                    }

                    final filteredDocs = snapshot.data!.docs.where((doc) {
                      final data = Map<String, dynamic>.from(
                        (doc.data() as Map?) ?? const {},
                      );
                      final String name =
                      (data['name'] ?? '').toString().toLowerCase();
                      final String nameEn =
                      (data['nameEn'] ?? '').toString().toLowerCase();
                      final String category =
                      (data['category'] ?? '').toString();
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
                        top: 16,
                        right: 16,
                        left: 16,
                        bottom: 90,
                      ),
                      itemCount: filteredDocs.length,
                      itemBuilder: (listContext, index) {
                        final doc = filteredDocs[index];
                        final data = Map<String, dynamic>.from(
                          (doc.data() as Map?) ?? const {},
                        );
                        final bool isActive = data['isActive'] != false;
                        final String rawName = (data['name'] ??
                            (isArabic ? 'بدون اسم' : 'Untitled'))
                            .toString();
                        final String rawNameEn =
                        (data['nameEn'] ?? '').toString().trim();
                        final String displayName = isArabic
                            ? rawName
                            : (rawNameEn.isNotEmpty ? rawNameEn : rawName);
                        final String category = (data['category'] ??
                            (isArabic ? 'عام' : 'General'))
                            .toString();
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

                        return Card(
                          color: isActive
                              ? Colors.white
                              : const Color(0xFFFAFAFA),
                          margin: const EdgeInsets.only(bottom: 16),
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
                            padding: const EdgeInsets.all(16.0),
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
                                            width: 90,
                                            height: 90,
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
                                                      color: Colors
                                                          .grey.shade400,
                                                    ),
                                              )
                                                  : Icon(
                                                Icons.add_a_photo,
                                                color:
                                                Colors.grey.shade300,
                                                size: 40,
                                              ),
                                            ),
                                          ),
                                          if (productImages.length > 1)
                                            Container(
                                              padding:
                                              const EdgeInsets.symmetric(
                                                horizontal: 6,
                                                vertical: 2,
                                              ),
                                              decoration: const BoxDecoration(
                                                color: Colors.black87,
                                                borderRadius: BorderRadius.only(
                                                  topLeft: Radius.circular(10),
                                                  bottomRight:
                                                  Radius.circular(10),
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
                                    const SizedBox(width: 16),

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
                                                    fontSize: 14,
                                                    fontFamily: 'Cairo',
                                                    color: isActive
                                                        ? appPrimaryColor
                                                        : Colors.grey.shade600,
                                                    height: 1.4,
                                                  ),
                                                ),
                                              ),
                                              const SizedBox(width: 8),
                                              Tooltip(
                                                message: isActive
                                                    ? context.tr(
                                                  'المنتج متاح',
                                                  'Product is active',
                                                )
                                                    : context.tr(
                                                  'المنتج مخفي',
                                                  'Product is hidden',
                                                ),
                                                child: SizedBox(
                                                  height: 24,
                                                  child: Switch(
                                                    value: isActive,
                                                    activeThumbColor:
                                                    Colors.green,
                                                    materialTapTargetSize:
                                                    MaterialTapTargetSize
                                                        .shrinkWrap,
                                                    onChanged: (val) {
                                                      HapticFeedback
                                                          .lightImpact();
                                                      _firestore
                                                          .collection(
                                                        'products',
                                                      )
                                                          .doc(doc.id)
                                                          .update({
                                                        'isActive': val,
                                                      });
                                                    },
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ),
                                          const SizedBox(height: 6),
                                          Text(
                                            category,
                                            style: TextStyle(
                                              fontSize: 12,
                                              color: Colors.grey.shade500,
                                              fontFamily: 'Cairo',
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                          const SizedBox(height: 12),

                                          Row(
                                            children: [
                                              Expanded(
                                                child: Container(
                                                  padding: const EdgeInsets
                                                      .symmetric(
                                                    vertical: 6,
                                                    horizontal: 4,
                                                  ),
                                                  decoration: BoxDecoration(
                                                    color: appSecondaryColor
                                                        .withValues(alpha: 0.1),
                                                    borderRadius:
                                                    BorderRadius.circular(
                                                      8,
                                                    ),
                                                  ),
                                                  child: FittedBox(
                                                    fit: BoxFit.scaleDown,
                                                    child: Text(
                                                      isArabic
                                                          ? 'سعر البيع: ${context.fmtNum(formattedPrice)} ج.م'
                                                          : 'Price: $formattedPrice EGP',
                                                      style: TextStyle(
                                                        color:
                                                        appSecondaryColor,
                                                        fontWeight:
                                                        FontWeight.bold,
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
                                                  padding: const EdgeInsets
                                                      .symmetric(
                                                    vertical: 6,
                                                    horizontal: 4,
                                                  ),
                                                  decoration: BoxDecoration(
                                                    color: isLowStock
                                                        ? Colors.red.withValues(
                                                      alpha: 0.1,
                                                    )
                                                        : Colors.green
                                                        .withValues(
                                                      alpha: 0.1,
                                                    ),
                                                    borderRadius:
                                                    BorderRadius.circular(
                                                      8,
                                                    ),
                                                    border: Border.all(
                                                      color: isLowStock
                                                          ? Colors.red
                                                          .withValues(
                                                        alpha: 0.5,
                                                      )
                                                          : Colors.transparent,
                                                    ),
                                                  ),
                                                  child: FittedBox(
                                                    fit: BoxFit.scaleDown,
                                                    child: Row(
                                                      mainAxisAlignment:
                                                      MainAxisAlignment
                                                          .center,
                                                      children: [
                                                        if (isLowStock) ...[
                                                          const Icon(
                                                            Icons
                                                                .warning_amber_rounded,
                                                            color: Colors.red,
                                                            size: 14,
                                                          ),
                                                          const SizedBox(
                                                            width: 4,
                                                          ),
                                                        ],
                                                        Text(
                                                          isArabic
                                                              ? 'المخزون: ${context.fmtNum(stock)}'
                                                              : 'Stock: $stock',
                                                          style: TextStyle(
                                                            color: isLowStock
                                                                ? Colors.red
                                                                .shade700
                                                                : Colors.green
                                                                .shade700,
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

                                          const SizedBox(height: 8),
                                          InkWell(
                                            onTap: isActive
                                                ? () => _showWarrantyModal(
                                              doc.id,
                                              displayName,
                                              warranty,
                                            )
                                                : null,
                                            borderRadius:
                                            BorderRadius.circular(8),
                                            child: Container(
                                              width: double.infinity,
                                              padding:
                                              const EdgeInsets.symmetric(
                                                vertical: 5,
                                                horizontal: 8,
                                              ),
                                              decoration: BoxDecoration(
                                                color: warranty.isNotEmpty
                                                    ? Colors.indigo.withValues(
                                                  alpha: 0.08,
                                                )
                                                    : Colors.grey.shade100,
                                                borderRadius:
                                                BorderRadius.circular(8),
                                                border: Border.all(
                                                  color: warranty.isNotEmpty
                                                      ? Colors.indigo
                                                      .withValues(
                                                    alpha: 0.35,
                                                  )
                                                      : Colors.grey.shade300,
                                                ),
                                              ),
                                              child: Row(
                                                children: [
                                                  Icon(
                                                    warranty.isNotEmpty
                                                        ? Icons
                                                        .verified_user_rounded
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
                                                      overflow:
                                                      TextOverflow.ellipsis,
                                                      style: TextStyle(
                                                        fontFamily: 'Cairo',
                                                        fontSize: 11.5,
                                                        fontWeight:
                                                        FontWeight.bold,
                                                        color: warranty
                                                            .isNotEmpty
                                                            ? Colors
                                                            .indigo.shade700
                                                            : Colors
                                                            .grey.shade600,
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
                                  ],
                                ),

                                const Padding(
                                  padding: EdgeInsets.symmetric(vertical: 12),
                                  child: Divider(height: 1),
                                ),

                                Row(
                                  children: [
                                    Expanded(
                                      child: ElevatedButton(
                                        style: ElevatedButton.styleFrom(
                                          backgroundColor: Colors.teal
                                              .withValues(alpha: 0.1),
                                          foregroundColor: Colors.teal.shade700,
                                          elevation: 0,
                                          padding: const EdgeInsets.symmetric(
                                            vertical: 8,
                                          ),
                                          shape: RoundedRectangleBorder(
                                            borderRadius:
                                            BorderRadius.circular(8),
                                          ),
                                        ),
                                        onPressed: isActive
                                            ? () => _showAddBatchModal(
                                          doc.id,
                                          displayName,
                                        )
                                            : null,
                                        child: FittedBox(
                                          fit: BoxFit.scaleDown,
                                          child: Row(
                                            mainAxisAlignment:
                                            MainAxisAlignment.center,
                                            children: [
                                              const Icon(
                                                Icons.add_box_rounded,
                                                size: 14,
                                              ),
                                              const SizedBox(width: 4),
                                              Text(
                                                context.tr('كمية', 'Stock'),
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
                                    ),
                                    const SizedBox(width: 6),
                                    Expanded(
                                      child: ElevatedButton(
                                        style: ElevatedButton.styleFrom(
                                          backgroundColor: appPrimaryColor
                                              .withValues(alpha: 0.08),
                                          foregroundColor: appPrimaryColor,
                                          elevation: 0,
                                          padding: const EdgeInsets.symmetric(
                                            vertical: 8,
                                          ),
                                          shape: RoundedRectangleBorder(
                                            borderRadius:
                                            BorderRadius.circular(8),
                                          ),
                                        ),
                                        onPressed: isActive
                                            ? () => _navigateToEditProduct(
                                          doc.id,
                                          data,
                                        )
                                            : null,
                                        child: FittedBox(
                                          fit: BoxFit.scaleDown,
                                          child: Row(
                                            mainAxisAlignment:
                                            MainAxisAlignment.center,
                                            children: [
                                              const Icon(
                                                Icons.edit_rounded,
                                                size: 14,
                                              ),
                                              const SizedBox(width: 4),
                                              Text(
                                                context.tr('تعديل', 'Edit'),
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
                                    ),
                                    const SizedBox(width: 6),
                                    Expanded(
                                      child: ElevatedButton(
                                        style: ElevatedButton.styleFrom(
                                          backgroundColor: Colors.indigo
                                              .withValues(alpha: 0.1),
                                          foregroundColor:
                                          Colors.indigo.shade700,
                                          elevation: 0,
                                          padding: const EdgeInsets.symmetric(
                                            vertical: 8,
                                          ),
                                          shape: RoundedRectangleBorder(
                                            borderRadius:
                                            BorderRadius.circular(8),
                                          ),
                                        ),
                                        onPressed: isActive
                                            ? () => _showWarrantyModal(
                                          doc.id,
                                          displayName,
                                          warranty,
                                        )
                                            : null,
                                        child: FittedBox(
                                          fit: BoxFit.scaleDown,
                                          child: Row(
                                            mainAxisAlignment:
                                            MainAxisAlignment.center,
                                            children: [
                                              const Icon(
                                                Icons.verified_user_rounded,
                                                size: 14,
                                              ),
                                              const SizedBox(width: 4),
                                              Text(
                                                context.tr('ضمان', 'Warranty'),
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
                                    ),
                                    const SizedBox(width: 6),
                                    Expanded(
                                      child: ElevatedButton(
                                        style: ElevatedButton.styleFrom(
                                          backgroundColor: Colors.purple
                                              .withValues(alpha: 0.1),
                                          foregroundColor:
                                          Colors.purple.shade700,
                                          elevation: 0,
                                          padding: const EdgeInsets.symmetric(
                                            vertical: 8,
                                          ),
                                          shape: RoundedRectangleBorder(
                                            borderRadius:
                                            BorderRadius.circular(8),
                                          ),
                                        ),
                                        onPressed: isActive
                                            ? () => _generateAIDescription(
                                          doc.id,
                                          rawName,
                                        )
                                            : null,
                                        child: FittedBox(
                                          fit: BoxFit.scaleDown,
                                          child: Row(
                                            mainAxisAlignment:
                                            MainAxisAlignment.center,
                                            children: [
                                              const Icon(
                                                Icons.auto_awesome,
                                                size: 14,
                                              ),
                                              const SizedBox(width: 4),
                                              Text(
                                                context.tr('وصف AI', 'AI Desc'),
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
        ),
        floatingActionButtonLocation: FloatingActionButtonLocation.startFloat,
        floatingActionButton: FloatingActionButton.extended(
          onPressed: () => context.push(Routes.addProduct),
          backgroundColor: appPrimaryColor,
          foregroundColor: Colors.white,
          icon: const Icon(Icons.add_rounded),
          label: Text(
            context.tr('إضافة منتج جديد', 'Add New Product'),
            style: const TextStyle(
              fontFamily: 'Cairo',
              fontWeight: FontWeight.bold,
              fontSize: 15,
            ),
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