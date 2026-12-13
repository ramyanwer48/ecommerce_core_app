import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:image_picker/image_picker.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:go_router/go_router.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import '../../../core/localization/locale_cubit.dart';
import '../logic/add_product_cubit.dart';
import '../logic/add_product_state.dart';
import 'widgets/google_image_picker_dialog.dart';

typedef StringList = List<String>;
typedef StringFuture = Future<String>;

class AddProductScreen extends StatefulWidget {
  final Map<String, dynamic>? productData;

  const AddProductScreen({super.key, this.productData});

  @override
  State<AddProductScreen> createState() => _AddProductScreenState();
}

class _AddProductScreenState extends State<AddProductScreen> {
  final _formKey = GlobalKey<FormState>();

  final _nameController = TextEditingController();
  final _priceController = TextEditingController();
  final _barcodeController = TextEditingController();
  final _descController = TextEditingController();
  final _variationsController = TextEditingController();

  final _nameFocus = FocusNode();
  final _priceFocus = FocusNode();
  final _barcodeFocus = FocusNode();
  final _descFocus = FocusNode();
  final _variationsFocus = FocusNode();

  final Color appPrimaryColor = const Color(0xFF0B1E3F); // الكحلي
  final Color appSecondaryColor = const Color(0xFFFF9F0A); // البرتقالي

  String? _selectedMainCategory;
  String? _selectedSubCategory;
  List<String> _currentSubCategories = [];

  bool _inStock = true;
  bool _isDownloadingGoogleImage = false;
  bool _isUpdating = false;

  File? _selectedImage;
  final List<File> _extraImages = [];

  String? _existingMainImageUrl;
  List<String> _existingExtraImageUrls = [];

  final ImagePicker _picker = ImagePicker();

  @override
  void initState() {
    super.initState();
    if (widget.productData != null) {
      final Map<String, dynamic> data = widget.productData!;
      _nameController.text = (data['name'] ?? '').toString();

      final double price =
          double.tryParse((data['price'] ?? 0).toString()) ?? 0.0;
      _priceController.text = _formatPrice(price);

      _barcodeController.text = (data['barcode'] ?? '').toString();
      _descController.text = (data['description'] ?? '').toString();
      _variationsController.text =
          (data['variations'] as List<dynamic>?)?.join(', ') ?? '';

      _inStock = (data['isActive'] ?? data['inStock']) != false;
      _selectedMainCategory = data['category']?.toString();
      _selectedSubCategory = data['subCategory']?.toString();

      _existingMainImageUrl = data['imageUrl']?.toString();

      final dynamic rawImages = data['imageUrls'] ?? data['images'];
      final List<dynamic>? dbImages = rawImages is List ? rawImages : null;

      if (dbImages != null && dbImages.isNotEmpty) {
        if (_existingMainImageUrl == null || _existingMainImageUrl!.isEmpty) {
          _existingMainImageUrl = dbImages.first.toString();
        }

        _existingExtraImageUrls = dbImages.map((e) => e.toString()).toList();
        if (_existingMainImageUrl != null) {
          _existingExtraImageUrls.remove(_existingMainImageUrl);
        }
      }
    }
  }

  String _formatPrice(num price) {
    if (price % 1 == 0) {
      return price.toInt().toString();
    }
    return price.toString();
  }

  @override
  void dispose() {
    _nameController.dispose();
    _priceController.dispose();
    _barcodeController.dispose();
    _descController.dispose();
    _variationsController.dispose();
    _nameFocus.dispose();
    _priceFocus.dispose();
    _barcodeFocus.dispose();
    _descFocus.dispose();
    _variationsFocus.dispose();
    super.dispose();
  }

