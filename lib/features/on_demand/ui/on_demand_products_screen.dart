import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:image_picker/image_picker.dart';
import 'package:ecommerce_core_app/core/localization/locale_cubit.dart';
import 'package:ecommerce_core_app/features/on_demand/core/on_demand_ui.dart';
import 'package:ecommerce_core_app/features/on_demand/data/models/on_demand_product_model.dart';
import 'package:ecommerce_core_app/features/on_demand/data/models/on_demand_supplier_model.dart';
import 'package:ecommerce_core_app/features/on_demand/logic/on_demand_cubit.dart';
import 'package:ecommerce_core_app/features/on_demand/logic/on_demand_state.dart';
import 'package:ecommerce_core_app/features/on_demand/services/on_demand_ai_pipeline_service.dart';

class OnDemandProductsScreen extends StatefulWidget {
  const OnDemandProductsScreen({super.key});

  @override
  State<OnDemandProductsScreen> createState() => _OnDemandProductsScreenState();
}

class _OnDemandProductsScreenState extends State<OnDemandProductsScreen> {
  final TextEditingController _searchController = TextEditingController();
  final ImagePicker _imagePicker = ImagePicker();
  late final Stream<List<OnDemandProductModel>> _archivedProductsStream;

  String _searchQuery = '';
  String _selectedTab = 'all'; // all | consignment | frozen | lab_80_20 | archived
  int _lastHandledNonce = -1;
  bool _suppressListenerFeedback = false;

  bool _isSelectionMode = false;
  final Set<String> _selectedIds = <String>{};

  static final TextInputFormatter _decimalFormatter =
  FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d{0,2}'));

