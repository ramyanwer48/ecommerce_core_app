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

  // متحكمات الظهور والشارات (العربي أساسي والإنجليزي اختياري)
  final _orderLimitController = TextEditingController();
  final _ownedBadgeArController = TextEditingController();
  final _ownedBadgeEnController = TextEditingController();
  final _consignBadgeArController = TextEditingController();
  final _consignBadgeEnController = TextEditingController();
  final _onDemandBadgeArController = TextEditingController();
  final _onDemandBadgeEnController = TextEditingController();

  // متحكمات الدفعات والعربون والسلة المختلطة
  final _urgentThresholdController = TextEditingController();
  final _depositThresholdController = TextEditingController();
  final _depositValueController = TextEditingController();
  final _extraSplitShipFeeController = TextEditingController();

  // نصوص المصداقية وقوالب الرسائل (تُعدّل عبر Modals منظمة)
  late String _productTrustNoteAr;
  late String _productTrustNoteEn;
  late String _howWeWorkPolicyAr;
  late String _howWeWorkPolicyEn;
  late String _batchOrderPendingNoteAr;
  late String _batchOrderPendingNoteEn;
  late String _depositTransferInstructionsAr;
  late String _whatsappCustomerConfirmTemplateAr;
  late String _whatsappSupplierBatchTemplateAr;

  late bool _isModuleEnabled;
  late bool _autoApplySafePriceUpdates;
  late bool _autoFreezeDisappearedItems;
  late bool _whatsappFallbackEnabled;
  late bool _showOnDemandInHome;
  late bool _mergeOnDemandCategoriesInHome;
  late bool _showOnDemandBadgeOnHomeCard;
  late String _ownedStockBadgeColorHex;
  late String _consignmentBadgeColorHex;
  late String _onDemandBadgeColorHex;

  late bool _enableSupplierBatching;
  late List<String> _defaultBatchSlots;
  late bool _enableSmartDeposit;
  late String _depositType; // 'percent' | 'fixed' | 'shipping'
  late bool _enablePaymobCheckout;
  late bool _defaultCombineMixedCartShipment;
  late bool _allowSplitShipmentChoice;

  bool _showOptionalEnglishFields = false;

  late List<PricingTierModel> _pricingTiers;
  late _TtlMap _categoryTtlHours;
  late DateTime _lastUpdatedAt;

  int _lastHandledNonce = -1;

  static final TextInputFormatter _decimalFormatter =
  FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d{0,2}'));

  static const List<String> _badgePresetHexes = [
    '#15803D', // أخضر
    '#0B1E3F', // كحلي
    '#FF9F0A', // برتقالي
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
    _ownedStockBadgeColorHex = config.ownedStockBadgeColorHex;
    _consignmentBadgeColorHex = config.consignmentBadgeColorHex;
    _onDemandBadgeColorHex = config.onDemandBadgeColorHex;

    _enableSupplierBatching = config.enableSupplierBatching;
    _defaultBatchSlots = List<String>.from(config.defaultBatchSlots);
    _enableSmartDeposit = config.enableSmartDeposit;
    _depositType = config.depositType;
    _enablePaymobCheckout = config.enablePaymobCheckout;
    _defaultCombineMixedCartShipment = config.defaultCombineMixedCartShipment;
    _allowSplitShipmentChoice = config.allowSplitShipmentChoice;

    _productTrustNoteAr = config.productTrustNoteAr;
    _productTrustNoteEn = config.productTrustNoteEn;
    _howWeWorkPolicyAr = config.howWeWorkPolicyAr;
    _howWeWorkPolicyEn = config.howWeWorkPolicyEn;
    _batchOrderPendingNoteAr = config.batchOrderPendingNoteAr;
    _batchOrderPendingNoteEn = config.batchOrderPendingNoteEn;
    _depositTransferInstructionsAr = config.depositTransferInstructionsAr;
    _whatsappCustomerConfirmTemplateAr =
        config.whatsappCustomerConfirmTemplateAr;
    _whatsappSupplierBatchTemplateAr = config.whatsappSupplierBatchTemplateAr;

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
    _ownedBadgeArController.text = config.ownedStockBadgeAr;
    _ownedBadgeEnController.text = config.ownedStockBadgeEn;
    _consignBadgeArController.text = config.consignmentBadgeAr;
    _consignBadgeEnController.text = config.consignmentBadgeEn;
    _onDemandBadgeArController.text = config.onDemandBadgeAr;
    _onDemandBadgeEnController.text = config.onDemandBadgeEn;

    _urgentThresholdController.text =
        _cleanNum(config.urgentInquiryThresholdEgp);
    _depositThresholdController.text = _cleanNum(config.depositThresholdEgp);
    _depositValueController.text = _cleanNum(config.depositValue);
    _extraSplitShipFeeController.text =
        _cleanNum(config.extraSplitShipmentFeeEgp);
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
    _ownedBadgeArController.dispose();
    _ownedBadgeEnController.dispose();
    _consignBadgeArController.dispose();
    _consignBadgeEnController.dispose();
    _onDemandBadgeArController.dispose();
    _onDemandBadgeEnController.dispose();
    _urgentThresholdController.dispose();
    _depositThresholdController.dispose();
    _depositValueController.dispose();
    _extraSplitShipFeeController.dispose();
    super.dispose();
  }

  OnDemandConfigModel _buildDraftConfig() {
    final defaults = OnDemandConfigModel.defaults();
    final sortedTiers = List<PricingTierModel>.from(_pricingTiers)
      ..sort((a, b) => a.minWholesale.compareTo(b.minWholesale));

    final int confidenceInt =
    odParseInt(_aiConfidenceController.text, defaultValue: 85)
        .clamp(50, 99);

    final sortedSlots = List<String>.from(_defaultBatchSlots)..sort();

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
      ownedStockBadgeAr: _ownedBadgeArController.text.trim().isNotEmpty
          ? _ownedBadgeArController.text.trim()
          : defaults.ownedStockBadgeAr,
      ownedStockBadgeEn: _ownedBadgeEnController.text.trim().isNotEmpty
          ? _ownedBadgeEnController.text.trim()
          : defaults.ownedStockBadgeEn,
      ownedStockBadgeColorHex: _ownedStockBadgeColorHex,
      consignmentBadgeAr: _consignBadgeArController.text.trim().isNotEmpty
          ? _consignBadgeArController.text.trim()
          : defaults.consignmentBadgeAr,
      consignmentBadgeEn: _consignBadgeEnController.text.trim().isNotEmpty
          ? _consignBadgeEnController.text.trim()
          : defaults.consignmentBadgeEn,
      onDemandBadgeAr: _onDemandBadgeArController.text.trim().isNotEmpty
          ? _onDemandBadgeArController.text.trim()
          : defaults.onDemandBadgeAr,
      onDemandBadgeEn: _onDemandBadgeEnController.text.trim().isNotEmpty
          ? _onDemandBadgeEnController.text.trim()
          : defaults.onDemandBadgeEn,
      consignmentBadgeColorHex: _consignmentBadgeColorHex,
      onDemandBadgeColorHex: _onDemandBadgeColorHex,
      productTrustNoteAr: _productTrustNoteAr.trim().isNotEmpty
          ? _productTrustNoteAr.trim()
          : defaults.productTrustNoteAr,
      productTrustNoteEn: _productTrustNoteEn.trim().isNotEmpty
          ? _productTrustNoteEn.trim()
          : defaults.productTrustNoteEn,
      howWeWorkPolicyAr: _howWeWorkPolicyAr.trim().isNotEmpty
          ? _howWeWorkPolicyAr.trim()
          : defaults.howWeWorkPolicyAr,
      howWeWorkPolicyEn: _howWeWorkPolicyEn.trim().isNotEmpty
          ? _howWeWorkPolicyEn.trim()
          : defaults.howWeWorkPolicyEn,
      enableSupplierBatching: _enableSupplierBatching,
      defaultBatchSlots:
      sortedSlots.isNotEmpty ? sortedSlots : defaults.defaultBatchSlots,
      urgentInquiryThresholdEgp: odParseDouble(
        _urgentThresholdController.text,
        defaultValue: defaults.urgentInquiryThresholdEgp,
      ).clamp(0.0, 500000.0).toDouble(),
      batchOrderPendingNoteAr: _batchOrderPendingNoteAr.trim().isNotEmpty
          ? _batchOrderPendingNoteAr.trim()
          : defaults.batchOrderPendingNoteAr,
      batchOrderPendingNoteEn: _batchOrderPendingNoteEn.trim().isNotEmpty
          ? _batchOrderPendingNoteEn.trim()
          : defaults.batchOrderPendingNoteEn,
      enableSmartDeposit: _enableSmartDeposit,
      depositThresholdEgp: odParseDouble(
        _depositThresholdController.text,
        defaultValue: defaults.depositThresholdEgp,
      ).clamp(0.0, 500000.0).toDouble(),
      depositType: _depositType,
      depositValue: odParseDouble(
        _depositValueController.text,
        defaultValue: defaults.depositValue,
      ).clamp(0.0, 100000.0).toDouble(),
      depositTransferInstructionsAr:
      _depositTransferInstructionsAr.trim().isNotEmpty
          ? _depositTransferInstructionsAr.trim()
          : defaults.depositTransferInstructionsAr,
      enablePaymobCheckout: _enablePaymobCheckout,
      defaultCombineMixedCartShipment: _defaultCombineMixedCartShipment,
      allowSplitShipmentChoice: _allowSplitShipmentChoice,
      extraSplitShipmentFeeEgp: odParseDouble(
        _extraSplitShipFeeController.text,
        defaultValue: defaults.extraSplitShipmentFeeEgp,
      ).clamp(0.0, 5000.0).toDouble(),
      whatsappCustomerConfirmTemplateAr:
      _whatsappCustomerConfirmTemplateAr.trim().isNotEmpty
          ? _whatsappCustomerConfirmTemplateAr.trim()
          : defaults.whatsappCustomerConfirmTemplateAr,
      whatsappSupplierBatchTemplateAr:
      _whatsappSupplierBatchTemplateAr.trim().isNotEmpty
          ? _whatsappSupplierBatchTemplateAr.trim()
          : defaults.whatsappSupplierBatchTemplateAr,
      updatedAt: DateTime.now(),
    );
  }

  Future<void> _saveSettings() async {
    FocusManager.instance.primaryFocus?.unfocus();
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
        _defaultBatchSlots = draft.defaultBatchSlots;
        _lastUpdatedAt = draft.updatedAt;
      });
    }
  }

  Future<void> _confirmResetDefaults() async {
    FocusManager.instance.primaryFocus?.unfocus();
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
                  ? 'هل تريد استعادة جميع الإعدادات والشارات والمهل للقيم الافتراضية المعتمدة؟ (لن يتم الحفظ إلا بعد الضغط على زر الحفظ)'
                  : 'Restore all settings, badges, and thresholds to defaults? (Applied only when you save)',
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

  String _depositTypeLabel(bool isArabic) {
    switch (_depositType) {
      case 'fixed':
        return isArabic ? 'مبلغ ثابت (ج.م)' : 'Fixed Amount (EGP)';
      case 'shipping':
        return isArabic ? 'قيمة مصاريف الشحن' : 'Shipping Fee Value';
      case 'percent':
      default:
        return isArabic ? 'نسبة مئوية من الطلب (%)' : 'Percentage (%)';
    }
  }

  Future<void> _openDepositTypeModal() async {
    FocusManager.instance.primaryFocus?.unfocus();
    final isArabic = context.isArabicRead;
    final options = [
      (
      'percent',
      isArabic ? 'نسبة مئوية من الطلب (%)' : 'Percentage (%)',
      isArabic ? 'مثال: 10% من إجمالي قطع التوريد' : 'e.g. 10% of on-demand total',
      ),
      (
      'fixed',
      isArabic ? 'مبلغ ثابت (ج.م)' : 'Fixed Amount (EGP)',
      isArabic ? 'مثال: 200 جنيه عربون جدية' : 'e.g. 200 EGP fixed deposit',
      ),
      (
      'shipping',
      isArabic ? 'قيمة مصاريف الشحن' : 'Shipping Fee Value',
      isArabic
          ? 'تحصيل قيمة الشحن فقط لتأكيد الجدية'
          : 'Collect shipping fee only as confirmation',
      ),
    ];

    final picked = await OnDemandUI.showDarkModal<String>(
      context: context,
      title: isArabic ? 'اختيار طريقة حساب العربون' : 'Select Deposit Type',
      maxHeightFactor: 0.55,
      builder: (sheetCtx) {
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: options.map((opt) {
            final isSelected = _depositType == opt.$1;
            return InkWell(
              onTap: () => Navigator.of(sheetCtx).pop(opt.$1),
              borderRadius: BorderRadius.circular(12),
              child: Container(
                margin: const EdgeInsets.only(bottom: 10),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: isSelected
                      ? OnDemandUI.brandOrange.withValues(alpha: 0.14)
                      : OnDemandUI.navyBg,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: isSelected
                        ? OnDemandUI.brandOrange
                        : OnDemandUI.borderPetrol,
                  ),
                ),
                child: Row(
                  children: [
                    Icon(
                      isSelected
                          ? Icons.radio_button_checked_rounded
                          : Icons.radio_button_off_rounded,
                      color: isSelected
                          ? OnDemandUI.brandOrange
                          : Colors.white54,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            opt.$2,
                            style: const TextStyle(
                              fontFamily: OnDemandUI.fontFamily,
                              color: Colors.white,
                              fontWeight: FontWeight.bold,
                              fontSize: 13.5,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            opt.$3,
                            style: const TextStyle(
                              fontFamily: OnDemandUI.fontFamily,
                              color: Colors.white60,
                              fontSize: 11.5,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            );
          }).toList(),
        );
      },
    );

    if (picked != null && mounted) {
      setState(() => _depositType = picked);
    }
  }

  Future<void> _addBatchSlotTime() async {
    FocusManager.instance.primaryFocus?.unfocus();
    final picked = await showTimePicker(
      context: context,
      initialTime: const TimeOfDay(hour: 13, minute: 0),
    );
    if (picked == null || !mounted) return;
    final formatted =
        '${picked.hour.toString().padLeft(2, '0')}:${picked.minute.toString().padLeft(2, '0')}';
    if (!_defaultBatchSlots.contains(formatted)) {
      setState(() {
        _defaultBatchSlots.add(formatted);
        _defaultBatchSlots.sort();
      });
    }
  }

  Future<void> _openPoliciesAndTemplatesModal() async {
    FocusManager.instance.primaryFocus?.unfocus();
    final isArabic = context.isArabicRead;
    final trustArCtrl = TextEditingController(text: _productTrustNoteAr);
    final howWeWorkArCtrl = TextEditingController(text: _howWeWorkPolicyAr);
    final batchPendingArCtrl =
    TextEditingController(text: _batchOrderPendingNoteAr);
    final depositInstrCtrl =
    TextEditingController(text: _depositTransferInstructionsAr);
    final custWaCtrl =
    TextEditingController(text: _whatsappCustomerConfirmTemplateAr);
    final supWaCtrl =
    TextEditingController(text: _whatsappSupplierBatchTemplateAr);

    final applied = await OnDemandUI.showDarkModal<bool>(
      context: context,
      title: isArabic
          ? 'نصوص المصداقية وقوالب رسائل واتساب'
          : 'Trust Policies & WhatsApp Templates',
      maxHeightFactor: 0.88,
      builder: (sheetCtx) {
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              isArabic
                  ? 'كل النصوص هنا تتحدث في التطبيق فوراً بدون تعديل كود.\nالمتغيرات المتاحة: {customer_name} • {order_code} • {items_list} • {total_amount} • {deposit_line} • {next_batch_time} • {supplier_name} • {batch_slot}'
                  : 'All texts update live without app rebuild.',
              style: const TextStyle(
                fontFamily: OnDemandUI.fontFamily,
                color: Colors.white60,
                fontSize: 11.5,
                height: 1.45,
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: trustArCtrl,
              maxLines: 2,
              style: const TextStyle(
                fontFamily: OnDemandUI.fontFamily,
                color: Colors.white,
                fontSize: 12.5,
              ),
              decoration: OnDemandUI.fieldDecoration(
                isArabic
                    ? 'سطر الثقة في صفحة المنتج'
                    : 'Product Page Trust Note',
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: batchPendingArCtrl,
              maxLines: 3,
              style: const TextStyle(
                fontFamily: OnDemandUI.fontFamily,
                color: Colors.white,
                fontSize: 12.5,
              ),
              decoration: OnDemandUI.fieldDecoration(
                isArabic
                    ? 'رسالة جولة التأكيد بعد طلب التوريد'
                    : 'Post-Order Batch Check Message',
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: howWeWorkArCtrl,
              maxLines: 4,
              style: const TextStyle(
                fontFamily: OnDemandUI.fontFamily,
                color: Colors.white,
                fontSize: 12.5,
              ),
              decoration: OnDemandUI.fieldDecoration(
                isArabic
                    ? 'نص صفحة «كيف نعمل وسياسة الاسترجاع»'
                    : 'How We Work & Return Policy',
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: depositInstrCtrl,
              maxLines: 2,
              style: const TextStyle(
                fontFamily: OnDemandUI.fontFamily,
                color: Colors.white,
                fontSize: 12.5,
              ),
              decoration: OnDemandUI.fieldDecoration(
                isArabic
                    ? 'توضيح سياسة العربون للعميل'
                    : 'Deposit Policy Explanation',
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: custWaCtrl,
              maxLines: 4,
              style: const TextStyle(
                fontFamily: OnDemandUI.fontFamily,
                color: Colors.white,
                fontSize: 12.5,
              ),
              decoration: OnDemandUI.fieldDecoration(
                isArabic
                    ? 'قالب واتساب تأكيد العميل'
                    : 'Customer WhatsApp Confirm Template',
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: supWaCtrl,
              maxLines: 4,
              style: const TextStyle(
                fontFamily: OnDemandUI.fontFamily,
                color: Colors.white,
                fontSize: 12.5,
              ),
              decoration: OnDemandUI.fieldDecoration(
                isArabic
                    ? 'قالب واتساب دفعة استعلام المورد'
                    : 'Supplier Batch WhatsApp Template',
              ),
            ),
            const SizedBox(height: 16),
            SizedBox(
              height: 48,
              child: ElevatedButton.icon(
                onPressed: () {
                  FocusManager.instance.primaryFocus?.unfocus();
                  Navigator.of(sheetCtx).pop(true);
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
                  isArabic ? 'تطبيق النصوص والقوالب' : 'Apply Texts & Templates',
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

    if (applied == true && mounted) {
      setState(() {
        _productTrustNoteAr = trustArCtrl.text.trim();
        _howWeWorkPolicyAr = howWeWorkArCtrl.text.trim();
        _batchOrderPendingNoteAr = batchPendingArCtrl.text.trim();
        _depositTransferInstructionsAr = depositInstrCtrl.text.trim();
        _whatsappCustomerConfirmTemplateAr = custWaCtrl.text.trim();
        _whatsappSupplierBatchTemplateAr = supWaCtrl.text.trim();
      });
    }

    _disposeControllersSafe([
      trustArCtrl,
      howWeWorkArCtrl,
      batchPendingArCtrl,
      depositInstrCtrl,
      custWaCtrl,
      supWaCtrl,
    ]);
  }

  Future<void> _openPricingTierModal({
    PricingTierModel? existing,
    int? index,
  }) async {
    FocusManager.instance.primaryFocus?.unfocus();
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
                      FocusManager.instance.primaryFocus?.unfocus();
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
    FocusManager.instance.primaryFocus?.unfocus();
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
                  FocusManager.instance.primaryFocus?.unfocus();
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
        listener: (context, state) async {
          if (state.feedbackNonce != _lastHandledNonce) {
            _lastHandledNonce = state.feedbackNonce;
            final cubit = context.read<OnDemandCubit>();
            final String? err = state.errorMessage;
            final String? okMsg = state.successMessage;

            if (err != null && err.isNotEmpty) {
              cubit.clearFeedback();
              await OnDemandUI.showStatusDialog(
                context: context,
                title: isArabic ? 'تعذر الحفظ' : 'Action Failed',
                message: err,
                isError: true,
              );
            } else if (okMsg != null && okMsg.isNotEmpty) {
              cubit.clearFeedback();
              await OnDemandUI.showStatusDialog(
                context: context,
                title: isArabic ? 'تم الحفظ بنجاح' : 'Saved Successfully',
                message: okMsg,
              );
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
                'إعدادات المتجر والأتمتة (صفر ثوابت)',
                'Master Store & Automation Config',
              ),
            ),
            body: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 28),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _buildHeaderKillSwitchCard(context),
                  const SizedBox(height: 16),

                  // 1. الظهور على المتجر الرئيسي ولغة المصداقية (الشارات الـ 3)
                  _buildSectionCard(
                    title: context.tr(
                      'لغة المصداقية والشارات الـ 3 على الهوم',
                      'Storefront Credibility & 3 Badges',
                    ),
                    icon: Icons.verified_rounded,
                    children: [
                      _buildSwitchTile(
                        title: context.tr(
                          'إظهار منتجات التوريد والأمانة في الهوم',
                          'Show On-Demand Products in Home',
                        ),
                        subtitle: context.tr(
                          'أي منتج معتمد يظهر فوراً ويختفي تلقائياً عند التجميد',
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
                          'تمييز واضح بين المخزون الفوري والتجهيز والتوريد عند الطلب',
                          'Clearly distinguish owned stock, ready to pack & on-demand',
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

                      // شارة المخزون المملوك
                      TextField(
                        controller: _ownedBadgeArController,
                        style: const TextStyle(
                          fontFamily: OnDemandUI.fontFamily,
                          color: Colors.white,
                          fontSize: 13,
                        ),
                        decoration: OnDemandUI.fieldDecoration(
                          context.tr(
                            'شارة مخزونك الجاهز (عربي)',
                            'Owned Stock Badge (AR)',
                          ),
                        ),
                      ),
                      const SizedBox(height: 8),
                      _buildColorHexPickerRow(
                        label: context.tr('لون شارة المخزون:', 'Stock Color:'),
                        selectedHex: _ownedStockBadgeColorHex,
                        onSelect: (hex) =>
                            setState(() => _ownedStockBadgeColorHex = hex),
                      ),
                      const SizedBox(height: 12),

                      // شارة الأمانة (تظهر للعميل بصياغة آمنة بدون كلمة أمانة)
                      TextField(
                        controller: _consignBadgeArController,
                        style: const TextStyle(
                          fontFamily: OnDemandUI.fontFamily,
                          color: Colors.white,
                          fontSize: 13,
                        ),
                        decoration: OnDemandUI.fieldDecoration(
                          context.tr(
                            'شارة بضاعة الأمانة للعميل (عربي)',
                            'Consignment Client Badge (AR)',
                          ),
                        ),
                      ),
                      const SizedBox(height: 8),
                      _buildColorHexPickerRow(
                        label: context.tr('لون شارة الأمانة:', 'Consign Color:'),
                        selectedHex: _consignmentBadgeColorHex,
                        onSelect: (hex) =>
                            setState(() => _consignmentBadgeColorHex = hex),
                      ),
                      const SizedBox(height: 12),

                      // شارة التوريد عند الطلب (ممنوع 24-48 ساعة)
                      TextField(
                        controller: _onDemandBadgeArController,
                        style: const TextStyle(
                          fontFamily: OnDemandUI.fontFamily,
                          color: Colors.white,
                          fontSize: 13,
                        ),
                        decoration: OnDemandUI.fieldDecoration(
                          context.tr(
                            'شارة التوريد عند الطلب (عربي — بدون وعد زمني ثابت)',
                            'On-Demand Badge (AR - No fixed ETA)',
                          ),
                        ),
                      ),
                      const SizedBox(height: 8),
                      _buildColorHexPickerRow(
                        label:
                        context.tr('لون شارة التوريد:', 'On-Demand Color:'),
                        selectedHex: _onDemandBadgeColorHex,
                        onSelect: (hex) =>
                            setState(() => _onDemandBadgeColorHex = hex),
                      ),
                      const SizedBox(height: 10),

                      // خيار إظهار حقول الإنجليزي الاختيارية فقط عند الحاجة
                      InkWell(
                        onTap: () => setState(() =>
                        _showOptionalEnglishFields =
                        !_showOptionalEnglishFields),
                        borderRadius: BorderRadius.circular(10),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 6),
                          child: Row(
                            children: [
                              Icon(
                                _showOptionalEnglishFields
                                    ? Icons.expand_less_rounded
                                    : Icons.translate_rounded,
                                color: OnDemandUI.infoCyan,
                                size: 18,
                              ),
                              const SizedBox(width: 6),
                              Text(
                                _showOptionalEnglishFields
                                    ? context.tr(
                                  'إخفاء نصوص الإنجليزي الاختيارية',
                                  'Hide Optional English Fields',
                                )
                                    : context.tr(
                                  'تعديل نصوص الإنجليزي (اختياري — تُملأ تلقائياً)',
                                  'Edit Optional English Badges',
                                ),
                                style: const TextStyle(
                                  fontFamily: OnDemandUI.fontFamily,
                                  color: OnDemandUI.infoCyan,
                                  fontSize: 12,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      if (_showOptionalEnglishFields) ...[
                        const SizedBox(height: 8),
                        TextField(
                          controller: _ownedBadgeEnController,
                          textDirection: TextDirection.ltr,
                          style: const TextStyle(
                            fontFamily: OnDemandUI.fontFamily,
                            color: Colors.white,
                            fontSize: 12.5,
                          ),
                          decoration: OnDemandUI.fieldDecoration(
                            'Owned Stock Badge (EN - Optional)',
                          ),
                        ),
                        const SizedBox(height: 8),
                        TextField(
                          controller: _consignBadgeEnController,
                          textDirection: TextDirection.ltr,
                          style: const TextStyle(
                            fontFamily: OnDemandUI.fontFamily,
                            color: Colors.white,
                            fontSize: 12.5,
                          ),
                          decoration: OnDemandUI.fieldDecoration(
                            'Consignment Badge (EN - Optional)',
                          ),
                        ),
                        const SizedBox(height: 8),
                        TextField(
                          controller: _onDemandBadgeEnController,
                          textDirection: TextDirection.ltr,
                          style: const TextStyle(
                            fontFamily: OnDemandUI.fontFamily,
                            color: Colors.white,
                            fontSize: 12.5,
                          ),
                          decoration: OnDemandUI.fieldDecoration(
                            'On-Demand Badge (EN - Optional)',
                          ),
                        ),
                      ],
                      const SizedBox(height: 12),
                      OnDemandUI.buildModalSelectorField(
                        label: context.tr(
                          'نصوص المصداقية وقوالب رسائل واتساب',
                          'Trust Policies & WhatsApp Templates',
                        ),
                        valueText: context.tr(
                          'تعديل سطر الثقة + كيف نعمل + قوالب واتساب',
                          'Edit Trust Note, Policy & WhatsApp Templates',
                        ),
                        subtitle: context.tr(
                          'تتحدث فورياً في التطبيق بدون تعديل كود',
                          'Updates live across the app with zero rebuilds',
                        ),
                        icon: Icons.chat_rounded,
                        onTap: _openPoliciesAndTemplatesModal,
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),

                  // 2. نظام الدفعات المجمعة للموردين (Supplier Inquiry Batching)
                  _buildSectionCard(
                    title: context.tr(
                      'نظام الدفعات المجمّعة للموردين (بدون إزعاج)',
                      'Supplier Inquiry Batching Schedule',
                    ),
                    icon: Icons.schedule_send_rounded,
                    trailing: InkWell(
                      onTap: _addBatchSlotTime,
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
                            color:
                            OnDemandUI.brandOrange.withValues(alpha: 0.7),
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              Icons.add_alarm_rounded,
                              color: OnDemandUI.brandOrange,
                              size: 16,
                            ),
                            const SizedBox(width: 4),
                            Text(
                              context.tr('ميعاد', 'Add Slot'),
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
                      _buildSwitchTile(
                        title: context.tr(
                          'تفعيل تجميع الطلبات في مواعيد يومية ثابتة',
                          'Enable Daily Batched Supplier Inquiries',
                        ),
                        subtitle: context.tr(
                          'تُجمع طلبات التوريد وتُرسل للمورد دفعة واحدة في المواعيد المحددة',
                          'Batch orders and ping suppliers once per scheduled slot',
                        ),
                        value: _enableSupplierBatching,
                        onChanged: (v) =>
                            setState(() => _enableSupplierBatching = v),
                      ),
                      const SizedBox(height: 12),
                      Text(
                        context.tr(
                          'مواعيد الدفعات اليومية الافتراضية:',
                          'Default Daily Batch Slots:',
                        ),
                        style: const TextStyle(
                          fontFamily: OnDemandUI.fontFamily,
                          color: Colors.white70,
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: _defaultBatchSlots.map((slot) {
                          return Chip(
                            backgroundColor: OnDemandUI.navyBg,
                            side: const BorderSide(
                              color: OnDemandUI.brandOrange,
                            ),
                            label: Text(
                              OnDemandConfigModel.formatSlot12Hour(
                                slot,
                                isArabic: isArabic,
                              ),
                              style: const TextStyle(
                                fontFamily: OnDemandUI.fontFamily,
                                color: Colors.white,
                                fontWeight: FontWeight.bold,
                                fontSize: 12.5,
                              ),
                            ),
                            deleteIcon: _defaultBatchSlots.length > 1
                                ? const Icon(
                              Icons.close_rounded,
                              size: 16,
                              color: OnDemandUI.dangerRed,
                            )
                                : null,
                            onDeleted: _defaultBatchSlots.length > 1
                                ? () => setState(
                                    () => _defaultBatchSlots.remove(slot))
                                : null,
                          );
                        }).toList(),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: _urgentThresholdController,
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
                          context.tr(
                            'حد الاستعلام الفوري العاجل (ج.م — استثناء من الدفعة)',
                            'Urgent Instant-Inquiry Threshold (EGP)',
                          ),
                          prefixIcon: Icons.flash_on_rounded,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),

                  // 3. سياسة العربون الذكي والسلة المختلطة وبوابات الدفع
                  _buildSectionCard(
                    title: context.tr(
                      'العربون الذكي، السلة المختلطة، والدفع',
                      'Smart Deposit, Mixed Cart & Payment',
                    ),
                    icon: Icons.account_balance_wallet_rounded,
                    children: [
                      _buildSwitchTile(
                        title: context.tr(
                          'تفعيل سياسة العربون الذكي لطلبات التوريد',
                          'Enable Smart Deposit Policy',
                        ),
                        subtitle: context.tr(
                          'يُطلب عربون جدية بعد تأكيد المورد للطلبات فوق الحد أو الأصناف الخاصة',
                          'Request deposit after supplier confirmation for high-risk orders',
                        ),
                        value: _enableSmartDeposit,
                        onChanged: (v) =>
                            setState(() => _enableSmartDeposit = v),
                      ),
                      if (_enableSmartDeposit) ...[
                        const SizedBox(height: 12),
                        OnDemandUI.buildModalSelectorField(
                          label: context.tr(
                            'طريقة حساب العربون',
                            'Deposit Calculation Method',
                          ),
                          valueText: _depositTypeLabel(isArabic),
                          icon: Icons.payments_outlined,
                          onTap: _openDepositTypeModal,
                        ),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            Expanded(
                              child: TextField(
                                controller: _depositThresholdController,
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
                                    'حد التفعيل (ج.م)',
                                    'Trigger Limit (EGP)',
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: TextField(
                                controller: _depositValueController,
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
                                  _depositType == 'percent'
                                      ? context.tr('النسبة %', 'Percent %')
                                      : context.tr('القيمة (ج.م)', 'Value EGP'),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                      const SizedBox(height: 12),
                      _buildSwitchTile(
                        title: context.tr(
                          'تجميع السلة المختلطة في شحنة واحدة افتراضياً',
                          'Combine Mixed Cart in One Shipment by Default',
                        ),
                        subtitle: context.tr(
                          'مخزون + توريد يتشحنوا سوا ببوليصة واحدة لتوفير الشحن على العميل',
                          'Ship stock + on-demand together in a single waybill',
                        ),
                        value: _defaultCombineMixedCartShipment,
                        onChanged: (v) => setState(
                                () => _defaultCombineMixedCartShipment = v),
                      ),
                      const SizedBox(height: 8),
                      _buildSwitchTile(
                        title: context.tr(
                          'السماح للعميل باختيار شحن المتوفر فوراً بشحنة مستقلة',
                          'Allow Customer to Request Split Shipment',
                        ),
                        subtitle: context.tr(
                          'يعرض تكلفة الشحنة الإضافية بوضوح للعميل قبل التأكيد',
                          'Clearly shows extra shipment cost before confirmation',
                        ),
                        value: _allowSplitShipmentChoice,
                        onChanged: (v) =>
                            setState(() => _allowSplitShipmentChoice = v),
                      ),
                      if (_allowSplitShipmentChoice) ...[
                        const SizedBox(height: 10),
                        TextField(
                          controller: _extraSplitShipFeeController,
                          keyboardType: const TextInputType.numberWithOptions(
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
                              'تكلفة الشحنة الإضافية عند فصل السلة (ج.م)',
                              'Extra Split Shipment Fee (EGP)',
                            ),
                            prefixIcon: Icons.local_shipping_outlined,
                          ),
                        ),
                      ],
                      const SizedBox(height: 10),
                      _buildSwitchTile(
                        title: context.tr(
                          'إظهار بوابة الدفع الإلكتروني (Paymob)',
                          'Enable Online Payment Gateway (Paymob)',
                        ),
                        subtitle: context.tr(
                          'مغلقة حالياً — الاعتماد على COD والتحويل الموثق (إنستا باي/فودافون كاش)',
                          'Disabled by default — COD & verified transfers active',
                        ),
                        value: _enablePaymobCheckout,
                        onChanged: (v) =>
                            setState(() => _enablePaymobCheckout = v),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),

                  // 4. محرك التسعير التلقائي والحد الأدنى للربح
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
                            color:
                            OnDemandUI.brandOrange.withValues(alpha: 0.7),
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
                            color:
                            OnDemandUI.brandOrange.withValues(alpha: 0.45),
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

                  // 5. بوت التليجرام والرابط السحري والأتمتة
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
                            'Telegram Admin Chat ID (لتنبيهاتك واستقبال الكتالوجات)',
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
                          'تجميد المنتجات المنتهية الصلاحية تلقائياً',
                          'Auto-Freeze Disappeared / Expired Items',
                        ),
                        subtitle: context.tr(
                          'يمنع طلب أي منتج عدّى مدة الـ TTL بدون تحديث سعر',
                          'Prevents orders on stale or missing catalog items',
                        ),
                        value: _autoFreezeDisappearedItems,
                        onChanged: (v) =>
                            setState(() => _autoFreezeDisappearedItems = v),
                      ),
                      const SizedBox(height: 8),
                      _buildSwitchTile(
                        title: context.tr(
                          'تفعيل واتساب كاحتياطي للموردين التقليديين',
                          'Enable WhatsApp Fallback for Suppliers',
                        ),
                        subtitle: context.tr(
                          'إظهار زر إرسال دفعة الاستعلام عبر واتساب + تسجيل الرد يدوياً',
                          'Allow WhatsApp batch ping + quick manual response',
                        ),
                        value: _whatsappFallbackEnabled,
                        onChanged: (v) =>
                            setState(() => _whatsappFallbackEnabled = v),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),

                  // 6. حراس الأمان والمهل الزمنية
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

                  // 7. مختبر السوق 80/20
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
                          'استعادة القيم الافتراضية المعتمدة',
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
              if (trailing != null) trailing,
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