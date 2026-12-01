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

  String _cleanNum(double value) {
    return odRoundMoney(value)
        .toStringAsFixed(2)
        .replaceAll(RegExp(r'\.00$'), '');
  }

  /// نافذة إضافة أو تعديل منتج في كتالوج التوريد (بدون أي Dropdowns)
  Future<void> _openProductFormModal({OnDemandProductModel? existing}) async {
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

    await OnDemandUI.showDarkModal<void>(
      context: context,
      title: existing == null
          ? (isArabic ? 'إضافة منتج توريد جديد' : 'Add On-Demand Product')
          : (isArabic ? 'تعديل المنتج' : 'Edit Product'),
      maxHeightFactor: 0.94,
      builder: (sheetCtx) {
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
                    color: Colors.white,
                    fontWeight: FontWeight.bold,
                  ),
                  decoration: OnDemandUI.fieldDecoration(
                    isArabic ? 'اسم المنتج *' : 'Product Name *',
                    prefixIcon: Icons.inventory_2_outlined,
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
                          isArabic ? 'الماركة (Brand)' : 'Brand',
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
                OnDemandUI.buildModalSelectorField(
                  label: isArabic ? 'القسم الرئيسي' : 'Main Category',
                  valueText: mainCategory,
                  icon: Icons.category_rounded,
                  onTap: () async {
                    final picked =
                    await OnDemandUI.showOptionPickerModal<String>(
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
                    final picked =
                    await OnDemandUI.showOptionPickerModal<String>(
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
                if (existing == null && suppliers.isNotEmpty) ...[
                  OnDemandUI.buildModalSelectorField(
                    label: isArabic ? 'المورد الأساسي' : 'Primary Supplier',
                    valueText: selectedSupplierName.isNotEmpty
                        ? selectedSupplierName
                        : (isArabic ? 'اختر المورد' : 'Select Supplier'),
                    icon: Icons.storefront_rounded,
                    onTap: () async {
                      final picked = await OnDemandUI.showOptionPickerModal<
                          OnDemandSupplierModel>(
                        context: sheetCtx,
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
                      if (picked != null) {
                        setModalState(() {
                          selectedSupplierId = picked.id;
                          selectedSupplierName = picked.name;
                          selectedSupplierReliability = picked.reliabilityScore;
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
                            color: OnDemandUI.warningAmber,
                            fontWeight: FontWeight.bold,
                          ),
                          decoration: OnDemandUI.fieldDecoration(
                            isArabic ? 'سعر الجملة (ج) *' : 'Wholesale *',
                            prefixIcon: Icons.price_change_rounded,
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
                            color: OnDemandUI.successGreen,
                            fontWeight: FontWeight.bold,
                          ),
                          decoration: OnDemandUI.fieldDecoration(
                            isArabic
                                ? 'سعر بيع مخصص (اختياري)'
                                : 'Custom Sell (opt)',
                            prefixIcon: Icons.sell_rounded,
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
                      color: OnDemandUI.successGreen,
                      fontWeight: FontWeight.bold,
                    ),
                    decoration: OnDemandUI.fieldDecoration(
                      isArabic
                          ? 'تثبيت سعر بيع يدوي (اتركه فارغاً للتسعير التلقائي)'
                          : 'Manual Price Override (blank = auto tier)',
                      prefixIcon: Icons.sell_rounded,
                    ),
                  ),
                  const SizedBox(height: 10),
                ],
                TextField(
                  controller: imageCtrl,
                  textDirection: TextDirection.ltr,
                  style: const TextStyle(
                    fontFamily: OnDemandUI.fontFamily,
                    color: Colors.white,
                    fontSize: 12.5,
                  ),
                  decoration: OnDemandUI.fieldDecoration(
                    isArabic ? 'رابط صورة المنتج (URL)' : 'Product Image URL',
                    prefixIcon: Icons.image_outlined,
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: descCtrl,
                  maxLines: 2,
                  style: const TextStyle(
                    fontFamily: OnDemandUI.fontFamily,
                    color: Colors.white,
                    fontSize: 12.5,
                  ),
                  decoration: OnDemandUI.fieldDecoration(
                    isArabic ? 'وصف المنتج' : 'Description',
                    prefixIcon: Icons.description_outlined,
                  ),
                ),
                const SizedBox(height: 10),
                if (existing == null) ...[
                  Container(
                    decoration: BoxDecoration(
                      color: OnDemandUI.cardPetrol,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: OnDemandUI.borderPetrol),
                    ),
                    child: SwitchListTile(
                      dense: true,
                      title: Text(
                        isArabic
                            ? 'بضاعة أمانة متاحة للشحن الفوري'
                            : 'Consignment Stock (Instant Dispatch)',
                        style: const TextStyle(
                          fontFamily: OnDemandUI.fontFamily,
                          color: Colors.white,
                          fontSize: 13,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      value: isConsignment,
                      activeThumbColor: OnDemandUI.successGreen,
                      activeTrackColor:
                      OnDemandUI.successGreen.withValues(alpha: 0.35),
                      onChanged: (v) => setModalState(() => isConsignment = v),
                    ),
                  ),
                  if (isConsignment) ...[
                    const SizedBox(height: 8),
                    TextField(
                      controller: consignmentQtyCtrl,
                      keyboardType: TextInputType.number,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      style: const TextStyle(
                        fontFamily: OnDemandUI.fontFamily,
                        color: OnDemandUI.successGreen,
                        fontWeight: FontWeight.bold,
                      ),
                      decoration: OnDemandUI.fieldDecoration(
                        isArabic ? 'كمية الأمانة المستلمة' : 'Consignment Qty',
                      ),
                    ),
                  ],
                  const SizedBox(height: 10),
                ],
                Container(
                  decoration: BoxDecoration(
                    color: OnDemandUI.cardPetrol,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: OnDemandUI.borderPetrol),
                  ),
                  child: SwitchListTile(
                    dense: true,
                    title: Text(
                      isArabic
                          ? 'تجميد المنتج مؤقتاً عن الظهور للطلب'
                          : 'Freeze Product Temporarily',
                      style: const TextStyle(
                        fontFamily: OnDemandUI.fontFamily,
                        color: Colors.white,
                        fontSize: 13,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    value: isFrozen,
                    activeThumbColor: OnDemandUI.dangerRed,
                    activeTrackColor:
                    OnDemandUI.dangerRed.withValues(alpha: 0.35),
                    onChanged: (v) => setModalState(() => isFrozen = v),
                  ),
                ),
                const SizedBox(height: 16),
                SizedBox(
                  height: 48,
                  child: ElevatedButton.icon(
                    onPressed: () async {
                      if (nameCtrl.text.trim().isEmpty) {
                        await OnDemandUI.showStatusDialog(
                          context: sheetCtx,
                          title: isArabic ? 'تنبيه' : 'Notice',
                          message: isArabic
                              ? 'برجاء إدخال اسم المنتج'
                              : 'Please enter product name',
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

                      if (existing == null && selectedSupplierId.isNotEmpty) {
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
                        images: imgUrl.isNotEmpty ? [imgUrl] : const [],
                        variations: existing?.variations ?? const [],
                        barcodes: existing?.barcodes ?? const [],
                        supplierOffers: offers,
                        manualPriceOverride: manualOverride,
                        isFrozen: isFrozen,
                        isActive: existing?.isActive ?? true,
                        isArchived: existing?.isArchived ?? false,
                        totalSoldUnits: existing?.totalSoldUnits ?? 0,
                        totalReturnedUnits: existing?.totalReturnedUnits ?? 0,
                        uniqueBuyerIds: existing?.uniqueBuyerIds ?? const [],
                        totalNetProfitGenerated:
                        existing?.totalNetProfitGenerated ?? 0.0,
                        lastSyncedAt: now,
                        createdAt: existing?.createdAt ?? now,
                        updatedAt: now,
                      );

                      final ok = await cubit.saveProduct(model);
                      if (ok && sheetCtx.mounted) {
                        Navigator.of(sheetCtx).pop();
                      }
                    },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: OnDemandUI.brandOrange,
                      foregroundColor: OnDemandUI.navyBg,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    icon: const Icon(Icons.save_rounded),
                    label: Text(
                      isArabic ? 'حفظ المنتج' : 'Save Product',
                      style: const TextStyle(
                        fontFamily: OnDemandUI.fontFamily,
                        fontSize: 15,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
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
    imageCtrl.dispose();
    descCtrl.dispose();
    wholesaleCtrl.dispose();
    manualPriceCtrl.dispose();
    consignmentQtyCtrl.dispose();
  }

  /// نافذة إضافة/تعديل عرض مورد داخل نفس المنتج (Multi-Supplier)
  Future<void> _openAddOfferModal(OnDemandProductModel product) async {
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

    await OnDemandUI.showDarkModal<void>(
      context: context,
      title: isArabic
          ? 'إضافة / تحديث مورد — ${product.name}'
          : 'Add/Update Offer — ${product.name}',
      maxHeightFactor: 0.75,
      builder: (sheetCtx) {
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                OnDemandUI.buildModalSelectorField(
                  label: isArabic ? 'اختر المورد' : 'Select Supplier',
                  valueText: supplierName,
                  icon: Icons.storefront_rounded,
                  onTap: () async {
                    final picked = await OnDemandUI.showOptionPickerModal<
                        OnDemandSupplierModel>(
                      context: sheetCtx,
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
                    if (picked != null) {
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
                    color: OnDemandUI.brandOrange,
                    fontSize: 15,
                    fontWeight: FontWeight.bold,
                  ),
                  decoration: OnDemandUI.fieldDecoration(
                    isArabic ? 'سعر الجملة لدى هذا المورد (ج) *' : 'Wholesale *',
                    prefixIcon: Icons.price_change_rounded,
                  ),
                ),
                const SizedBox(height: 10),
                Container(
                  decoration: BoxDecoration(
                    color: OnDemandUI.cardPetrol,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: OnDemandUI.borderPetrol),
                  ),
                  child: SwitchListTile(
                    dense: true,
                    title: Text(
                      isArabic ? 'بضاعة أمانة فورية' : 'Instant Consignment',
                      style: const TextStyle(
                        fontFamily: OnDemandUI.fontFamily,
                        color: Colors.white,
                        fontSize: 13,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    value: isConsignment,
                    activeThumbColor: OnDemandUI.successGreen,
                    activeTrackColor:
                    OnDemandUI.successGreen.withValues(alpha: 0.35),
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
                      color: OnDemandUI.successGreen,
                      fontWeight: FontWeight.bold,
                    ),
                    decoration: OnDemandUI.fieldDecoration(
                      isArabic ? 'كمية الأمانة' : 'Consignment Qty',
                    ),
                  ),
                ],
                const SizedBox(height: 16),
                SizedBox(
                  height: 48,
                  child: ElevatedButton.icon(
                    onPressed: () async {
                      final w = odParseDouble(priceCtrl.text);
                      if (w <= 0) {
                        await OnDemandUI.showStatusDialog(
                          context: sheetCtx,
                          title: isArabic ? 'تنبيه' : 'Notice',
                          message: isArabic
                              ? 'برجاء إدخال سعر جملة صحيح'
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
                      if (ok && sheetCtx.mounted) {
                        Navigator.of(sheetCtx).pop();
                      }
                    },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: OnDemandUI.brandOrange,
                      foregroundColor: OnDemandUI.navyBg,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    icon: const Icon(Icons.merge_rounded),
                    label: Text(
                      isArabic ? 'حفظ العرض في المنتج' : 'Save Supplier Offer',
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
      },
    );

    priceCtrl.dispose();
    qtyCtrl.dispose();
  }

  /// نافذة إدارة الأمانة السريعة لمنتج قائم
  Future<void> _openConsignmentModal(OnDemandProductModel product) async {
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

    await OnDemandUI.showDarkModal<void>(
      context: context,
      title: isArabic
          ? 'بضاعة أمانة — ${product.name}'
          : 'Consignment — ${product.name}',
      maxHeightFactor: 0.72,
      builder: (sheetCtx) {
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (product.supplierOffers.isNotEmpty) ...[
                  OnDemandUI.buildModalSelectorField(
                    label: isArabic
                        ? 'المورد صاحب الأمانة'
                        : 'Consignment Supplier',
                    valueText: supplierName,
                    icon: Icons.storefront_rounded,
                    onTap: () async {
                      final picked = await OnDemandUI.showOptionPickerModal<
                          SupplierOfferModel>(
                        context: sheetCtx,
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
                      if (picked != null) {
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
                    color: OnDemandUI.cardPetrol,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: OnDemandUI.borderPetrol),
                  ),
                  child: SwitchListTile(
                    dense: true,
                    title: Text(
                      isArabic
                          ? 'تفعيل وضع الأمانة (شحن فوري)'
                          : 'Enable Consignment (Instant)',
                      style: const TextStyle(
                        fontFamily: OnDemandUI.fontFamily,
                        color: Colors.white,
                        fontSize: 13,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    value: isConsignment,
                    activeThumbColor: OnDemandUI.successGreen,
                    activeTrackColor:
                    OnDemandUI.successGreen.withValues(alpha: 0.35),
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
                      color: OnDemandUI.successGreen,
                      fontSize: 15,
                      fontWeight: FontWeight.bold,
                    ),
                    decoration: OnDemandUI.fieldDecoration(
                      isArabic ? 'الكمية المتاحة أمانة' : 'Consignment Qty',
                      prefixIcon: Icons.inventory_rounded,
                    ),
                  ),
                ],
                const SizedBox(height: 16),
                SizedBox(
                  height: 48,
                  child: ElevatedButton.icon(
                    onPressed: () async {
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
                      if (ok && sheetCtx.mounted) {
                        Navigator.of(sheetCtx).pop();
                      }
                    },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: OnDemandUI.successGreen,
                      foregroundColor: OnDemandUI.navyBg,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    icon: const Icon(Icons.check_circle_rounded),
                    label: Text(
                      isArabic ? 'تحديث رصيد الأمانة' : 'Save Consignment',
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
      },
    );

    qtyCtrl.dispose();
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
            backgroundColor: OnDemandUI.navyBg,
            appBar: OnDemandUI.buildAppBar(
              context,
              title: context.tr(
                'كتالوج التوريد والأمانة ومختبر 80/20',
                'On-Demand Catalog & Lab',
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
                          color: OnDemandUI.infoCyan.withValues(alpha: 0.6),
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.hourglass_bottom_rounded,
                            size: 16,
                            color: OnDemandUI.infoCyan,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            context.tr('فحص TTL', 'TTL Sweep'),
                            style: const TextStyle(
                              fontFamily: OnDemandUI.fontFamily,
                              fontSize: 11,
                              fontWeight: FontWeight.bold,
                              color: OnDemandUI.infoCyan,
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
                            'ابحث بالمنتج أو الماركة أو الموديل أو القسم...',
                            'Search product, brand, model, or category...',
                          ),
                          prefixIcon: Icons.search_rounded,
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
                              color: OnDemandUI.brandOrange,
                            ),
                            const SizedBox(width: 8),
                            _tabChip(
                              id: 'consignment',
                              label: isArabic ? 'أمانة فورية' : 'Consignment',
                              color: OnDemandUI.successGreen,
                            ),
                            const SizedBox(width: 8),
                            _tabChip(
                              id: 'frozen',
                              label: isArabic
                                  ? 'مجمد (${context.fmtNum(state.frozenProductsCount)})'
                                  : 'Frozen (${state.frozenProductsCount})',
                              color: OnDemandUI.dangerRed,
                            ),
                            const SizedBox(width: 8),
                            _tabChip(
                              id: 'lab_80_20',
                              label: isArabic
                                  ? 'مختبر 80/20 (${context.fmtNum(state.graduationCandidateProducts.length)})'
                                  : 'Lab 80/20 (${state.graduationCandidateProducts.length})',
                              color: OnDemandUI.infoCyan,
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
                        color: Colors.white60,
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
              foregroundColor: OnDemandUI.navyBg,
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
    );
  }

  Widget _tabChip({
    required String id,
    required String label,
    required Color color,
  }) {
    final selected = _selectedTab == id;
    return InkWell(
      onTap: () => setState(() => _selectedTab = id),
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

    Color statusColor = OnDemandUI.brandOrange;
    if (status == OnDemandAvailabilityStatus.consignmentInstant) {
      statusColor = OnDemandUI.successGreen;
    } else if (status == OnDemandAvailabilityStatus.frozen ||
        status == OnDemandAvailabilityStatus.unavailable) {
      statusColor = OnDemandUI.dangerRed;
    } else if (status == OnDemandAvailabilityStatus.needsCheck) {
      statusColor = OnDemandUI.warningAmber;
    }

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: OnDemandUI.cardPetrol,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isQualified8020
              ? OnDemandUI.infoCyan.withValues(alpha: 0.75)
              : OnDemandUI.borderPetrol,
          width: 1.2,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(12),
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
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      product.name,
                      style: const TextStyle(
                        fontFamily: OnDemandUI.fontFamily,
                        color: Colors.white,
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
                        color: Colors.white60,
                        fontSize: 11.5,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      children: [
                        _pill(status.label(isArabic), statusColor),
                        _pill(
                          isArabic
                              ? '${context.fmtNum(product.supplierOffers.length)} مورد'
                              : '${product.supplierOffers.length} suppliers',
                          OnDemandUI.brandOrange,
                        ),
                        if (isQualified8020)
                          _pill(
                            isArabic ? 'مرشح للشراء 80/20' : '80/20 Candidate',
                            OnDemandUI.infoCyan,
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
              color: OnDemandUI.navyBg,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: OnDemandUI.borderPetrol),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  isArabic
                      ? 'البيع: ${OnDemandUI.formatMoney(context, sellPrice)}'
                      : 'Sell: ${OnDemandUI.formatMoney(context, sellPrice)}',
                  style: const TextStyle(
                    fontFamily: OnDemandUI.fontFamily,
                    color: OnDemandUI.successGreen,
                    fontSize: 13,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                Text(
                  best != null
                      ? (isArabic
                      ? 'الأفضل: ${best.supplierName} (${OnDemandUI.formatMoney(context, best.wholesalePrice)})'
                      : 'Best: ${best.supplierName}')
                      : (isArabic ? 'لا يوجد مورد نشط' : 'No active offer'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontFamily: OnDemandUI.fontFamily,
                    color: Colors.white70,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
          if (product.totalSoldUnits > 0) ...[
            const SizedBox(height: 6),
            Text(
              isArabic
                  ? 'مباع: ${context.fmtNum(product.totalSoldUnits)} • عملاء: ${context.fmtNum(product.uniqueBuyerIds.length)} • مرتجع: ${context.fmtNum(_cleanNum(product.returnRatePercent))}% • صافي ربح: ${OnDemandUI.formatMoney(context, product.totalNetProfitGenerated)}'
                  : 'Sold: ${product.totalSoldUnits} • Buyers: ${product.uniqueBuyerIds.length} • Net Profit: ${OnDemandUI.formatMoney(context, product.totalNetProfitGenerated)}',
              style: const TextStyle(
                fontFamily: OnDemandUI.fontFamily,
                color: Colors.white60,
                fontSize: 11,
              ),
            ),
          ],
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => _openAddOfferModal(product),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: OnDemandUI.brandOrange,
                    side: const BorderSide(color: OnDemandUI.borderPetrol),
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  icon: const Icon(Icons.add_link_rounded, size: 17),
                  label: Text(
                    isArabic ? 'مورد / سعر' : 'Offer',
                    style: const TextStyle(
                      fontFamily: OnDemandUI.fontFamily,
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => _openConsignmentModal(product),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: OnDemandUI.successGreen,
                    side: const BorderSide(color: OnDemandUI.borderPetrol),
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  icon: const Icon(Icons.inventory_rounded, size: 17),
                  label: Text(
                    isArabic ? 'الأمانة' : 'Consign',
                    style: const TextStyle(
                      fontFamily: OnDemandUI.fontFamily,
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ),
              IconButton(
                onPressed: state.isBusy
                    ? null
                    : () => cubit.toggleProductFreeze(
                  product.id,
                  !product.isFrozen,
                ),
                icon: Icon(
                  product.isFrozen
                      ? Icons.play_arrow_rounded
                      : Icons.pause_rounded,
                  color: product.isFrozen
                      ? OnDemandUI.successGreen
                      : OnDemandUI.warningAmber,
                  size: 20,
                ),
              ),
              IconButton(
                onPressed: () => _openProductFormModal(existing: product),
                icon: const Icon(
                  Icons.edit_rounded,
                  color: OnDemandUI.brandOrange,
                  size: 20,
                ),
              ),
              IconButton(
                onPressed:
                state.isBusy ? null : () => cubit.archiveProduct(product.id),
                icon: const Icon(
                  Icons.archive_outlined,
                  color: Colors.white54,
                  size: 20,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _thumbFallback() {
    return Container(
      width: 68,
      height: 68,
      color: OnDemandUI.navyBg,
      child: const Icon(
        Icons.devices_other_rounded,
        color: OnDemandUI.brandOrange,
        size: 26,
      ),
    );
  }

  Widget _pill(String text, Color color) {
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