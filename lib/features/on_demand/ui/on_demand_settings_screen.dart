import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:ecommerce_core_app/core/localization/locale_cubit.dart';
import 'package:ecommerce_core_app/features/on_demand/core/on_demand_ui.dart';
import 'package:ecommerce_core_app/features/on_demand/data/models/on_demand_config_model.dart';
import 'package:ecommerce_core_app/features/on_demand/logic/on_demand_cubit.dart';
import 'package:ecommerce_core_app/features/on_demand/logic/on_demand_state.dart';

typedef _TtlMap = Map<String, int>;

class OnDemandSettingsScreen extends StatefulWidget {
  const OnDemandSettingsScreen({super.key});

  @override
  State<OnDemandSettingsScreen> createState() => _OnDemandSettingsScreenState();
}

class _OnDemandSettingsScreenState extends State<OnDemandSettingsScreen> {
  final _slaController = TextEditingController();
  final _defaultTtlController = TextEditingController();
  final _sanityPercentController = TextEditingController();
  final _aiConfidenceController = TextEditingController();
  final _marginGuardrailController = TextEditingController();
  final _runnerFeeController = TextEditingController();
  final _consignmentAlertController = TextEditingController();
  final _gradBuyersController = TextEditingController();
  final _gradSoldController = TextEditingController();
  final _gradReturnRateController = TextEditingController();
  final _botUsernameController = TextEditingController();
  final _adminChatIdController = TextEditingController();
  final _magicLinkUrlController = TextEditingController();
  final _simulatorWholesaleController = TextEditingController(text: '1000');

  // متحكمات إعدادات الظهور على الهوم والشارات
  final _orderLimitController = TextEditingController();
  final _consignBadgeArController = TextEditingController();
  final _consignBadgeEnController = TextEditingController();
  final _onDemandBadgeArController = TextEditingController();
  final _onDemandBadgeEnController = TextEditingController();

  late bool _isModuleEnabled;
  late bool _autoApplySafePriceUpdates;
  late bool _autoFreezeDisappearedItems;
  late bool _whatsappFallbackEnabled;
  late bool _showOnDemandInHome;
  late bool _mergeOnDemandCategoriesInHome;
  late bool _showOnDemandBadgeOnHomeCard;
  late String _consignmentBadgeColorHex;
  late String _onDemandBadgeColorHex;

  late List<PricingTierModel> _pricingTiers;
  late _TtlMap _categoryTtlHours;
  late DateTime _lastUpdatedAt;

  int _lastHandledNonce = -1;

  static final TextInputFormatter _decimalFormatter =
  FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d{0,2}'));

  static const List<String> _badgePresetHexes = [
    '#0B1E3F', // كحلي
    '#FF9F0A', // برتقالي
    '#15803D', // أخضر
    '#0284C7', // أزرق
    '#B91C1C', // أحمر
    '#7C3AED', // بنفسجي
  ];

  @override
  void initState() {
    super.initState();
    final config = context.read<OnDemandCubit>().state.config;
    _lastHandledNonce = context.read<OnDemandCubit>().state.feedbackNonce;
    _populateFromConfig(config);
  }

  void _populateFromConfig(OnDemandConfigModel config) {
    _isModuleEnabled = config.isModuleEnabled;
    _autoApplySafePriceUpdates = config.autoApplySafePriceUpdates;
    _autoFreezeDisappearedItems = config.autoFreezeDisappearedItems;
    _whatsappFallbackEnabled = config.whatsappFallbackEnabled;
    _showOnDemandInHome = config.showOnDemandInHome;
    _mergeOnDemandCategoriesInHome = config.mergeOnDemandCategoriesInHome;
    _showOnDemandBadgeOnHomeCard = config.showOnDemandBadgeOnHomeCard;
    _consignmentBadgeColorHex = config.consignmentBadgeColorHex;
    _onDemandBadgeColorHex = config.onDemandBadgeColorHex;

    _pricingTiers = List<PricingTierModel>.from(config.pricingTiers);
    _categoryTtlHours = _TtlMap.from(config.categoryTtlHours);
    _lastUpdatedAt = config.updatedAt;

    _slaController.text = config.supplierSlaMinutes.toString();
    _defaultTtlController.text = config.defaultTtlHours.toString();
    _sanityPercentController.text =
        _cleanNum(config.priceSanityMaxChangePercent);
    _aiConfidenceController.text =
        (config.aiConfidenceThreshold * 100).round().toString();
    _marginGuardrailController.text = _cleanNum(config.minMarginGuardrailEgp);
    _runnerFeeController.text = _cleanNum(config.defaultRunnerFeeEgp);
    _consignmentAlertController.text = config.consignmentAlertDays.toString();
    _gradBuyersController.text = config.graduationMinUniqueBuyers.toString();
    _gradSoldController.text = config.graduationMinTotalSold.toString();
    _gradReturnRateController.text =
        _cleanNum(config.graduationMaxReturnRatePercent);
    _botUsernameController.text = config.telegramBotUsername;
    _adminChatIdController.text = config.telegramAdminChatId;
    _magicLinkUrlController.text = config.magicLinkBaseUrl;

    _orderLimitController.text = config.defaultOnDemandOrderLimit.toString();
    _consignBadgeArController.text = config.consignmentBadgeAr;
    _consignBadgeEnController.text = config.consignmentBadgeEn;
    _onDemandBadgeArController.text = config.onDemandBadgeAr;
    _onDemandBadgeEnController.text = config.onDemandBadgeEn;
  }

  String _cleanNum(double value) {
    return odRoundMoney(value)
        .toStringAsFixed(2)
        .replaceAll(RegExp(r'\.00$'), '');
  }

