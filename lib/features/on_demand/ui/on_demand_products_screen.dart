import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:ecommerce_core_app/core/localization/locale_cubit.dart';
import 'package:ecommerce_core_app/features/on_demand/core/on_demand_ui.dart';
import 'package:ecommerce_core_app/features/on_demand/data/models/on_demand_product_model.dart';
import 'package:ecommerce_core_app/features/on_demand/data/models/on_demand_supplier_model.dart';
import 'package:ecommerce_core_app/features/on_demand/logic/on_demand_cubit.dart';
import 'package:ecommerce_core_app/features/on_demand/logic/on_demand_state.dart';

class OnDemandProductsScreen extends StatefulWidget {
  const OnDemandProductsScreen({super.key});

  @override
  State<OnDemandProductsScreen> createState() => _OnDemandProductsScreenState();
}

class _OnDemandProductsScreenState extends State<OnDemandProductsScreen> {
  final TextEditingController _searchController = TextEditingController();
  String _searchQuery = '';
  String _selectedTab = 'all'; // all | consignment | frozen | lab_80_20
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

  void _disposeControllersSafely(List<TextEditingController> controllers) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      for (final ctrl in controllers) {
        try {
          ctrl.dispose();
        } catch (_) {}
      }
    });
  }

  String _cleanNum(double value) {
    return odRoundMoney(value)
        .toStringAsFixed(2)
        .replaceAll(RegExp(r'\.00$'), '');
  }

  /// نافذة إضافة أو تعديل منتج في كتالوج التوريد (بدون أي Dropdowns)
  Future<void> _openProductFormModal({OnDemandProductModel? existing}) async {
    FocusManager.instance.primaryFocus?.unfocus();
    final bool isArabic = context.isArabicRead;
    final cubit = context.read<OnDemandCubit>();
    final suppliers = cubit.state.suppliers
        .where((s) => s.isActive && !s.isArchived)
        .toList();

    final nameCtrl = TextEditingController(text: existing?.name ?? '');
    final brandCtrl = TextEditingController(text: existing?.brand ?? '');
    final modelCtrl = TextEditingController(text: existing?.modelNumber ?? '');
    final imageCtrl = TextEditingController(
      text: existing?.imageUrl ??
          (existing?.images.isNotEmpty == true ? existing!.images.first : ''),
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
        initialOffer?.supplierReliabilityScore ?? 85.0;

    bool isConsignment = initialOffer?.isConsignment ?? false;
    final consignmentQtyCtrl = TextEditingController(
      text: initialOffer != null && initialOffer.consignmentQty > 0
          ? initialOffer.consignmentQty.toString()
          : '1',
    );
    bool isFrozen = existing?.isFrozen ?? false;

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

    try {
      await OnDemandUI.showDarkModal<void>(
        context: context,
        isLight: true,
        title: existing == null
            ? (isArabic ? 'منتج توريد جديد' : 'Add Product')
            : (isArabic ? 'تعديل المنتج' : 'Edit Product'),
        maxHeightFactor: 0.94,
        builder: (_) {
          return StatefulBuilder(
            builder: (ctx, setModalState) {
              return Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextField(
                    controller: nameCtrl,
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
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: brandCtrl,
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
                  OnDemandUI.buildModalSelectorField(
                    label: isArabic ? 'القسم الرئيسي' : 'Main Category',
                    valueText: mainCategory,
                    icon: Icons.category_rounded,
                    isLight: true,
                    onTap: () async {
                      final picked =
                      await OnDemandUI.showOptionPickerModal<String>(
                        context: ctx,
                        isLight: true,
                        title: isArabic ? 'القسم الرئيسي' : 'Main Category',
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
                      if (picked != null && ctx.mounted) {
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
                    isLight: true,
                    onTap: () async {
                      final picked =
                      await OnDemandUI.showOptionPickerModal<String>(
                        context: ctx,
                        isLight: true,
                        title: isArabic ? 'القسم الفرعي' : 'Sub-Category',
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
                      if (picked != null && ctx.mounted) {
                        setModalState(() => subCategory = picked);
                      }
                    },
                  ),
                  const SizedBox(height: 10),
                  if (existing == null && suppliers.isNotEmpty) ...[
                    OnDemandUI.buildModalSelectorField(
                      label: isArabic ? 'المورد الأساسي' : 'Primary Supplier',
                      valueText: selectedSupplierName.isNotEmpty
                          ? selectedSupplierName
                          : (isArabic ? 'اختر المورد' : 'Select Supplier'),
                      icon: Icons.storefront_rounded,
                      isLight: true,
                      onTap: () async {
                        final picked = await OnDemandUI.showOptionPickerModal<
                            OnDemandSupplierModel>(
                          context: ctx,
                          isLight: true,
                          title: isArabic ? 'اختر المورد' : 'Select Supplier',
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
                            keyboardType: const TextInputType.numberWithOptions(
                              decimal: true,
                            ),
                            inputFormatters: [_decimalFormatter],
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
                            keyboardType: const TextInputType.numberWithOptions(
                              decimal: true,
                            ),
                            inputFormatters: [_decimalFormatter],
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
                    const SizedBox(height: 10),
                  ] else ...[
                    TextField(
                      controller: manualPriceCtrl,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      inputFormatters: [_decimalFormatter],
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
                    style: const TextStyle(
                      fontFamily: OnDemandUI.fontFamily,
                      color: OnDemandUI.brandNavy,
                      fontSize: 12.5,
                    ),
                    decoration: OnDemandUI.fieldDecoration(
                      isArabic ? 'رابط صورة المنتج' : 'Product Image URL',
                      prefixIcon: Icons.image_outlined,
                      isLight: true,
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: descCtrl,
                    maxLines: 2,
                    style: const TextStyle(
                      fontFamily: OnDemandUI.fontFamily,
                      color: OnDemandUI.brandNavy,
                      fontSize: 12.5,
                    ),
                    decoration: OnDemandUI.fieldDecoration(
                      isArabic ? 'وصف المنتج' : 'Description',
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
                        onChanged: (v) =>
                            setModalState(() => isConsignment = v),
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
                      onChanged: (v) => setModalState(() => isFrozen = v),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          onPressed: () {
                            FocusManager.instance.primaryFocus?.unfocus();
                            if (ctx.mounted && Navigator.canPop(ctx)) {
                              Navigator.of(ctx).pop();
                            }
                          },
                          style: OutlinedButton.styleFrom(
                            backgroundColor: OnDemandUI.lightCard,
                            foregroundColor: OnDemandUI.brandNavy,
                            side:
                            const BorderSide(color: OnDemandUI.lightBorder),
                            padding: const EdgeInsets.symmetric(vertical: 13),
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
                            FocusManager.instance.primaryFocus?.unfocus();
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
                            final imgUrl = imageCtrl.text.trim();
                            final double? manualOverride =
                            manualPriceCtrl.text.trim().isEmpty
                                ? null
                                : odParseDouble(manualPriceCtrl.text);

                            List<SupplierOfferModel> offers =
                                existing?.supplierOffers ?? const [];

                            if (existing == null &&
                                selectedSupplierId.isNotEmpty) {
                              final wPrice = odParseDouble(wholesaleCtrl.text);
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
                                  isConsignment: isConsignment && cQty > 0,
                                  consignmentQty: isConsignment ? cQty : 0,
                                  consignmentReceivedAt:
                                  isConsignment && cQty > 0 ? now : null,
                                ),
                              ];
                            }

                            final List<String> updatedImages;
                            if (existing != null &&
                                existing.images.isNotEmpty) {
                              if (imgUrl.isNotEmpty &&
                                  !existing.images.contains(imgUrl)) {
                                updatedImages = [imgUrl, ...existing.images];
                              } else {
                                updatedImages = existing.images;
                              }
                            } else {
                              updatedImages =
                              imgUrl.isNotEmpty ? [imgUrl] : const [];
                            }

                            final model = OnDemandProductModel(
                              id: existing?.id ?? '',
                              name: nameCtrl.text.trim(),
                              nameAr: existing?.nameAr.isNotEmpty == true
                                  ? existing!.nameAr
                                  : nameCtrl.text.trim(),
                              nameEn: existing?.nameEn.isNotEmpty == true
                                  ? existing!.nameEn
                                  : nameCtrl.text.trim(),
                              description: descCtrl.text.trim(),
                              descriptionAr: descCtrl.text.trim(),
                              descriptionEn: existing?.descriptionEn ?? '',
                              brand: brandCtrl.text.trim(),
                              modelNumber: modelCtrl.text.trim(),
                              normalizedMatchKey:
                              OnDemandProductModel.buildNormalizedKey(
                                brandCtrl.text.trim(),
                                modelCtrl.text.trim(),
                              ),
                              category: mainCategory,
                              subCategory: subCategory,
                              imageUrl: imgUrl,
                              images: updatedImages,
                              variations: existing?.variations ?? const [],
                              barcodes: existing?.barcodes ?? const [],
                              supplierOffers: offers,
                              manualPriceOverride: manualOverride,
                              isFrozen: isFrozen,
                              isActive: existing?.isActive ?? true,
                              isArchived: existing?.isArchived ?? false,
                              totalSoldUnits: existing?.totalSoldUnits ?? 0,
                              totalReturnedUnits:
                              existing?.totalReturnedUnits ?? 0,
                              uniqueBuyerIds:
                              existing?.uniqueBuyerIds ?? const [],
                              totalNetProfitGenerated:
                              existing?.totalNetProfitGenerated ?? 0.0,
                              lastSyncedAt: now,
                              createdAt: existing?.createdAt ?? now,
                              updatedAt: now,
                            );

                            final ok = await cubit.saveProduct(model);
                            if (ok && ctx.mounted && Navigator.canPop(ctx)) {
                              Navigator.of(ctx).pop();
                            }
                          },
                          style: ElevatedButton.styleFrom(
                            backgroundColor: OnDemandUI.brandOrange,
                            foregroundColor: OnDemandUI.brandNavy,
                            padding: const EdgeInsets.symmetric(vertical: 13),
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
              );
            },
          );
        },
      );
    } finally {
      FocusManager.instance.primaryFocus?.unfocus();
      _disposeControllersSafely(allControllers);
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

    String supplierId = suppliers.first.id;
    String supplierName = suppliers.first.name;
    double reliability = suppliers.first.reliabilityScore;
    final priceCtrl = TextEditingController();
    bool isConsignment = false;
    final qtyCtrl = TextEditingController(text: '1');

    try {
      await OnDemandUI.showDarkModal<void>(
        context: context,
        isLight: true,
        title: isArabic ? 'إضافة / تحديث مورد' : 'Add / Update Offer',
        maxHeightFactor: 0.75,
        builder: (_) {
          return StatefulBuilder(
            builder: (ctx, setModalState) {
              return Column(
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
                      final picked = await OnDemandUI.showOptionPickerModal<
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
                        isArabic ? 'بضاعة أمانة فورية' : 'Instant Consignment',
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
                      onChanged: (v) => setModalState(() => isConsignment = v),
                    ),
                  ),
                  if (isConsignment) ...[
                    const SizedBox(height: 10),
                    TextField(
                      controller: qtyCtrl,
                      keyboardType: TextInputType.number,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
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
                            FocusManager.instance.primaryFocus?.unfocus();
                            if (ctx.mounted && Navigator.canPop(ctx)) {
                              Navigator.of(ctx).pop();
                            }
                          },
                          style: OutlinedButton.styleFrom(
                            backgroundColor: OnDemandUI.lightCard,
                            foregroundColor: OnDemandUI.brandNavy,
                            side:
                            const BorderSide(color: OnDemandUI.lightBorder),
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
                          onPressed: () async {
                            FocusManager.instance.primaryFocus?.unfocus();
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
                            if (ok && ctx.mounted && Navigator.canPop(ctx)) {
                              Navigator.of(ctx).pop();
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
              );
            },
          );
        },
      );
    } finally {
      FocusManager.instance.primaryFocus?.unfocus();
      _disposeControllersSafely([priceCtrl, qtyCtrl]);
    }
  }

  /// نافذة إدارة الأمانة السريعة لمنتج قائم
  Future<void> _openConsignmentModal(OnDemandProductModel product) async {
    FocusManager.instance.primaryFocus?.unfocus();
    final bool isArabic = context.isArabicRead;
    final cubit = context.read<OnDemandCubit>();
    final firstOffer =
    product.supplierOffers.isNotEmpty ? product.supplierOffers.first : null;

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

    try {
      await OnDemandUI.showDarkModal<void>(
        context: context,
        isLight: true,
        title: isArabic ? 'بضاعة أمانة' : 'Consignment Stock',
        maxHeightFactor: 0.72,
        builder: (_) {
          return StatefulBuilder(
            builder: (ctx, setModalState) {
              return Column(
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
                        final picked = await OnDemandUI.showOptionPickerModal<
                            SupplierOfferModel>(
                          context: ctx,
                          isLight: true,
                          title: isArabic ? 'اختر المورد' : 'Select Supplier',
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
                      onChanged: (v) => setModalState(() => isConsignment = v),
                    ),
                  ),
                  if (isConsignment) ...[
                    const SizedBox(height: 10),
                    TextField(
                      controller: qtyCtrl,
                      keyboardType: TextInputType.number,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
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
                            FocusManager.instance.primaryFocus?.unfocus();
                            if (ctx.mounted && Navigator.canPop(ctx)) {
                              Navigator.of(ctx).pop();
                            }
                          },
                          style: OutlinedButton.styleFrom(
                            backgroundColor: OnDemandUI.lightCard,
                            foregroundColor: OnDemandUI.brandNavy,
                            side:
                            const BorderSide(color: OnDemandUI.lightBorder),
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
                          onPressed: () async {
                            FocusManager.instance.primaryFocus?.unfocus();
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
                            if (ok && ctx.mounted && Navigator.canPop(ctx)) {
                              Navigator.of(ctx).pop();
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
              );
            },
          );
        },
      );
    } finally {
      FocusManager.instance.primaryFocus?.unfocus();
      _disposeControllersSafely([qtyCtrl]);
    }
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
        listener: (context, state) {
          _lastHandledNonce = state.feedbackNonce;
          if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;

          final cubit = context.read<OnDemandCubit>();
          final bool useArabic = context.isArabicRead;

          if (state.errorMessage != null && state.errorMessage!.isNotEmpty) {
            OnDemandUI.showStatusDialog(
              context: context,
              title: useArabic ? 'تنبيه' : 'Notice',
              message: state.errorMessage,
              isError: true,
            );
            cubit.clearFeedback();
          } else if (state.successMessage != null &&
              state.successMessage!.isNotEmpty) {
            OnDemandUI.showStatusDialog(
              context: context,
              title: useArabic ? 'تم' : 'Done',
              message: state.successMessage,
            );
            cubit.clearFeedback();
          }
        },
        child: BlocBuilder<OnDemandCubit, OnDemandState>(
          builder: (context, state) {
            final cubit = context.read<OnDemandCubit>();

            List<OnDemandProductModel> list;
            if (_selectedTab == 'consignment') {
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

            return Scaffold(
              backgroundColor: OnDemandUI.lightBg,
              appBar: OnDemandUI.buildAppBar(
                context,
                title: context.tr(
                  'كتالوج التوريد والأمانة',
                  'On-Demand Catalog',
                ),
                extraActions: [
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: InkWell(
                      onTap: state.isBusy ? null : cubit.runTtlSweep,
                      borderRadius: BorderRadius.circular(10),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        decoration: BoxDecoration(
                          color: OnDemandUI.cardPetrol,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color:
                            OnDemandUI.brandOrange.withValues(alpha: 0.7),
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              Icons.hourglass_bottom_rounded,
                              size: 15,
                              color: OnDemandUI.brandOrange,
                            ),
                            const SizedBox(width: 4),
                            Text(
                              context.tr('فحص TTL', 'TTL'),
                              style: const TextStyle(
                                fontFamily: OnDemandUI.fontFamily,
                                fontSize: 11,
                                fontWeight: FontWeight.bold,
                                color: OnDemandUI.brandOrange,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              body: Column(
                children: [
                  Container(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                    decoration: const BoxDecoration(
                      color: OnDemandUI.lightCard,
                      border: Border(
                        bottom: BorderSide(color: OnDemandUI.lightBorder),
                      ),
                    ),
                    child: Column(
                      children: [
                        TextField(
                          controller: _searchController,
                          onChanged: (v) => setState(() => _searchQuery = v),
                          style: const TextStyle(
                            fontFamily: OnDemandUI.fontFamily,
                            color: OnDemandUI.brandNavy,
                            fontSize: 13.5,
                          ),
                          decoration: OnDemandUI.fieldDecoration(
                            context.tr(
                              'ابحث بالمنتج أو الماركة أو الموديل...',
                              'Search product, brand, or model...',
                            ),
                            prefixIcon: Icons.search_rounded,
                            isLight: true,
                          ),
                        ),
                        const SizedBox(height: 10),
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
                                label: isArabic ? 'أمانة فورية' : 'Consignment',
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
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: list.isEmpty
                        ? Center(
                      child: Text(
                        context.tr(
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
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 90),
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
                ],
              ),
              floatingActionButton: FloatingActionButton.extended(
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
      onTap: () => setState(() => _selectedTab = id),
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

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: OnDemandUI.lightCard,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isQualified8020
              ? OnDemandUI.brandOrange
              : OnDemandUI.lightBorder,
          width: isQualified8020 ? 1.6 : 1.1,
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
                    errorBuilder: (_, _, _) => _thumbFallback(),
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
                        if (product.modelNumber.isNotEmpty) product.modelNumber,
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
                          status.label(isArabic),
                          filled: product.isFrozen,
                        ),
                        _pill(
                          isArabic
                              ? '${context.fmtNum(product.supplierOffers.length)} مورد'
                              : '${product.supplierOffers.length} suppliers',
                        ),
                        if (isQualified8020)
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

          // صف السعر وأفضل مورد (محمي تماماً ضد Overflow مهما طال اسم المورد أو السعر)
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
          const SizedBox(height: 10),

          // صف الأزرار السفلية (بدون التفاف النص على سطرين وبألوان الهوية فقط)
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
                      side: const BorderSide(color: OnDemandUI.brandOrange),
                      padding: const EdgeInsets.symmetric(horizontal: 8),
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
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    icon: const Icon(Icons.inventory_rounded, size: 15),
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
              const SizedBox(width: 4),
              _compactIconAction(
                icon: product.isFrozen
                    ? Icons.play_arrow_rounded
                    : Icons.pause_rounded,
                onTap: state.isBusy
                    ? null
                    : () => cubit.toggleProductFreeze(
                  product.id,
                  !product.isFrozen,
                ),
              ),
              const SizedBox(width: 4),
              _compactIconAction(
                icon: Icons.edit_rounded,
                onTap: () => _openProductFormModal(existing: product),
              ),
              const SizedBox(width: 4),
              _compactIconAction(
                icon: Icons.archive_outlined,
                onTap: state.isBusy
                    ? null
                    : () => cubit.archiveProduct(product.id),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _compactIconAction({
    required IconData icon,
    required VoidCallback? onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(9),
      child: Container(
        width: 34,
        height: 36,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: OnDemandUI.lightBg,
          borderRadius: BorderRadius.circular(9),
          border: Border.all(color: OnDemandUI.lightBorder),
        ),
        child: Icon(
          icon,
          color: onTap == null
              ? OnDemandUI.lightMutedText.withValues(alpha: 0.4)
              : OnDemandUI.brandNavy,
          size: 18,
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