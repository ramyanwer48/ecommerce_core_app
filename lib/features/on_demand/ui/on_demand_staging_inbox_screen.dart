import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:image_picker/image_picker.dart';
import 'package:ecommerce_core_app/core/localization/locale_cubit.dart';
import 'package:ecommerce_core_app/features/on_demand/core/on_demand_ui.dart';
import 'package:ecommerce_core_app/features/on_demand/data/models/on_demand_staging_model.dart';
import 'package:ecommerce_core_app/features/on_demand/data/models/on_demand_supplier_model.dart';
import 'package:ecommerce_core_app/features/on_demand/logic/on_demand_cubit.dart';
import 'package:ecommerce_core_app/features/on_demand/logic/on_demand_state.dart';
import 'package:ecommerce_core_app/features/on_demand/services/on_demand_ai_pipeline_service.dart';

class OnDemandStagingInboxScreen extends StatefulWidget {
  const OnDemandStagingInboxScreen({super.key});

  @override
  State<OnDemandStagingInboxScreen> createState() =>
      _OnDemandStagingInboxScreenState();
}

class _OnDemandStagingInboxScreenState
    extends State<OnDemandStagingInboxScreen> {
  final ImagePicker _picker = ImagePicker();
  final TextEditingController _searchController = TextEditingController();

  String _searchQuery = '';
  String _selectedFilter = 'all'; // all | quarantine | duplicates | low_trust
  int _lastHandledNonce = -1;

  static final TextInputFormatter _decimalFormatter =
  FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d{0,2}'));

  @override
  void initState() {
    super.initState();
    _lastHandledNonce = context.read<OnDemandCubit>().state.feedbackNonce;
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  String _cleanNum(double value) {
    return odRoundMoney(value)
        .toStringAsFixed(2)
        .replaceAll(RegExp(r'\.00$'), '');
  }

  /// اختيار مورد ثم التقاط / رفع دفعة صور دفعة واحدة للتحليل بالـ AI
  Future<void> _startBatchUploadFlow() async {
    final bool isArabic = context.isArabicRead;
    final cubit = context.read<OnDemandCubit>();
    final suppliers = cubit.state.suppliers
        .where((s) => s.isActive && !s.isArchived)
        .toList();

    if (suppliers.isEmpty) {
      await OnDemandUI.showStatusDialog(
        context: context,
        title: isArabic ? 'تنبيه' : 'Notice',
        message: isArabic
            ? 'برجاء إضافة مورد نشط أولاً من شاشة الموردين قبل رفع الكتالوج'
            : 'Please add an active supplier first before uploading catalog images',
        isError: true,
      );
      return;
    }

    OnDemandSupplierModel? chosenSupplier =
    suppliers.length == 1 ? suppliers.first : null;

    if (chosenSupplier == null) {
      chosenSupplier =
      await OnDemandUI.showOptionPickerModal<OnDemandSupplierModel>(
        context: context,
        title: isArabic
            ? 'اختر المورد صاحب هذا الكتالوج'
            : 'Select Catalog Supplier',
        options: suppliers
            .map(
              (s) => OnDemandPickerOption(
            value: s,
            label: s.name,
            subtitle: s.pickupArea.isNotEmpty ? s.pickupArea : null,
            icon: Icons.storefront_rounded,
          ),
        )
            .toList(),
      );
    }

    if (chosenSupplier == null || !mounted) return;

    final sourceChoice = await OnDemandUI.showOptionPickerModal<String>(
      context: context,
      title: isArabic ? 'طريقة إدخال الصور' : 'Select Image Source',
      options: [
        OnDemandPickerOption(
          value: 'gallery_multi',
          label: isArabic
              ? 'اختيار عدة صور دفعة واحدة من المعرض'
              : 'Pick Multiple Images from Gallery',
          icon: Icons.photo_library_rounded,
        ),
        OnDemandPickerOption(
          value: 'camera',
          label: isArabic
              ? 'تصوير منتج مباشرة بالكاميرا'
              : 'Capture Photo with Camera',
          icon: Icons.camera_alt_rounded,
        ),
      ],
    );

    if (sourceChoice == null || !mounted) return;

    final List<File> files = [];
    if (sourceChoice == 'gallery_multi') {
      final pickedList = await _picker.pickMultiImage(imageQuality: 85);
      for (final x in pickedList) {
        files.add(File(x.path));
      }
    } else {
      final shot = await _picker.pickImage(
        source: ImageSource.camera,
        imageQuality: 85,
      );
      if (shot != null) files.add(File(shot.path));
    }

    if (files.isEmpty || !mounted) return;

    final captionCtrl = TextEditingController();
    final proceed = await OnDemandUI.showDarkModal<bool>(
      context: context,
      title: isArabic
          ? 'تأكيد رفع ${context.fmtNum(files.length)} صورة للـ AI'
          : 'Confirm AI Batch (${files.length} images)',
      maxHeightFactor: 0.48,
      builder: (sheetCtx) {
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              isArabic
                  ? 'المورد: ${chosenSupplier!.name} — سيتم استخراج الأسماء والموديلات والأسعار تلقائياً.'
                  : 'Supplier: ${chosenSupplier!.name} — Names, models & prices will be extracted automatically.',
              style: const TextStyle(
                fontFamily: OnDemandUI.fontFamily,
                color: Colors.white70,
                fontSize: 12.5,
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: captionCtrl,
              style: const TextStyle(
                fontFamily: OnDemandUI.fontFamily,
                color: Colors.white,
              ),
              decoration: OnDemandUI.fieldDecoration(
                isArabic
                    ? 'تعليق أو ملاحظة مشتركة للدفعة (اختياري)'
                    : 'Optional batch caption',
                prefixIcon: Icons.text_fields_rounded,
              ),
            ),
            const SizedBox(height: 16),
            SizedBox(
              height: 46,
              child: ElevatedButton.icon(
                onPressed: () => Navigator.of(sheetCtx).pop(true),
                style: ElevatedButton.styleFrom(
                  backgroundColor: OnDemandUI.brandOrange,
                  foregroundColor: OnDemandUI.navyBg,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                icon: const Icon(Icons.auto_awesome_rounded),
                label: Text(
                  isArabic ? 'بدء التحليل الذكي' : 'Start AI Extraction',
                  style: const TextStyle(
                    fontFamily: OnDemandUI.fontFamily,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );

    final caption = captionCtrl.text.trim();
    captionCtrl.dispose();

    if (proceed == true && mounted) {
      await cubit.uploadCatalogBatch(
        imageFiles: files,
        supplier: chosenSupplier,
        rawCaption: caption,
      );
    }
  }

  /// نافذة تعديل ومراجعة العنصر (3 اقتراحات اسم + جلب صور جوجل + الوصف + التسعير + القسم)
  Future<void> _openItemEditorModal(OnDemandStagingItemModel item) async {
    final bool isArabic = context.isArabicRead;
    final cubit = context.read<OnDemandCubit>();
    final config = cubit.state.config;

    final nameCtrl = TextEditingController(text: item.selectedName);
    final brandCtrl = TextEditingController(text: item.brand);
    final modelCtrl = TextEditingController(text: item.modelNumber);
    final wholesaleCtrl = TextEditingController(
      text: item.extractedWholesalePrice > 0
          ? _cleanNum(item.extractedWholesalePrice)
          : '',
    );
    final sellingCtrl = TextEditingController(
      text: item.calculatedSellingPrice > 0
          ? _cleanNum(item.calculatedSellingPrice)
          : '',
    );
    final descCtrl = TextEditingController(text: item.aiGeneratedDescription);

    String mainCategory =
    OnDemandTaxonomy.categories.containsKey(item.suggestedCategory)
        ? item.suggestedCategory
        : 'Uncategorized';
    List<String> subCats = OnDemandTaxonomy.subCategoriesFor(mainCategory);
    String subCategory = subCats.contains(item.suggestedSubCategory)
        ? item.suggestedSubCategory
        : subCats.first;

    List<String> images = List<String>.from(
      item.cleanImages.isNotEmpty
          ? item.cleanImages
          : (item.sourceImageUrl.isNotEmpty
          ? [item.sourceImageUrl]
          : const <String>[]),
    );

    void recalculateSellingFromWholesale(
        String val,
        void Function(void Function()) setModalState,
        ) {
      final w = odParseDouble(val);
      if (w > 0) {
        final sup = cubit.state.suppliers
            .where((s) => s.id == item.supplierId)
            .cast<OnDemandSupplierModel?>()
            .firstWhere((_) => true, orElse: () => null);
        final calc = config.calculateSellingPrice(
          w,
          supplierCustomPercent: sup?.customProfitPercent,
          supplierCustomFloorEgp: sup?.customMinProfitFloorEgp,
        );
        setModalState(() {
          sellingCtrl.text = _cleanNum(calc);
        });
      }
    }

    await OnDemandUI.showDarkModal<void>(
      context: context,
      title: isArabic ? 'مراجعة وتجهيز المنتج' : 'Review & Prepare Product',
      maxHeightFactor: 0.94,
      builder: (sheetCtx) {
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // معاينة الصور الحالية + زر جلب صور نظيفة من جوجل
                if (images.isNotEmpty) ...[
                  SizedBox(
                    height: 92,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      itemCount: images.length,
                      separatorBuilder: (_, _) => const SizedBox(width: 8),
                      itemBuilder: (_, idx) {
                        final url = images[idx];
                        return Stack(
                          children: [
                            ClipRRect(
                              borderRadius: BorderRadius.circular(12),
                              child: Image.network(
                                url,
                                width: 92,
                                height: 92,
                                fit: BoxFit.cover,
                                errorBuilder: (_, _, _) => Container(
                                  width: 92,
                                  height: 92,
                                  color: OnDemandUI.cardPetrol,
                                  child: const Icon(
                                    Icons.broken_image_rounded,
                                    color: Colors.white38,
                                  ),
                                ),
                              ),
                            ),
                            if (images.length > 1)
                              Positioned(
                                top: 4,
                                right: 4,
                                child: GestureDetector(
                                  onTap: () => setModalState(
                                        () => images.removeAt(idx),
                                  ),
                                  child: Container(
                                    padding: const EdgeInsets.all(3),
                                    decoration: const BoxDecoration(
                                      color: OnDemandUI.dangerRed,
                                      shape: BoxShape.circle,
                                    ),
                                    child: const Icon(
                                      Icons.close,
                                      size: 13,
                                      color: Colors.white,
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

                OutlinedButton.icon(
                  onPressed: () async {
                    final query = nameCtrl.text.trim().isNotEmpty
                        ? nameCtrl.text.trim()
                        : '${brandCtrl.text} ${modelCtrl.text}'.trim();
                    if (query.isEmpty) return;

                    final List<GoogleImageCandidate> candidates =
                    await cubit.searchGoogleImages(query);
                    if (candidates.isEmpty || !sheetCtx.mounted) return;

                    final pickedImg =
                    await OnDemandUI.showOptionPickerModal<String>(
                      context: sheetCtx,
                      title: isArabic
                          ? 'اختر صورة نظيفة من نتائج جوجل'
                          : 'Pick Clean Google Image',
                      options: candidates
                          .map(
                            (c) => OnDemandPickerOption(
                          value: c.link,
                          label: c.title.isNotEmpty ? c.title : query,
                          subtitle: c.link,
                          icon: Icons.image_search_rounded,
                        ),
                      )
                          .toList(),
                    );
                    if (pickedImg != null) {
                      setModalState(() {
                        if (!images.contains(pickedImg)) {
                          images.insert(0, pickedImg);
                        }
                      });
                    }
                  },
                  style: OutlinedButton.styleFrom(
                    foregroundColor: OnDemandUI.infoCyan,
                    side: const BorderSide(color: OnDemandUI.borderPetrol),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  icon: const Icon(Icons.image_search_rounded, size: 18),
                  label: Text(
                    isArabic
                        ? 'جلب صور نظيفة من جوجل (Serper)'
                        : 'Fetch Clean Images via Google',
                    style: const TextStyle(
                      fontFamily: OnDemandUI.fontFamily,
                      fontSize: 12.5,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                const SizedBox(height: 12),

                // الـ 3 اقتراحات الذكية لاسم المنتج من الذكاء الاصطناعي
                if (item.aiNameSuggestions.isNotEmpty) ...[
                  Text(
                    isArabic
                        ? 'اقتراحات الـ AI للاسم (اضغط لاختيار أي اقتراح):'
                        : 'AI Name Suggestions (tap to pick):',
                    style: const TextStyle(
                      fontFamily: OnDemandUI.fontFamily,
                      color: OnDemandUI.brandOrange,
                      fontSize: 11.5,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: item.aiNameSuggestions.map((sug) {
                      final active = nameCtrl.text.trim() == sug.trim();
                      return InkWell(
                        onTap: () => setModalState(() => nameCtrl.text = sug),
                        borderRadius: BorderRadius.circular(10),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            color: active
                                ? OnDemandUI.brandOrange.withValues(alpha: 0.18)
                                : OnDemandUI.cardPetrol,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: active
                                  ? OnDemandUI.brandOrange
                                  : OnDemandUI.borderPetrol,
                            ),
                          ),
                          child: Text(
                            sug,
                            style: TextStyle(
                              fontFamily: OnDemandUI.fontFamily,
                              color:
                              active ? OnDemandUI.brandOrange : Colors.white,
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 10),
                ],

                TextField(
                  controller: nameCtrl,
                  style: const TextStyle(
                    fontFamily: OnDemandUI.fontFamily,
                    color: Colors.white,
                    fontWeight: FontWeight.bold,
                  ),
                  decoration: OnDemandUI.fieldDecoration(
                    isArabic ? 'اسم المنتج المعتمد *' : 'Approved Product Name *',
                    prefixIcon: Icons.edit_rounded,
                  ),
                ),
                const SizedBox(height: 10),

                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: brandCtrl,
                        style: const TextStyle(
                          fontFamily: OnDemandUI.fontFamily,
                          color: Colors.white,
                        ),
                        decoration: OnDemandUI.fieldDecoration(
                          isArabic ? 'الماركة' : 'Brand',
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextField(
                        controller: modelCtrl,
                        style: const TextStyle(
                          fontFamily: OnDemandUI.fontFamily,
                          color: Colors.white,
                        ),
                        decoration: OnDemandUI.fieldDecoration(
                          isArabic ? 'رقم الموديل' : 'Model #',
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),

                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: wholesaleCtrl,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        inputFormatters: [_decimalFormatter],
                        onChanged: (v) =>
                            recalculateSellingFromWholesale(v, setModalState),
                        style: const TextStyle(
                          fontFamily: OnDemandUI.fontFamily,
                          color: OnDemandUI.warningAmber,
                          fontWeight: FontWeight.bold,
                        ),
                        decoration: OnDemandUI.fieldDecoration(
                          isArabic ? 'سعر الجملة (ج) *' : 'Wholesale (EGP) *',
                          prefixIcon: Icons.price_change_rounded,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextField(
                        controller: sellingCtrl,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        inputFormatters: [_decimalFormatter],
                        style: const TextStyle(
                          fontFamily: OnDemandUI.fontFamily,
                          color: OnDemandUI.successGreen,
                          fontWeight: FontWeight.bold,
                        ),
                        decoration: OnDemandUI.fieldDecoration(
                          isArabic ? 'سعر البيع للعميل' : 'Selling Price',
                          prefixIcon: Icons.sell_rounded,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),

                // القسم الرئيسي والفرعي عبر Modal (بدون Dropdown)
                OnDemandUI.buildModalSelectorField(
                  label: isArabic ? 'القسم الرئيسي' : 'Main Category',
                  valueText: mainCategory,
                  icon: Icons.category_rounded,
                  onTap: () async {
                    final picked = await OnDemandUI.showOptionPickerModal<String>(
                      context: sheetCtx,
                      title: isArabic ? 'اختر القسم الرئيسي' : 'Main Category',
                      selectedValue: mainCategory,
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
                    if (picked != null) {
                      setModalState(() {
                        mainCategory = picked;
                        subCats = OnDemandTaxonomy.subCategoriesFor(picked);
                        subCategory = subCats.first;
                      });
                    }
                  },
                ),
                const SizedBox(height: 10),

                OnDemandUI.buildModalSelectorField(
                  label: isArabic ? 'القسم الفرعي' : 'Sub-Category',
                  valueText: subCategory,
                  icon: Icons.account_tree_outlined,
                  onTap: () async {
                    final picked = await OnDemandUI.showOptionPickerModal<String>(
                      context: sheetCtx,
                      title: isArabic ? 'اختر القسم الفرعي' : 'Sub-Category',
                      selectedValue: subCategory,
                      options: subCats
                          .map(
                            (s) => OnDemandPickerOption(
                          value: s,
                          label: s,
                          icon: Icons.subdirectory_arrow_right_rounded,
                        ),
                      )
                          .toList(),
                    );
                    if (picked != null) {
                      setModalState(() => subCategory = picked);
                    }
                  },
                ),
                const SizedBox(height: 10),

                TextField(
                  controller: descCtrl,
                  maxLines: 3,
                  style: const TextStyle(
                    fontFamily: OnDemandUI.fontFamily,
                    color: Colors.white,
                    fontSize: 12.5,
                  ),
                  decoration: OnDemandUI.fieldDecoration(
                    isArabic
                        ? 'وصف المنتج (يُولّد تلقائياً عند النشر إن تُرك فارغاً)'
                        : 'Product Description (auto-generated if empty)',
                    prefixIcon: Icons.description_outlined,
                  ),
                ),
                const SizedBox(height: 8),

                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: TextButton.icon(
                    onPressed: () async {
                      if (nameCtrl.text.trim().isEmpty) return;
                      final generated = await cubit
                          .generateAiDescription(nameCtrl.text.trim());
                      if (generated != null && generated.isNotEmpty) {
                        setModalState(() => descCtrl.text = generated);
                      }
                    },
                    icon: const Icon(
                      Icons.auto_awesome_rounded,
                      color: OnDemandUI.brandOrange,
                      size: 17,
                    ),
                    label: Text(
                      isArabic
                          ? 'توليد وصف تسويقي الآن بالذكاء الاصطناعي'
                          : 'Generate AI Description Now',
                      style: const TextStyle(
                        fontFamily: OnDemandUI.fontFamily,
                        color: OnDemandUI.brandOrange,
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 12),

                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () async {
                          final updatedDraft = item.copyWith(
                            selectedName: nameCtrl.text.trim(),
                            brand: brandCtrl.text.trim(),
                            modelNumber: modelCtrl.text.trim(),
                            suggestedCategory: mainCategory,
                            suggestedSubCategory: subCategory,
                            extractedWholesalePrice:
                            odParseDouble(wholesaleCtrl.text),
                            calculatedSellingPrice:
                            odParseDouble(sellingCtrl.text),
                            aiGeneratedDescription: descCtrl.text.trim(),
                            cleanImages: images,
                          );
                          await cubit.updateStagingDraft(updatedDraft);
                          if (sheetCtx.mounted) Navigator.of(sheetCtx).pop();
                        },
                        style: OutlinedButton.styleFrom(
                          foregroundColor: Colors.white,
                          side: const BorderSide(color: OnDemandUI.borderPetrol),
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        icon: const Icon(Icons.bookmark_add_outlined, size: 18),
                        label: Text(
                          isArabic ? 'حفظ كمسودة' : 'Save Draft',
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
                        onPressed: () async {
                          final readyItem = item.copyWith(
                            selectedName: nameCtrl.text.trim(),
                            brand: brandCtrl.text.trim(),
                            modelNumber: modelCtrl.text.trim(),
                            suggestedCategory: mainCategory,
                            suggestedSubCategory: subCategory,
                            extractedWholesalePrice:
                            odParseDouble(wholesaleCtrl.text),
                            calculatedSellingPrice:
                            odParseDouble(sellingCtrl.text),
                            aiGeneratedDescription: descCtrl.text.trim(),
                            cleanImages: images,
                          );
                          final ok = await cubit.approveStagingAsNew(readyItem);
                          if (ok && sheetCtx.mounted) {
                            Navigator.of(sheetCtx).pop();
                          }
                        },
                        style: ElevatedButton.styleFrom(
                          backgroundColor: OnDemandUI.successGreen,
                          foregroundColor: OnDemandUI.navyBg,
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        icon: const Icon(Icons.publish_rounded, size: 18),
                        label: Text(
                          isArabic ? 'اعتماد ونشر' : 'Approve & Publish',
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
      },
    );

    nameCtrl.dispose();
    brandCtrl.dispose();
    modelCtrl.dispose();
    wholesaleCtrl.dispose();
    sellingCtrl.dispose();
    descCtrl.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bool isArabic = context.isArabic;

    return Directionality(
      textDirection: context.appDirection,
      child: BlocConsumer<OnDemandCubit, OnDemandState>(
        listener: (context, state) {
          if (state.feedbackNonce != _lastHandledNonce) {
            _lastHandledNonce = state.feedbackNonce;
            if (state.errorMessage != null && state.errorMessage!.isNotEmpty) {
              OnDemandUI.showStatusDialog(
                context: context,
                title: isArabic ? 'تنبيه' : 'Notice',
                message: state.errorMessage,
                isError: true,
              );
              context.read<OnDemandCubit>().clearFeedback();
            } else if (state.successMessage != null &&
                state.successMessage!.isNotEmpty) {
              OnDemandUI.showStatusDialog(
                context: context,
                title: isArabic ? 'تم بنجاح' : 'Success',
                message: state.successMessage,
              );
              context.read<OnDemandCubit>().clearFeedback();
            }
          }
        },
        builder: (context, state) {
          final pending = state.pendingStagingItems.where((item) {
            if (_selectedFilter == 'quarantine' &&
                item.type != StagingItemType.quarantinePriceAnomaly) {
              return false;
            }
            if (_selectedFilter == 'duplicates' && !item.hasDuplicateMatch) {
              return false;
            }
            if (_selectedFilter == 'low_trust' &&
                item.aiConfidenceScore >= state.config.aiConfidenceThreshold) {
              return false;
            }
            if (_searchQuery.trim().isNotEmpty) {
              final q = _searchQuery.trim().toLowerCase();
              return item.selectedName.toLowerCase().contains(q) ||
                  item.supplierName.toLowerCase().contains(q) ||
                  item.modelNumber.toLowerCase().contains(q);
            }
            return true;
          }).toList();

          return Scaffold(
            backgroundColor: OnDemandUI.navyBg,
            appBar: OnDemandUI.buildAppBar(
              context,
              title: context.tr(
                'صندوق الاستيراد والحجر الصحي',
                'AI Staging & Quarantine Inbox',
              ),
            ),
            body: Column(
              children: [
                // شريط تقدم الرفع الجماعي بالـ AI عند التشغيل
                if (state.isBusy && state.batchTotal > 0)
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 10,
                    ),
                    color: OnDemandUI.petrolMid,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          state.busyMessage,
                          style: const TextStyle(
                            fontFamily: OnDemandUI.fontFamily,
                            color: OnDemandUI.brandOrange,
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 6),
                        LinearProgressIndicator(
                          value: state.batchCurrent / state.batchTotal,
                          backgroundColor: OnDemandUI.navyBg,
                          color: OnDemandUI.brandOrange,
                        ),
                      ],
                    ),
                  ),

                // البحث والفلاتر السريعة
                Container(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                  decoration: const BoxDecoration(
                    color: OnDemandUI.cardPetrol,
                    border: Border(
                      bottom: BorderSide(color: OnDemandUI.borderPetrol),
                    ),
                  ),
                  child: Column(
                    children: [
                      TextField(
                        controller: _searchController,
                        onChanged: (v) => setState(() => _searchQuery = v),
                        style: const TextStyle(
                          fontFamily: OnDemandUI.fontFamily,
                          color: Colors.white,
                          fontSize: 13.5,
                        ),
                        decoration: OnDemandUI.fieldDecoration(
                          context.tr(
                            'ابحث بالمنتج أو المورد أو الموديل...',
                            'Search item, supplier, or model...',
                          ),
                          prefixIcon: Icons.search_rounded,
                        ),
                      ),
                      const SizedBox(height: 10),
                      SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          children: [
                            _filterChip(
                              key: 'all',
                              label: isArabic
                                  ? 'الكل (${context.fmtNum(state.pendingStagingCount)})'
                                  : 'All (${state.pendingStagingCount})',
                              color: OnDemandUI.brandOrange,
                            ),
                            const SizedBox(width: 8),
                            _filterChip(
                              key: 'quarantine',
                              label: isArabic
                                  ? 'حجر صحي (${context.fmtNum(state.quarantineCount)})'
                                  : 'Quarantine (${state.quarantineCount})',
                              color: OnDemandUI.dangerRed,
                            ),
                            const SizedBox(width: 8),
                            _filterChip(
                              key: 'duplicates',
                              label: isArabic
                                  ? 'مرشح للدمج (${context.fmtNum(state.duplicateCandidatesCount)})'
                                  : 'Duplicates (${state.duplicateCandidatesCount})',
                              color: OnDemandUI.infoCyan,
                            ),
                            const SizedBox(width: 8),
                            _filterChip(
                              key: 'low_trust',
                              label: isArabic
                                  ? 'ثقة AI منخفضة'
                                  : 'Low AI Trust',
                              color: OnDemandUI.warningAmber,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),

                Expanded(
                  child: pending.isEmpty
                      ? Center(
                    child: Text(
                      context.tr(
                        'صندوق الاستيراد نظيف — ارفع صور كتالوج المورد بالـ AI من الزر بالأسفل',
                        'Staging inbox is clear — upload catalog photos via AI below',
                      ),
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontFamily: OnDemandUI.fontFamily,
                        color: Colors.white60,
                        fontSize: 13.5,
                      ),
                    ),
                  )
                      : ListView.builder(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 90),
                    itemCount: pending.length,
                    itemBuilder: (context, index) {
                      return _buildStagingCard(
                        context,
                        pending[index],
                        state.config.aiConfidenceThreshold,
                        state.isBusy,
                      );
                    },
                  ),
                ),
              ],
            ),
            floatingActionButton: FloatingActionButton.extended(
              onPressed: state.isBusy ? null : _startBatchUploadFlow,
              backgroundColor: OnDemandUI.brandOrange,
              foregroundColor: OnDemandUI.navyBg,
              icon: const Icon(Icons.auto_awesome_motion_rounded),
              label: Text(
                context.tr('رفع جماعي بالـ AI', 'AI Batch Upload'),
                style: const TextStyle(
                  fontFamily: OnDemandUI.fontFamily,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _filterChip({
    required String key,
    required String label,
    required Color color,
  }) {
    final selected = _selectedFilter == key;
    return InkWell(
      onTap: () => setState(() => _selectedFilter = key),
      borderRadius: BorderRadius.circular(10),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: selected ? color.withValues(alpha: 0.2) : OnDemandUI.navyBg,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: selected ? color : OnDemandUI.borderPetrol,
            width: selected ? 1.5 : 1,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontFamily: OnDemandUI.fontFamily,
            color: selected ? color : Colors.white70,
            fontSize: 11.5,
            fontWeight: FontWeight.bold,
          ),
        ),
      ),
    );
  }

  Widget _buildStagingCard(
      BuildContext context,
      OnDemandStagingItemModel item,
      double confidenceThreshold,
      bool isBusy,
      ) {
    final bool isArabic = context.isArabicRead;
    final cubit = context.read<OnDemandCubit>();

    final bool isQuarantine =
        item.type == StagingItemType.quarantinePriceAnomaly;
    final bool isLowTrust = item.aiConfidenceScore < confidenceThreshold;

    Color borderCol = OnDemandUI.borderPetrol;
    if (isQuarantine) {
      borderCol = OnDemandUI.dangerRed;
    } else if (isLowTrust) {
      borderCol = OnDemandUI.warningAmber;
    }

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: OnDemandUI.cardPetrol,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: borderCol, width: 1.3),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: item.sourceImageUrl.isNotEmpty
                    ? Image.network(
                  item.sourceImageUrl,
                  width: 72,
                  height: 72,
                  fit: BoxFit.cover,
                  errorBuilder: (_, _, _) => _imgFallback(),
                )
                    : _imgFallback(),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.selectedName.isNotEmpty
                          ? item.selectedName
                          : (isArabic ? 'منتج بانتظار التسمية' : 'Unnamed Item'),
                      style: const TextStyle(
                        fontFamily: OnDemandUI.fontFamily,
                        color: Colors.white,
                        fontSize: 14.5,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '${item.supplierName} • ${item.suggestedCategory}',
                      style: const TextStyle(
                        fontFamily: OnDemandUI.fontFamily,
                        color: Colors.white60,
                        fontSize: 11.5,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      children: [
                        _badge(
                          item.type.label(isArabic),
                          isQuarantine
                              ? OnDemandUI.dangerRed
                              : OnDemandUI.brandOrange,
                        ),
                        _badge(
                          isArabic
                              ? 'ثقة AI: ${context.fmtNum((item.aiConfidenceScore * 100).round())}%'
                              : 'AI: ${(item.aiConfidenceScore * 100).round()}%',
                          isLowTrust
                              ? OnDemandUI.warningAmber
                              : OnDemandUI.successGreen,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),

          // أسعار الجملة والبيع المتوقع
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: OnDemandUI.navyBg,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: OnDemandUI.borderPetrol),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  isArabic
                      ? 'الجملة: ${OnDemandUI.formatMoney(context, item.extractedWholesalePrice)}'
                      : 'Cost: ${OnDemandUI.formatMoney(context, item.extractedWholesalePrice)}',
                  style: const TextStyle(
                    fontFamily: OnDemandUI.fontFamily,
                    color: OnDemandUI.warningAmber,
                    fontSize: 12.5,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                Text(
                  isArabic
                      ? 'البيع: ${OnDemandUI.formatMoney(context, item.calculatedSellingPrice)}'
                      : 'Sell: ${OnDemandUI.formatMoney(context, item.calculatedSellingPrice)}',
                  style: const TextStyle(
                    fontFamily: OnDemandUI.fontFamily,
                    color: OnDemandUI.successGreen,
                    fontSize: 12.5,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),
          ),

          if (item.hasDuplicateMatch) ...[
            const SizedBox(height: 8),
            Text(
              isArabic
                  ? 'مطابق للمنتج القائم: "${item.matchedExistingProductName}" — يمكن دمجه كمورد بديل'
                  : 'Matches existing product: "${item.matchedExistingProductName}"',
              style: const TextStyle(
                fontFamily: OnDemandUI.fontFamily,
                color: OnDemandUI.infoCyan,
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],

          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => _openItemEditorModal(item),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.white,
                    side: const BorderSide(color: OnDemandUI.borderPetrol),
                    padding: const EdgeInsets.symmetric(vertical: 9),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  icon: const Icon(Icons.tune_rounded, size: 17),
                  label: Text(
                    isArabic ? 'مراجعة وتعديل' : 'Review',
                    style: const TextStyle(
                      fontFamily: OnDemandUI.fontFamily,
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              if (item.hasDuplicateMatch)
                Expanded(
                  child: ElevatedButton.icon(
                    onPressed: isBusy
                        ? null
                        : () => cubit.mergeStagingIntoProduct(
                      item: item,
                      targetProductId: item.matchedExistingProductId,
                    ),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: OnDemandUI.infoCyan,
                      foregroundColor: OnDemandUI.navyBg,
                      padding: const EdgeInsets.symmetric(vertical: 9),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    icon: const Icon(Icons.merge_rounded, size: 17),
                    label: Text(
                      isArabic ? 'دمج كمورد' : 'Merge Offer',
                      style: const TextStyle(
                        fontFamily: OnDemandUI.fontFamily,
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                )
              else
                Expanded(
                  child: ElevatedButton.icon(
                    onPressed: isBusy
                        ? null
                        : () => cubit.approveStagingAsNew(item),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: OnDemandUI.brandOrange,
                      foregroundColor: OnDemandUI.navyBg,
                      padding: const EdgeInsets.symmetric(vertical: 9),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    icon: const Icon(Icons.publish_rounded, size: 17),
                    label: Text(
                      isArabic ? 'نشر سريع' : 'Quick Publish',
                      style: const TextStyle(
                        fontFamily: OnDemandUI.fontFamily,
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ),
              const SizedBox(width: 4),
              IconButton(
                onPressed: isBusy ? null : () => cubit.rejectStagingItem(item.id),
                icon: const Icon(
                  Icons.delete_outline_rounded,
                  color: OnDemandUI.dangerRed,
                  size: 20,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _imgFallback() {
    return Container(
      width: 72,
      height: 72,
      color: OnDemandUI.navyBg,
      child: const Icon(
        Icons.inventory_2_outlined,
        color: OnDemandUI.brandOrange,
        size: 28,
      ),
    );
  }

  Widget _badge(String text, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: color.withValues(alpha: 0.5)),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontFamily: OnDemandUI.fontFamily,
          color: color,
          fontSize: 10.5,
          fontWeight: FontWeight.bold,
        ),
      ),
    );
  }
}