  @override
  void initState() {
    super.initState();
    final cubit = context.read<OnDemandCubit>();
    _lastHandledNonce = cubit.state.feedbackNonce;
    _archivedProductsStream = cubit.watchArchivedProducts();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _disposeResourcesSafely(
      List<TextEditingController> controllers, [
        List<FocusNode> nodes = const [],
      ]) {
    Future<void>.delayed(const Duration(milliseconds: 500), () {
      for (final ctrl in controllers) {
        try {
          ctrl.dispose();
        } catch (_) {}
      }
      for (final node in nodes) {
        try {
          node.dispose();
        } catch (_) {}
      }
    });
  }

  void _hideKeyboardWithNode(BuildContext ctx, FocusNode unfocusNode) {
    FocusScope.of(ctx).requestFocus(unfocusNode);
    SystemChannels.textInput.invokeMethod('TextInput.hide');
  }

  String _cleanNum(double value) {
    return odRoundMoney(value)
        .toStringAsFixed(2)
        .replaceAll(RegExp(r'\.00$'), '');
  }

  void _exitSelectionMode() {
    if (!_isSelectionMode && _selectedIds.isEmpty) return;
    setState(() {
      _isSelectionMode = false;
      _selectedIds.clear();
    });
  }

  void _toggleItemSelection(String productId) {
    setState(() {
      _isSelectionMode = true;
      if (_selectedIds.contains(productId)) {
        _selectedIds.remove(productId);
        if (_selectedIds.isEmpty) {
          _isSelectionMode = false;
        }
      } else {
        _selectedIds.add(productId);
      }
    });
  }

  Future<void> _showTtlExplanationDialog() async {
    FocusManager.instance.primaryFocus?.unfocus();
    final bool isArabic = context.isArabicRead;
    await OnDemandUI.showStatusDialog(
      context: context,
      iconOverride: Icons.hourglass_bottom_rounded,
      title: isArabic
          ? 'ما هو فحص صلاحية الأسعار (TTL)؟'
          : 'What is Price Freshness Check (TTL)?',
      message: isArabic
          ? 'يقوم هذا الفحص بمراجعة كل منتجات التوريد (ما عدا بضاعة الأمانة)، وأي منتج مرّت عليه مدة الصلاحية المحددة لقسمه بدون تحديث سعر من المورد يتم تجميده تلقائياً وإخفاؤه من المتجر لحمايتك من البيع بسعر قديم أو نفاذ الصنف.\n\nيمكنك تعديل عدد الساعات لكل قسم من شاشة الإعدادات.'
          : 'Scans all on-demand products (excluding consignment) and auto-freezes items whose supplier price has not been updated within the configured category TTL hours to prevent outdated pricing.',
    );
  }

  /// نافذة اختيار مصدر الصور للتحليل بالذكاء الاصطناعي (المعرض متعدد الزوايا أو الكاميرا)
  Future<List<File>> _pickImagesForAiAnalysis({
    required BuildContext parentCtx,
    required bool isArabic,
  }) async {
    final source = await OnDemandUI.showOptionPickerModal<String>(
      context: parentCtx,
      isLight: true,
      title: isArabic
          ? 'اختر مصدر صور المنتج للتحليل (AI)'
          : 'Select Product Photo Source (AI)',
      options: [
        OnDemandPickerOption<String>(
          value: 'gallery',
          label: isArabic
              ? 'اختيار صورة أو عدة زوايا من المعرض'
              : 'Pick Photo(s) from Gallery',
          subtitle: isArabic
              ? 'يدعم حتى 6 زوايا لنفس المنتج لاستخراج أدق للموديل والسعر'
              : 'Supports up to 6 angles for accurate model & price extraction',
          icon: Icons.photo_library_rounded,
        ),
        OnDemandPickerOption<String>(
          value: 'camera',
          label: isArabic
              ? 'التقاط صورة مباشرة بالكاميرا'
              : 'Take Photo with Camera',
          subtitle: isArabic
              ? 'صوّر المنتج أو الكرتونة أو ملصق الموديل مباشرة'
              : 'Capture product, box, or model sticker directly',
          icon: Icons.camera_alt_rounded,
        ),
      ],
    );

    if (source == null) return const [];

    try {
      if (source == 'camera') {
        final XFile? shot = await _imagePicker.pickImage(
          source: ImageSource.camera,
          imageQuality: 85,
          maxWidth: 1600,
        );
        if (shot == null) return const [];
        return [File(shot.path)];
      } else {
        final List<XFile> picked = await _imagePicker.pickMultiImage(
          imageQuality: 85,
          maxWidth: 1600,
        );
        if (picked.isEmpty) return const [];
        return picked.take(6).map((x) => File(x.path)).toList();
      }
    } catch (_) {
      return const [];
    }
  }

  /// نافذة تأكيد سريعة قبل الحذف النهائي (لمنتج واحد أو مجموعة منتجات)
  Future<bool> _confirmPermanentDelete({
    required int count,
    String? singleName,
  }) async {
    FocusManager.instance.primaryFocus?.unfocus();
    final bool isArabic = context.isArabicRead;
    final String bodyText = count == 1 && singleName != null
        ? (isArabic
        ? 'سيتم حذف «$singleName» نهائياً من قاعدة البيانات ولا يمكن التراجع عن هذه الخطوة.'
        : 'Permanently delete "$singleName"? This cannot be undone.')
        : (isArabic
        ? 'سيتم حذف ${context.fmtNum(count)} منتج نهائياً من قاعدة البيانات ولا يمكن التراجع عن هذه الخطوة.'
        : 'Permanently delete $count selected products? This cannot be undone.');

    final confirmed = await OnDemandUI.showDarkModal<bool>(
      context: context,
      isLight: true,
      maxHeightFactor: 0.44,
      title: isArabic ? 'تأكيد الحذف النهائي' : 'Confirm Permanent Delete',
      builder: (sheetCtx) {
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: OnDemandUI.dangerRed.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: OnDemandUI.dangerRed.withValues(alpha: 0.45),
                ),
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.delete_forever_rounded,
                    color: OnDemandUI.dangerRed,
                    size: 24,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      bodyText,
                      style: const TextStyle(
                        fontFamily: OnDemandUI.fontFamily,
                        color: OnDemandUI.brandNavy,
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        height: 1.5,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => Navigator.of(sheetCtx).pop(false),
                    style: OutlinedButton.styleFrom(
                      backgroundColor: OnDemandUI.lightCard,
                      foregroundColor: OnDemandUI.brandNavy,
                      side: const BorderSide(color: OnDemandUI.lightBorder),
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    child: Text(
                      isArabic ? 'إلغاء' : 'Cancel',
                      style: const TextStyle(
                        fontFamily: OnDemandUI.fontFamily,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: ElevatedButton.icon(
                    onPressed: () => Navigator.of(sheetCtx).pop(true),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: OnDemandUI.dangerRed,
                      foregroundColor: Colors.white,
                      elevation: 0,
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    icon: const Icon(Icons.delete_forever_rounded, size: 18),
                    label: Text(
                      isArabic ? 'حذف نهائي' : 'Delete',
                      style: const TextStyle(
                        fontFamily: OnDemandUI.fontFamily,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
        );
      },
    );

    return confirmed == true;
  }

  /// نافذة إضافة قسم رئيسي أو فرعي ديناميكي وحفظه في Firestore
  Future<String?> _openAddCustomCategoryModal({
    required BuildContext parentCtx,
    required OnDemandCubit cubit,
    required bool isArabic,
    String? fixedMainCategory,
  }) async {
    final bool isAddingSubOnly =
        fixedMainCategory != null && fixedMainCategory.trim().isNotEmpty;
    final mainCtrl = TextEditingController(text: fixedMainCategory ?? '');
    final subCtrl = TextEditingController();
    final unfocusNode = FocusNode();
    bool isSaving = false;

    final addedValue = await OnDemandUI.showDarkModal<String>(
      context: parentCtx,
      isLight: true,
      title: isAddingSubOnly
          ? (isArabic
          ? 'إضافة قسم فرعي تحت «$fixedMainCategory»'
          : 'Add Sub-Category')
          : (isArabic ? 'إضافة قسم رئيسي جديد' : 'Add Main Category'),
      maxHeightFactor: 0.62,
      builder: (modalCtx) {
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            return Focus(
              focusNode: unfocusNode,
              child: GestureDetector(
                behavior: HitTestBehavior.translucent,
                onTap: () => _hideKeyboardWithNode(ctx, unfocusNode),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (!isAddingSubOnly) ...[
                      TextField(
                        controller: mainCtrl,
                        style: const TextStyle(
                          fontFamily: OnDemandUI.fontFamily,
                          color: OnDemandUI.brandNavy,
                          fontWeight: FontWeight.bold,
                        ),
                        decoration: OnDemandUI.fieldDecoration(
                          isArabic
                              ? 'اسم القسم الرئيسي *'
                              : 'Main Category Name *',
                          hint: isArabic
                              ? 'مثال: Smart Home / أجهزة ذكية'
                              : 'e.g. Smart Home',
                          prefixIcon: Icons.create_new_folder_outlined,
                          isLight: true,
                        ),
                      ),
                      const SizedBox(height: 10),
                    ],
                    TextField(
                      controller: subCtrl,
                      style: const TextStyle(
                        fontFamily: OnDemandUI.fontFamily,
                        color: OnDemandUI.brandNavy,
                        fontWeight: FontWeight.bold,
                      ),
                      decoration: OnDemandUI.fieldDecoration(
                        isAddingSubOnly
                            ? (isArabic
                            ? 'اسم القسم الفرعي *'
                            : 'Sub-Category Name *')
                            : (isArabic
                            ? 'أول قسم فرعي (اختياري)'
                            : 'First Sub-Category (Optional)'),
                        hint: isArabic
                            ? 'مثال: شواحن أصلية / Switches'
                            : 'e.g. Original Chargers',
                        prefixIcon: Icons.subdirectory_arrow_right_rounded,
                        isLight: true,
                      ),
                    ),
                    const SizedBox(height: 16),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton(
                            onPressed: isSaving
                                ? null
                                : () {
                              _hideKeyboardWithNode(ctx, unfocusNode);
                              Navigator.of(modalCtx).pop();
                            },
                            style: OutlinedButton.styleFrom(
                              backgroundColor: OnDemandUI.lightCard,
                              foregroundColor: OnDemandUI.brandNavy,
                              side: const BorderSide(
                                color: OnDemandUI.lightBorder,
                              ),
                              padding: const EdgeInsets.symmetric(vertical: 12),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                            ),
                            child: Text(
                              isArabic ? 'إلغاء' : 'Cancel',
                              style: const TextStyle(
                                fontFamily: OnDemandUI.fontFamily,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          flex: 2,
                          child: ElevatedButton.icon(
                            onPressed: isSaving
                                ? null
                                : () async {
                              _hideKeyboardWithNode(ctx, unfocusNode);
                              final mainName = isAddingSubOnly
                                  ? fixedMainCategory.trim()
                                  : mainCtrl.text.trim();
                              final subName = subCtrl.text.trim();

                              if (mainName.isEmpty) {
                                await OnDemandUI.showStatusDialog(
                                  context: ctx,
                                  title: isArabic ? 'تنبيه' : 'Notice',
                                  message: isArabic
                                      ? 'برجاء إدخال اسم القسم الرئيسي'
                                      : 'Please enter main category name',
                                  isError: true,
                                );
                                return;
                              }

                              if (isAddingSubOnly && subName.isEmpty) {
                                await OnDemandUI.showStatusDialog(
                                  context: ctx,
                                  title: isArabic ? 'تنبيه' : 'Notice',
                                  message: isArabic
                                      ? 'برجاء إدخال اسم القسم الفرعي'
                                      : 'Please enter sub-category name',
                                  isError: true,
                                );
                                return;
                              }

                              setModalState(() => isSaving = true);
                              final ok = await cubit.addCustomCategory(
                                mainCategory: mainName,
                                subCategory:
                                subName.isNotEmpty ? subName : null,
                              );
                              final errMsg = cubit.state.errorMessage;
                              _lastHandledNonce =
                                  cubit.state.feedbackNonce;
                              cubit.clearFeedback();

                              if (ok) {
                                if (modalCtx.mounted) {
                                  Navigator.of(modalCtx).pop(
                                    isAddingSubOnly ? subName : mainName,
                                  );
                                }
                              } else if (ctx.mounted) {
                                setModalState(() => isSaving = false);
                                await OnDemandUI.showStatusDialog(
                                  context: ctx,
                                  title: isArabic ? 'تنبيه' : 'Notice',
                                  message: errMsg ??
                                      (isArabic
                                          ? 'تعذر حفظ القسم الجديد'
                                          : 'Failed to save category'),
                                  isError: true,
                                );
                              }
                            },
                            style: ElevatedButton.styleFrom(
                              backgroundColor: OnDemandUI.brandOrange,
                              foregroundColor: OnDemandUI.brandNavy,
                              padding: const EdgeInsets.symmetric(vertical: 12),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                            ),
                            icon: isSaving
                                ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: OnDemandUI.brandNavy,
                              ),
                            )
                                : const Icon(Icons.add_rounded),
                            label: Text(
                              isArabic ? 'حفظ القسم' : 'Save Category',
                              style: const TextStyle(
                                fontFamily: OnDemandUI.fontFamily,
                                fontWeight: FontWeight.bold,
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
    );

    _disposeResourcesSafely([mainCtrl, subCtrl], [unfocusNode]);
    return addedValue;
  }

  /// نافذة اختيار صورة أو عدة صور من نتائج بحث صور جوجل مع إمكانية تعديل البحث
  Future<List<String>?> _openGoogleImagesPickerModal({
    required BuildContext parentCtx,
    required OnDemandCubit cubit,
    required String initialQuery,
    required List<String> alreadySelectedUrls,
    required bool isArabic,
    List<GoogleImageCandidate> preloadedCandidates = const [],
  }) async {
    final online = await OnDemandUI.hasInternetConnection();
    if (!online) {
      if (parentCtx.mounted) {
        await OnDemandUI.showOfflineDialog(parentCtx);
      }
      return null;
    }
    if (!parentCtx.mounted) return null;

    final queryCtrl = TextEditingController(text: initialQuery.trim());
    final unfocusNode = FocusNode();
    List<GoogleImageCandidate> candidates =
    List<GoogleImageCandidate>.from(preloadedCandidates);
    final List<String> selectedUrls = List<String>.from(alreadySelectedUrls);
    bool isLoading = false;
    bool initialized = false;
    String? errorMsg;

    final pickedList = await OnDemandUI.showDarkModal<List<String>>(
      context: parentCtx,
      isLight: true,
      title: isArabic ? 'جلب صور المنتج من جوجل' : 'Google Image Search',
      maxHeightFactor: 0.88,
      builder: (modalCtx) {
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            Future<void> runSearch() async {
              final q = queryCtrl.text.trim();
              if (q.isEmpty) return;
              _hideKeyboardWithNode(ctx, unfocusNode);
              setModalState(() {
                isLoading = true;
                errorMsg = null;
              });

              final found = await cubit.searchGoogleImages(q);
              final err = cubit.state.errorMessage;
              _lastHandledNonce = cubit.state.feedbackNonce;
              cubit.clearFeedback();

              if (!ctx.mounted) return;
              setModalState(() {
                isLoading = false;
                candidates = found;
                if (err != null && err.isNotEmpty) {
                  errorMsg = err;
                } else if (found.isEmpty) {
                  errorMsg = isArabic
                      ? 'لم يتم العثور على صور — جرّب تعديل كلمات البحث'
                      : 'No images found — try refining keywords';
                }
              });
            }

            if (!initialized) {
              initialized = true;
              if (candidates.isEmpty && queryCtrl.text.trim().isNotEmpty) {
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (ctx.mounted) runSearch();
                });
              }
            }

            return Focus(
              focusNode: unfocusNode,
              child: GestureDetector(
                behavior: HitTestBehavior.translucent,
                onTap: () => _hideKeyboardWithNode(ctx, unfocusNode),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: queryCtrl,
                            textInputAction: TextInputAction.search,
                            onSubmitted: (_) => runSearch(),
                            style: const TextStyle(
                              fontFamily: OnDemandUI.fontFamily,
                              color: OnDemandUI.brandNavy,
                              fontSize: 13,
                            ),
                            decoration: OnDemandUI.fieldDecoration(
                              isArabic
                                  ? 'اسم المنتج أو الموديل للبحث في جوجل...'
                                  : 'Search Google images...',
                              prefixIcon: Icons.search_rounded,
                              isLight: true,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        SizedBox(
                          height: 48,
                          child: ElevatedButton(
                            onPressed: isLoading ? null : runSearch,
                            style: ElevatedButton.styleFrom(
                              backgroundColor: OnDemandUI.brandNavy,
                              foregroundColor: OnDemandUI.brandOrange,
                              elevation: 0,
                              padding:
                              const EdgeInsets.symmetric(horizontal: 14),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                            ),
                            child: Text(
                              isArabic ? 'بحث' : 'Search',
                              style: const TextStyle(
                                fontFamily: OnDemandUI.fontFamily,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Text(
                      isArabic
                          ? 'اضغط على أي صورة لتحديدها (يمكنك اختيار أكثر من صورة)'
                          : 'Tap images to select one or more',
                      style: const TextStyle(
                        fontFamily: OnDemandUI.fontFamily,
                        color: OnDemandUI.lightMutedText,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 10),
                    if (isLoading)
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 38),
                        child: Center(
                          child: CircularProgressIndicator(
                            color: OnDemandUI.brandOrange,
                          ),
                        ),
                      )
                    else if (errorMsg != null)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 28),
                        child: Text(
                          errorMsg!,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            fontFamily: OnDemandUI.fontFamily,
                            color: OnDemandUI.lightMutedText,
                            fontSize: 13,
                          ),
                        ),
                      )
                    else if (candidates.isEmpty)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 28),
                          child: Text(
                            isArabic
                                ? 'اكتب اسم المنتج واضغط «بحث» لجلب الصور من جوجل'
                                : 'Enter product name and tap Search',
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              fontFamily: OnDemandUI.fontFamily,
                              color: OnDemandUI.lightMutedText,
                              fontSize: 13,
                            ),
                          ),
                        )
                      else
                        GridView.builder(
                          shrinkWrap: true,
                          physics: const NeverScrollableScrollPhysics(),
                          itemCount: candidates.length,
                          gridDelegate:
                          const SliverGridDelegateWithFixedCrossAxisCount(
                            crossAxisCount: 2,
                            crossAxisSpacing: 10,
                            mainAxisSpacing: 10,
                            childAspectRatio: 0.95,
                          ),
                          itemBuilder: (context, index) {
                            final item = candidates[index];
                            final bool isPicked =
                            selectedUrls.contains(item.link);
                            return InkWell(
                              onTap: () {
                                _hideKeyboardWithNode(ctx, unfocusNode);
                                setModalState(() {
                                  if (isPicked) {
                                    selectedUrls.remove(item.link);
                                  } else {
                                    selectedUrls.add(item.link);
                                  }
                                });
                              },
                              borderRadius: BorderRadius.circular(14),
                              child: Container(
                                decoration: BoxDecoration(
                                  color: OnDemandUI.lightCard,
                                  borderRadius: BorderRadius.circular(14),
                                  border: Border.all(
                                    color: isPicked
                                        ? OnDemandUI.brandOrange
                                        : OnDemandUI.lightBorder,
                                    width: isPicked ? 2.2 : 1.1,
                                  ),
                                ),
                                child: ClipRRect(
                                  borderRadius: BorderRadius.circular(12),
                                  child: Stack(
                                    fit: StackFit.expand,
                                    children: [
                                      Container(
                                        color: OnDemandUI.lightBg,
                                        padding: const EdgeInsets.all(6),
                                        child: Image.network(
                                          item.link,
                                          fit: BoxFit.contain,
                                          loadingBuilder: (c, child, progress) {
                                            if (progress == null) return child;
                                            return const Center(
                                              child: SizedBox(
                                                width: 22,
                                                height: 22,
                                                child: CircularProgressIndicator(
                                                  strokeWidth: 2,
                                                  color: OnDemandUI.brandOrange,
                                                ),
                                              ),
                                            );
                                          },
                                          errorBuilder: (c, e, s) => const Center(
                                            child: Icon(
                                              Icons.broken_image_outlined,
                                              color: OnDemandUI.lightMutedText,
                                              size: 28,
                                            ),
                                          ),
                                        ),
                                      ),
                                      Positioned(
                                        top: 6,
                                        right: 6,
                                        child: Container(
                                          width: 26,
                                          height: 26,
                                          decoration: BoxDecoration(
                                            color: isPicked
                                                ? OnDemandUI.brandOrange
                                                : Colors.white
                                                .withValues(alpha: 0.9),
                                            shape: BoxShape.circle,
                                            border: Border.all(
                                              color: isPicked
                                                  ? OnDemandUI.brandNavy
                                                  : OnDemandUI.lightBorder,
                                              width: 1.5,
                                            ),
                                          ),
                                          child: Icon(
                                            isPicked
                                                ? Icons.check_rounded
                                                : Icons.add_rounded,
                                            size: 16,
                                            color: OnDemandUI.brandNavy,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                    const SizedBox(height: 14),
                    SizedBox(
                      height: 46,
                      child: ElevatedButton.icon(
                        onPressed: () {
                          _hideKeyboardWithNode(ctx, unfocusNode);
                          Navigator.of(modalCtx).pop(selectedUrls);
                        },
                        style: ElevatedButton.styleFrom(
                          backgroundColor: OnDemandUI.brandOrange,
                          foregroundColor: OnDemandUI.brandNavy,
                          elevation: 0,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        icon: const Icon(Icons.check_circle_rounded),
                        label: Text(
                          isArabic
                              ? 'اعتماد الصور المختارة (${context.fmtNum(selectedUrls.length)})'
                              : 'Apply Selected Images (${selectedUrls.length})',
                          style: const TextStyle(
                            fontFamily: OnDemandUI.fontFamily,
                            fontSize: 14,
                            fontWeight: FontWeight.bold,
                          ),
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
    );

    _disposeResourcesSafely([queryCtrl], [unfocusNode]);
    return pickedList;
  }

  Widget _buildAddCategoryActionButton({
    required String label,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
        decoration: BoxDecoration(
          color: OnDemandUI.brandOrange.withValues(alpha: 0.14),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: OnDemandUI.brandOrange,
            width: 1.4,
          ),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(
              Icons.add_circle_outline_rounded,
              color: OnDemandUI.brandNavy,
              size: 19,
            ),
            const SizedBox(width: 8),
            Text(
              label,
              style: const TextStyle(
                fontFamily: OnDemandUI.fontFamily,
                color: OnDemandUI.brandNavy,
                fontSize: 13.5,
                fontWeight: FontWeight.bold,
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// مطابقة القسم المستخرج من الـ AI مع شجرة الأقسام الحالية (أو تسجيله تلقائياً)
  ({String main, String sub}) _resolveExtractedTaxonomy(
      String rawMain,
      String rawSub,
      ) {
    final cleanMain = rawMain.trim();
    final cleanSub = rawSub.trim();
    if (cleanMain.isEmpty) {
      return (main: 'Uncategorized', sub: 'Uncategorized');
    }

    String matchedMain = '';
    for (final existingMain in OnDemandTaxonomy.mainCategories) {
      if (existingMain.toLowerCase() == cleanMain.toLowerCase()) {
        matchedMain = existingMain;
        break;
      }
    }

    if (matchedMain.isEmpty) {
      matchedMain = cleanMain;
      OnDemandTaxonomy.registerCustomCategory(
        mainCategory: matchedMain,
        subCategory: cleanSub.isNotEmpty ? cleanSub : null,
      );
    }

    final subs = OnDemandTaxonomy.subCategoriesFor(matchedMain);
    String matchedSub = '';
    if (cleanSub.isNotEmpty) {
      for (final existingSub in subs) {
        if (existingSub.toLowerCase() == cleanSub.toLowerCase()) {
          matchedSub = existingSub;
          break;
        }
      }
      if (matchedSub.isEmpty) {
        matchedSub = cleanSub;
        OnDemandTaxonomy.registerCustomCategory(
          mainCategory: matchedMain,
          subCategory: matchedSub,
        );
      }
    } else {
      matchedSub = subs.isNotEmpty ? subs.first : 'Uncategorized';
    }

    return (main: matchedMain, sub: matchedSub);
  }

  /// نافذة إضافة أو تعديل منتج في كتالوج التوريد (تحليل من صورة AI + صور جوجل + وصف AI + أقسام ديناميكية)
  Future<void> _openProductFormModal({OnDemandProductModel? existing}) async {
    FocusManager.instance.primaryFocus?.unfocus();
    final bool isArabic = context.isArabicRead;
    final cubit = context.read<OnDemandCubit>();
    final suppliers = cubit.state.suppliers
        .where((s) => s.isActive && !s.isArchived)
        .toList();

    final unfocusNode = FocusNode();
    final nameCtrl = TextEditingController(text: existing?.name ?? '');
    final brandCtrl = TextEditingController(text: existing?.brand ?? '');
    final modelCtrl = TextEditingController(text: existing?.modelNumber ?? '');

    final List<String> productImages = <String>[];
    if (existing != null) {
      if (existing.imageUrl.trim().isNotEmpty) {
        productImages.add(existing.imageUrl.trim());
      }
      for (final img in existing.images) {
        final clean = img.trim();
        if (clean.isNotEmpty && !productImages.contains(clean)) {
          productImages.add(clean);
        }
      }
    }

    final imageCtrl = TextEditingController(
      text: productImages.isNotEmpty ? productImages.first : '',
    );
    final descCtrl = TextEditingController(text: existing?.description ?? '');

    final initialOffer = existing?.supplierOffers.isNotEmpty == true
        ? existing!.supplierOffers.first
        : null;

    final wholesaleCtrl = TextEditingController(
      text: initialOffer != null && initialOffer.wholesalePrice > 0
          ? _cleanNum(initialOffer.wholesalePrice)
          : '',
    );
    final manualPriceCtrl = TextEditingController(
      text: existing?.manualPriceOverride != null &&
          existing!.manualPriceOverride! > 0
          ? _cleanNum(existing.manualPriceOverride!)
          : '',
    );

    if (existing != null &&
        existing.category.trim().isNotEmpty &&
        !OnDemandTaxonomy.categories.containsKey(existing.category)) {
      OnDemandTaxonomy.registerCustomCategory(
        mainCategory: existing.category,
        subCategory: existing.subCategory,
      );
    }

    String mainCategory = existing != null &&
        OnDemandTaxonomy.categories.containsKey(existing.category)
        ? existing.category
        : 'Uncategorized';
    List<String> subCats = OnDemandTaxonomy.subCategoriesFor(mainCategory);
    String subCategory =
    existing != null && subCats.contains(existing.subCategory)
        ? existing.subCategory
        : subCats.first;

    String selectedSupplierId = initialOffer?.supplierId ??
        (suppliers.isNotEmpty ? suppliers.first.id : '');
    String selectedSupplierName = initialOffer?.supplierName ??
        (suppliers.isNotEmpty ? suppliers.first.name : '');
    double selectedSupplierReliability =
        initialOffer?.supplierReliabilityScore ??
            (suppliers.isNotEmpty ? suppliers.first.reliabilityScore : 85.0);

    bool isConsignment = initialOffer?.isConsignment ?? false;
    final consignmentQtyCtrl = TextEditingController(
      text: initialOffer != null && initialOffer.consignmentQty > 0
          ? initialOffer.consignmentQty.toString()
          : '1',
    );
    bool isFrozen = existing?.isFrozen ?? false;
    bool isGeneratingDesc = false;
    bool isAnalyzingPhoto = false;

    List<String> aiNameSuggestions = <String>[];
    List<GoogleImageCandidate> aiGoogleSuggestions = <GoogleImageCandidate>[];

    final allControllers = [
      nameCtrl,
      brandCtrl,
      modelCtrl,
      imageCtrl,
      descCtrl,
      wholesaleCtrl,
      manualPriceCtrl,
      consignmentQtyCtrl,
    ];

    OnDemandSupplierModel? findSelectedSupplier() {
      for (final s in suppliers) {
        if (s.id == selectedSupplierId) return s;
      }
      return null;
    }

    String buildAiQuery() {
      final parts = <String>[
        if (nameCtrl.text.trim().isNotEmpty) nameCtrl.text.trim(),
        if (brandCtrl.text.trim().isNotEmpty &&
            !nameCtrl.text
                .toLowerCase()
                .contains(brandCtrl.text.trim().toLowerCase()))
          brandCtrl.text.trim(),
        if (modelCtrl.text.trim().isNotEmpty &&
            !nameCtrl.text
                .toLowerCase()
                .contains(modelCtrl.text.trim().toLowerCase()))
          modelCtrl.text.trim(),
      ];
      return parts.join(' ').trim();
    }

    _suppressListenerFeedback = true;
    String? savedMessage;

    try {
      savedMessage = await OnDemandUI.showDarkModal<String>(
        context: context,
        isLight: true,
        title: existing == null
            ? (isArabic ? 'منتج توريد جديد' : 'Add Product')
            : (isArabic ? 'تعديل المنتج' : 'Edit Product'),
        maxHeightFactor: 0.94,
        builder: (sheetCtx) {
          return StatefulBuilder(
            builder: (ctx, setModalState) {
              Future<void> triggerAnalyzeFromPhoto() async {
                _hideKeyboardWithNode(ctx, unfocusNode);

                final online = await OnDemandUI.hasInternetConnection();
                if (!online) {
                  if (ctx.mounted) {
                    await OnDemandUI.showOfflineDialog(ctx);
                  }
                  return;
                }
                if (!ctx.mounted) return;

                final files = await _pickImagesForAiAnalysis(
                  parentCtx: ctx,
                  isArabic: isArabic,
                );
                if (files.isEmpty || !ctx.mounted) return;

                setModalState(() => isAnalyzingPhoto = true);

                final extracted = await cubit.analyzeProductImagesForForm(
                  imageFiles: files,
                  supplierName: selectedSupplierName,
                  generateDescription: true,
                  fetchGoogleImages: true,
                );
                final errMsg = cubit.state.errorMessage;
                _lastHandledNonce = cubit.state.feedbackNonce;
                cubit.clearFeedback();

                if (!ctx.mounted) return;
                setModalState(() => isAnalyzingPhoto = false);

                if (extracted == null) {
                  await OnDemandUI.showStatusDialog(
                    context: ctx,
                    title: isArabic ? 'تعذر التحليل' : 'Analysis Failed',
                    message: errMsg ??
                        (isArabic
                            ? 'لم نتمكن من استخراج البيانات من الصورة — حاول بصورة أوضح'
                            : 'Could not extract data from the photo'),
                    isError: true,
                  );
                  return;
                }

                setModalState(() {
                  if (extracted.selectedName.isNotEmpty) {
                    nameCtrl.text = extracted.selectedName;
                  }
                  aiNameSuggestions = List<String>.from(
                    extracted.nameSuggestions,
                  );
                  if (extracted.brand.isNotEmpty) {
                    brandCtrl.text = extracted.brand;
                  }
                  if (extracted.modelNumber.isNotEmpty) {
                    modelCtrl.text = extracted.modelNumber;
                  }

                  final resolvedTax = _resolveExtractedTaxonomy(
                    extracted.mainCategory,
                    extracted.subCategory,
                  );
                  mainCategory = resolvedTax.main;
                  subCats = OnDemandTaxonomy.subCategoriesFor(mainCategory);
                  subCategory = resolvedTax.sub;

                  if (extracted.extractedWholesalePrice > 0 &&
                      existing == null) {
                    wholesaleCtrl.text = _cleanNum(
                      extracted.extractedWholesalePrice,
                    );
                  }

                  if (extracted.generatedDescription.isNotEmpty) {
                    descCtrl.text = extracted.generatedDescription;
                  }

                  aiGoogleSuggestions = List<GoogleImageCandidate>.from(
                    extracted.googleImageCandidates,
                  );

                  // إضافة صور جوجل النظيفة الأولى أو صور المورد المرفوعة لمعرض المنتج
                  if (extracted.googleImageCandidates.isNotEmpty) {
                    final firstClean =
                        extracted.googleImageCandidates.first.link;
                    if (!productImages.contains(firstClean)) {
                      productImages.insert(0, firstClean);
                    }
                  }
                  for (final uploaded in extracted.uploadedImageUrls) {
                    if (uploaded.isNotEmpty &&
                        !productImages.contains(uploaded)) {
                      productImages.add(uploaded);
                    }
                  }
                  if (productImages.isNotEmpty) {
                    imageCtrl.text = productImages.first;
                  }
                });
              }

              Future<void> triggerGoogleImages() async {
                _hideKeyboardWithNode(ctx, unfocusNode);
                final query = buildAiQuery();
                final picked = await _openGoogleImagesPickerModal(
                  parentCtx: ctx,
                  cubit: cubit,
                  initialQuery: query,
                  alreadySelectedUrls: productImages,
                  preloadedCandidates: aiGoogleSuggestions,
                  isArabic: isArabic,
                );
                if (ctx.mounted) {
                  _hideKeyboardWithNode(ctx, unfocusNode);
                }
                if (picked != null && ctx.mounted) {
                  setModalState(() {
                    productImages
                      ..clear()
                      ..addAll(picked);
                    imageCtrl.text =
                    productImages.isNotEmpty ? productImages.first : '';
                  });
                }
              }

              Future<void> triggerAiDescription() async {
                _hideKeyboardWithNode(ctx, unfocusNode);
                final query = buildAiQuery();
                if (query.isEmpty) {
                  await OnDemandUI.showStatusDialog(
                    context: ctx,
                    title: isArabic ? 'تنبيه' : 'Notice',
                    message: isArabic
                        ? 'اكتب اسم المنتج أولاً لتوليد الوصف بالذكاء الاصطناعي'
                        : 'Enter product name first to generate AI description',
                    isError: true,
                  );
                  return;
                }

                final online = await OnDemandUI.hasInternetConnection();
                if (!online) {
                  if (ctx.mounted) {
                    await OnDemandUI.showOfflineDialog(ctx);
                  }
                  return;
                }

                setModalState(() => isGeneratingDesc = true);
                final generated = await cubit.generateAiDescription(query);
                final errMsg = cubit.state.errorMessage;
                _lastHandledNonce = cubit.state.feedbackNonce;
                cubit.clearFeedback();

                if (!ctx.mounted) return;
                setModalState(() => isGeneratingDesc = false);

                if (generated != null && generated.trim().isNotEmpty) {
                  setModalState(() {
                    descCtrl.text = generated.trim();
                  });
                } else {
                  await OnDemandUI.showStatusDialog(
                    context: ctx,
                    title: isArabic ? 'تنبيه' : 'Notice',
                    message: errMsg ??
                        (isArabic
                            ? 'تعذر توليد الوصف حالياً — حاول مرة أخرى'
                            : 'Could not generate description'),
                    isError: true,
                  );
                }
              }

              final selectedSupplier = findSelectedSupplier();
              final double testWholesale = odParseDouble(wholesaleCtrl.text);
              final double previewSellPrice = testWholesale > 0
                  ? cubit.state.config.calculateSellingPrice(
                testWholesale,
                supplierCustomPercent:
                selectedSupplier?.customProfitPercent,
                supplierCustomFloorEgp:
                selectedSupplier?.customMinProfitFloorEgp,
              )
                  : 0.0;
              final double previewMargin = testWholesale > 0
                  ? odRoundMoney(previewSellPrice - testWholesale)
                  : 0.0;

              return Focus(
                focusNode: unfocusNode,
                child: GestureDetector(
                  behavior: HitTestBehavior.translucent,
                  onTap: () => _hideKeyboardWithNode(ctx, unfocusNode),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // بطاقة الاستخراج الذكي من صورة المنتج (اسم + ماركة + موديل + قسم + وصف + صور جوجل)
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: OnDemandUI.brandNavy,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: OnDemandUI.brandOrange,
                            width: 1.4,
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            SizedBox(
                              height: 44,
                              child: ElevatedButton.icon(
                                onPressed: isAnalyzingPhoto
                                    ? null
                                    : triggerAnalyzeFromPhoto,
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: OnDemandUI.brandOrange,
                                  foregroundColor: OnDemandUI.brandNavy,
                                  disabledBackgroundColor: OnDemandUI
                                      .brandOrange
                                      .withValues(alpha: 0.55),
                                  elevation: 0,
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                ),
                                icon: isAnalyzingPhoto
                                    ? const SizedBox(
                                  width: 17,
                                  height: 17,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2.2,
                                    color: OnDemandUI.brandNavy,
                                  ),
                                )
                                    : const Icon(
                                  Icons.document_scanner_rounded,
                                  size: 20,
                                ),
                                label: Text(
                                  isAnalyzingPhoto
                                      ? (isArabic
                                      ? 'جاري تحليل الصورة وتوليد البيانات والوصف...'
                                      : 'Analyzing photo & generating data...')
                                      : (isArabic
                                      ? 'تحليل من صورة (AI) — استخراج الاسم والموديل والوصف'
                                      : 'Analyze from Photo (AI) — Auto-Fill All'),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontFamily: OnDemandUI.fontFamily,
                                    fontSize: 12.2,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(height: 8),
                            Row(
                              children: [
                                Expanded(
                                  child: SizedBox(
                                    height: 36,
                                    child: OutlinedButton.icon(
                                      onPressed: isAnalyzingPhoto
                                          ? null
                                          : triggerGoogleImages,
                                      style: OutlinedButton.styleFrom(
                                        backgroundColor: OnDemandUI.cardPetrol,
                                        foregroundColor: Colors.white,
                                        side: BorderSide(
                                          color: OnDemandUI.brandOrange
                                              .withValues(alpha: 0.75),
                                        ),
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 8,
                                        ),
                                        shape: RoundedRectangleBorder(
                                          borderRadius:
                                          BorderRadius.circular(9),
                                        ),
                                      ),
                                      icon: const Icon(
                                        Icons.image_search_rounded,
                                        size: 16,
                                        color: OnDemandUI.brandOrange,
                                      ),
                                      label: Text(
                                        isArabic
                                            ? 'صور جوجل'
                                            : 'Google Images',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          fontFamily: OnDemandUI.fontFamily,
                                          fontSize: 11.5,
                                          fontWeight: FontWeight.bold,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: SizedBox(
                                    height: 36,
                                    child: OutlinedButton.icon(
                                      onPressed:
                                      (isGeneratingDesc || isAnalyzingPhoto)
                                          ? null
                                          : triggerAiDescription,
                                      style: OutlinedButton.styleFrom(
                                        backgroundColor: OnDemandUI.cardPetrol,
                                        foregroundColor: Colors.white,
                                        side: BorderSide(
                                          color: OnDemandUI.brandOrange
                                              .withValues(alpha: 0.75),
                                        ),
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 8,
                                        ),
                                        shape: RoundedRectangleBorder(
                                          borderRadius:
                                          BorderRadius.circular(9),
                                        ),
                                      ),
                                      icon: isGeneratingDesc
                                          ? const SizedBox(
                                        width: 13,
                                        height: 13,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                          color: OnDemandUI.brandOrange,
                                        ),
                                      )
                                          : const Icon(
                                        Icons.auto_awesome_rounded,
                                        size: 16,
                                        color: OnDemandUI.brandOrange,
                                      ),
                                      label: Text(
                                        isGeneratingDesc
                                            ? (isArabic
                                            ? 'جاري التوليد...'
                                            : 'Generating...')
                                            : (isArabic
                                            ? 'وصف بالـ AI'
                                            : 'AI Description'),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          fontFamily: OnDemandUI.fontFamily,
                                          fontSize: 11.5,
                                          fontWeight: FontWeight.bold,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 10),

                      TextField(
                        controller: nameCtrl,
                        textInputAction: TextInputAction.done,
                        onSubmitted: (_) =>
                            _hideKeyboardWithNode(ctx, unfocusNode),
                        style: const TextStyle(
                          fontFamily: OnDemandUI.fontFamily,
                          color: OnDemandUI.brandNavy,
                          fontWeight: FontWeight.bold,
                        ),
                        decoration: OnDemandUI.fieldDecoration(
                          isArabic ? 'اسم المنتج *' : 'Product Name *',
                          prefixIcon: Icons.inventory_2_outlined,
                          isLight: true,
                        ),
                      ),

                      // اقتراحات الأسماء المستخرجة من الصورة (تبديل بلمسة واحدة)
                      if (aiNameSuggestions.length > 1) ...[
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: aiNameSuggestions.map((sug) {
                            final bool isCurrent = nameCtrl.text.trim() == sug;
                            return InkWell(
                              onTap: () {
                                _hideKeyboardWithNode(ctx, unfocusNode);
                                setModalState(() => nameCtrl.text = sug);
                              },
                              borderRadius: BorderRadius.circular(8),
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 9,
                                  vertical: 5,
                                ),
                                decoration: BoxDecoration(
                                  color: isCurrent
                                      ? OnDemandUI.brandNavy
                                      : OnDemandUI.brandOrange
                                      .withValues(alpha: 0.14),
                                  borderRadius: BorderRadius.circular(8),
                                  border: Border.all(
                                    color: isCurrent
                                        ? OnDemandUI.brandOrange
                                        : OnDemandUI.brandOrange
                                        .withValues(alpha: 0.5),
                                  ),
                                ),
                                child: Text(
                                  sug,
                                  style: TextStyle(
                                    fontFamily: OnDemandUI.fontFamily,
                                    color: isCurrent
                                        ? OnDemandUI.brandOrange
                                        : OnDemandUI.brandNavy,
                                    fontSize: 11,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ),
                            );
                          }).toList(),
                        ),
                      ],
                      const SizedBox(height: 10),

                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: brandCtrl,
                              textInputAction: TextInputAction.done,
                              onSubmitted: (_) =>
                                  _hideKeyboardWithNode(ctx, unfocusNode),
                              style: const TextStyle(
                                fontFamily: OnDemandUI.fontFamily,
                                color: OnDemandUI.brandNavy,
                              ),
                              decoration: OnDemandUI.fieldDecoration(
                                isArabic ? 'الماركة' : 'Brand',
                                isLight: true,
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: TextField(
                              controller: modelCtrl,
                              textInputAction: TextInputAction.done,
                              onSubmitted: (_) =>
                                  _hideKeyboardWithNode(ctx, unfocusNode),
                              style: const TextStyle(
                                fontFamily: OnDemandUI.fontFamily,
                                color: OnDemandUI.brandNavy,
                              ),
                              decoration: OnDemandUI.fieldDecoration(
                                isArabic ? 'الموديل' : 'Model #',
                                isLight: true,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),

                      // شريط سريع لصور جوجل المقترحة تلقائياً بعد تحليل الصورة
                      if (aiGoogleSuggestions.isNotEmpty) ...[
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              isArabic
                                  ? 'صور جوجل المقترحة (اضغط للإضافة/التبديل):'
                                  : 'Suggested Google Photos (tap to toggle):',
                              style: const TextStyle(
                                fontFamily: OnDemandUI.fontFamily,
                                color: OnDemandUI.brandNavy,
                                fontSize: 11.5,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            TextButton(
                              onPressed: triggerGoogleImages,
                              style: TextButton.styleFrom(
                                padding: EdgeInsets.zero,
                                minimumSize: Size.zero,
                                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                              ),
                              child: Text(
                                isArabic ? 'عرض الكل' : 'See All',
                                style: const TextStyle(
                                  fontFamily: OnDemandUI.fontFamily,
                                  color: OnDemandUI.brandOrange,
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        SizedBox(
                          height: 74,
                          child: ListView.separated(
                            scrollDirection: Axis.horizontal,
                            itemCount: aiGoogleSuggestions.length,
                            separatorBuilder: (c, i) =>
                            const SizedBox(width: 8),
                            itemBuilder: (c, i) {
                              final cand = aiGoogleSuggestions[i];
                              final bool isAdded =
                              productImages.contains(cand.link);
                              return InkWell(
                                onTap: () {
                                  _hideKeyboardWithNode(ctx, unfocusNode);
                                  setModalState(() {
                                    if (isAdded) {
                                      productImages.remove(cand.link);
                                    } else {
                                      productImages.insert(0, cand.link);
                                    }
                                    imageCtrl.text = productImages.isNotEmpty
                                        ? productImages.first
                                        : '';
                                  });
                                },
                                borderRadius: BorderRadius.circular(10),
                                child: Stack(
                                  children: [
                                    Container(
                                      width: 74,
                                      height: 74,
                                      padding: const EdgeInsets.all(4),
                                      decoration: BoxDecoration(
                                        color: OnDemandUI.lightCard,
                                        borderRadius: BorderRadius.circular(10),
                                        border: Border.all(
                                          color: isAdded
                                              ? OnDemandUI.brandOrange
                                              : OnDemandUI.lightBorder,
                                          width: isAdded ? 2 : 1,
                                        ),
                                      ),
                                      child: ClipRRect(
                                        borderRadius: BorderRadius.circular(7),
                                        child: Image.network(
                                          cand.link,
                                          fit: BoxFit.contain,
                                          errorBuilder: (c, e, s) => const Icon(
                                            Icons.broken_image_outlined,
                                            color: OnDemandUI.lightMutedText,
                                            size: 20,
                                          ),
                                        ),
                                      ),
                                    ),
                                    Positioned(
                                      top: 3,
                                      right: 3,
                                      child: Container(
                                        width: 19,
                                        height: 19,
                                        decoration: BoxDecoration(
                                          color: isAdded
                                              ? OnDemandUI.brandOrange
                                              : Colors.white
                                              .withValues(alpha: 0.9),
                                          shape: BoxShape.circle,
                                          border: Border.all(
                                            color: OnDemandUI.brandNavy,
                                          ),
                                        ),
                                        child: Icon(
                                          isAdded
                                              ? Icons.check_rounded
                                              : Icons.add_rounded,
                                          size: 12,
                                          color: OnDemandUI.brandNavy,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              );
                            },
                          ),
                        ),
                        const SizedBox(height: 10),
                      ],

                      // معاينة معرض صور المنتج المعتمدة حالياً (اضغط لتعيين الرئيسية أو X للحذف)
                      if (productImages.isNotEmpty) ...[
                        Text(
                          isArabic
                              ? 'صور المنتج المعتمدة (${context.fmtNum(productImages.length)}) — اضغط على أي صورة لتكون الرئيسية:'
                              : 'Product Photos (${productImages.length}) — tap to set Main:',
                          style: const TextStyle(
                            fontFamily: OnDemandUI.fontFamily,
                            color: OnDemandUI.lightMutedText,
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 6),
                        SizedBox(
                          height: 82,
                          child: ListView.separated(
                            scrollDirection: Axis.horizontal,
                            itemCount: productImages.length,
                            separatorBuilder: (c, i) =>
                            const SizedBox(width: 8),
                            itemBuilder: (c, i) {
                              final url = productImages[i];
                              final isMain = i == 0;
                              return Stack(
                                children: [
                                  GestureDetector(
                                    onTap: () {
                                      if (!isMain) {
                                        setModalState(() {
                                          productImages.removeAt(i);
                                          productImages.insert(0, url);
                                          imageCtrl.text = url;
                                        });
                                      }
                                    },
                                    child: Container(
                                      width: 82,
                                      height: 82,
                                      padding: const EdgeInsets.all(4),
                                      decoration: BoxDecoration(
                                        color: OnDemandUI.lightCard,
                                        borderRadius: BorderRadius.circular(12),
                                        border: Border.all(
                                          color: isMain
                                              ? OnDemandUI.brandOrange
                                              : OnDemandUI.lightBorder,
                                          width: isMain ? 2 : 1,
                                        ),
                                      ),
                                      child: ClipRRect(
                                        borderRadius: BorderRadius.circular(8),
                                        child: Image.network(
                                          url,
                                          fit: BoxFit.contain,
                                          errorBuilder: (c, e, s) => const Icon(
                                            Icons.broken_image_outlined,
                                            color: OnDemandUI.lightMutedText,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                  Positioned(
                                    top: 3,
                                    left: 3,
                                    child: GestureDetector(
                                      onTap: () {
                                        setModalState(() {
                                          productImages.removeAt(i);
                                          imageCtrl.text =
                                          productImages.isNotEmpty
                                              ? productImages.first
                                              : '';
                                        });
                                      },
                                      child: Container(
                                        width: 20,
                                        height: 20,
                                        decoration: const BoxDecoration(
                                          color: OnDemandUI.dangerRed,
                                          shape: BoxShape.circle,
                                        ),
                                        child: const Icon(
                                          Icons.close_rounded,
                                          color: Colors.white,
                                          size: 13,
                                        ),
                                      ),
                                    ),
                                  ),
                                  if (isMain)
                                    Positioned(
                                      bottom: 3,
                                      right: 3,
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 5,
                                          vertical: 1,
                                        ),
                                        decoration: BoxDecoration(
                                          color: OnDemandUI.brandNavy,
                                          borderRadius:
                                          BorderRadius.circular(6),
                                        ),
                                        child: Text(
                                          isArabic ? 'رئيسية' : 'Main',
                                          style: const TextStyle(
                                            fontFamily: OnDemandUI.fontFamily,
                                            color: OnDemandUI.brandOrange,
                                            fontSize: 9,
                                            fontWeight: FontWeight.bold,
                                          ),
                                        ),
                                      ),
                                    ),
                                ],
                              );
                            },
                          ),
                        ),
                        const SizedBox(height: 10),
                      ],

                      // اختيار القسم الرئيسي مع زر إضافة قسم رئيسي جديد
                      OnDemandUI.buildModalSelectorField(
                        label: isArabic ? 'القسم الرئيسي' : 'Main Category',
                        valueText: mainCategory,
                        icon: Icons.category_rounded,
                        isLight: true,
                        onTap: () async {
                          _hideKeyboardWithNode(ctx, unfocusNode);
                          const addMainSentinel = '__add_main_category__';
                          final picked =
                          await OnDemandUI.showOptionPickerModal<String>(
                            context: ctx,
                            isLight: true,
                            title: isArabic ? 'القسم الرئيسي' : 'Main Category',
                            selectedValue: mainCategory,
                            topAction: Builder(
                              builder: (btnCtx) =>
                                  _buildAddCategoryActionButton(
                                    label: isArabic
                                        ? '+ إضافة قسم رئيسي جديد'
                                        : '+ Add Main Category',
                                    onTap: () =>
                                        Navigator.of(btnCtx).pop(addMainSentinel),
                                  ),
                            ),
                            options: OnDemandTaxonomy.mainCategories
                                .map(
                                  (c) => OnDemandPickerOption(
                                value: c,
                                label: c,
                                icon: Icons.folder_outlined,
                              ),
                            )
                                .toList(),
                          );

                          if (ctx.mounted) {
                            _hideKeyboardWithNode(ctx, unfocusNode);
                          }

                          if (picked == addMainSentinel && ctx.mounted) {
                            final addedMain = await _openAddCustomCategoryModal(
                              parentCtx: ctx,
                              cubit: cubit,
                              isArabic: isArabic,
                            );
                            if (ctx.mounted) {
                              _hideKeyboardWithNode(ctx, unfocusNode);
                            }
                            if (addedMain != null &&
                                addedMain.isNotEmpty &&
                                ctx.mounted) {
                              setModalState(() {
                                mainCategory = addedMain;
                                subCats =
                                    OnDemandTaxonomy.subCategoriesFor(addedMain);
                                subCategory = subCats.first;
                              });
                            }
                          } else if (picked != null && ctx.mounted) {
                            setModalState(() {
                              mainCategory = picked;
                              subCats =
                                  OnDemandTaxonomy.subCategoriesFor(picked);
                              subCategory = subCats.first;
                            });
                          }
                        },
                      ),
                      const SizedBox(height: 10),

                      // اختيار القسم الفرعي مع زر إضافة قسم فرعي جديد
                      OnDemandUI.buildModalSelectorField(
                        label: isArabic ? 'القسم الفرعي' : 'Sub-Category',
                        valueText: subCategory,
                        icon: Icons.account_tree_outlined,
                        isLight: true,
                        onTap: () async {
                          _hideKeyboardWithNode(ctx, unfocusNode);
                          const addSubSentinel = '__add_sub_category__';
                          final currentSubs =
                          OnDemandTaxonomy.subCategoriesFor(mainCategory);
                          final picked =
                          await OnDemandUI.showOptionPickerModal<String>(
                            context: ctx,
                            isLight: true,
                            title: isArabic ? 'القسم الفرعي' : 'Sub-Category',
                            selectedValue: subCategory,
                            topAction: Builder(
                              builder: (btnCtx) =>
                                  _buildAddCategoryActionButton(
                                    label: isArabic
                                        ? '+ إضافة قسم فرعي جديد'
                                        : '+ Add Sub-Category',
                                    onTap: () =>
                                        Navigator.of(btnCtx).pop(addSubSentinel),
                                  ),
                            ),
                            options: currentSubs
                                .map(
                                  (s) => OnDemandPickerOption(
                                value: s,
                                label: s,
                                icon: Icons.subdirectory_arrow_right_rounded,
                              ),
                            )
                                .toList(),
                          );

                          if (ctx.mounted) {
                            _hideKeyboardWithNode(ctx, unfocusNode);
                          }

                          if (picked == addSubSentinel && ctx.mounted) {
                            final addedSub = await _openAddCustomCategoryModal(
                              parentCtx: ctx,
                              cubit: cubit,
                              isArabic: isArabic,
                              fixedMainCategory: mainCategory,
                            );
                            if (ctx.mounted) {
                              _hideKeyboardWithNode(ctx, unfocusNode);
                            }
                            if (addedSub != null &&
                                addedSub.isNotEmpty &&
                                ctx.mounted) {
                              setModalState(() {
                                subCats = OnDemandTaxonomy.subCategoriesFor(
                                  mainCategory,
                                );
                                subCategory = addedSub;
                              });
                            }
                          } else if (picked != null && ctx.mounted) {
                            setModalState(() => subCategory = picked);
                          }
                        },
                      ),
                      const SizedBox(height: 10),

                      if (existing == null && suppliers.isNotEmpty) ...[
                        OnDemandUI.buildModalSelectorField(
                          label:
                          isArabic ? 'المورد الأساسي' : 'Primary Supplier',
                          valueText: selectedSupplierName.isNotEmpty
                              ? selectedSupplierName
                              : (isArabic ? 'اختر المورد' : 'Select Supplier'),
                          icon: Icons.storefront_rounded,
                          isLight: true,
                          onTap: () async {
                            _hideKeyboardWithNode(ctx, unfocusNode);
                            final picked =
                            await OnDemandUI.showOptionPickerModal<
                                OnDemandSupplierModel>(
                              context: ctx,
                              isLight: true,
                              title:
                              isArabic ? 'اختر المورد' : 'Select Supplier',
                              options: suppliers
                                  .map(
                                    (s) => OnDemandPickerOption(
                                  value: s,
                                  label: s.name,
                                  subtitle: s.pickupArea.isNotEmpty
                                      ? s.pickupArea
                                      : null,
                                  icon: Icons.storefront_rounded,
                                ),
                              )
                                  .toList(),
                            );
                            if (ctx.mounted) {
                              _hideKeyboardWithNode(ctx, unfocusNode);
                            }
                            if (picked != null && ctx.mounted) {
                              setModalState(() {
                                selectedSupplierId = picked.id;
                                selectedSupplierName = picked.name;
                                selectedSupplierReliability =
                                    picked.reliabilityScore;
                              });
                            }
                          },
                        ),
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            Expanded(
                              child: TextField(
                                controller: wholesaleCtrl,
                                keyboardType:
                                const TextInputType.numberWithOptions(
                                  decimal: true,
                                ),
                                inputFormatters: [_decimalFormatter],
                                textInputAction: TextInputAction.done,
                                onChanged: (_) => setModalState(() {}),
                                onSubmitted: (_) =>
                                    _hideKeyboardWithNode(ctx, unfocusNode),
                                style: const TextStyle(
                                  fontFamily: OnDemandUI.fontFamily,
                                  color: OnDemandUI.brandNavy,
                                  fontWeight: FontWeight.bold,
                                ),
                                decoration: OnDemandUI.fieldDecoration(
                                  isArabic ? 'سعر الجملة *' : 'Wholesale *',
                                  prefixIcon: Icons.price_change_rounded,
                                  isLight: true,
                                ),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: TextField(
                                controller: manualPriceCtrl,
                                keyboardType:
                                const TextInputType.numberWithOptions(
                                  decimal: true,
                                ),
                                inputFormatters: [_decimalFormatter],
                                textInputAction: TextInputAction.done,
                                onSubmitted: (_) =>
                                    _hideKeyboardWithNode(ctx, unfocusNode),
                                style: const TextStyle(
                                  fontFamily: OnDemandUI.fontFamily,
                                  color: OnDemandUI.brandNavy,
                                  fontWeight: FontWeight.bold,
                                ),
                                decoration: OnDemandUI.fieldDecoration(
                                  isArabic ? 'سعر بيع مخصص' : 'Custom Sell',
                                  prefixIcon: Icons.sell_rounded,
                                  isLight: true,
                                ),
                              ),
                            ),
                          ],
                        ),
                        if (testWholesale > 0) ...[
                          const SizedBox(height: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 7,
                            ),
                            decoration: BoxDecoration(
                              color: OnDemandUI.brandOrange
                                  .withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: OnDemandUI.brandOrange
                                    .withValues(alpha: 0.55),
                              ),
                            ),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                  isArabic
                                      ? 'البيع التلقائي: ${OnDemandUI.formatMoney(context, previewSellPrice)}'
                                      : 'Auto Sell: ${OnDemandUI.formatMoney(context, previewSellPrice)}',
                                  style: const TextStyle(
                                    fontFamily: OnDemandUI.fontFamily,
                                    color: OnDemandUI.brandNavy,
                                    fontSize: 12,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                Text(
                                  isArabic
                                      ? 'الربح: ${OnDemandUI.formatMoney(context, previewMargin)}'
                                      : 'Margin: ${OnDemandUI.formatMoney(context, previewMargin)}',
                                  style: TextStyle(
                                    fontFamily: OnDemandUI.fontFamily,
                                    color: Colors.green.shade800,
                                    fontSize: 12,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                        const SizedBox(height: 10),
                      ] else ...[
                        TextField(
                          controller: manualPriceCtrl,
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          inputFormatters: [_decimalFormatter],
                          textInputAction: TextInputAction.done,
                          onSubmitted: (_) =>
                              _hideKeyboardWithNode(ctx, unfocusNode),
                          style: const TextStyle(
                            fontFamily: OnDemandUI.fontFamily,
                            color: OnDemandUI.brandNavy,
                            fontWeight: FontWeight.bold,
                          ),
                          decoration: OnDemandUI.fieldDecoration(
                            isArabic
                                ? 'تثبيت سعر بيع يدوي (فارغ = تلقائي)'
                                : 'Manual Price Override (blank = auto)',
                            prefixIcon: Icons.sell_rounded,
                            isLight: true,
                          ),
                        ),
                        const SizedBox(height: 10),
                      ],

                      TextField(
                        controller: imageCtrl,
                        textDirection: TextDirection.ltr,
                        onSubmitted: (val) {
                          _hideKeyboardWithNode(ctx, unfocusNode);
                          final clean = val.trim();
                          if (clean.isNotEmpty &&
                              !productImages.contains(clean)) {
                            setModalState(() => productImages.insert(0, clean));
                          }
                        },
                        style: const TextStyle(
                          fontFamily: OnDemandUI.fontFamily,
                          color: OnDemandUI.brandNavy,
                          fontSize: 12,
                        ),
                        decoration: OnDemandUI.fieldDecoration(
                          isArabic
                              ? 'رابط الصورة الرئيسية (أو اختر من صور جوجل)'
                              : 'Main Image URL (or pick from Google)',
                          prefixIcon: Icons.image_outlined,
                          suffixIcon: IconButton(
                            tooltip: isArabic ? 'بحث صور جوجل' : 'Google',
                            onPressed: triggerGoogleImages,
                            icon: const Icon(
                              Icons.image_search_rounded,
                              color: OnDemandUI.brandOrange,
                              size: 20,
                            ),
                          ),
                          isLight: true,
                        ),
                      ),
                      const SizedBox(height: 10),

                      TextField(
                        controller: descCtrl,
                        maxLines: 3,
                        style: const TextStyle(
                          fontFamily: OnDemandUI.fontFamily,
                          color: OnDemandUI.brandNavy,
                          fontSize: 12.5,
                        ),
                        decoration: OnDemandUI.fieldDecoration(
                          isArabic
                              ? 'وصف المنتج (اكتبه أو ولّده بالـ AI)'
                              : 'Description',
                          prefixIcon: Icons.description_outlined,
                          isLight: true,
                        ),
                      ),
                      const SizedBox(height: 10),

                      if (existing == null) ...[
                        Container(
                          decoration: BoxDecoration(
                            color: OnDemandUI.lightCard,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: OnDemandUI.lightBorder),
                          ),
                          child: SwitchListTile(
                            dense: true,
                            title: Text(
                              isArabic
                                  ? 'بضاعة أمانة للشحن الفوري'
                                  : 'Consignment Stock (Instant)',
                              style: const TextStyle(
                                fontFamily: OnDemandUI.fontFamily,
                                color: OnDemandUI.brandNavy,
                                fontSize: 13,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            value: isConsignment,
                            activeThumbColor: OnDemandUI.brandOrange,
                            activeTrackColor:
                            OnDemandUI.brandOrange.withValues(alpha: 0.35),
                            onChanged: (v) {
                              _hideKeyboardWithNode(ctx, unfocusNode);
                              setModalState(() => isConsignment = v);
                            },
                          ),
                        ),
                        if (isConsignment) ...[
                          const SizedBox(height: 8),
                          TextField(
                            controller: consignmentQtyCtrl,
                            keyboardType: TextInputType.number,
                            inputFormatters: [
                              FilteringTextInputFormatter.digitsOnly,
                            ],
                            style: const TextStyle(
                              fontFamily: OnDemandUI.fontFamily,
                              color: OnDemandUI.brandNavy,
                              fontWeight: FontWeight.bold,
                            ),
                            decoration: OnDemandUI.fieldDecoration(
                              isArabic ? 'كمية الأمانة' : 'Consignment Qty',
                              isLight: true,
                            ),
                          ),
                        ],
                        const SizedBox(height: 10),
                      ],
                      Container(
                        decoration: BoxDecoration(
                          color: OnDemandUI.lightCard,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: OnDemandUI.lightBorder),
                        ),
                        child: SwitchListTile(
                          dense: true,
                          title: Text(
                            isArabic
                                ? 'تجميد المنتج مؤقتاً'
                                : 'Freeze Product Temporarily',
                            style: const TextStyle(
                              fontFamily: OnDemandUI.fontFamily,
                              color: OnDemandUI.brandNavy,
                              fontSize: 13,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          value: isFrozen,
                          activeThumbColor: OnDemandUI.brandOrange,
                          activeTrackColor:
                          OnDemandUI.brandOrange.withValues(alpha: 0.35),
                          onChanged: (v) {
                            _hideKeyboardWithNode(ctx, unfocusNode);
                            setModalState(() => isFrozen = v);
                          },
                        ),
                      ),
                      const SizedBox(height: 16),
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton(
                              onPressed: () {
                                _hideKeyboardWithNode(ctx, unfocusNode);
                                if (sheetCtx.mounted &&
                                    Navigator.canPop(sheetCtx)) {
                                  Navigator.of(sheetCtx).pop();
                                }
                              },
                              style: OutlinedButton.styleFrom(
                                backgroundColor: OnDemandUI.lightCard,
                                foregroundColor: OnDemandUI.brandNavy,
                                side: const BorderSide(
                                  color: OnDemandUI.lightBorder,
                                ),
                                padding:
                                const EdgeInsets.symmetric(vertical: 13),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12),
                                ),
                              ),
                              child: Text(
                                isArabic ? 'إلغاء' : 'Cancel',
                                style: const TextStyle(
                                  fontFamily: OnDemandUI.fontFamily,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            flex: 2,
                            child: ElevatedButton.icon(
                              onPressed: isAnalyzingPhoto
                                  ? null
                                  : () async {
                                _hideKeyboardWithNode(ctx, unfocusNode);
                                if (nameCtrl.text.trim().isEmpty) {
                                  await OnDemandUI.showStatusDialog(
                                    context: ctx,
                                    title: isArabic ? 'تنبيه' : 'Notice',
                                    message: isArabic
                                        ? 'أدخل اسم المنتج'
                                        : 'Enter product name',
                                    isError: true,
                                  );
                                  return;
                                }

                                final now = DateTime.now();
                                final manualImg = imageCtrl.text.trim();
                                final List<String> finalImages =
                                List<String>.from(productImages);
                                if (manualImg.isNotEmpty &&
                                    !finalImages.contains(manualImg)) {
                                  finalImages.insert(0, manualImg);
                                }
                                final String primaryImg =
                                finalImages.isNotEmpty
                                    ? finalImages.first
                                    : '';

                                final double? manualOverride =
                                manualPriceCtrl.text.trim().isEmpty
                                    ? null
                                    : odParseDouble(
                                  manualPriceCtrl.text,
                                );

                                List<SupplierOfferModel> offers =
                                    existing?.supplierOffers ?? const [];

                                if (existing == null &&
                                    selectedSupplierId.isNotEmpty) {
                                  final wPrice =
                                  odParseDouble(wholesaleCtrl.text);
                                  final cQty = isConsignment
                                      ? odParseInt(
                                    consignmentQtyCtrl.text,
                                    defaultValue: 1,
                                  )
                                      : 0;
                                  offers = [
                                    SupplierOfferModel(
                                      supplierId: selectedSupplierId,
                                      supplierName: selectedSupplierName,
                                      wholesalePrice: wPrice,
                                      supplierReliabilityScore:
                                      selectedSupplierReliability,
                                      isAvailable: true,
                                      isSupplierActive: true,
                                      lastSyncedAt: now,
                                      isConsignment:
                                      isConsignment && cQty > 0,
                                      consignmentQty:
                                      isConsignment ? cQty : 0,
                                      consignmentReceivedAt:
                                      isConsignment && cQty > 0
                                          ? now
                                          : null,
                                    ),
                                  ];
                                }

                                final model = OnDemandProductModel(
                                  id: existing?.id ?? '',
                                  name: nameCtrl.text.trim(),
                                  nameAr:
                                  existing?.nameAr.isNotEmpty == true
                                      ? existing!.nameAr
                                      : nameCtrl.text.trim(),
                                  nameEn:
                                  existing?.nameEn.isNotEmpty == true
                                      ? existing!.nameEn
                                      : nameCtrl.text.trim(),
                                  description: descCtrl.text.trim(),
                                  descriptionAr: descCtrl.text.trim(),
                                  descriptionEn:
                                  existing?.descriptionEn ?? '',
                                  brand: brandCtrl.text.trim(),
                                  modelNumber: modelCtrl.text.trim(),
                                  normalizedMatchKey: OnDemandProductModel
                                      .buildNormalizedKey(
                                    brandCtrl.text.trim(),
                                    modelCtrl.text.trim(),
                                  ),
                                  category: mainCategory,
                                  subCategory: subCategory,
                                  imageUrl: primaryImg,
                                  images: finalImages,
                                  variations:
                                  existing?.variations ?? const [],
                                  barcodes:
                                  existing?.barcodes ?? const [],
                                  supplierOffers: offers,
                                  manualPriceOverride: manualOverride,
                                  isFrozen: isFrozen,
                                  isActive: existing?.isActive ?? true,
                                  isArchived:
                                  existing?.isArchived ?? false,
                                  totalSoldUnits:
                                  existing?.totalSoldUnits ?? 0,
                                  totalReturnedUnits:
                                  existing?.totalReturnedUnits ?? 0,
                                  uniqueBuyerIds:
                                  existing?.uniqueBuyerIds ??
                                      const [],
                                  totalNetProfitGenerated:
                                  existing?.totalNetProfitGenerated ??
                                      0.0,
                                  lastSyncedAt: now,
                                  createdAt: existing?.createdAt ?? now,
                                  updatedAt: now,
                                );

                                final sup = findSelectedSupplier();
                                final ok = await cubit.saveProduct(
                                  model,
                                  supplierCustomPercent:
                                  sup?.customProfitPercent,
                                  supplierCustomFloorEgp:
                                  sup?.customMinProfitFloorEgp,
                                );
                                final errMsg = cubit.state.errorMessage;
                                final okMsg = cubit.state.successMessage;
                                _lastHandledNonce =
                                    cubit.state.feedbackNonce;
                                cubit.clearFeedback();

                                if (ok) {
                                  if (sheetCtx.mounted &&
                                      Navigator.canPop(sheetCtx)) {
                                    Navigator.of(sheetCtx).pop(
                                      okMsg ??
                                          (isArabic
                                              ? 'تم حفظ المنتج بنجاح'
                                              : 'Product saved'),
                                    );
                                  }
                                } else if (ctx.mounted) {
                                  await OnDemandUI.showStatusDialog(
                                    context: ctx,
                                    title: isArabic ? 'تنبيه' : 'Notice',
                                    message: errMsg ??
                                        (isArabic
                                            ? 'تعذر حفظ المنتج'
                                            : 'Failed to save product'),
                                    isError: true,
                                  );
                                }
                              },
                              style: ElevatedButton.styleFrom(
                                backgroundColor: OnDemandUI.brandOrange,
                                foregroundColor: OnDemandUI.brandNavy,
                                padding:
                                const EdgeInsets.symmetric(vertical: 13),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12),
                                ),
                              ),
                              icon: const Icon(Icons.save_rounded),
                              label: Text(
                                isArabic ? 'حفظ' : 'Save',
                                style: const TextStyle(
                                  fontFamily: OnDemandUI.fontFamily,
                                  fontSize: 14.5,
                                  fontWeight: FontWeight.bold,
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
      );
    } finally {
      _suppressListenerFeedback = false;
      FocusManager.instance.primaryFocus?.unfocus();
      _disposeResourcesSafely(allControllers, [unfocusNode]);
    }

    if (savedMessage != null && savedMessage.isNotEmpty && mounted) {
      await OnDemandUI.showStatusDialog(
        context: context,
        title: isArabic ? 'تم بنجاح' : 'Success',
        message: savedMessage,
      );
    }
  }

  /// نافذة إضافة/تعديل عرض مورد داخل نفس المنتج (Multi-Supplier)
  Future<void> _openAddOfferModal(OnDemandProductModel product) async {
    FocusManager.instance.primaryFocus?.unfocus();
    final bool isArabic = context.isArabicRead;
    final cubit = context.read<OnDemandCubit>();
    final suppliers = cubit.state.suppliers
        .where((s) => s.isActive && !s.isArchived)
        .toList();

    if (suppliers.isEmpty) return;

    final unfocusNode = FocusNode();
    String supplierId = suppliers.first.id;
    String supplierName = suppliers.first.name;
    double reliability = suppliers.first.reliabilityScore;
    final priceCtrl = TextEditingController();
    bool isConsignment = false;
    final qtyCtrl = TextEditingController(text: '1');

    _suppressListenerFeedback = true;
    String? savedMessage;

    try {
      savedMessage = await OnDemandUI.showDarkModal<String>(
        context: context,
        isLight: true,
        title: isArabic ? 'إضافة / تحديث مورد' : 'Add / Update Offer',
        maxHeightFactor: 0.75,
        builder: (sheetCtx) {
          return StatefulBuilder(
            builder: (ctx, setModalState) {
              return Focus(
                focusNode: unfocusNode,
                child: GestureDetector(
                  behavior: HitTestBehavior.translucent,
                  onTap: () => _hideKeyboardWithNode(ctx, unfocusNode),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        product.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontFamily: OnDemandUI.fontFamily,
                          color: OnDemandUI.brandNavy,
                          fontSize: 13,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 10),
                      OnDemandUI.buildModalSelectorField(
                        label: isArabic ? 'اختر المورد' : 'Select Supplier',
                        valueText: supplierName,
                        icon: Icons.storefront_rounded,
                        isLight: true,
                        onTap: () async {
                          _hideKeyboardWithNode(ctx, unfocusNode);
                          final picked =
                          await OnDemandUI.showOptionPickerModal<
                              OnDemandSupplierModel>(
                            context: ctx,
                            isLight: true,
                            title: isArabic ? 'اختر المورد' : 'Select Supplier',
                            options: suppliers
                                .map(
                                  (s) => OnDemandPickerOption(
                                value: s,
                                label: s.name,
                                subtitle: isArabic
                                    ? 'التزام ${context.fmtNum(_cleanNum(s.reliabilityScore))}%'
                                    : 'Reliability ${s.reliabilityScore}%',
                                icon: Icons.storefront_rounded,
                              ),
                            )
                                .toList(),
                          );
                          if (ctx.mounted) {
                            _hideKeyboardWithNode(ctx, unfocusNode);
                          }
                          if (picked != null && ctx.mounted) {
                            setModalState(() {
                              supplierId = picked.id;
                              supplierName = picked.name;
                              reliability = picked.reliabilityScore;
                            });
                          }
                        },
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: priceCtrl,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        inputFormatters: [_decimalFormatter],
                        style: const TextStyle(
                          fontFamily: OnDemandUI.fontFamily,
                          color: OnDemandUI.brandNavy,
                          fontSize: 15,
                          fontWeight: FontWeight.bold,
                        ),
                        decoration: OnDemandUI.fieldDecoration(
                          isArabic ? 'سعر الجملة (ج) *' : 'Wholesale *',
                          prefixIcon: Icons.price_change_rounded,
                          isLight: true,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Container(
                        decoration: BoxDecoration(
                          color: OnDemandUI.lightCard,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: OnDemandUI.lightBorder),
                        ),
                        child: SwitchListTile(
                          dense: true,
                          title: Text(
                            isArabic
                                ? 'بضاعة أمانة فورية'
                                : 'Instant Consignment',
                            style: const TextStyle(
                              fontFamily: OnDemandUI.fontFamily,
                              color: OnDemandUI.brandNavy,
                              fontSize: 13,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          value: isConsignment,
                          activeThumbColor: OnDemandUI.brandOrange,
                          activeTrackColor:
                          OnDemandUI.brandOrange.withValues(alpha: 0.35),
                          onChanged: (v) {
                            _hideKeyboardWithNode(ctx, unfocusNode);
                            setModalState(() => isConsignment = v);
                          },
                        ),
                      ),
                      if (isConsignment) ...[
                        const SizedBox(height: 10),
                        TextField(
                          controller: qtyCtrl,
                          keyboardType: TextInputType.number,
                          inputFormatters: [
                            FilteringTextInputFormatter.digitsOnly,
                          ],
                          style: const TextStyle(
                            fontFamily: OnDemandUI.fontFamily,
                            color: OnDemandUI.brandNavy,
                            fontWeight: FontWeight.bold,
                          ),
                          decoration: OnDemandUI.fieldDecoration(
                            isArabic ? 'كمية الأمانة' : 'Consignment Qty',
                            isLight: true,
                          ),
                        ),
                      ],
                      const SizedBox(height: 16),
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton(
                              onPressed: () {
                                _hideKeyboardWithNode(ctx, unfocusNode);
                                if (sheetCtx.mounted &&
                                    Navigator.canPop(sheetCtx)) {
                                  Navigator.of(sheetCtx).pop();
                                }
                              },
                              style: OutlinedButton.styleFrom(
                                backgroundColor: OnDemandUI.lightCard,
                                foregroundColor: OnDemandUI.brandNavy,
                                side: const BorderSide(
                                  color: OnDemandUI.lightBorder,
                                ),
                                padding:
                                const EdgeInsets.symmetric(vertical: 12),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12),
                                ),
                              ),
                              child: Text(
                                isArabic ? 'إلغاء' : 'Cancel',
                                style: const TextStyle(
                                  fontFamily: OnDemandUI.fontFamily,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            flex: 2,
                            child: ElevatedButton.icon(
                              onPressed: () async {
                                _hideKeyboardWithNode(ctx, unfocusNode);
                                final w = odParseDouble(priceCtrl.text);
                                if (w <= 0) {
                                  await OnDemandUI.showStatusDialog(
                                    context: ctx,
                                    title: isArabic ? 'تنبيه' : 'Notice',
                                    message: isArabic
                                        ? 'أدخل سعر جملة صحيح'
                                        : 'Enter valid wholesale price',
                                    isError: true,
                                  );
                                  return;
                                }
                                final now = DateTime.now();
                                final cQty = isConsignment
                                    ? odParseInt(qtyCtrl.text, defaultValue: 1)
                                    : 0;

                                final offer = SupplierOfferModel(
                                  supplierId: supplierId,
                                  supplierName: supplierName,
                                  wholesalePrice: w,
                                  supplierReliabilityScore: reliability,
                                  isAvailable: true,
                                  isSupplierActive: true,
                                  lastSyncedAt: now,
                                  isConsignment: isConsignment && cQty > 0,
                                  consignmentQty: isConsignment ? cQty : 0,
                                  consignmentReceivedAt:
                                  isConsignment && cQty > 0 ? now : null,
                                );

                                final ok = await cubit.mergeSupplierOffer(
                                  productId: product.id,
                                  offer: offer,
                                );
                                final errMsg = cubit.state.errorMessage;
                                final okMsg = cubit.state.successMessage;
                                _lastHandledNonce = cubit.state.feedbackNonce;
                                cubit.clearFeedback();

                                if (ok) {
                                  if (sheetCtx.mounted &&
                                      Navigator.canPop(sheetCtx)) {
                                    Navigator.of(sheetCtx).pop(
                                      okMsg ??
                                          (isArabic
                                              ? 'تم ربط المورد بنجاح'
                                              : 'Offer saved'),
                                    );
                                  }
                                } else if (ctx.mounted) {
                                  await OnDemandUI.showStatusDialog(
                                    context: ctx,
                                    title: isArabic ? 'تنبيه' : 'Notice',
                                    message: errMsg ??
                                        (isArabic
                                            ? 'تعذر حفظ العرض'
                                            : 'Failed to save offer'),
                                    isError: true,
                                  );
                                }
                              },
                              style: ElevatedButton.styleFrom(
                                backgroundColor: OnDemandUI.brandOrange,
                                foregroundColor: OnDemandUI.brandNavy,
                                padding:
                                const EdgeInsets.symmetric(vertical: 12),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12),
                                ),
                              ),
                              icon: const Icon(Icons.merge_rounded),
                              label: Text(
                                isArabic ? 'حفظ العرض' : 'Save Offer',
                                style: const TextStyle(
                                  fontFamily: OnDemandUI.fontFamily,
                                  fontWeight: FontWeight.bold,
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
      );
    } finally {
      _suppressListenerFeedback = false;
      FocusManager.instance.primaryFocus?.unfocus();
      _disposeResourcesSafely([priceCtrl, qtyCtrl], [unfocusNode]);
    }

    if (savedMessage != null && savedMessage.isNotEmpty && mounted) {
      await OnDemandUI.showStatusDialog(
        context: context,
        title: isArabic ? 'تم بنجاح' : 'Success',
        message: savedMessage,
      );
    }
  }

  /// نافذة إدارة الأمانة السريعة لمنتج قائم
  Future<void> _openConsignmentModal(OnDemandProductModel product) async {
    FocusManager.instance.primaryFocus?.unfocus();
    final bool isArabic = context.isArabicRead;
    final cubit = context.read<OnDemandCubit>();
    final firstOffer =
    product.supplierOffers.isNotEmpty ? product.supplierOffers.first : null;

    final unfocusNode = FocusNode();
    String supplierId = firstOffer?.supplierId ??
        (cubit.state.suppliers.isNotEmpty ? cubit.state.suppliers.first.id : '');
    String supplierName = firstOffer?.supplierName ??
        (cubit.state.suppliers.isNotEmpty
            ? cubit.state.suppliers.first.name
            : '');
    bool isConsignment = firstOffer?.isConsignment ?? true;
    final qtyCtrl = TextEditingController(
      text: firstOffer != null && firstOffer.consignmentQty > 0
          ? firstOffer.consignmentQty.toString()
          : '2',
    );

    _suppressListenerFeedback = true;
    String? savedMessage;

    try {
      savedMessage = await OnDemandUI.showDarkModal<String>(
        context: context,
        isLight: true,
        title: isArabic ? 'بضاعة أمانة' : 'Consignment Stock',
        maxHeightFactor: 0.72,
        builder: (sheetCtx) {
          return StatefulBuilder(
            builder: (ctx, setModalState) {
              return Focus(
                focusNode: unfocusNode,
                child: GestureDetector(
                  behavior: HitTestBehavior.translucent,
                  onTap: () => _hideKeyboardWithNode(ctx, unfocusNode),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        product.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontFamily: OnDemandUI.fontFamily,
                          color: OnDemandUI.brandNavy,
                          fontSize: 13,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 10),
                      if (product.supplierOffers.isNotEmpty) ...[
                        OnDemandUI.buildModalSelectorField(
                          label: isArabic
                              ? 'المورد صاحب الأمانة'
                              : 'Consignment Supplier',
                          valueText: supplierName,
                          icon: Icons.storefront_rounded,
                          isLight: true,
                          onTap: () async {
                            _hideKeyboardWithNode(ctx, unfocusNode);
                            final picked =
                            await OnDemandUI.showOptionPickerModal<
                                SupplierOfferModel>(
                              context: ctx,
                              isLight: true,
                              title:
                              isArabic ? 'اختر المورد' : 'Select Supplier',
                              options: product.supplierOffers
                                  .map(
                                    (o) => OnDemandPickerOption(
                                  value: o,
                                  label: o.supplierName,
                                  subtitle: isArabic
                                      ? 'الجملة: ${OnDemandUI.formatMoney(context, o.wholesalePrice)}'
                                      : 'Cost: ${o.wholesalePrice}',
                                  icon: Icons.storefront_rounded,
                                ),
                              )
                                  .toList(),
                            );
                            if (ctx.mounted) {
                              _hideKeyboardWithNode(ctx, unfocusNode);
                            }
                            if (picked != null && ctx.mounted) {
                              setModalState(() {
                                supplierId = picked.supplierId;
                                supplierName = picked.supplierName;
                              });
                            }
                          },
                        ),
                        const SizedBox(height: 10),
                      ],
                      Container(
                        decoration: BoxDecoration(
                          color: OnDemandUI.lightCard,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: OnDemandUI.lightBorder),
                        ),
                        child: SwitchListTile(
                          dense: true,
                          title: Text(
                            isArabic
                                ? 'تفعيل الأمانة (شحن فوري)'
                                : 'Enable Consignment',
                            style: const TextStyle(
                              fontFamily: OnDemandUI.fontFamily,
                              color: OnDemandUI.brandNavy,
                              fontSize: 13,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          value: isConsignment,
                          activeThumbColor: OnDemandUI.brandOrange,
                          activeTrackColor:
                          OnDemandUI.brandOrange.withValues(alpha: 0.35),
                          onChanged: (v) {
                            _hideKeyboardWithNode(ctx, unfocusNode);
                            setModalState(() => isConsignment = v);
                          },
                        ),
                      ),
                      if (isConsignment) ...[
                        const SizedBox(height: 10),
                        TextField(
                          controller: qtyCtrl,
                          keyboardType: TextInputType.number,
                          inputFormatters: [
                            FilteringTextInputFormatter.digitsOnly,
                          ],
                          style: const TextStyle(
                            fontFamily: OnDemandUI.fontFamily,
                            color: OnDemandUI.brandNavy,
                            fontSize: 15,
                            fontWeight: FontWeight.bold,
                          ),
                          decoration: OnDemandUI.fieldDecoration(
                            isArabic ? 'كمية الأمانة' : 'Consignment Qty',
                            prefixIcon: Icons.inventory_rounded,
                            isLight: true,
                          ),
                        ),
                      ],
                      const SizedBox(height: 16),
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton(
                              onPressed: () {
                                _hideKeyboardWithNode(ctx, unfocusNode);
                                if (sheetCtx.mounted &&
                                    Navigator.canPop(sheetCtx)) {
                                  Navigator.of(sheetCtx).pop();
                                }
                              },
                              style: OutlinedButton.styleFrom(
                                backgroundColor: OnDemandUI.lightCard,
                                foregroundColor: OnDemandUI.brandNavy,
                                side: const BorderSide(
                                  color: OnDemandUI.lightBorder,
                                ),
                                padding:
                                const EdgeInsets.symmetric(vertical: 12),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12),
                                ),
                              ),
                              child: Text(
                                isArabic ? 'إلغاء' : 'Cancel',
                                style: const TextStyle(
                                  fontFamily: OnDemandUI.fontFamily,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            flex: 2,
                            child: ElevatedButton.icon(
                              onPressed: () async {
                                _hideKeyboardWithNode(ctx, unfocusNode);
                                if (supplierId.isEmpty) return;
                                final qty = isConsignment
                                    ? odParseInt(qtyCtrl.text, defaultValue: 1)
                                    : 0;
                                final ok = await cubit.updateConsignment(
                                  productId: product.id,
                                  supplierId: supplierId,
                                  isConsignment: isConsignment && qty > 0,
                                  consignmentQty: qty,
                                );
                                final errMsg = cubit.state.errorMessage;
                                final okMsg = cubit.state.successMessage;
                                _lastHandledNonce = cubit.state.feedbackNonce;
                                cubit.clearFeedback();

                                if (ok) {
                                  if (sheetCtx.mounted &&
                                      Navigator.canPop(sheetCtx)) {
                                    Navigator.of(sheetCtx).pop(
                                      okMsg ??
                                          (isArabic
                                              ? 'تم تحديث الأمانة بنجاح'
                                              : 'Consignment updated'),
                                    );
                                  }
                                } else if (ctx.mounted) {
                                  await OnDemandUI.showStatusDialog(
                                    context: ctx,
                                    title: isArabic ? 'تنبيه' : 'Notice',
                                    message: errMsg ??
                                        (isArabic
                                            ? 'تعذر تحديث الأمانة'
                                            : 'Failed to update consignment'),
                                    isError: true,
                                  );
                                }
                              },
                              style: ElevatedButton.styleFrom(
                                backgroundColor: OnDemandUI.brandOrange,
                                foregroundColor: OnDemandUI.brandNavy,
                                padding:
                                const EdgeInsets.symmetric(vertical: 12),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12),
                                ),
                              ),
                              icon: const Icon(Icons.check_circle_rounded),
                              label: Text(
                                isArabic ? 'حفظ الأمانة' : 'Save Consignment',
                                style: const TextStyle(
                                  fontFamily: OnDemandUI.fontFamily,
                                  fontWeight: FontWeight.bold,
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
      );
    } finally {
      _suppressListenerFeedback = false;
      FocusManager.instance.primaryFocus?.unfocus();
      _disposeResourcesSafely([qtyCtrl], [unfocusNode]);
    }

    if (savedMessage != null && savedMessage.isNotEmpty && mounted) {
      await OnDemandUI.showStatusDialog(
        context: context,
        title: isArabic ? 'تم بنجاح' : 'Success',
        message: savedMessage,
      );
    }
  }

  /// شريط فحص صلاحية الأسعار (TTL) بشكل واضح ومفهوم للمستخدم
  Widget _buildTtlFreshnessBanner({
    required BuildContext context,
    required OnDemandCubit cubit,
    required bool isBusy,
  }) {
    final bool isArabic = context.isArabicRead;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        color: OnDemandUI.lightBg,
        borderRadius: BorderRadius.circular(11),
        border: Border.all(
          color: OnDemandUI.brandOrange.withValues(alpha: 0.45),
        ),
      ),
      child: Row(
        children: [
          const Icon(
            Icons.hourglass_bottom_rounded,
            size: 18,
            color: OnDemandUI.brandOrange,
          ),
          const SizedBox(width: 7),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  isArabic
                      ? 'فحص صلاحية الأسعار (TTL)'
                      : 'Price Freshness Check (TTL)',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontFamily: OnDemandUI.fontFamily,
                    color: OnDemandUI.brandNavy,
                    fontSize: 11.5,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                Text(
                  isArabic
                      ? 'يجمد الأصناف المنتهية صلاحية سعرها تلقائياً'
                      : 'Auto-freezes products with expired prices',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontFamily: OnDemandUI.fontFamily,
                    color: OnDemandUI.lightMutedText,
                    fontSize: 10,
                  ),
                ),
              ],
            ),
          ),
          InkWell(
            onTap: _showTtlExplanationDialog,
            borderRadius: BorderRadius.circular(20),
            child: const Padding(
              padding: EdgeInsets.all(4),
              child: Icon(
                Icons.help_outline_rounded,
                size: 18,
                color: OnDemandUI.lightMutedText,
              ),
            ),
          ),
          const SizedBox(width: 4),
          SizedBox(
            height: 30,
            child: ElevatedButton(
              onPressed: isBusy ? null : cubit.runTtlSweep,
              style: ElevatedButton.styleFrom(
                backgroundColor: OnDemandUI.brandNavy,
                foregroundColor: OnDemandUI.brandOrange,
                elevation: 0,
                padding: const EdgeInsets.symmetric(horizontal: 10),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
              ),
              child: Text(
                isArabic ? 'فحص الآن' : 'Scan Now',
                style: const TextStyle(
                  fontFamily: OnDemandUI.fontFamily,
                  fontSize: 11,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// شريط الإجراءات الجماعية السفلي عند تحديد منتج أو أكثر
  Widget _buildBulkActionBar({
    required BuildContext context,
    required OnDemandCubit cubit,
    required bool isBusy,
    required bool isArchivedTab,
  }) {
    final bool isArabic = context.isArabicRead;
    final ids = _selectedIds.toList();

    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
      decoration: const BoxDecoration(
        color: OnDemandUI.brandNavy,
        border: Border(
          top: BorderSide(color: OnDemandUI.brandOrange, width: 1.6),
        ),
      ),
      child: SafeArea(
        top: false,
        child: isArchivedTab
            ? Row(
          children: [
            Expanded(
              child: _bulkActionButton(
                icon: Icons.unarchive_rounded,
                label: isArabic ? 'استعادة المحدد' : 'Restore',
                bgColor: OnDemandUI.brandOrange,
                fgColor: OnDemandUI.brandNavy,
                onTap: isBusy
                    ? null
                    : () async {
                  await cubit.batchRestoreProducts(ids);
                  if (mounted) _exitSelectionMode();
                },
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _bulkActionButton(
                icon: Icons.delete_forever_rounded,
                label: isArabic ? 'حذف نهائي' : 'Delete',
                bgColor: OnDemandUI.dangerRed,
                fgColor: Colors.white,
                onTap: isBusy
                    ? null
                    : () async {
                  final ok = await _confirmPermanentDelete(
                    count: ids.length,
                  );
                  if (!ok) return;
                  await cubit.batchDeleteProducts(ids);
                  if (mounted) _exitSelectionMode();
                },
              ),
            ),
          ],
        )
            : Row(
          children: [
            Expanded(
              child: _bulkActionButton(
                icon: Icons.pause_rounded,
                label: isArabic ? 'تجميد' : 'Freeze',
                bgColor: OnDemandUI.cardPetrol,
                fgColor: OnDemandUI.brandOrange,
                onTap: isBusy
                    ? null
                    : () async {
                  await cubit.batchToggleProductFreeze(ids, true);
                  if (mounted) _exitSelectionMode();
                },
              ),
            ),
            const SizedBox(width: 6),
            Expanded(
              child: _bulkActionButton(
                icon: Icons.play_arrow_rounded,
                label: isArabic ? 'تنشيط' : 'Activate',
                bgColor: OnDemandUI.successGreen,
                fgColor: OnDemandUI.navyBg,
                onTap: isBusy
                    ? null
                    : () async {
                  await cubit.batchToggleProductFreeze(ids, false);
                  if (mounted) _exitSelectionMode();
                },
              ),
            ),
            const SizedBox(width: 6),
            Expanded(
              child: _bulkActionButton(
                icon: Icons.archive_outlined,
                label: isArabic ? 'أرشفة' : 'Archive',
                bgColor: OnDemandUI.brandOrange,
                fgColor: OnDemandUI.brandNavy,
                onTap: isBusy
                    ? null
                    : () async {
                  await cubit.batchArchiveProducts(ids);
                  if (mounted) _exitSelectionMode();
                },
              ),
            ),
            const SizedBox(width: 6),
            Expanded(
              child: _bulkActionButton(
                icon: Icons.delete_forever_rounded,
                label: isArabic ? 'حذف' : 'Delete',
                bgColor: OnDemandUI.dangerRed,
                fgColor: Colors.white,
                onTap: isBusy
                    ? null
                    : () async {
                  final ok = await _confirmPermanentDelete(
                    count: ids.length,
                  );
                  if (!ok) return;
                  await cubit.batchDeleteProducts(ids);
                  if (mounted) _exitSelectionMode();
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _bulkActionButton({
    required IconData icon,
    required String label,
    required Color bgColor,
    required Color fgColor,
    required VoidCallback? onTap,
  }) {
    return SizedBox(
      height: 42,
      child: ElevatedButton(
        onPressed: onTap,
        style: ElevatedButton.styleFrom(
          backgroundColor: bgColor,
          foregroundColor: fgColor,
          elevation: 0,
          padding: const EdgeInsets.symmetric(horizontal: 6),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
          ),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 16),
            const SizedBox(width: 4),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                softWrap: false,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontFamily: OnDemandUI.fontFamily,
                  fontSize: 11.5,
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
    final bool isArabic = context.isArabic;

    return Directionality(
      textDirection: context.appDirection,
      child: BlocListener<OnDemandCubit, OnDemandState>(
        listenWhen: (prev, curr) =>
        curr.feedbackNonce != _lastHandledNonce &&
            curr.feedbackNonce != prev.feedbackNonce,
        listener: (context, state) async {
          _lastHandledNonce = state.feedbackNonce;
          if (_suppressListenerFeedback ||
              !mounted ||
              ModalRoute.of(context)?.isCurrent != true) {
            return;
          }

          final cubit = context.read<OnDemandCubit>();
          final bool useArabic = context.isArabicRead;
          final String? err = state.errorMessage;
          final String? okMsg = state.successMessage;

          if (err != null && err.isNotEmpty) {
            cubit.clearFeedback();
            await OnDemandUI.showStatusDialog(
              context: context,
              title: useArabic ? 'تنبيه' : 'Notice',
              message: err,
              isError: true,
            );
          } else if (okMsg != null && okMsg.isNotEmpty) {
            cubit.clearFeedback();
            await OnDemandUI.showStatusDialog(
              context: context,
              title: useArabic ? 'تم' : 'Done',
              message: okMsg,
            );
          }
        },
        child: StreamBuilder<List<OnDemandProductModel>>(
          stream: _archivedProductsStream,
          initialData: const [],
          builder: (context, archivedSnap) {
            final archivedProducts = archivedSnap.data ?? const [];

            return BlocBuilder<OnDemandCubit, OnDemandState>(
              builder: (context, state) {
                final cubit = context.read<OnDemandCubit>();

                List<OnDemandProductModel> list;
                if (_selectedTab == 'archived') {
                  list = List<OnDemandProductModel>.from(archivedProducts);
                } else if (_selectedTab == 'consignment') {
                  list = state.products
                      .where((p) => !p.isArchived && p.hasInstantConsignment)
                      .toList();
                } else if (_selectedTab == 'frozen') {
                  list = state.products
                      .where((p) => !p.isArchived && p.isFrozen)
                      .toList();
                } else if (_selectedTab == 'lab_80_20') {
                  list = state.graduationCandidateProducts;
                } else {
                  list = state.products.where((p) => !p.isArchived).toList();
                }

                if (_searchQuery.trim().isNotEmpty) {
                  final q = _searchQuery.trim().toLowerCase();
                  list = list.where((p) {
                    return p.name.toLowerCase().contains(q) ||
                        p.brand.toLowerCase().contains(q) ||
                        p.modelNumber.toLowerCase().contains(q) ||
                        p.category.toLowerCase().contains(q);
                  }).toList();
                }

                final visibleIds = list.map((p) => p.id).toSet();
                _selectedIds.removeWhere((id) => !visibleIds.contains(id));
                final bool allVisibleSelected = list.isNotEmpty &&
                    _selectedIds.length == visibleIds.length;

                return Scaffold(
                  backgroundColor: OnDemandUI.lightBg,
                  appBar: OnDemandUI.buildAppBar(
                    context,
                    title: context.tr(
                      'كتالوج التوريد والأمانة',
                      'On-Demand Catalog',
                    ),
                  ),
                  body: Column(
                    children: [
                      Container(
                        padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
                        decoration: const BoxDecoration(
                          color: OnDemandUI.lightCard,
                          border: Border(
                            bottom: BorderSide(color: OnDemandUI.lightBorder),
                          ),
                        ),
                        child: Column(
                          children: [
                            // مربع بحث مصغّر بحدود برتقالي + زر «تحديد» جنبه على الشمال
                            Row(
                              children: [
                                Expanded(
                                  child: SizedBox(
                                    height: 42,
                                    child: TextField(
                                      controller: _searchController,
                                      onChanged: (v) =>
                                          setState(() => _searchQuery = v),
                                      style: const TextStyle(
                                        fontFamily: OnDemandUI.fontFamily,
                                        color: OnDemandUI.brandNavy,
                                        fontSize: 12.5,
                                      ),
                                      decoration: InputDecoration(
                                        hintText: context.tr(
                                          'ابحث بالمنتج أو الماركة أو الموديل...',
                                          'Search product, brand, or model...',
                                        ),
                                        hintStyle: TextStyle(
                                          fontFamily: OnDemandUI.fontFamily,
                                          color: OnDemandUI.lightMutedText
                                              .withValues(alpha: 0.75),
                                          fontSize: 11.5,
                                        ),
                                        filled: true,
                                        fillColor: OnDemandUI.lightFieldBg,
                                        isDense: true,
                                        prefixIcon: const Icon(
                                          Icons.search_rounded,
                                          color: OnDemandUI.brandOrange,
                                          size: 19,
                                        ),
                                        suffixIcon: _searchQuery.isNotEmpty
                                            ? IconButton(
                                          onPressed: () {
                                            _searchController.clear();
                                            setState(
                                                  () => _searchQuery = '',
                                            );
                                          },
                                          icon: const Icon(
                                            Icons.clear_rounded,
                                            color:
                                            OnDemandUI.lightMutedText,
                                            size: 17,
                                          ),
                                        )
                                            : null,
                                        contentPadding:
                                        const EdgeInsets.symmetric(
                                          horizontal: 10,
                                          vertical: 9,
                                        ),
                                        border: OutlineInputBorder(
                                          borderRadius:
                                          BorderRadius.circular(11),
                                          borderSide: const BorderSide(
                                            color: OnDemandUI.brandOrange,
                                            width: 1.4,
                                          ),
                                        ),
                                        enabledBorder: OutlineInputBorder(
                                          borderRadius:
                                          BorderRadius.circular(11),
                                          borderSide: const BorderSide(
                                            color: OnDemandUI.brandOrange,
                                            width: 1.4,
                                          ),
                                        ),
                                        focusedBorder: OutlineInputBorder(
                                          borderRadius:
                                          BorderRadius.circular(11),
                                          borderSide: const BorderSide(
                                            color: OnDemandUI.brandOrange,
                                            width: 2.0,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                InkWell(
                                  onTap: list.isEmpty
                                      ? null
                                      : () {
                                    FocusManager.instance.primaryFocus
                                        ?.unfocus();
                                    setState(() {
                                      if (_isSelectionMode) {
                                        _isSelectionMode = false;
                                        _selectedIds.clear();
                                      } else {
                                        _isSelectionMode = true;
                                      }
                                    });
                                  },
                                  borderRadius: BorderRadius.circular(11),
                                  child: Container(
                                    height: 42,
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 12,
                                    ),
                                    decoration: BoxDecoration(
                                      color: _isSelectionMode
                                          ? OnDemandUI.brandOrange
                                          : OnDemandUI.brandNavy,
                                      borderRadius: BorderRadius.circular(11),
                                      border: Border.all(
                                        color: OnDemandUI.brandOrange,
                                        width: 1.4,
                                      ),
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(
                                          _isSelectionMode
                                              ? Icons.close_rounded
                                              : Icons.checklist_rounded,
                                          size: 17,
                                          color: _isSelectionMode
                                              ? OnDemandUI.brandNavy
                                              : OnDemandUI.brandOrange,
                                        ),
                                        const SizedBox(width: 5),
                                        Text(
                                          _isSelectionMode
                                              ? context.tr('إلغاء', 'Cancel')
                                              : context.tr('تحديد', 'Select'),
                                          style: TextStyle(
                                            fontFamily: OnDemandUI.fontFamily,
                                            fontSize: 12,
                                            fontWeight: FontWeight.bold,
                                            color: _isSelectionMode
                                                ? OnDemandUI.brandNavy
                                                : OnDemandUI.brandOrange,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 9),
                            SingleChildScrollView(
                              scrollDirection: Axis.horizontal,
                              child: Row(
                                children: [
                                  _tabChip(
                                    id: 'all',
                                    label: isArabic ? 'الكل' : 'All',
                                  ),
                                  const SizedBox(width: 8),
                                  _tabChip(
                                    id: 'consignment',
                                    label: isArabic
                                        ? 'أمانة فورية'
                                        : 'Consignment',
                                  ),
                                  const SizedBox(width: 8),
                                  _tabChip(
                                    id: 'frozen',
                                    label: isArabic
                                        ? 'مجمد (${context.fmtNum(state.frozenProductsCount)})'
                                        : 'Frozen (${state.frozenProductsCount})',
                                  ),
                                  const SizedBox(width: 8),
                                  _tabChip(
                                    id: 'lab_80_20',
                                    label: isArabic
                                        ? 'مختبر 80/20 (${context.fmtNum(state.graduationCandidateProducts.length)})'
                                        : 'Lab 80/20 (${state.graduationCandidateProducts.length})',
                                  ),
                                  const SizedBox(width: 8),
                                  _tabChip(
                                    id: 'archived',
                                    label: isArabic
                                        ? 'الأرشيف (${context.fmtNum(archivedProducts.length)})'
                                        : 'Archived (${archivedProducts.length})',
                                  ),
                                ],
                              ),
                            ),
                            if (_isSelectionMode) ...[
                              const SizedBox(height: 9),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 7,
                                ),
                                decoration: BoxDecoration(
                                  color: OnDemandUI.brandNavy,
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Row(
                                  children: [
                                    const Icon(
                                      Icons.check_box_rounded,
                                      color: OnDemandUI.brandOrange,
                                      size: 18,
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        isArabic
                                            ? 'محدد: ${context.fmtNum(_selectedIds.length)} من ${context.fmtNum(list.length)}'
                                            : 'Selected: ${_selectedIds.length} / ${list.length}',
                                        style: const TextStyle(
                                          fontFamily: OnDemandUI.fontFamily,
                                          color: Colors.white,
                                          fontSize: 12,
                                          fontWeight: FontWeight.bold,
                                        ),
                                      ),
                                    ),
                                    TextButton(
                                      onPressed: () {
                                        setState(() {
                                          if (allVisibleSelected) {
                                            _selectedIds.clear();
                                          } else {
                                            _selectedIds
                                              ..clear()
                                              ..addAll(visibleIds);
                                          }
                                        });
                                      },
                                      style: TextButton.styleFrom(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 10,
                                          vertical: 4,
                                        ),
                                        minimumSize: Size.zero,
                                        tapTargetSize:
                                        MaterialTapTargetSize.shrinkWrap,
                                      ),
                                      child: Text(
                                        allVisibleSelected
                                            ? (isArabic
                                            ? 'إلغاء الكل'
                                            : 'Unselect All')
                                            : (isArabic
                                            ? 'تحديد الكل'
                                            : 'Select All'),
                                        style: const TextStyle(
                                          fontFamily: OnDemandUI.fontFamily,
                                          color: OnDemandUI.brandOrange,
                                          fontSize: 12,
                                          fontWeight: FontWeight.bold,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ] else if (_selectedTab != 'archived') ...[
                              const SizedBox(height: 9),
                              _buildTtlFreshnessBanner(
                                context: context,
                                cubit: cubit,
                                isBusy: state.isBusy,
                              ),
                            ],
                          ],
                        ),
                      ),
                      Expanded(
                        child: list.isEmpty
                            ? Center(
                          child: Text(
                            _selectedTab == 'archived'
                                ? context.tr(
                              'لا توجد منتجات مؤرشفة حالياً',
                              'No archived products right now',
                            )
                                : context.tr(
                              'لا توجد منتجات في هذا التصنيف حالياً',
                              'No products found in this view',
                            ),
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              fontFamily: OnDemandUI.fontFamily,
                              color: OnDemandUI.lightMutedText,
                              fontSize: 13.5,
                            ),
                          ),
                        )
                            : ListView.builder(
                          padding: EdgeInsets.fromLTRB(
                            16,
                            12,
                            16,
                            _isSelectionMode ? 24 : 90,
                          ),
                          itemCount: list.length,
                          itemBuilder: (context, index) {
                            return _buildProductCard(
                              context,
                              list[index],
                              state,
                            );
                          },
                        ),
                      ),
                      if (_isSelectionMode && _selectedIds.isNotEmpty)
                        _buildBulkActionBar(
                          context: context,
                          cubit: cubit,
                          isBusy: state.isBusy,
                          isArchivedTab: _selectedTab == 'archived',
                        ),
                    ],
                  ),
                  floatingActionButton: _isSelectionMode
                      ? null
                      : FloatingActionButton.extended(
                    onPressed: () => _openProductFormModal(),
                    backgroundColor: OnDemandUI.brandOrange,
                    foregroundColor: OnDemandUI.brandNavy,
                    icon: const Icon(Icons.add_box_rounded),
                    label: Text(
                      context.tr('منتج جديد', 'New Product'),
                      style: const TextStyle(
                        fontFamily: OnDemandUI.fontFamily,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                );
              },
            );
          },
        ),
      ),
    );
  }

  Widget _tabChip({
    required String id,
    required String label,
  }) {
    final selected = _selectedTab == id;
    return InkWell(
      onTap: () {
        FocusManager.instance.primaryFocus?.unfocus();
        setState(() {
          _selectedTab = id;
          _isSelectionMode = false;
          _selectedIds.clear();
        });
      },
      borderRadius: BorderRadius.circular(10),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        decoration: BoxDecoration(
          color: selected ? OnDemandUI.brandNavy : OnDemandUI.lightBg,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: selected ? OnDemandUI.brandOrange : OnDemandUI.lightBorder,
            width: selected ? 1.5 : 1,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontFamily: OnDemandUI.fontFamily,
            color: selected ? OnDemandUI.brandOrange : OnDemandUI.brandNavy,
            fontSize: 11.5,
            fontWeight: FontWeight.bold,
          ),
        ),
      ),
    );
  }

  Widget _buildProductCard(
      BuildContext context,
      OnDemandProductModel product,
      OnDemandState state,
      ) {
    final bool isArabic = context.isArabicRead;
    final cubit = context.read<OnDemandCubit>();
    final status = product.availabilityStatus(state.config);
    final sellPrice = product.effectiveSellingPrice(state.config);
    final best = product.bestOffer(state.config);
    final isQualified8020 = product.meetsGraduationCriteria(state.config);
    final bool isArchivedCard = product.isArchived || _selectedTab == 'archived';
    final bool isSelected = _selectedIds.contains(product.id);

    return GestureDetector(
      onLongPress: () => _toggleItemSelection(product.id),
      onTap: _isSelectionMode ? () => _toggleItemSelection(product.id) : null,
      child: Container(
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: isSelected
              ? OnDemandUI.brandOrange.withValues(alpha: 0.08)
              : OnDemandUI.lightCard,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: isSelected
                ? OnDemandUI.brandOrange
                : (isArchivedCard
                ? OnDemandUI.lightMutedText.withValues(alpha: 0.45)
                : (isQualified8020
                ? OnDemandUI.brandOrange
                : OnDemandUI.lightBorder)),
            width: (isSelected || isQualified8020) ? 1.8 : 1.1,
          ),
          boxShadow: [
            BoxShadow(
              color: OnDemandUI.brandNavy.withValues(alpha: 0.05),
              blurRadius: 10,
              offset: const Offset(0, 3),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (_isSelectionMode) ...[
                  Padding(
                    padding: const EdgeInsets.only(top: 18, left: 6, right: 2),
                    child: Icon(
                      isSelected
                          ? Icons.check_box_rounded
                          : Icons.check_box_outline_blank_rounded,
                      color: isSelected
                          ? OnDemandUI.brandOrange
                          : OnDemandUI.lightMutedText,
                      size: 24,
                    ),
                  ),
                ],
                Container(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: OnDemandUI.lightBorder),
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(11),
                    child: product.imageUrl.isNotEmpty
                        ? Image.network(
                      product.imageUrl,
                      width: 68,
                      height: 68,
                      fit: BoxFit.cover,
                      errorBuilder: (c, e, s) => _thumbFallback(),
                    )
                        : _thumbFallback(),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        product.name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontFamily: OnDemandUI.fontFamily,
                          color: OnDemandUI.brandNavy,
                          fontSize: 14.5,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        [
                          product.category,
                          if (product.brand.isNotEmpty) product.brand,
                          if (product.modelNumber.isNotEmpty)
                            product.modelNumber,
                        ].join(' • '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontFamily: OnDemandUI.fontFamily,
                          color: OnDemandUI.lightMutedText,
                          fontSize: 11.5,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        children: [
                          _pill(
                            isArchivedCard
                                ? (isArabic ? 'مؤرشف' : 'Archived')
                                : status.label(isArabic),
                            filled: isArchivedCard || product.isFrozen,
                          ),
                          _pill(
                            isArabic
                                ? '${context.fmtNum(product.supplierOffers.length)} مورد'
                                : '${product.supplierOffers.length} suppliers',
                          ),
                          if (!isArchivedCard && isQualified8020)
                            _pill(
                              isArabic ? 'مرشح 80/20' : '80/20 Ready',
                              filled: true,
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: OnDemandUI.lightBg,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: OnDemandUI.lightBorder),
              ),
              child: Row(
                children: [
                  Text(
                    isArabic
                        ? 'البيع: ${OnDemandUI.formatMoney(context, sellPrice)}'
                        : 'Sell: ${OnDemandUI.formatMoney(context, sellPrice)}',
                    style: const TextStyle(
                      fontFamily: OnDemandUI.fontFamily,
                      color: OnDemandUI.brandNavy,
                      fontSize: 12.5,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      best != null
                          ? (isArabic
                          ? 'الأفضل: ${best.supplierName} (${OnDemandUI.formatMoney(context, best.wholesalePrice)})'
                          : 'Best: ${best.supplierName}')
                          : (isArabic ? 'لا يوجد مورد نشط' : 'No active offer'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.end,
                      style: const TextStyle(
                        fontFamily: OnDemandUI.fontFamily,
                        color: OnDemandUI.lightMutedText,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            if (product.totalSoldUnits > 0) ...[
              const SizedBox(height: 6),
              Text(
                isArabic
                    ? 'مباع: ${context.fmtNum(product.totalSoldUnits)} • عملاء: ${context.fmtNum(product.uniqueBuyerIds.length)} • مرتجع: ${context.fmtNum(_cleanNum(product.returnRatePercent))}% • ربح: ${OnDemandUI.formatMoney(context, product.totalNetProfitGenerated)}'
                    : 'Sold: ${product.totalSoldUnits} • Buyers: ${product.uniqueBuyerIds.length} • Profit: ${OnDemandUI.formatMoney(context, product.totalNetProfitGenerated)}',
                style: const TextStyle(
                  fontFamily: OnDemandUI.fontFamily,
                  color: OnDemandUI.lightMutedText,
                  fontSize: 11,
                ),
              ),
            ],
            if (!_isSelectionMode) ...[
              const SizedBox(height: 10),
              if (isArchivedCard)
                Row(
                  children: [
                    Expanded(
                      child: SizedBox(
                        height: 38,
                        child: ElevatedButton.icon(
                          onPressed: state.isBusy
                              ? null
                              : () => cubit.restoreProduct(product.id),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: OnDemandUI.brandOrange,
                            foregroundColor: OnDemandUI.brandNavy,
                            elevation: 0,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                          ),
                          icon: const Icon(Icons.unarchive_rounded, size: 17),
                          label: Text(
                            isArabic ? 'استعادة وتنشيط' : 'Restore',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontFamily: OnDemandUI.fontFamily,
                              fontSize: 12.5,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    _compactIconAction(
                      icon: Icons.edit_rounded,
                      onTap: () => _openProductFormModal(existing: product),
                    ),
                    const SizedBox(width: 6),
                    _compactIconAction(
                      icon: Icons.delete_forever_rounded,
                      iconColor: OnDemandUI.dangerRed,
                      borderColor:
                      OnDemandUI.dangerRed.withValues(alpha: 0.45),
                      onTap: state.isBusy
                          ? null
                          : () async {
                        final ok = await _confirmPermanentDelete(
                          count: 1,
                          singleName: product.name,
                        );
                        if (ok) {
                          await cubit.deleteProduct(product.id);
                        }
                      },
                    ),
                  ],
                )
              else
                Column(
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: SizedBox(
                            height: 36,
                            child: OutlinedButton.icon(
                              onPressed: () => _openAddOfferModal(product),
                              style: OutlinedButton.styleFrom(
                                backgroundColor: OnDemandUI.lightCard,
                                foregroundColor: OnDemandUI.brandNavy,
                                side: const BorderSide(
                                  color: OnDemandUI.brandOrange,
                                ),
                                padding:
                                const EdgeInsets.symmetric(horizontal: 8),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(10),
                                ),
                              ),
                              icon: const Icon(
                                Icons.add_link_rounded,
                                size: 16,
                                color: OnDemandUI.brandOrange,
                              ),
                              label: Text(
                                isArabic ? 'مورد / سعر' : 'Offer',
                                maxLines: 1,
                                softWrap: false,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontFamily: OnDemandUI.fontFamily,
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: SizedBox(
                            height: 36,
                            child: ElevatedButton.icon(
                              onPressed: () => _openConsignmentModal(product),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: OnDemandUI.brandNavy,
                                foregroundColor: OnDemandUI.brandOrange,
                                elevation: 0,
                                padding:
                                const EdgeInsets.symmetric(horizontal: 8),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(10),
                                ),
                              ),
                              icon:
                              const Icon(Icons.inventory_rounded, size: 15),
                              label: Text(
                                isArabic ? 'الأمانة' : 'Consign',
                                maxLines: 1,
                                softWrap: false,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontFamily: OnDemandUI.fontFamily,
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        Expanded(
                          child: _smallLabeledAction(
                            icon: product.isFrozen
                                ? Icons.play_arrow_rounded
                                : Icons.pause_rounded,
                            label: product.isFrozen
                                ? (isArabic ? 'تنشيط' : 'Active')
                                : (isArabic ? 'تجميد' : 'Freeze'),
                            onTap: state.isBusy
                                ? null
                                : () => cubit.toggleProductFreeze(
                              product.id,
                              !product.isFrozen,
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: _smallLabeledAction(
                            icon: Icons.edit_rounded,
                            label: isArabic ? 'تعديل' : 'Edit',
                            onTap: () =>
                                _openProductFormModal(existing: product),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: _smallLabeledAction(
                            icon: Icons.archive_outlined,
                            label: isArabic ? 'أرشفة' : 'Archive',
                            onTap: state.isBusy
                                ? null
                                : () => cubit.archiveProduct(product.id),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: _smallLabeledAction(
                            icon: Icons.delete_forever_rounded,
                            label: isArabic ? 'حذف' : 'Delete',
                            color: OnDemandUI.dangerRed,
                            onTap: state.isBusy
                                ? null
                                : () async {
                              final ok = await _confirmPermanentDelete(
                                count: 1,
                                singleName: product.name,
                              );
                              if (ok) {
                                await cubit.deleteProduct(product.id);
                              }
                            },
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _smallLabeledAction({
    required IconData icon,
    required String label,
    required VoidCallback? onTap,
    Color color = OnDemandUI.brandNavy,
  }) {
    final bool disabled = onTap == null;
    final Color effectiveColor =
    disabled ? OnDemandUI.lightMutedText.withValues(alpha: 0.4) : color;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(9),
      child: Container(
        height: 34,
        padding: const EdgeInsets.symmetric(horizontal: 4),
        decoration: BoxDecoration(
          color: OnDemandUI.lightBg,
          borderRadius: BorderRadius.circular(9),
          border: Border.all(
            color: color == OnDemandUI.dangerRed
                ? OnDemandUI.dangerRed.withValues(alpha: 0.4)
                : OnDemandUI.lightBorder,
          ),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 15, color: effectiveColor),
            const SizedBox(width: 3),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                softWrap: false,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontFamily: OnDemandUI.fontFamily,
                  color: effectiveColor,
                  fontSize: 10.5,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _compactIconAction({
    required IconData icon,
    required VoidCallback? onTap,
    Color iconColor = OnDemandUI.brandNavy,
    Color borderColor = OnDemandUI.lightBorder,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(9),
      child: Container(
        width: 38,
        height: 38,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: OnDemandUI.lightBg,
          borderRadius: BorderRadius.circular(9),
          border: Border.all(color: borderColor),
        ),
        child: Icon(
          icon,
          color: onTap == null
              ? OnDemandUI.lightMutedText.withValues(alpha: 0.4)
              : iconColor,
          size: 19,
        ),
      ),
    );
  }

  Widget _thumbFallback() {
    return Container(
      width: 68,
      height: 68,
      color: OnDemandUI.lightBg,
      child: const Icon(
        Icons.devices_other_rounded,
        color: OnDemandUI.brandOrange,
        size: 26,
      ),
    );
  }

  Widget _pill(String text, {bool filled = false}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: filled
            ? OnDemandUI.brandNavy
            : OnDemandUI.brandOrange.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(
          color: filled
              ? OnDemandUI.brandNavy
              : OnDemandUI.brandOrange.withValues(alpha: 0.65),
        ),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontFamily: OnDemandUI.fontFamily,
          color: filled ? OnDemandUI.brandOrange : OnDemandUI.brandNavy,
          fontSize: 10.5,
          fontWeight: FontWeight.bold,
        ),
      ),
    );
  }
}