  void _disposeControllersSafe(List<TextEditingController> ctrls) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      for (final c in ctrls) {
        c.dispose();
      }
    });
  }

  @override
  void dispose() {
    _slaController.dispose();
    _defaultTtlController.dispose();
    _sanityPercentController.dispose();
    _aiConfidenceController.dispose();
    _marginGuardrailController.dispose();
    _runnerFeeController.dispose();
    _consignmentAlertController.dispose();
    _gradBuyersController.dispose();
    _gradSoldController.dispose();
    _gradReturnRateController.dispose();
    _botUsernameController.dispose();
    _adminChatIdController.dispose();
    _magicLinkUrlController.dispose();
    _simulatorWholesaleController.dispose();
    _orderLimitController.dispose();
    _consignBadgeArController.dispose();
    _consignBadgeEnController.dispose();
    _onDemandBadgeArController.dispose();
    _onDemandBadgeEnController.dispose();
    super.dispose();
  }

  OnDemandConfigModel _buildDraftConfig() {
    final sortedTiers = List<PricingTierModel>.from(_pricingTiers)
      ..sort((a, b) => a.minWholesale.compareTo(b.minWholesale));

    final int confidenceInt =
    odParseInt(_aiConfidenceController.text, defaultValue: 85)
        .clamp(50, 99);

    return OnDemandConfigModel(
      isModuleEnabled: _isModuleEnabled,
      pricingTiers: sortedTiers,
      categoryTtlHours: _TtlMap.from(_categoryTtlHours),
      defaultTtlHours:
      odParseInt(_defaultTtlController.text, defaultValue: 72)
          .clamp(6, 720),
      supplierSlaMinutes:
      odParseInt(_slaController.text, defaultValue: 25).clamp(5, 240),
      priceSanityMaxChangePercent: odParseDouble(
        _sanityPercentController.text,
        defaultValue: 25.0,
      ).clamp(5.0, 200.0).toDouble(),
      aiConfidenceThreshold: confidenceInt / 100.0,
      autoApplySafePriceUpdates: _autoApplySafePriceUpdates,
      autoFreezeDisappearedItems: _autoFreezeDisappearedItems,
      minMarginGuardrailEgp: odParseDouble(
        _marginGuardrailController.text,
        defaultValue: 50.0,
      ).clamp(0.0, 100000.0).toDouble(),
      defaultRunnerFeeEgp: odParseDouble(
        _runnerFeeController.text,
        defaultValue: 35.0,
      ).clamp(0.0, 5000.0).toDouble(),
      consignmentAlertDays:
      odParseInt(_consignmentAlertController.text, defaultValue: 25)
          .clamp(5, 90),
      graduationMinUniqueBuyers:
      odParseInt(_gradBuyersController.text, defaultValue: 3).clamp(1, 100),
      graduationMinTotalSold:
      odParseInt(_gradSoldController.text, defaultValue: 5).clamp(1, 500),
      graduationMaxReturnRatePercent: odParseDouble(
        _gradReturnRateController.text,
        defaultValue: 10.0,
      ).clamp(0.0, 100.0).toDouble(),
      telegramBotUsername:
      _botUsernameController.text.trim().replaceAll('@', ''),
      telegramAdminChatId: _adminChatIdController.text.trim(),
      magicLinkBaseUrl: _magicLinkUrlController.text.trim(),
      whatsappFallbackEnabled: _whatsappFallbackEnabled,
      showOnDemandInHome: _showOnDemandInHome,
      mergeOnDemandCategoriesInHome: _mergeOnDemandCategoriesInHome,
      defaultOnDemandOrderLimit:
      odParseInt(_orderLimitController.text, defaultValue: 5).clamp(1, 99),
      showOnDemandBadgeOnHomeCard: _showOnDemandBadgeOnHomeCard,
      consignmentBadgeAr: _consignBadgeArController.text.trim().isNotEmpty
          ? _consignBadgeArController.text.trim()
          : 'شحن فوري',
      consignmentBadgeEn: _consignBadgeEnController.text.trim().isNotEmpty
          ? _consignBadgeEnController.text.trim()
          : 'Instant Ship',
      onDemandBadgeAr: _onDemandBadgeArController.text.trim().isNotEmpty
          ? _onDemandBadgeArController.text.trim()
          : 'توفير ٢٤-٤٨ ساعة',
      onDemandBadgeEn: _onDemandBadgeEnController.text.trim().isNotEmpty
          ? _onDemandBadgeEnController.text.trim()
          : 'Ships in 24-48h',
      consignmentBadgeColorHex: _consignmentBadgeColorHex,
      onDemandBadgeColorHex: _onDemandBadgeColorHex,
      updatedAt: DateTime.now(),
    );
  }

  Future<void> _saveSettings() async {
    FocusScope.of(context).unfocus();
    if (_pricingTiers.isEmpty) {
      await OnDemandUI.showStatusDialog(
        context: context,
        title: context.tr('تنبيه', 'Notice'),
        message: context.tr(
          'يجب وجود شريحة تسعير واحدة على الأقل',
          'At least one pricing tier is required',
        ),
        isError: true,
      );
      return;
    }

    final draft = _buildDraftConfig();
    final saved = await context.read<OnDemandCubit>().saveConfig(draft);
    if (saved && mounted) {
      setState(() {
        _pricingTiers = draft.pricingTiers;
        _lastUpdatedAt = draft.updatedAt;
      });
    }
  }

  Future<void> _confirmResetDefaults() async {
    FocusScope.of(context).unfocus();
    final bool isArabic = context.isArabicRead;
    final confirmed = await OnDemandUI.showDarkModal<bool>(
      context: context,
      title: isArabic ? 'استعادة الإعدادات الافتراضية' : 'Restore Defaults',
      maxHeightFactor: 0.45,
      builder: (sheetCtx) {
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              isArabic
                  ? 'هل تريد استعادة جميع شرائح التسعير والمهل الزمنية للقيم الافتراضية المقترحة؟ (لن يتم الحفظ إلا بعد الضغط على زر الحفظ)'
                  : 'Restore all pricing tiers and thresholds to defaults? (Changes are applied only when you save)',
              style: const TextStyle(
                fontFamily: OnDemandUI.fontFamily,
                color: Colors.white70,
                fontSize: 13.5,
                height: 1.5,
              ),
            ),
            const SizedBox(height: 18),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => Navigator.of(sheetCtx).pop(false),
                    style: OutlinedButton.styleFrom(
                      side: const BorderSide(color: OnDemandUI.borderPetrol),
                      foregroundColor: Colors.white,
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
                  child: ElevatedButton(
                    onPressed: () => Navigator.of(sheetCtx).pop(true),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: OnDemandUI.brandOrange,
                      foregroundColor: OnDemandUI.navyBg,
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    child: Text(
                      isArabic ? 'نعم، استعادة' : 'Yes, Restore',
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

    if (confirmed == true && mounted) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        setState(() {
          _populateFromConfig(OnDemandConfigModel.defaults());
        });
      });
    }
  }

  Future<void> _openPricingTierModal({
    PricingTierModel? existing,
    int? index,
  }) async {
    FocusScope.of(context).unfocus();
    final bool isArabic = context.isArabicRead;
    final minCtrl = TextEditingController(
      text: existing != null ? _cleanNum(existing.minWholesale) : '0',
    );
    final maxCtrl = TextEditingController(
      text: existing?.maxWholesale != null
          ? _cleanNum(existing!.maxWholesale!)
          : '',
    );
    final percentCtrl = TextEditingController(
      text: existing != null ? _cleanNum(existing.profitPercent) : '12',
    );
    final floorCtrl = TextEditingController(
      text: existing != null ? _cleanNum(existing.minProfitFloorEgp) : '75',
    );
    final roundCtrl = TextEditingController(
      text: existing != null ? _cleanNum(existing.roundingStepEgp) : '5',
    );
    bool isOpenEnded = existing != null && existing.maxWholesale == null;
    String? validationError;

    final result = await OnDemandUI.showDarkModal<PricingTierModel>(
      context: context,
      title: existing == null
          ? (isArabic ? 'إضافة شريحة تسعير جديدة' : 'Add Pricing Tier')
          : (isArabic ? 'تعديل شريحة التسعير' : 'Edit Pricing Tier'),
      builder: (sheetCtx) {
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: minCtrl,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        inputFormatters: [_decimalFormatter],
                        style: const TextStyle(
                          fontFamily: OnDemandUI.fontFamily,
                          color: Colors.white,
                        ),
                        decoration: OnDemandUI.fieldDecoration(
                          isArabic ? 'من سعر جملة (ج)' : 'Min Wholesale',
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextField(
                        controller: maxCtrl,
                        enabled: !isOpenEnded,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        inputFormatters: [_decimalFormatter],
                        style: TextStyle(
                          fontFamily: OnDemandUI.fontFamily,
                          color: isOpenEnded ? Colors.white38 : Colors.white,
                        ),
                        decoration: OnDemandUI.fieldDecoration(
                          isArabic ? 'إلى سعر جملة (ج)' : 'Max Wholesale',
                          hint: isOpenEnded
                              ? (isArabic ? 'بلا حد أقصى' : 'No limit')
                              : null,
                        ),
                      ),
                    ),
                  ],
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
                      isArabic
                          ? 'شريحة مفتوحة (إلى ما لا نهاية)'
                          : 'Open-ended tier (No upper limit)',
                      style: const TextStyle(
                        fontFamily: OnDemandUI.fontFamily,
                        color: Colors.white,
                        fontSize: 13,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    value: isOpenEnded,
                    activeThumbColor: OnDemandUI.brandOrange,
                    activeTrackColor:
                    OnDemandUI.brandOrange.withValues(alpha: 0.35),
                    onChanged: (val) {
                      setModalState(() {
                        isOpenEnded = val;
                        validationError = null;
                        if (val) maxCtrl.clear();
                      });
                    },
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: percentCtrl,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        inputFormatters: [_decimalFormatter],
                        style: const TextStyle(
                          fontFamily: OnDemandUI.fontFamily,
                          color: OnDemandUI.brandOrange,
                          fontWeight: FontWeight.bold,
                        ),
                        decoration: OnDemandUI.fieldDecoration(
                          isArabic ? 'نسبة الربح %' : 'Profit %',
                          prefixIcon: Icons.percent_rounded,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextField(
                        controller: floorCtrl,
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
                          isArabic ? 'حد أدنى للربح (ج)' : 'Min Profit (EGP)',
                          prefixIcon: Icons.shield_outlined,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: roundCtrl,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  inputFormatters: [_decimalFormatter],
                  style: const TextStyle(
                    fontFamily: OnDemandUI.fontFamily,
                    color: Colors.white,
                  ),
                  decoration: OnDemandUI.fieldDecoration(
                    isArabic
                        ? 'التقريب لأعلى لأقرب (ج) — مثال 5 أو 10'
                        : 'Round Up Step (EGP) — e.g. 5 or 10',
                    prefixIcon: Icons.trending_up_rounded,
                  ),
                ),
                if (validationError != null) ...[
                  const SizedBox(height: 10),
                  Text(
                    validationError!,
                    style: const TextStyle(
                      fontFamily: OnDemandUI.fontFamily,
                      color: OnDemandUI.dangerRed,
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ],
                const SizedBox(height: 18),
                SizedBox(
                  height: 48,
                  child: ElevatedButton.icon(
                    onPressed: () {
                      final minW = odParseDouble(minCtrl.text);
                      final double? maxW =
                      isOpenEnded || maxCtrl.text.trim().isEmpty
                          ? null
                          : odParseDouble(maxCtrl.text);
                      if (maxW != null && maxW < minW) {
                        setModalState(() {
                          validationError = isArabic
                              ? 'الحد الأقصى يجب أن يكون أكبر من أو يساوي الحد الأدنى'
                              : 'Max wholesale must be >= Min wholesale';
                        });
                        return;
                      }
                      final tier = PricingTierModel(
                        id: existing?.id ??
                            'tier_${DateTime.now().millisecondsSinceEpoch}',
                        minWholesale: minW,
                        maxWholesale: maxW,
                        profitPercent: odParseDouble(
                          percentCtrl.text,
                          defaultValue: 12.0,
                        ),
                        minProfitFloorEgp: odParseDouble(
                          floorCtrl.text,
                          defaultValue: 50.0,
                        ),
                        roundingStepEgp: odParseDouble(
                          roundCtrl.text,
                          defaultValue: 5.0,
                        ),
                      );
                      FocusScope.of(sheetCtx).unfocus();
                      Navigator.of(sheetCtx).pop(tier);
                    },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: OnDemandUI.brandOrange,
                      foregroundColor: OnDemandUI.navyBg,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    icon: const Icon(Icons.check_rounded),
                    label: Text(
                      isArabic ? 'اعتماد الشريحة' : 'Apply Tier',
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

    _disposeControllersSafe([
      minCtrl,
      maxCtrl,
      percentCtrl,
      floorCtrl,
      roundCtrl,
    ]);

    if (result != null && mounted) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        setState(() {
          if (index != null && index >= 0 && index < _pricingTiers.length) {
            _pricingTiers[index] = result;
          } else {
            _pricingTiers.add(result);
          }
          _pricingTiers.sort((a, b) => a.minWholesale.compareTo(b.minWholesale));
        });
      });
    }
  }

  Future<void> _openCategoryTtlModal() async {
    FocusScope.of(context).unfocus();
    final bool isArabic = context.isArabicRead;
    final Map<String, TextEditingController> controllers = {};
    final int fallbackTtl =
    odParseInt(_defaultTtlController.text, defaultValue: 72);

    for (final cat in OnDemandTaxonomy.mainCategories) {
      final hours = _categoryTtlHours[cat] ?? fallbackTtl;
      controllers[cat] = TextEditingController(text: hours.toString());
    }

    final savedMap = await OnDemandUI.showDarkModal<_TtlMap>(
      context: context,
      title: isArabic
          ? 'صلاحية الكتالوج المتدرجة حسب القسم (بالساعات)'
          : 'Tiered Category TTL (Hours)',
      maxHeightFactor: 0.85,
      builder: (sheetCtx) {
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              isArabic
                  ? 'حدد عدد الساعات المسموح ببقاء المنتج "متاح" خلالها بدون تحديث من المورد قبل تجميده تلقائياً (مثال: 48 للابتوبات، 336 للكابلات).'
                  : 'Set how many hours a product stays available without supplier sync before auto-freezing.',
              style: const TextStyle(
                fontFamily: OnDemandUI.fontFamily,
                color: Colors.white60,
                fontSize: 12,
                height: 1.5,
              ),
            ),
            const SizedBox(height: 14),
            ...OnDemandTaxonomy.mainCategories.map((cat) {
              return Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Row(
                  children: [
                    Expanded(
                      flex: 3,
                      child: Text(
                        cat,
                        style: const TextStyle(
                          fontFamily: OnDemandUI.fontFamily,
                          color: Colors.white,
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      flex: 2,
                      child: TextField(
                        controller: controllers[cat],
                        textAlign: TextAlign.center,
                        keyboardType: TextInputType.number,
                        inputFormatters: [
                          FilteringTextInputFormatter.digitsOnly,
                        ],
                        style: const TextStyle(
                          fontFamily: OnDemandUI.fontFamily,
                          color: OnDemandUI.brandOrange,
                          fontWeight: FontWeight.bold,
                        ),
                        decoration: OnDemandUI.fieldDecoration(
                          isArabic ? 'ساعة' : 'Hours',
                        ),
                      ),
                    ),
                  ],
                ),
              );
            }),
            const SizedBox(height: 12),
            SizedBox(
              height: 48,
              child: ElevatedButton.icon(
                onPressed: () {
                  final _TtlMap nextMap = {};
                  controllers.forEach((cat, ctrl) {
                    nextMap[cat] =
                        odParseInt(ctrl.text, defaultValue: fallbackTtl)
                            .clamp(6, 720);
                  });
                  FocusScope.of(sheetCtx).unfocus();
                  Navigator.of(sheetCtx).pop(nextMap);
                },
                style: ElevatedButton.styleFrom(
                  backgroundColor: OnDemandUI.brandOrange,
                  foregroundColor: OnDemandUI.navyBg,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                icon: const Icon(Icons.check_rounded),
                label: Text(
                  isArabic ? 'تطبيق الصلاحيات' : 'Apply TTL Rules',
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

    _disposeControllersSafe(controllers.values.toList());

    if (savedMap != null && mounted) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        setState(() {
          _categoryTtlHours = savedMap;
        });
      });
    }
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
                title: isArabic ? 'تعذر الحفظ' : 'Action Failed',
                message: state.errorMessage,
                isError: true,
              );
              context.read<OnDemandCubit>().clearFeedback();
            } else if (state.successMessage != null &&
                state.successMessage!.isNotEmpty) {
              OnDemandUI.showStatusDialog(
                context: context,
                title: isArabic ? 'تم الحفظ بنجاح' : 'Saved Successfully',
                message: state.successMessage,
              );
              context.read<OnDemandCubit>().clearFeedback();
            }
          }
        },
        builder: (context, state) {
          final draftForSim = _buildDraftConfig();
          final simWholesale = odParseDouble(_simulatorWholesaleController.text);
          final simSelling = draftForSim.calculateSellingPrice(simWholesale);
          final simProfit = odRoundMoney(simSelling - simWholesale);

          return Scaffold(
            backgroundColor: OnDemandUI.navyBg,
            appBar: OnDemandUI.buildAppBar(
              context,
              title: context.tr(
                'إعدادات التوريد والأتمتة (صفر ثوابت)',
                'On-Demand & Automation Settings',
              ),
            ),
            body: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 28),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _buildHeaderKillSwitchCard(context),
                  const SizedBox(height: 16),

                  // قسم التحكم الكامل بالظهور على الهوم والشارات والألوان
                  _buildSectionCard(
                    title: context.tr(
                      'الظهور على المتجر الرئيسي والشارات (صفر ثوابت)',
                      'Home Storefront & Badges',
                    ),
                    icon: Icons.storefront_rounded,
                    children: [
                      _buildSwitchTile(
                        title: context.tr(
                          'إظهار منتجات التوريد والأمانة في الهوم',
                          'Show On-Demand Products in Home',
                        ),
                        subtitle: context.tr(
                          'أي منتج معتمد يظهر فوراً للعملاء ويختفي عند التجميد',
                          'Approved products appear live on Home',
                        ),
                        value: _showOnDemandInHome,
                        onChanged: (v) =>
                            setState(() => _showOnDemandInHome = v),
                      ),
                      const SizedBox(height: 8),
                      _buildSwitchTile(
                        title: context.tr(
                          'دمج أقسام التوريد في شريط «تسوق حسب القسم»',
                          'Merge On-Demand Categories in Home',
                        ),
                        subtitle: context.tr(
                          'إضافة أقسام منتجات التوريد النشطة تلقائياً لأقسام الهوم',
                          'Auto-include active on-demand categories',
                        ),
                        value: _mergeOnDemandCategoriesInHome,
                        onChanged: (v) =>
                            setState(() => _mergeOnDemandCategoriesInHome = v),
                      ),
                      const SizedBox(height: 8),
                      _buildSwitchTile(
                        title: context.tr(
                          'إظهار شارة التوفر على كارت المنتج',
                          'Show Availability Badge on Card',
                        ),
                        subtitle: context.tr(
                          'تمييز بضاعة الأمانة الفورية عن التوريد عند الطلب',
                          'Distinguish instant consignment vs on-demand',
                        ),
                        value: _showOnDemandBadgeOnHomeCard,
                        onChanged: (v) =>
                            setState(() => _showOnDemandBadgeOnHomeCard = v),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: _orderLimitController,
                        keyboardType: TextInputType.number,
                        inputFormatters: [
                          FilteringTextInputFormatter.digitsOnly,
                        ],
                        style: const TextStyle(
                          fontFamily: OnDemandUI.fontFamily,
                          color: OnDemandUI.brandOrange,
                          fontWeight: FontWeight.bold,
                        ),
                        decoration: OnDemandUI.fieldDecoration(
                          context.tr(
                            'أقصى كمية متاحة للطلب (لمنتجات التوريد)',
                            'Default Order Limit (On-Demand)',
                          ),
                          prefixIcon: Icons.shopping_bag_outlined,
                        ),
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: _consignBadgeArController,
                              style: const TextStyle(
                                fontFamily: OnDemandUI.fontFamily,
                                color: Colors.white,
                                fontSize: 12.5,
                              ),
                              decoration: OnDemandUI.fieldDecoration(
                                context.tr('شارة الأمانة (عربي)', 'Consign AR'),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: TextField(
                              controller: _consignBadgeEnController,
                              textDirection: TextDirection.ltr,
                              style: const TextStyle(
                                fontFamily: OnDemandUI.fontFamily,
                                color: Colors.white,
                                fontSize: 12.5,
                              ),
                              decoration: OnDemandUI.fieldDecoration(
                                context.tr('شارة الأمانة (EN)', 'Consign EN'),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      _buildColorHexPickerRow(
                        label: context.tr('لون شارة الأمانة:', 'Consign Color:'),
                        selectedHex: _consignmentBadgeColorHex,
                        onSelect: (hex) =>
                            setState(() => _consignmentBadgeColorHex = hex),
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: _onDemandBadgeArController,
                              style: const TextStyle(
                                fontFamily: OnDemandUI.fontFamily,
                                color: Colors.white,
                                fontSize: 12.5,
                              ),
                              decoration: OnDemandUI.fieldDecoration(
                                context.tr('شارة التوريد (عربي)', 'On-Demand AR'),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: TextField(
                              controller: _onDemandBadgeEnController,
                              textDirection: TextDirection.ltr,
                              style: const TextStyle(
                                fontFamily: OnDemandUI.fontFamily,
                                color: Colors.white,
                                fontSize: 12.5,
                              ),
                              decoration: OnDemandUI.fieldDecoration(
                                context.tr('شارة التوريد (EN)', 'On-Demand EN'),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      _buildColorHexPickerRow(
                        label: context.tr('لون شارة التوريد:', 'On-Demand Color:'),
                        selectedHex: _onDemandBadgeColorHex,
                        onSelect: (hex) =>
                            setState(() => _onDemandBadgeColorHex = hex),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),

                  _buildSectionCard(
                    title: context.tr(
                      'محرك التسعير التلقائي والحد الأدنى للربح',
                      'Auto-Pricing Tiers & Margin Floor',
                    ),
                    icon: Icons.calculate_rounded,
                    trailing: InkWell(
                      onTap: () => _openPricingTierModal(),
                      borderRadius: BorderRadius.circular(10),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: OnDemandUI.brandOrange.withValues(alpha: 0.16),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: OnDemandUI.brandOrange.withValues(alpha: 0.7),
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              Icons.add_rounded,
                              color: OnDemandUI.brandOrange,
                              size: 16,
                            ),
                            const SizedBox(width: 4),
                            Text(
                              context.tr('شريحة', 'Add Tier'),
                              style: const TextStyle(
                                fontFamily: OnDemandUI.fontFamily,
                                color: OnDemandUI.brandOrange,
                                fontSize: 12,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    children: [
                      ..._pricingTiers.asMap().entries.map((entry) {
                        final idx = entry.key;
                        final tier = entry.value;
                        final rangeText = tier.maxWholesale == null
                            ? '${context.fmtNum(_cleanNum(tier.minWholesale))}+'
                            : '${context.fmtNum(_cleanNum(tier.minWholesale))} - ${context.fmtNum(_cleanNum(tier.maxWholesale!))}';

                        return Container(
                          margin: const EdgeInsets.only(bottom: 10),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 10,
                          ),
                          decoration: BoxDecoration(
                            color: OnDemandUI.navyBg,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: OnDemandUI.borderPetrol),
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      context.tr(
                                        'جملة: $rangeText ج.م',
                                        'Wholesale: $rangeText EGP',
                                      ),
                                      style: const TextStyle(
                                        fontFamily: OnDemandUI.fontFamily,
                                        color: Colors.white,
                                        fontSize: 13,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                    const SizedBox(height: 4),
                                    Wrap(
                                      spacing: 8,
                                      runSpacing: 4,
                                      children: [
                                        _miniTag(
                                          '${context.fmtNum(_cleanNum(tier.profitPercent))}%',
                                          OnDemandUI.brandOrange,
                                        ),
                                        _miniTag(
                                          context.tr(
                                            'حد أدنى ${context.fmtNum(_cleanNum(tier.minProfitFloorEgp))} ج',
                                            'Min ${tier.minProfitFloorEgp} EGP',
                                          ),
                                          OnDemandUI.successGreen,
                                        ),
                                        _miniTag(
                                          context.tr(
                                            'تقريب ${context.fmtNum(_cleanNum(tier.roundingStepEgp))}',
                                            'Step ${tier.roundingStepEgp}',
                                          ),
                                          OnDemandUI.infoCyan,
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                              IconButton(
                                onPressed: () => _openPricingTierModal(
                                  existing: tier,
                                  index: idx,
                                ),
                                icon: const Icon(
                                  Icons.edit_rounded,
                                  color: OnDemandUI.brandOrange,
                                  size: 20,
                                ),
                              ),
                              if (_pricingTiers.length > 1)
                                IconButton(
                                  onPressed: () {
                                    setState(() => _pricingTiers.removeAt(idx));
                                  },
                                  icon: const Icon(
                                    Icons.delete_outline_rounded,
                                    color: OnDemandUI.dangerRed,
                                    size: 20,
                                  ),
                                ),
                            ],
                          ),
                        );
                      }),
                      const SizedBox(height: 6),
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          gradient: const LinearGradient(
                            colors: [
                              OnDemandUI.petrolMid,
                              OnDemandUI.cardPetrol,
                            ],
                          ),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: OnDemandUI.brandOrange.withValues(alpha: 0.45),
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              context.tr(
                                'اختبار التسعير الفوري (تجربة حية)',
                                'Live Pricing Simulator',
                              ),
                              style: const TextStyle(
                                fontFamily: OnDemandUI.fontFamily,
                                color: OnDemandUI.brandOrange,
                                fontSize: 12,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            const SizedBox(height: 8),
                            Row(
                              children: [
                                Expanded(
                                  flex: 2,
                                  child: TextField(
                                    controller: _simulatorWholesaleController,
                                    keyboardType:
                                    const TextInputType.numberWithOptions(
                                      decimal: true,
                                    ),
                                    inputFormatters: [_decimalFormatter],
                                    onChanged: (_) => setState(() {}),
                                    style: const TextStyle(
                                      fontFamily: OnDemandUI.fontFamily,
                                      color: Colors.white,
                                      fontWeight: FontWeight.bold,
                                      fontSize: 14,
                                    ),
                                    decoration: OnDemandUI.fieldDecoration(
                                      context.tr('جملة تجريبية', 'Test Cost'),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  flex: 3,
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.end,
                                    children: [
                                      Text(
                                        context.tr(
                                          'سعر البيع: ${OnDemandUI.formatMoney(context, simSelling)}',
                                          'Selling: ${OnDemandUI.formatMoney(context, simSelling)}',
                                        ),
                                        style: const TextStyle(
                                          fontFamily: OnDemandUI.fontFamily,
                                          color: Colors.white,
                                          fontSize: 13.5,
                                          fontWeight: FontWeight.bold,
                                        ),
                                      ),
                                      const SizedBox(height: 3),
                                      Text(
                                        context.tr(
                                          'الربح: ${OnDemandUI.formatMoney(context, simProfit)}',
                                          'Margin: ${OnDemandUI.formatMoney(context, simProfit)}',
                                        ),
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
                              ],
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),

                  _buildSectionCard(
                    title: context.tr(
                      'بوت التليجرام والرابط السحري والأتمتة',
                      'Telegram Bot, Magic Link & Automation',
                    ),
                    icon: Icons.smart_toy_rounded,
                    children: [
                      TextField(
                        controller: _botUsernameController,
                        textDirection: TextDirection.ltr,
                        style: const TextStyle(
                          fontFamily: OnDemandUI.fontFamily,
                          color: Colors.white,
                          fontSize: 13,
                        ),
                        decoration: OnDemandUI.fieldDecoration(
                          context.tr(
                            'اسم بوت التليجرام (بدون @)',
                            'Telegram Bot Username (no @)',
                          ),
                          hint: 'RamyStoreOpsBot',
                          prefixIcon: Icons.send_rounded,
                        ),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: _adminChatIdController,
                        textDirection: TextDirection.ltr,
                        keyboardType: TextInputType.number,
                        style: const TextStyle(
                          fontFamily: OnDemandUI.fontFamily,
                          color: Colors.white,
                          fontSize: 13,
                        ),
                        decoration: OnDemandUI.fieldDecoration(
                          context.tr(
                            'Telegram Admin Chat ID (لتنبيهاتك الفورية)',
                            'Telegram Admin Chat ID',
                          ),
                          prefixIcon: Icons.admin_panel_settings_rounded,
                        ),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: _magicLinkUrlController,
                        textDirection: TextDirection.ltr,
                        style: const TextStyle(
                          fontFamily: OnDemandUI.fontFamily,
                          color: Colors.white,
                          fontSize: 12.5,
                        ),
                        decoration: OnDemandUI.fieldDecoration(
                          context.tr(
                            'الرابط الأساسي لصفحة تأكيد المورد (Magic Link URL)',
                            'Supplier Magic Link Base URL',
                          ),
                          hint: 'https://your-project.web.app/supplier-confirm',
                          prefixIcon: Icons.link_rounded,
                        ),
                      ),
                      const SizedBox(height: 12),
                      _buildSwitchTile(
                        title: context.tr(
                          'تطبيق تحديثات الأسعار الآمنة تلقائياً',
                          'Auto-Apply Safe Price Updates',
                        ),
                        subtitle: context.tr(
                          'تحديث السعر فوراً بدون مراجعة يدوية إذا كان داخل نطاق الأمان',
                          'Update prices automatically when within sanity threshold',
                        ),
                        value: _autoApplySafePriceUpdates,
                        onChanged: (v) =>
                            setState(() => _autoApplySafePriceUpdates = v),
                      ),
                      const SizedBox(height: 8),
                      _buildSwitchTile(
                        title: context.tr(
                          'تجميد المنتجات المختفية / المنتهية الصلاحية تلقائياً',
                          'Auto-Freeze Disappeared / Expired Items',
                        ),
                        subtitle: context.tr(
                          'يمنع طلب أي منتج اختفى من كتالوج اليوم أو عدّى مدة الـ TTL',
                          'Prevents orders on stale or missing catalog items',
                        ),
                        value: _autoFreezeDisappearedItems,
                        onChanged: (v) =>
                            setState(() => _autoFreezeDisappearedItems = v),
                      ),
                      const SizedBox(height: 8),
                      _buildSwitchTile(
                        title: context.tr(
                          'تفعيل واتساب كاحتياطي للموردين',
                          'Enable WhatsApp Fallback',
                        ),
                        subtitle: context.tr(
                          'إظهار زر إرسال الرابط السحري عبر واتساب للمورد بدون تيليجرام',
                          'Allow WhatsApp Magic-Link ping for non-Telegram suppliers',
                        ),
                        value: _whatsappFallbackEnabled,
                        onChanged: (v) =>
                            setState(() => _whatsappFallbackEnabled = v),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),

                  _buildSectionCard(
                    title: context.tr(
                      'حراس الأمان والمهل الزمنية (SLA & TTL)',
                      'Safety Guardrails, SLA & Tiered TTL',
                    ),
                    icon: Icons.security_rounded,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: _slaController,
                              keyboardType: TextInputType.number,
                              inputFormatters: [
                                FilteringTextInputFormatter.digitsOnly,
                              ],
                              style: const TextStyle(
                                fontFamily: OnDemandUI.fontFamily,
                                color: OnDemandUI.brandOrange,
                                fontWeight: FontWeight.bold,
                              ),
                              decoration: OnDemandUI.fieldDecoration(
                                context.tr('مهلة المورد (دقيقة)', 'SLA (Mins)'),
                                prefixIcon: Icons.timer_rounded,
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: TextField(
                              controller: _sanityPercentController,
                              keyboardType:
                              const TextInputType.numberWithOptions(
                                decimal: true,
                              ),
                              inputFormatters: [_decimalFormatter],
                              style: const TextStyle(
                                fontFamily: OnDemandUI.fontFamily,
                                color: OnDemandUI.dangerRed,
                                fontWeight: FontWeight.bold,
                              ),
                              decoration: OnDemandUI.fieldDecoration(
                                context.tr(
                                  'الحجر الصحي (% تغير)',
                                  'Quarantine (% Diff)',
                                ),
                                prefixIcon: Icons.warning_amber_rounded,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: _aiConfidenceController,
                              keyboardType: TextInputType.number,
                              inputFormatters: [
                                FilteringTextInputFormatter.digitsOnly,
                              ],
                              style: const TextStyle(
                                fontFamily: OnDemandUI.fontFamily,
                                color: Colors.white,
                                fontWeight: FontWeight.bold,
                              ),
                              decoration: OnDemandUI.fieldDecoration(
                                context.tr('حد ثقة الـ AI (%)', 'AI Trust (%)'),
                                prefixIcon: Icons.auto_awesome_rounded,
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: TextField(
                              controller: _marginGuardrailController,
                              keyboardType:
                              const TextInputType.numberWithOptions(
                                decimal: true,
                              ),
                              inputFormatters: [_decimalFormatter],
                              style: const TextStyle(
                                fontFamily: OnDemandUI.fontFamily,
                                color: OnDemandUI.successGreen,
                                fontWeight: FontWeight.bold,
                              ),
                              decoration: OnDemandUI.fieldDecoration(
                                context.tr(
                                  'صمام ربح البديل (ج)',
                                  'Backup Floor (EGP)',
                                ),
                                prefixIcon: Icons.verified_user_rounded,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: _runnerFeeController,
                              keyboardType:
                              const TextInputType.numberWithOptions(
                                decimal: true,
                              ),
                              inputFormatters: [_decimalFormatter],
                              style: const TextStyle(
                                fontFamily: OnDemandUI.fontFamily,
                                color: Colors.white,
                                fontWeight: FontWeight.bold,
                              ),
                              decoration: OnDemandUI.fieldDecoration(
                                context.tr(
                                  'مصروف المندوب (ج)',
                                  'Runner Fee (EGP)',
                                ),
                                prefixIcon: Icons.delivery_dining_rounded,
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: TextField(
                              controller: _consignmentAlertController,
                              keyboardType: TextInputType.number,
                              inputFormatters: [
                                FilteringTextInputFormatter.digitsOnly,
                              ],
                              style: const TextStyle(
                                fontFamily: OnDemandUI.fontFamily,
                                color: Colors.white,
                                fontWeight: FontWeight.bold,
                              ),
                              decoration: OnDemandUI.fieldDecoration(
                                context.tr(
                                  'تنبيه الأمانة (يوم)',
                                  'Consignment Alert (d)',
                                ),
                                prefixIcon: Icons.event_available_rounded,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: _defaultTtlController,
                        keyboardType: TextInputType.number,
                        inputFormatters: [
                          FilteringTextInputFormatter.digitsOnly,
                        ],
                        style: const TextStyle(
                          fontFamily: OnDemandUI.fontFamily,
                          color: Colors.white,
                        ),
                        decoration: OnDemandUI.fieldDecoration(
                          context.tr(
                            'الصلاحية الافتراضية العامة TTL (بالساعات)',
                            'Default Global TTL (Hours)',
                          ),
                          prefixIcon: Icons.hourglass_bottom_rounded,
                        ),
                      ),
                      const SizedBox(height: 12),
                      OnDemandUI.buildModalSelectorField(
                        label: context.tr(
                          'الصلاحية المتدرجة حسب القسم (Tiered TTL)',
                          'Tiered Category TTL Rules',
                        ),
                        valueText: context.tr(
                          'تخصيص ساعات الصلاحية لـ ${context.fmtNum(_categoryTtlHours.length)} قسم',
                          'Customize TTL hours for ${_categoryTtlHours.length} categories',
                        ),
                        subtitle: context.tr(
                          'مثال: لابتوب 48 ساعة • كاميرات 120 ساعة • كابلات 336 ساعة',
                          'e.g. Laptops 48h • CCTV 120h • Cables 336h',
                        ),
                        icon: Icons.tune_rounded,
                        onTap: _openCategoryTtlModal,
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),

                  _buildSectionCard(
                    title: context.tr(
                      'معايير مختبر السوق 80/20 (التخرج للمخزون الخاص)',
                      'Market Lab 80/20 Graduation Rules',
                    ),
                    icon: Icons.science_rounded,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: _gradBuyersController,
                              keyboardType: TextInputType.number,
                              inputFormatters: [
                                FilteringTextInputFormatter.digitsOnly,
                              ],
                              style: const TextStyle(
                                fontFamily: OnDemandUI.fontFamily,
                                color: Colors.white,
                                fontWeight: FontWeight.bold,
                              ),
                              decoration: OnDemandUI.fieldDecoration(
                                context.tr('أقل عملاء', 'Min Buyers'),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: TextField(
                              controller: _gradSoldController,
                              keyboardType: TextInputType.number,
                              inputFormatters: [
                                FilteringTextInputFormatter.digitsOnly,
                              ],
                              style: const TextStyle(
                                fontFamily: OnDemandUI.fontFamily,
                                color: Colors.white,
                                fontWeight: FontWeight.bold,
                              ),
                              decoration: OnDemandUI.fieldDecoration(
                                context.tr('أقل مبيعات', 'Min Units'),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: TextField(
                              controller: _gradReturnRateController,
                              keyboardType:
                              const TextInputType.numberWithOptions(
                                decimal: true,
                              ),
                              inputFormatters: [_decimalFormatter],
                              style: const TextStyle(
                                fontFamily: OnDemandUI.fontFamily,
                                color: OnDemandUI.brandOrange,
                                fontWeight: FontWeight.bold,
                              ),
                              decoration: OnDemandUI.fieldDecoration(
                                context.tr('أقصى مرتجع %', 'Max Ret %'),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                  const SizedBox(height: 22),

                  SizedBox(
                    height: 52,
                    child: ElevatedButton.icon(
                      onPressed: state.isBusy ? null : _saveSettings,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: OnDemandUI.brandOrange,
                        foregroundColor: OnDemandUI.navyBg,
                        disabledBackgroundColor:
                        OnDemandUI.brandOrange.withValues(alpha: 0.45),
                        elevation: 0,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      icon: state.isBusy
                          ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2.2,
                          color: OnDemandUI.navyBg,
                        ),
                      )
                          : const Icon(Icons.cloud_done_rounded),
                      label: Text(
                        state.isBusy
                            ? context.tr('جاري الحفظ...', 'Saving...')
                            : context.tr(
                          'حفظ وتطبيق جميع الإعدادات فوراً',
                          'Save & Apply All Settings',
                        ),
                        style: const TextStyle(
                          fontFamily: OnDemandUI.fontFamily,
                          fontSize: 15,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  SizedBox(
                    height: 46,
                    child: OutlinedButton.icon(
                      onPressed: state.isBusy ? null : _confirmResetDefaults,
                      style: OutlinedButton.styleFrom(
                        foregroundColor: Colors.white70,
                        side: const BorderSide(color: OnDemandUI.borderPetrol),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      icon: const Icon(Icons.restore_rounded, size: 19),
                      label: Text(
                        context.tr(
                          'استعادة القيم الافتراضية المقترحة',
                          'Restore Recommended Defaults',
                        ),
                        style: const TextStyle(
                          fontFamily: OnDemandUI.fontFamily,
                          fontSize: 13.5,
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
      ),
    );
  }

  Widget _buildHeaderKillSwitchCard(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topRight,
          end: Alignment.bottomLeft,
          colors: [OnDemandUI.petrolMid, OnDemandUI.cardPetrol],
        ),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: _isModuleEnabled
              ? OnDemandUI.brandOrange.withValues(alpha: 0.6)
              : OnDemandUI.dangerRed.withValues(alpha: 0.7),
          width: 1.3,
        ),
      ),
      child: Column(
        children: [
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            dense: true,
            title: Text(
              context.tr(
                'تفعيل منظومة التوريد عند الطلب',
                'Enable On-Demand Module',
              ),
              style: const TextStyle(
                fontFamily: OnDemandUI.fontFamily,
                color: Colors.white,
                fontWeight: FontWeight.bold,
                fontSize: 15,
              ),
            ),
            subtitle: Text(
              _isModuleEnabled
                  ? context.tr(
                'المنظومة نشطة — المنتجات متاحة للطلب والبوتات تعمل',
                'Active — Products orderable & bots running',
              )
                  : context.tr(
                'متوقفة مؤقتاً (Kill Switch) — لن يتم قبول طلبات موردين جديدة',
                'Paused (Kill Switch) — New on-demand orders blocked',
              ),
              style: TextStyle(
                fontFamily: OnDemandUI.fontFamily,
                color: _isModuleEnabled
                    ? OnDemandUI.successGreen
                    : OnDemandUI.dangerRed,
                fontSize: 11.5,
              ),
            ),
            value: _isModuleEnabled,
            activeThumbColor: OnDemandUI.brandOrange,
            activeTrackColor: OnDemandUI.brandOrange.withValues(alpha: 0.35),
            onChanged: (v) => setState(() => _isModuleEnabled = v),
          ),
          const Divider(color: OnDemandUI.borderPetrol, height: 14),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                context.tr('آخر تحديث للإعدادات:', 'Last Updated:'),
                style: const TextStyle(
                  fontFamily: OnDemandUI.fontFamily,
                  color: Colors.white60,
                  fontSize: 11.5,
                ),
              ),
              Text(
                OnDemandUI.formatDate(context, _lastUpdatedAt),
                style: const TextStyle(
                  fontFamily: OnDemandUI.fontFamily,
                  color: OnDemandUI.brandOrange,
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildSectionCard({
    required String title,
    required IconData icon,
    required List<Widget> children,
    Widget? trailing,
  }) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: OnDemandUI.cardPetrol,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: OnDemandUI.borderPetrol),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(7),
                decoration: BoxDecoration(
                  color: OnDemandUI.brandOrange.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(icon, color: OnDemandUI.brandOrange, size: 19),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(
                    fontFamily: OnDemandUI.fontFamily,
                    color: Colors.white,
                    fontSize: 14.5,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              ?trailing,
            ],
          ),
          const SizedBox(height: 12),
          Container(
            height: 1,
            color: OnDemandUI.borderPetrol.withValues(alpha: 0.6),
          ),
          const SizedBox(height: 14),
          ...children,
        ],
      ),
    );
  }

  Widget _buildSwitchTile({
    required String title,
    required String subtitle,
    required bool value,
    required ValueChanged<bool> onChanged,
  }) {
    return Container(
      decoration: BoxDecoration(
        color: OnDemandUI.navyBg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: value
              ? OnDemandUI.brandOrange.withValues(alpha: 0.65)
              : OnDemandUI.borderPetrol,
        ),
      ),
      child: SwitchListTile(
        dense: true,
        title: Text(
          title,
          style: const TextStyle(
            fontFamily: OnDemandUI.fontFamily,
            color: Colors.white,
            fontSize: 13,
            fontWeight: FontWeight.bold,
          ),
        ),
        subtitle: Text(
          subtitle,
          style: const TextStyle(
            fontFamily: OnDemandUI.fontFamily,
            color: Colors.white60,
            fontSize: 11,
          ),
        ),
        value: value,
        activeThumbColor: OnDemandUI.brandOrange,
        activeTrackColor: OnDemandUI.brandOrange.withValues(alpha: 0.35),
        onChanged: onChanged,
      ),
    );
  }

  Widget _miniTag(String text, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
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
          fontSize: 11,
          fontWeight: FontWeight.bold,
        ),
      ),
    );
  }

  Color _parseHex(String hex) {
    final cleaned = hex.trim().replaceFirst('#', '');
    final val = int.tryParse('FF$cleaned', radix: 16);
    return val != null ? Color(val) : OnDemandUI.brandOrange;
  }

  Widget _buildColorHexPickerRow({
    required String label,
    required String selectedHex,
    required ValueChanged<String> onSelect,
  }) {
    return Row(
      children: [
        Text(
          label,
          style: const TextStyle(
            fontFamily: OnDemandUI.fontFamily,
            color: Colors.white70,
            fontSize: 11.5,
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Wrap(
            spacing: 8,
            runSpacing: 6,
            children: _badgePresetHexes.map((hex) {
              final isSelected =
                  selectedHex.toUpperCase() == hex.toUpperCase();
              return GestureDetector(
                onTap: () => onSelect(hex),
                child: Container(
                  width: 26,
                  height: 26,
                  decoration: BoxDecoration(
                    color: _parseHex(hex),
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: isSelected ? Colors.white : Colors.white24,
                      width: isSelected ? 2.5 : 1,
                    ),
                  ),
                  child: isSelected
                      ? const Icon(Icons.check, size: 14, color: Colors.white)
                      : null,
                ),
              );
            }).toList(),
          ),
        ),
      ],
    );
  }
}