  void _showSuccessCenterDialog(String message) {
    if (!mounted) return;
    final bool isArabic = context.isArabicRead;
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => Directionality(
        textDirection: isArabic ? TextDirection.rtl : TextDirection.ltr,
        child: Dialog(
          shape:
          RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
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
                    onPressed: () {
                      Navigator.pop(ctx);
                      if (mounted) context.pop();
                    },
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
    showDialog<void>(
      context: context,
      barrierDismissible: true,
      builder: (ctx) => Directionality(
        textDirection: isArabic ? TextDirection.rtl : TextDirection.ltr,
        child: Dialog(
          shape:
          RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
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

  Future<void> _scanProductBarcode() async {
    FocusManager.instance.primaryFocus?.unfocus();
    final String? res = await Navigator.push<String>(
      context,
      MaterialPageRoute(builder: (context) => const BarcodeScannerScreen()),
    );

    if (!mounted) return;
    if (res != null && res.isNotEmpty) {
      setState(() {
        _barcodeController.text = res;
      });
    }
  }

  Future<void> _pickMainImage() async {
    final XFile? image = await _picker.pickImage(source: ImageSource.gallery);
    if (!mounted) return;
    if (image != null) {
      setState(() {
        _selectedImage = File(image.path);
        _existingMainImageUrl = null;
      });
    }
  }

  Future<void> _onSearchImagePressed() async {
    final bool isArabic = context.isArabicRead;
    final String productName = _nameController.text.trim();

    if (productName.isEmpty) {
      _showErrorCenterDialog(
        isArabic
            ? 'برجاء كتابة اسم المنتج أولاً للبحث عن صوره'
            : 'Please enter the product name first to search for images',
      );
      return;
    }

    final StringList? selectedImageUrls = await showDialog<StringList>(
      context: context,
      barrierDismissible: false,
      builder: (context) => GoogleImagePickerDialog(productName: productName),
    );

    if (!mounted) return;

    if (selectedImageUrls != null && selectedImageUrls.isNotEmpty) {
      setState(() => _isDownloadingGoogleImage = true);

      try {
        final Directory documentDirectory = await getTemporaryDirectory();

        for (int i = 0; i < selectedImageUrls.length; i++) {
          final http.Response response = await http
              .get(Uri.parse(selectedImageUrls[i]))
              .timeout(const Duration(seconds: 15));
          if (response.statusCode != 200 || response.bodyBytes.isEmpty) {
            continue;
          }
          final File file = File(
            '${documentDirectory.path}/google_img_${DateTime.now().millisecondsSinceEpoch}_$i.jpg',
          );
          await file.writeAsBytes(response.bodyBytes);

          if (!mounted) return;
          setState(() {
            if (i == 0 &&
                _selectedImage == null &&
                _existingMainImageUrl == null) {
              _selectedImage = file;
            } else {
              _extraImages.add(file);
            }
          });
        }
      } catch (_) {
        if (mounted) {
          _showErrorCenterDialog(
            isArabic
                ? 'حدث خطأ أثناء معالجة الصور'
                : 'An error occurred while processing images',
          );
        }
      } finally {
        if (mounted) {
          setState(() => _isDownloadingGoogleImage = false);
        }
      }
    }
  }

  Future<void> _updateProductDirectly() async {
    final bool isArabic = context.isArabicRead;
    if (!_formKey.currentState!.validate()) {
      _showErrorCenterDialog(
        isArabic
            ? 'برجاء إكمال الحقول المطلوبة بشكل صحيح'
            : 'Please complete all required fields correctly',
      );
      return;
    }
    final bool hasAnyImage = _selectedImage != null ||
        (_existingMainImageUrl != null && _existingMainImageUrl!.isNotEmpty) ||
        _extraImages.isNotEmpty ||
        _existingExtraImageUrls.isNotEmpty;
    if (!hasAnyImage) {
      _showErrorCenterDialog(
        isArabic ? 'الصورة الرئيسية إلزامية' : 'Main image is required',
      );
      return;
    }

    setState(() => _isUpdating = true);

    try {
      String? finalMainImageUrl = _existingMainImageUrl;
      final List<String> finalExtraUrls = List<String>.from(
        _existingExtraImageUrls,
      );
      final List<StringFuture> uploadTasks = [];

      if (_selectedImage != null) {
        uploadTasks.add(_uploadImage(_selectedImage!, 'main'));
      }
      for (final File file in _extraImages) {
        uploadTasks.add(_uploadImage(file, 'extra'));
      }

      if (uploadTasks.isNotEmpty) {
        final List<String> uploadedUrls = await Future.wait(uploadTasks);
        if (_selectedImage != null) {
          finalMainImageUrl = uploadedUrls.first;
          uploadedUrls.removeAt(0);
        }
        finalExtraUrls.addAll(uploadedUrls);
      }

      final List<String> variationsList = _variationsController.text.isNotEmpty
          ? _variationsController.text.split(',').map((e) => e.trim()).toList()
          : [];
      final List<String> allImages = [];
      if (finalMainImageUrl != null && finalMainImageUrl.isNotEmpty) {
        allImages.add(finalMainImageUrl);
      } else if (finalExtraUrls.isNotEmpty) {
        finalMainImageUrl = finalExtraUrls.first;
        allImages.add(finalMainImageUrl);
        finalExtraUrls.removeAt(0);
      }
      allImages.addAll(finalExtraUrls);

      await FirebaseFirestore.instance
          .collection('products')
          .doc(widget.productData!['id'].toString())
          .update({
        'name': _nameController.text.trim(),
        'price': double.tryParse(_priceController.text.trim()) ?? 0,
        'barcode': _barcodeController.text.trim(),
        'category': _selectedMainCategory,
        'subCategory': _selectedSubCategory,
        'description': _descController.text.trim(),
        'variations': variationsList,
        'isActive': _inStock,
        'imageUrl': finalMainImageUrl,
        'imageUrls': allImages,
        'images': allImages,
      });

      if (mounted) {
        _showSuccessCenterDialog(
          isArabic
              ? 'تم تحديث بيانات المنتج بنجاح'
              : 'Product updated successfully',
        );
      }
    } catch (_) {
      if (mounted) {
        _showErrorCenterDialog(
          isArabic ? 'حدث خطأ أثناء التحديث' : 'An error occurred while updating',
        );
      }
    } finally {
      if (mounted) setState(() => _isUpdating = false);
    }
  }

  Future<String> _uploadImage(File file, String suffix) async {
    final Reference ref = FirebaseStorage.instance.ref().child(
      'products_images/${DateTime.now().millisecondsSinceEpoch}_${file.path.split('/').last}_$suffix.jpg',
    );
    await ref.putFile(file);
    return await ref.getDownloadURL();
  }

  void _showCategorySheet(
      String title,
      List<String> items,
      String? selectedItem,
      ValueChanged<String> onSelect,
      ) {
    final bool isArabic = context.isArabicRead;
    FocusManager.instance.primaryFocus?.unfocus();
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (ctx) => Directionality(
        textDirection: isArabic ? TextDirection.rtl : TextDirection.ltr,
        child: Container(
          padding:
          const EdgeInsets.only(top: 16, left: 16, right: 16, bottom: 40),
          decoration: const BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.vertical(top: Radius.circular(30)),
          ),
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
              const SizedBox(height: 12),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const SizedBox(width: 48),
                  Expanded(
                    child: Text(
                      title,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontFamily: 'Cairo',
                        fontWeight: FontWeight.bold,
                        fontSize: 18,
                        color: appPrimaryColor,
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
              const SizedBox(height: 8),
              ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: MediaQuery.of(context).size.height * 0.5,
                ),
                child: ListView.builder(
                  shrinkWrap: true,
                  itemCount: items.length,
                  itemBuilder: (context, index) {
                    final String item = items[index];
                    final bool isSelected = item == selectedItem;
                    return ListTile(
                      onTap: () {
                        HapticFeedback.selectionClick();
                        onSelect(item);
                        Navigator.pop(ctx);
                      },
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 4,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                      tileColor: isSelected
                          ? appSecondaryColor.withValues(alpha: 0.1)
                          : Colors.transparent,
                      title: Text(
                        item,
                        style: TextStyle(
                          fontFamily: 'Cairo',
                          fontWeight:
                          isSelected ? FontWeight.bold : FontWeight.w600,
                          color: isSelected
                              ? appSecondaryColor
                              : Colors.black87,
                        ),
                      ),
                      trailing: isSelected
                          ? Icon(
                        Icons.check_circle_rounded,
                        color: appSecondaryColor,
                      )
                          : null,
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

  Widget _buildModernSelectionField({
    required String label,
    required String hint,
    required String? value,
    required VoidCallback onTap,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: TextStyle(
            fontWeight: FontWeight.bold,
            fontFamily: 'Cairo',
            color: appPrimaryColor,
            fontSize: 14,
          ),
        ),
        const SizedBox(height: 8),
        FormField<String>(
          initialValue: value,
          validator: (_) =>
          value == null ? context.trRead('مطلوب', 'Required') : null,
          builder: (FormFieldState<String> state) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                InkWell(
                  onTap: () {
                    HapticFeedback.lightImpact();
                    onTap();
                  },
                  borderRadius: BorderRadius.circular(12),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 16,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: state.hasError
                            ? Colors.red
                            : (value != null
                            ? appSecondaryColor
                            : Colors.grey.shade300),
                        width: state.hasError || value != null ? 1.5 : 1.0,
                      ),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Text(
                            value ?? hint,
                            style: TextStyle(
                              fontFamily: 'Cairo',
                              fontWeight: value != null
                                  ? FontWeight.bold
                                  : FontWeight.w600,
                              color: value != null
                                  ? appPrimaryColor
                                  : Colors.grey.shade500,
                              fontSize: 14,
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        Icon(
                          Icons.keyboard_arrow_down_rounded,
                          color: value != null
                              ? appSecondaryColor
                              : Colors.grey.shade400,
                        ),
                      ],
                    ),
                  ),
                ),
                if (state.hasError)
                  Padding(
                    padding: const EdgeInsetsDirectional.only(top: 6, start: 12),
                    child: Text(
                      state.errorText!,
                      style: TextStyle(
                        color: Colors.red.shade700,
                        fontSize: 11,
                        fontFamily: 'Cairo',
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
      ],
    );
  }

  Widget _buildModernTextField({
    required TextEditingController controller,
    required FocusNode focusNode,
    required String label,
    IconData? icon,
    Color? iconColor,
    Widget? suffixIcon,
    TextInputType keyboardType = TextInputType.text,
    TextInputAction textInputAction = TextInputAction.next,
    int maxLines = 1,
    String? hintText,
    String? helperText,
    String? Function(String?)? validator,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: TextFormField(
        controller: controller,
        focusNode: focusNode,
        keyboardType: keyboardType,
        textInputAction: textInputAction,
        maxLines: maxLines,
        style: const TextStyle(
          fontFamily: 'Cairo',
          fontWeight: FontWeight.bold,
          fontSize: 14,
          color: Colors.black,
        ),
        decoration: InputDecoration(
          labelText: label,
          hintText: hintText,
          helperText: helperText,
          helperStyle: TextStyle(
            fontFamily: 'Cairo',
            fontSize: 11,
            color: Colors.red.shade700,
            fontWeight: FontWeight.bold,
          ),
          labelStyle: TextStyle(
            fontFamily: 'Cairo',
            fontSize: 13,
            color: Colors.grey.shade600,
          ),
          prefixIcon: icon != null
              ? Icon(icon, color: iconColor ?? appSecondaryColor, size: 22)
              : null,
          suffixIcon: suffixIcon,
          filled: true,
          fillColor: Colors.white,
          contentPadding:
          const EdgeInsets.symmetric(vertical: 16, horizontal: 16),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: BorderSide(color: Colors.grey.shade200),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: BorderSide(color: Colors.grey.shade200),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: BorderSide(color: appSecondaryColor, width: 1.5),
          ),
        ),
        validator: validator,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bool isArabic = context.isArabic;
    final bool isEditMode = widget.productData != null;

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
            onPressed: () => Navigator.pop(context),
          )
              : null,
          title: Text(
            isEditMode
                ? context.tr('تعديل بيانات المنتج', 'Edit Product')
                : context.tr('إضافة منتج للكتالوج', 'Add Product to Catalog'),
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
              onPressed: () => Navigator.pop(context),
            ),
            const SizedBox(width: 8),
          ]
              : null,
        ),
        body: GestureDetector(
          onTap: () => FocusManager.instance.primaryFocus?.unfocus(),
          child: Form(
            key: _formKey,
            child: BlocListener<AddProductCubit, AddProductState>(
              listener: (context, state) {
                if (state is AddProductSuccess) {
                  _showSuccessCenterDialog(
                    context.trRead(
                      'تم نشر المنتج بنجاح',
                      'Product published successfully',
                    ),
                  );
                } else if (state is AddProductError) {
                  _showErrorCenterDialog(
                    context.isArabicRead
                        ? 'حدث خطأ: ${state.error}'
                        : 'Error: ${state.error}',
                  );
                }
              },
              child: CustomScrollView(
                physics: const BouncingScrollPhysics(),
                slivers: [
                  SliverPadding(
                    padding: const EdgeInsets.all(20),
                    sliver: SliverList(
                      delegate: SliverChildListDelegate([
                        Row(
                          children: [
                            Icon(
                              Icons.image_outlined,
                              color: appPrimaryColor,
                              size: 20,
                            ),
                            const SizedBox(width: 8),
                            Text(
                              context.tr(
                                'الصورة الرئيسية للمنتج',
                                'Main Product Image',
                              ),
                              style: TextStyle(
                                fontWeight: FontWeight.bold,
                                fontFamily: 'Cairo',
                                color: appPrimaryColor,
                                fontSize: 15,
                              ),
                            ),
                            const Text(
                              ' *',
                              style: TextStyle(color: Colors.red, fontSize: 16),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        Container(
                          height: 180,
                          width: double.infinity,
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(
                              color: appSecondaryColor,
                              width: 2,
                            ),
                          ),
                          child: _isDownloadingGoogleImage
                              ? Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              CircularProgressIndicator(
                                color: appSecondaryColor,
                              ),
                              const SizedBox(height: 16),
                              Text(
                                context.tr(
                                  'جاري سحب الصور...',
                                  'Downloading images...',
                                ),
                                style: const TextStyle(
                                  fontFamily: 'Cairo',
                                  fontWeight: FontWeight.bold,
                                  color: Colors.grey,
                                ),
                              ),
                            ],
                          )
                              : _selectedImage != null
                              ? Stack(
                            fit: StackFit.expand,
                            children: [
                              ClipRRect(
                                borderRadius:
                                BorderRadius.circular(14),
                                child: Image.file(
                                  _selectedImage!,
                                  fit: BoxFit.cover,
                                ),
                              ),
                              PositionedDirectional(
                                top: 12,
                                end: 12,
                                child: InkWell(
                                  onTap: () => setState(
                                        () => _selectedImage = null,
                                  ),
                                  child: Container(
                                    padding: const EdgeInsets.all(8),
                                    decoration: BoxDecoration(
                                      color: Colors.white,
                                      shape: BoxShape.circle,
                                      boxShadow: [
                                        BoxShadow(
                                          color: Colors.black
                                              .withValues(alpha: 0.1),
                                          blurRadius: 5,
                                        ),
                                      ],
                                    ),
                                    child: const Icon(
                                      Icons.delete_outline,
                                      color: Colors.red,
                                      size: 20,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          )
                              : (_existingMainImageUrl != null &&
                              _existingMainImageUrl!.isNotEmpty)
                              ? Stack(
                            fit: StackFit.expand,
                            children: [
                              ClipRRect(
                                borderRadius:
                                BorderRadius.circular(14),
                                child: Image.network(
                                  _existingMainImageUrl!,
                                  fit: BoxFit.cover,
                                ),
                              ),
                              PositionedDirectional(
                                top: 12,
                                end: 12,
                                child: InkWell(
                                  onTap: () => setState(
                                        () =>
                                    _existingMainImageUrl =
                                    null,
                                  ),
                                  child: Container(
                                    padding:
                                    const EdgeInsets.all(8),
                                    decoration: BoxDecoration(
                                      color: Colors.white,
                                      shape: BoxShape.circle,
                                      boxShadow: [
                                        BoxShadow(
                                          color: Colors.black
                                              .withValues(
                                            alpha: 0.1,
                                          ),
                                          blurRadius: 5,
                                        ),
                                      ],
                                    ),
                                    child: const Icon(
                                      Icons.delete_outline,
                                      color: Colors.red,
                                      size: 20,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          )
                              : Row(
                            mainAxisAlignment:
                            MainAxisAlignment.spaceEvenly,
                            children: [
                              Expanded(
                                child: InkWell(
                                  onTap: _pickMainImage,
                                  borderRadius: isArabic
                                      ? const BorderRadius.only(
                                    topRight:
                                    Radius.circular(14),
                                    bottomRight:
                                    Radius.circular(14),
                                  )
                                      : const BorderRadius.only(
                                    topLeft:
                                    Radius.circular(14),
                                    bottomLeft:
                                    Radius.circular(14),
                                  ),
                                  child: Column(
                                    mainAxisAlignment:
                                    MainAxisAlignment.center,
                                    children: [
                                      Container(
                                        padding:
                                        const EdgeInsets.all(
                                          12,
                                        ),
                                        decoration: BoxDecoration(
                                          color: appSecondaryColor
                                              .withValues(
                                            alpha: 0.1,
                                          ),
                                          shape: BoxShape.circle,
                                        ),
                                        child: Icon(
                                          Icons
                                              .photo_library_rounded,
                                          size: 32,
                                          color:
                                          appSecondaryColor,
                                        ),
                                      ),
                                      const SizedBox(height: 12),
                                      Text(
                                        context.tr(
                                          'المعرض',
                                          'Gallery',
                                        ),
                                        style: TextStyle(
                                          color:
                                          appSecondaryColor,
                                          fontWeight:
                                          FontWeight.bold,
                                          fontFamily: 'Cairo',
                                          fontSize: 14,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                              Container(
                                width: 1,
                                height: 120,
                                color: appSecondaryColor
                                    .withValues(alpha: 0.3),
                              ),
                              Expanded(
                                child: InkWell(
                                  onTap: _onSearchImagePressed,
                                  borderRadius: isArabic
                                      ? const BorderRadius.only(
                                    topLeft:
                                    Radius.circular(14),
                                    bottomLeft:
                                    Radius.circular(14),
                                  )
                                      : const BorderRadius.only(
                                    topRight:
                                    Radius.circular(14),
                                    bottomRight:
                                    Radius.circular(14),
                                  ),
                                  child: Column(
                                    mainAxisAlignment:
                                    MainAxisAlignment.center,
                                    children: [
                                      Container(
                                        padding:
                                        const EdgeInsets.all(
                                          12,
                                        ),
                                        decoration: BoxDecoration(
                                          color: appSecondaryColor
                                              .withValues(
                                            alpha: 0.1,
                                          ),
                                          shape: BoxShape.circle,
                                        ),
                                        child: Icon(
                                          Icons
                                              .travel_explore_rounded,
                                          size: 32,
                                          color:
                                          appSecondaryColor,
                                        ),
                                      ),
                                      const SizedBox(height: 12),
                                      Text(
                                        context.tr(
                                          'بحث جوجل',
                                          'Google Search',
                                        ),
                                        style: TextStyle(
                                          color:
                                          appSecondaryColor,
                                          fontWeight:
                                          FontWeight.bold,
                                          fontFamily: 'Cairo',
                                          fontSize: 14,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 24),

                        _buildModernTextField(
                          controller: _nameController,
                          focusNode: _nameFocus,
                          label: context.tr('اسم المنتج *', 'Product Name *'),
                          icon: Icons.inventory_2_outlined,
                          iconColor: appPrimaryColor,
                          validator: (value) => value == null ||
                              value.trim().isEmpty
                              ? context.trRead(
                            'برجاء إدخال اسم المنتج',
                            'Please enter product name',
                          )
                              : null,
                        ),

                        _buildModernTextField(
                          controller: _priceController,
                          focusNode: _priceFocus,
                          label: context.tr(
                            'سعر البيع للعميل *',
                            'Customer Selling Price *',
                          ),
                          icon: Icons.sell_outlined,
                          iconColor: Colors.green.shade700,
                          keyboardType: TextInputType.number,
                          validator: (value) => value == null ||
                              value.trim().isEmpty ||
                              (double.tryParse(value.trim()) ?? 0) <= 0
                              ? context.trRead('سعر غير صالح', 'Invalid price')
                              : null,
                        ),

                        _buildModernTextField(
                          controller: _barcodeController,
                          focusNode: _barcodeFocus,
                          label: context.tr(
                            'باركود المنتج (اختياري)',
                            'Product Barcode (Optional)',
                          ),
                          icon: Icons.qr_code_rounded,
                          iconColor: Colors.blueGrey,
                          keyboardType: TextInputType.text,
                          suffixIcon: Padding(
                            padding: const EdgeInsets.all(6.0),
                            child: InkWell(
                              onTap: _scanProductBarcode,
                              borderRadius: BorderRadius.circular(10),
                              child: Container(
                                decoration: BoxDecoration(
                                  color: appSecondaryColor.withValues(
                                    alpha: 0.15,
                                  ),
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Icon(
                                  Icons.qr_code_scanner_rounded,
                                  color: appSecondaryColor,
                                  size: 24,
                                ),
                              ),
                            ),
                          ),
                        ),

                        Container(
                          margin: const EdgeInsets.only(bottom: 16),
                          padding: const EdgeInsets.all(16),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(color: Colors.grey.shade200),
                          ),
                          child: StreamBuilder<QuerySnapshot>(
                            stream: FirebaseFirestore.instance
                                .collection('categories')
                                .snapshots(),
                            builder: (context, snapshot) {
                              if (snapshot.connectionState ==
                                  ConnectionState.waiting) {
                                return Center(
                                  child: CircularProgressIndicator(
                                    color: appSecondaryColor,
                                  ),
                                );
                              }
                              if (!snapshot.hasData ||
                                  snapshot.data!.docs.isEmpty) {
                                return Text(
                                  context.tr(
                                    'لا توجد أقسام مسجلة',
                                    'No categories available',
                                  ),
                                  style: const TextStyle(fontFamily: 'Cairo'),
                                );
                              }

                              final List<QueryDocumentSnapshot> docs =
                                  snapshot.data!.docs;
                              final List<String> mainCategories =
                              docs.map((doc) => doc.id).toList();

                              return Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  _buildModernSelectionField(
                                    label: context.tr(
                                      'التصنيف الأساسي *',
                                      'Main Category *',
                                    ),
                                    hint: context.tr(
                                      'اضغط لاختيار القسم الأساسي',
                                      'Tap to select main category',
                                    ),
                                    value: _selectedMainCategory,
                                    onTap: () {
                                      _showCategorySheet(
                                        context.trRead(
                                          'اختر التصنيف الأساسي',
                                          'Select Main Category',
                                        ),
                                        mainCategories,
                                        _selectedMainCategory,
                                            (val) {
                                          setState(() {
                                            _selectedMainCategory = val;
                                            _selectedSubCategory = null;
                                            final Object? rawData = docs
                                                .firstWhere((d) => d.id == val)
                                                .data();
                                            final Map docData = rawData is Map
                                                ? rawData
                                                : const {};
                                            _currentSubCategories =
                                            List<String>.from(
                                              (docData['subCategories']
                                              as List?) ??
                                                  const ['General'],
                                            );
                                          });
                                        },
                                      );
                                    },
                                  ),
                                  if (_selectedMainCategory != null &&
                                      _currentSubCategories.isNotEmpty) ...[
                                    const SizedBox(height: 16),
                                    _buildModernSelectionField(
                                      label: context.tr(
                                        'التصنيف الفرعي *',
                                        'Subcategory *',
                                      ),
                                      hint: context.tr(
                                        'اضغط لاختيار القسم الفرعي',
                                        'Tap to select subcategory',
                                      ),
                                      value: _selectedSubCategory,
                                      onTap: () {
                                        _showCategorySheet(
                                          context.trRead(
                                            'اختر التصنيف الفرعي',
                                            'Select Subcategory',
                                          ),
                                          _currentSubCategories,
                                          _selectedSubCategory,
                                              (val) {
                                            setState(
                                                  () => _selectedSubCategory = val,
                                            );
                                          },
                                        );
                                      },
                                    ),
                                  ],
                                ],
                              );
                            },
                          ),
                        ),

                        _buildModernTextField(
                          controller: _variationsController,
                          focusNode: _variationsFocus,
                          label: context.tr(
                            'خيارات إضافية (اختياري)',
                            'Additional Variations (Optional)',
                          ),
                          hintText: '16GB, 32GB',
                          icon: Icons.memory_outlined,
                          iconColor: Colors.purple.shade300,
                        ),

                        _buildModernTextField(
                          controller: _descController,
                          focusNode: _descFocus,
                          label: context.tr(
                            'الوصف الخاص بالمنتج *',
                            'Product Description *',
                          ),
                          icon: Icons.description_outlined,
                          maxLines: 4,
                          textInputAction: TextInputAction.done,
                        ),

                        Container(
                          margin: const EdgeInsets.only(bottom: 32),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: Colors.grey.shade200),
                          ),
                          child: SwitchListTile(
                            title: Text(
                              context.tr(
                                'مرئي في المتجر للعملاء',
                                'Visible to customers in store',
                              ),
                              style: const TextStyle(
                                fontFamily: 'Cairo',
                                fontWeight: FontWeight.bold,
                                fontSize: 14,
                              ),
                            ),
                            value: _inStock,
                            activeThumbColor: Colors.white,
                            activeTrackColor: Colors.green,
                            onChanged: (val) => setState(() => _inStock = val),
                          ),
                        ),

                        BlocBuilder<AddProductCubit, AddProductState>(
                          builder: (context, state) {
                            final bool isLoading = _isUpdating ||
                                (state is AddProductLoading && !isEditMode);

                            if (isLoading) {
                              return Center(
                                child: CircularProgressIndicator(
                                  color: appSecondaryColor,
                                ),
                              );
                            }

                            return ElevatedButton.icon(
                              style: ElevatedButton.styleFrom(
                                backgroundColor: appSecondaryColor,
                                padding:
                                const EdgeInsets.symmetric(vertical: 16),
                                elevation: 0,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(16),
                                ),
                              ),
                              onPressed: () {
                                if (isEditMode) {
                                  _updateProductDirectly();
                                } else {
                                  if (!_formKey.currentState!.validate()) {
                                    _showErrorCenterDialog(
                                      context.trRead(
                                        'برجاء إكمال الحقول المطلوبة',
                                        'Please fill in all required fields',
                                      ),
                                    );
                                    return;
                                  }
                                  if (_selectedImage == null) {
                                    _showErrorCenterDialog(
                                      context.trRead(
                                        'الصورة الرئيسية إلزامية',
                                        'Main image is required',
                                      ),
                                    );
                                    return;
                                  }
                                  if (_selectedMainCategory == null ||
                                      _selectedSubCategory == null) {
                                    _showErrorCenterDialog(
                                      context.trRead(
                                        'برجاء اختيار التصنيفات الأساسية والفرعية',
                                        'Please select main and subcategories',
                                      ),
                                    );
                                    return;
                                  }

                                  final List<String> variationsList =
                                  _variationsController.text.isNotEmpty
                                      ? _variationsController.text
                                      .split(',')
                                      .map((e) => e.trim())
                                      .toList()
                                      : [];
                                  context
                                      .read<AddProductCubit>()
                                      .addProductToFirestore(
                                    name: _nameController.text.trim(),
                                    price: double.tryParse(
                                      _priceController.text.trim(),
                                    ) ??
                                        0.0,
                                    barcode: _barcodeController.text.trim(),
                                    costPrice: 0.0,
                                    category: _selectedMainCategory!,
                                    subCategory: _selectedSubCategory!,
                                    description:
                                    _descController.text.trim(),
                                    mainImageFile: _selectedImage!,
                                    extraImageFiles: _extraImages,
                                    variations: variationsList,
                                    inStock: _inStock,
                                    stockQuantity: 0,
                                  );
                                }
                              },
                              icon: Icon(
                                isEditMode
                                    ? Icons.save_rounded
                                    : Icons.cloud_upload_rounded,
                                color: Colors.white,
                              ),
                              label: Text(
                                isEditMode
                                    ? context.tr(
                                  'حفظ التعديلات',
                                  'Save Changes',
                                )
                                    : context.tr(
                                  'نشر كارت المنتج',
                                  'Publish Product',
                                ),
                                style: const TextStyle(
                                  fontSize: 18,
                                  color: Colors.white,
                                  fontWeight: FontWeight.bold,
                                  fontFamily: 'Cairo',
                                ),
                              ),
                            );
                          },
                        ),
                        const SizedBox(height: 40),
                      ]),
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
}

class BarcodeScannerScreen extends StatefulWidget {
  const BarcodeScannerScreen({super.key});

  @override
  State<BarcodeScannerScreen> createState() => _BarcodeScannerScreenState();
}

class _BarcodeScannerScreenState extends State<BarcodeScannerScreen> {
  bool _isScanned = false;

  @override
  Widget build(BuildContext context) {
    final bool isArabic = context.isArabic;

    return Directionality(
      textDirection: context.appDirection,
      child: Scaffold(
        appBar: AppBar(
          automaticallyImplyLeading: false,
          leading: !isArabic
              ? IconButton(
            icon: const Icon(
              Icons.arrow_back_ios_new_rounded,
              color: Colors.white,
              size: 20,
            ),
            onPressed: () => Navigator.pop(context),
          )
              : null,
          title: Text(
            context.tr('امسح باركود المنتج', 'Scan Product Barcode'),
            style: const TextStyle(
              fontFamily: 'Cairo',
              fontWeight: FontWeight.bold,
              color: Colors.white,
            ),
          ),
          centerTitle: true,
          backgroundColor: const Color(0xFF0D1B2A),
          iconTheme: const IconThemeData(color: Colors.white),
          actions: isArabic
              ? [
            IconButton(
              icon: const Icon(
                Icons.arrow_forward_ios_rounded,
                color: Colors.white,
                size: 20,
              ),
              onPressed: () => Navigator.pop(context),
            ),
            const SizedBox(width: 8),
          ]
              : null,
        ),
        body: MobileScanner(
          onDetect: (BarcodeCapture capture) {
            if (!_isScanned) {
              final List<Barcode> barcodes = capture.barcodes;
              if (barcodes.isNotEmpty && barcodes.first.rawValue != null) {
                _isScanned = true;
                Navigator.pop(context, barcodes.first.rawValue);
              }
            }
          },
        ),
      ),
    );
  }
}