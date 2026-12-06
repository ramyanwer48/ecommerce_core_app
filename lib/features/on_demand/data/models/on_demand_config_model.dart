import 'dart:math' as math;
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:equatable/equatable.dart';
import 'package:ecommerce_core_app/features/on_demand/core/on_demand_ui.dart';

class PricingTierModel extends Equatable {
  final String id;
  final double minWholesale;
  final double? maxWholesale; // null تعني "إلى ما لا نهاية"
  final double profitPercent;
  final double minProfitFloorEgp;
  final double roundingStepEgp;

  const PricingTierModel({
    required this.id,
    required this.minWholesale,
    this.maxWholesale,
    required this.profitPercent,
    required this.minProfitFloorEgp,
    this.roundingStepEgp = 5.0,
  });

  bool matches(double wholesalePrice) {
    if (wholesalePrice < minWholesale) return false;
    if (maxWholesale != null && wholesalePrice > maxWholesale!) return false;
    return true;
  }

  factory PricingTierModel.fromJson(Map<String, dynamic> json) {
    return PricingTierModel(
      id: (json['id'] ?? '').toString(),
      minWholesale: odParseDouble(json['minWholesale']),
      maxWholesale: json['maxWholesale'] == null
          ? null
          : odParseDouble(json['maxWholesale']),
      profitPercent: odParseDouble(json['profitPercent'], defaultValue: 12.0),
      minProfitFloorEgp:
      odParseDouble(json['minProfitFloorEgp'], defaultValue: 50.0),
      roundingStepEgp:
      odParseDouble(json['roundingStepEgp'], defaultValue: 5.0),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'minWholesale': odRoundMoney(minWholesale),
      'maxWholesale':
      maxWholesale == null ? null : odRoundMoney(maxWholesale!),
      'profitPercent': odRoundMoney(profitPercent),
      'minProfitFloorEgp': odRoundMoney(minProfitFloorEgp),
      'roundingStepEgp': odRoundMoney(roundingStepEgp),
    };
  }

  PricingTierModel copyWith({
    String? id,
    double? minWholesale,
    double? maxWholesale,
    bool clearMaxWholesale = false,
    double? profitPercent,
    double? minProfitFloorEgp,
    double? roundingStepEgp,
  }) {
    return PricingTierModel(
      id: id ?? this.id,
      minWholesale: minWholesale ?? this.minWholesale,
      maxWholesale:
      clearMaxWholesale ? null : (maxWholesale ?? this.maxWholesale),
      profitPercent: profitPercent ?? this.profitPercent,
      minProfitFloorEgp: minProfitFloorEgp ?? this.minProfitFloorEgp,
      roundingStepEgp: roundingStepEgp ?? this.roundingStepEgp,
    );
  }

  @override
  List<Object?> get props => [
    id,
    minWholesale,
    maxWholesale,
    profitPercent,
    minProfitFloorEgp,
    roundingStepEgp,
  ];
}

class OnDemandConfigModel extends Equatable {
  /// مفتاح الإيقاف العام للموديول (Kill Switch)
  final bool isModuleEnabled;

  /// شرائح التسعير التلقائي بالحد الأدنى للربح والتقريب الذكي
  final List<PricingTierModel> pricingTiers;

  /// الصلاحية المتدرجة حسب القسم بالساعات (Tiered TTL)
  final Map<String, int> categoryTtlHours;
  final int defaultTtlHours;

  /// مؤقت التصعيد التلقائي لرد المورد بالدقائق (SLA)
  final int supplierSlaMinutes;

  /// نسبة التغير القصوى المسموحة في السعر قبل الحجر الصحي (%)
  final double priceSanityMaxChangePercent;

  /// حد الثقة للذكاء الاصطناعي (أقل منه تظهر شارة للمراجعة)
  final double aiConfidenceThreshold;

  /// أتمتة التحديثات الآمنة (بدون تدخل يدوي)
  final bool autoApplySafePriceUpdates;
  final bool autoFreezeDisappearedItems;

  /// صمام أمان الهامش عند التحويل التلقائي لمورد بديل (بالجنيه)
  final double minMarginGuardrailEgp;

  /// مصروف التجميع والتغليف الافتراضي للمندوب لكل أوردر
  final double defaultRunnerFeeEgp;

  /// تنبيه مراجعة بضاعة الأمانة قبل انتهاء الـ 30 يوم
  final int consignmentAlertDays;

  /// شروط ترشيح مختبر السوق 80/20 (تعدد العملاء + المرتجعات)
  final int graduationMinUniqueBuyers;
  final int graduationMinTotalSold;
  final double graduationMaxReturnRatePercent;

  /// إعدادات بوت التليجرام والرابط السحري (الأتمتة المجانية)
  final String telegramBotUsername;
  final String telegramAdminChatId;
  final String magicLinkBaseUrl;
  final bool whatsappFallbackEnabled;

  /// إعدادات الظهور الديناميكي على الهوم والشارات والألوان (صفر ثوابت)
  final bool showOnDemandInHome;
  final bool mergeOnDemandCategoriesInHome;
  final int defaultOnDemandOrderLimit;
  final bool showOnDemandBadgeOnHomeCard;
  final String consignmentBadgeAr;
  final String consignmentBadgeEn;
  final String onDemandBadgeAr;
  final String onDemandBadgeEn;
  final String consignmentBadgeColorHex;
  final String onDemandBadgeColorHex;

  final DateTime updatedAt;

  const OnDemandConfigModel({
    required this.isModuleEnabled,
    required this.pricingTiers,
    required this.categoryTtlHours,
    required this.defaultTtlHours,
    required this.supplierSlaMinutes,
    required this.priceSanityMaxChangePercent,
    required this.aiConfidenceThreshold,
    required this.autoApplySafePriceUpdates,
    required this.autoFreezeDisappearedItems,
    required this.minMarginGuardrailEgp,
    required this.defaultRunnerFeeEgp,
    required this.consignmentAlertDays,
    required this.graduationMinUniqueBuyers,
    required this.graduationMinTotalSold,
    required this.graduationMaxReturnRatePercent,
    required this.telegramBotUsername,
    required this.telegramAdminChatId,
    required this.magicLinkBaseUrl,
    required this.whatsappFallbackEnabled,
    this.showOnDemandInHome = true,
    this.mergeOnDemandCategoriesInHome = true,
    this.defaultOnDemandOrderLimit = 5,
    this.showOnDemandBadgeOnHomeCard = true,
    this.consignmentBadgeAr = 'شحن فوري',
    this.consignmentBadgeEn = 'Instant Ship',
    this.onDemandBadgeAr = 'توفير ٢٤-٤٨ ساعة',
    this.onDemandBadgeEn = 'Ships in 24-48h',
    this.consignmentBadgeColorHex = '#0B1E3F',
    this.onDemandBadgeColorHex = '#FF9F0A',
    required this.updatedAt,
  });

  factory OnDemandConfigModel.defaults() {
    return OnDemandConfigModel(
      isModuleEnabled: true,
      pricingTiers: const [
        PricingTierModel(
          id: 'tier_low',
          minWholesale: 0,
          maxWholesale: 499.99,
          profitPercent: 20.0,
          minProfitFloorEgp: 60.0,
          roundingStepEgp: 5.0,
        ),
        PricingTierModel(
          id: 'tier_mid',
          minWholesale: 500,
          maxWholesale: 2999.99,
          profitPercent: 12.0,
          minProfitFloorEgp: 100.0,
          roundingStepEgp: 5.0,
        ),
        PricingTierModel(
          id: 'tier_high',
          minWholesale: 3000,
          maxWholesale: null,
          profitPercent: 8.0,
          minProfitFloorEgp: 250.0,
          roundingStepEgp: 10.0,
        ),
      ],
      categoryTtlHours: const {
        'Computers & Systems': 48,
        'PC Components': 48,
        'Displays & Monitors': 72,
        'Laptop Specific Parts': 72,
        'Networking': 120,
        'Security & Satellite': 120,
        'Peripherals & Accessories': 240,
        'Mobile Accessories': 240,
        'Cables & Adapters': 336,
        'Micro-Components & Maintenance': 336,
        'Uncategorized': 72,
      },
      defaultTtlHours: 72,
      supplierSlaMinutes: 25,
      priceSanityMaxChangePercent: 25.0,
      aiConfidenceThreshold: 0.85,
      autoApplySafePriceUpdates: true,
      autoFreezeDisappearedItems: true,
      minMarginGuardrailEgp: 50.0,
      defaultRunnerFeeEgp: 35.0,
      consignmentAlertDays: 25,
      graduationMinUniqueBuyers: 3,
      graduationMinTotalSold: 5,
      graduationMaxReturnRatePercent: 10.0,
      telegramBotUsername: '',
      telegramAdminChatId: '',
      magicLinkBaseUrl: '',
      whatsappFallbackEnabled: true,
      showOnDemandInHome: true,
      mergeOnDemandCategoriesInHome: true,
      defaultOnDemandOrderLimit: 5,
      showOnDemandBadgeOnHomeCard: true,
      consignmentBadgeAr: 'شحن فوري',
      consignmentBadgeEn: 'Instant Ship',
      onDemandBadgeAr: 'توفير ٢٤-٤٨ ساعة',
      onDemandBadgeEn: 'Ships in 24-48h',
      consignmentBadgeColorHex: '#0B1E3F',
      onDemandBadgeColorHex: '#FF9F0A',
      updatedAt: DateTime.now(),
    );
  }

  /// حساب سعر البيع التلقائي بدقة 100% مع حماية الحد الأدنى والتقريب لأعلى
  double calculateSellingPrice(
      double wholesalePrice, {
        double? supplierCustomPercent,
        double? supplierCustomFloorEgp,
      }) {
    if (wholesalePrice <= 0) return 0.0;

    PricingTierModel? matchedTier;
    for (final tier in pricingTiers) {
      if (tier.matches(wholesalePrice)) {
        matchedTier = tier;
        break;
      }
    }
    matchedTier ??= pricingTiers.isNotEmpty
        ? pricingTiers.last
        : const PricingTierModel(
      id: 'fallback',
      minWholesale: 0,
      profitPercent: 12.0,
      minProfitFloorEgp: 75.0,
      roundingStepEgp: 5.0,
    );

    final double effectivePercent =
        supplierCustomPercent ?? matchedTier.profitPercent;
    final double effectiveFloor =
        supplierCustomFloorEgp ?? matchedTier.minProfitFloorEgp;

    final double percentProfit = wholesalePrice * (effectivePercent / 100.0);
    final double effectiveProfit = math.max(percentProfit, effectiveFloor);
    final double rawSelling = wholesalePrice + effectiveProfit;

    final double step = matchedTier.roundingStepEgp;
    if (step > 0) {
      final double roundedUp = (rawSelling / step).ceil() * step;
      return odRoundMoney(roundedUp);
    }
    return odRoundMoney(rawSelling);
  }

  /// حارس الكوارث: يكتشف التغير السعري الشاذ (الحجر الصحي)
  bool isPriceAnomaly(double oldPrice, double newPrice) {
    if (newPrice <= 0) return true;
    if (oldPrice <= 0) return false;
    final double changePercent =
        ((newPrice - oldPrice).abs() / oldPrice) * 100.0;
    return changePercent > priceSanityMaxChangePercent;
  }

  /// صمام أمان الهامش عند التحويل لمورد بديل
  bool isMarginSafeForBackup({
    required double customerSellingPrice,
    required double backupWholesalePrice,
    double runnerFee = 0.0,
  }) {
    final double netMargin =
    odRoundMoney(customerSellingPrice - backupWholesalePrice - runnerFee);
    return netMargin >= minMarginGuardrailEgp;
  }

  /// جلب مدة الصلاحية بالساعات حسب القسم
  int getTtlHoursForCategory(String category) {
    return categoryTtlHours[category] ?? defaultTtlHours;
  }

  factory OnDemandConfigModel.fromJson(Map<String, dynamic> json) {
    final defaults = OnDemandConfigModel.defaults();

    final List<PricingTierModel> parsedTiers = [];
    if (json['pricingTiers'] is List) {
      for (final item in (json['pricingTiers'] as List)) {
        if (item is Map) {
          parsedTiers.add(
            PricingTierModel.fromJson(Map<String, dynamic>.from(item)),
          );
        }
      }
    }

    final Map<String, int> parsedTtl = Map<String, int>.from(
      defaults.categoryTtlHours,
    );
    if (json['categoryTtlHours'] is Map) {
      (json['categoryTtlHours'] as Map).forEach((key, value) {
        final k = key.toString().trim();
        final v = odParseInt(value);
        if (k.isNotEmpty && v > 0) {
          parsedTtl[k] = v;
        }
      });
    }

    String readStr(String key, String fallback) {
      final raw = (json[key] ?? '').toString().trim();
      return raw.isNotEmpty ? raw : fallback;
    }

    final int orderLimit = odParseInt(
      json['defaultOnDemandOrderLimit'],
      defaultValue: defaults.defaultOnDemandOrderLimit,
    );

    return OnDemandConfigModel(
      isModuleEnabled: odParseBool(
        json['isModuleEnabled'],
        defaultValue: defaults.isModuleEnabled,
      ),
      pricingTiers:
      parsedTiers.isNotEmpty ? parsedTiers : defaults.pricingTiers,
      categoryTtlHours: parsedTtl,
      defaultTtlHours: odParseInt(
        json['defaultTtlHours'],
        defaultValue: defaults.defaultTtlHours,
      ),
      supplierSlaMinutes: odParseInt(
        json['supplierSlaMinutes'],
        defaultValue: defaults.supplierSlaMinutes,
      ),
      priceSanityMaxChangePercent: odParseDouble(
        json['priceSanityMaxChangePercent'],
        defaultValue: defaults.priceSanityMaxChangePercent,
      ),
      aiConfidenceThreshold: odParseDouble(
        json['aiConfidenceThreshold'],
        defaultValue: defaults.aiConfidenceThreshold,
      ),
      autoApplySafePriceUpdates: odParseBool(
        json['autoApplySafePriceUpdates'],
        defaultValue: defaults.autoApplySafePriceUpdates,
      ),
      autoFreezeDisappearedItems: odParseBool(
        json['autoFreezeDisappearedItems'],
        defaultValue: defaults.autoFreezeDisappearedItems,
      ),
      minMarginGuardrailEgp: odParseDouble(
        json['minMarginGuardrailEgp'],
        defaultValue: defaults.minMarginGuardrailEgp,
      ),
      defaultRunnerFeeEgp: odParseDouble(
        json['defaultRunnerFeeEgp'],
        defaultValue: defaults.defaultRunnerFeeEgp,
      ),
      consignmentAlertDays: odParseInt(
        json['consignmentAlertDays'],
        defaultValue: defaults.consignmentAlertDays,
      ),
      graduationMinUniqueBuyers: odParseInt(
        json['graduationMinUniqueBuyers'],
        defaultValue: defaults.graduationMinUniqueBuyers,
      ),
      graduationMinTotalSold: odParseInt(
        json['graduationMinTotalSold'],
        defaultValue: defaults.graduationMinTotalSold,
      ),
      graduationMaxReturnRatePercent: odParseDouble(
        json['graduationMaxReturnRatePercent'],
        defaultValue: defaults.graduationMaxReturnRatePercent,
      ),
      telegramBotUsername: (json['telegramBotUsername'] ?? '').toString().trim(),
      telegramAdminChatId: (json['telegramAdminChatId'] ?? '').toString().trim(),
      magicLinkBaseUrl: (json['magicLinkBaseUrl'] ?? '').toString().trim(),
      whatsappFallbackEnabled: odParseBool(
        json['whatsappFallbackEnabled'],
        defaultValue: defaults.whatsappFallbackEnabled,
      ),
      showOnDemandInHome: odParseBool(
        json['showOnDemandInHome'],
        defaultValue: defaults.showOnDemandInHome,
      ),
      mergeOnDemandCategoriesInHome: odParseBool(
        json['mergeOnDemandCategoriesInHome'],
        defaultValue: defaults.mergeOnDemandCategoriesInHome,
      ),
      defaultOnDemandOrderLimit: orderLimit > 0 ? orderLimit : 5,
      showOnDemandBadgeOnHomeCard: odParseBool(
        json['showOnDemandBadgeOnHomeCard'],
        defaultValue: defaults.showOnDemandBadgeOnHomeCard,
      ),
      consignmentBadgeAr:
      readStr('consignmentBadgeAr', defaults.consignmentBadgeAr),
      consignmentBadgeEn:
      readStr('consignmentBadgeEn', defaults.consignmentBadgeEn),
      onDemandBadgeAr: readStr('onDemandBadgeAr', defaults.onDemandBadgeAr),
      onDemandBadgeEn: readStr('onDemandBadgeEn', defaults.onDemandBadgeEn),
      consignmentBadgeColorHex: readStr(
        'consignmentBadgeColorHex',
        defaults.consignmentBadgeColorHex,
      ),
      onDemandBadgeColorHex: readStr(
        'onDemandBadgeColorHex',
        defaults.onDemandBadgeColorHex,
      ),
      updatedAt: odParseDate(json['updatedAt']),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'isModuleEnabled': isModuleEnabled,
      'pricingTiers': pricingTiers.map((t) => t.toJson()).toList(),
      'categoryTtlHours': categoryTtlHours,
      'defaultTtlHours': defaultTtlHours,
      'supplierSlaMinutes': supplierSlaMinutes,
      'priceSanityMaxChangePercent': odRoundMoney(priceSanityMaxChangePercent),
      'aiConfidenceThreshold': aiConfidenceThreshold,
      'autoApplySafePriceUpdates': autoApplySafePriceUpdates,
      'autoFreezeDisappearedItems': autoFreezeDisappearedItems,
      'minMarginGuardrailEgp': odRoundMoney(minMarginGuardrailEgp),
      'defaultRunnerFeeEgp': odRoundMoney(defaultRunnerFeeEgp),
      'consignmentAlertDays': consignmentAlertDays,
      'graduationMinUniqueBuyers': graduationMinUniqueBuyers,
      'graduationMinTotalSold': graduationMinTotalSold,
      'graduationMaxReturnRatePercent':
      odRoundMoney(graduationMaxReturnRatePercent),
      'telegramBotUsername': telegramBotUsername,
      'telegramAdminChatId': telegramAdminChatId,
      'magicLinkBaseUrl': magicLinkBaseUrl,
      'whatsappFallbackEnabled': whatsappFallbackEnabled,
      'showOnDemandInHome': showOnDemandInHome,
      'mergeOnDemandCategoriesInHome': mergeOnDemandCategoriesInHome,
      'defaultOnDemandOrderLimit': defaultOnDemandOrderLimit,
      'showOnDemandBadgeOnHomeCard': showOnDemandBadgeOnHomeCard,
      'consignmentBadgeAr': consignmentBadgeAr,
      'consignmentBadgeEn': consignmentBadgeEn,
      'onDemandBadgeAr': onDemandBadgeAr,
      'onDemandBadgeEn': onDemandBadgeEn,
      'consignmentBadgeColorHex': consignmentBadgeColorHex,
      'onDemandBadgeColorHex': onDemandBadgeColorHex,
      'updatedAt': Timestamp.fromDate(updatedAt),
    };
  }

  OnDemandConfigModel copyWith({
    bool? isModuleEnabled,
    List<PricingTierModel>? pricingTiers,
    Map<String, int>? categoryTtlHours,
    int? defaultTtlHours,
    int? supplierSlaMinutes,
    double? priceSanityMaxChangePercent,
    double? aiConfidenceThreshold,
    bool? autoApplySafePriceUpdates,
    bool? autoFreezeDisappearedItems,
    double? minMarginGuardrailEgp,
    double? defaultRunnerFeeEgp,
    int? consignmentAlertDays,
    int? graduationMinUniqueBuyers,
    int? graduationMinTotalSold,
    double? graduationMaxReturnRatePercent,
    String? telegramBotUsername,
    String? telegramAdminChatId,
    String? magicLinkBaseUrl,
    bool? whatsappFallbackEnabled,
    bool? showOnDemandInHome,
    bool? mergeOnDemandCategoriesInHome,
    int? defaultOnDemandOrderLimit,
    bool? showOnDemandBadgeOnHomeCard,
    String? consignmentBadgeAr,
    String? consignmentBadgeEn,
    String? onDemandBadgeAr,
    String? onDemandBadgeEn,
    String? consignmentBadgeColorHex,
    String? onDemandBadgeColorHex,
    DateTime? updatedAt,
  }) {
    return OnDemandConfigModel(
      isModuleEnabled: isModuleEnabled ?? this.isModuleEnabled,
      pricingTiers: pricingTiers ?? this.pricingTiers,
      categoryTtlHours: categoryTtlHours ?? this.categoryTtlHours,
      defaultTtlHours: defaultTtlHours ?? this.defaultTtlHours,
      supplierSlaMinutes: supplierSlaMinutes ?? this.supplierSlaMinutes,
      priceSanityMaxChangePercent:
      priceSanityMaxChangePercent ?? this.priceSanityMaxChangePercent,
      aiConfidenceThreshold:
      aiConfidenceThreshold ?? this.aiConfidenceThreshold,
      autoApplySafePriceUpdates:
      autoApplySafePriceUpdates ?? this.autoApplySafePriceUpdates,
      autoFreezeDisappearedItems:
      autoFreezeDisappearedItems ?? this.autoFreezeDisappearedItems,
      minMarginGuardrailEgp:
      minMarginGuardrailEgp ?? this.minMarginGuardrailEgp,
      defaultRunnerFeeEgp: defaultRunnerFeeEgp ?? this.defaultRunnerFeeEgp,
      consignmentAlertDays: consignmentAlertDays ?? this.consignmentAlertDays,
      graduationMinUniqueBuyers:
      graduationMinUniqueBuyers ?? this.graduationMinUniqueBuyers,
      graduationMinTotalSold:
      graduationMinTotalSold ?? this.graduationMinTotalSold,
      graduationMaxReturnRatePercent:
      graduationMaxReturnRatePercent ?? this.graduationMaxReturnRatePercent,
      telegramBotUsername: telegramBotUsername ?? this.telegramBotUsername,
      telegramAdminChatId: telegramAdminChatId ?? this.telegramAdminChatId,
      magicLinkBaseUrl: magicLinkBaseUrl ?? this.magicLinkBaseUrl,
      whatsappFallbackEnabled:
      whatsappFallbackEnabled ?? this.whatsappFallbackEnabled,
      showOnDemandInHome: showOnDemandInHome ?? this.showOnDemandInHome,
      mergeOnDemandCategoriesInHome:
      mergeOnDemandCategoriesInHome ?? this.mergeOnDemandCategoriesInHome,
      defaultOnDemandOrderLimit:
      defaultOnDemandOrderLimit ?? this.defaultOnDemandOrderLimit,
      showOnDemandBadgeOnHomeCard:
      showOnDemandBadgeOnHomeCard ?? this.showOnDemandBadgeOnHomeCard,
      consignmentBadgeAr: consignmentBadgeAr ?? this.consignmentBadgeAr,
      consignmentBadgeEn: consignmentBadgeEn ?? this.consignmentBadgeEn,
      onDemandBadgeAr: onDemandBadgeAr ?? this.onDemandBadgeAr,
      onDemandBadgeEn: onDemandBadgeEn ?? this.onDemandBadgeEn,
      consignmentBadgeColorHex:
      consignmentBadgeColorHex ?? this.consignmentBadgeColorHex,
      onDemandBadgeColorHex:
      onDemandBadgeColorHex ?? this.onDemandBadgeColorHex,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  @override
  List<Object?> get props => [
    isModuleEnabled,
    pricingTiers,
    categoryTtlHours,
    defaultTtlHours,
    supplierSlaMinutes,
    priceSanityMaxChangePercent,
    aiConfidenceThreshold,
    autoApplySafePriceUpdates,
    autoFreezeDisappearedItems,
    minMarginGuardrailEgp,
    defaultRunnerFeeEgp,
    consignmentAlertDays,
    graduationMinUniqueBuyers,
    graduationMinTotalSold,
    graduationMaxReturnRatePercent,
    telegramBotUsername,
    telegramAdminChatId,
    magicLinkBaseUrl,
    whatsappFallbackEnabled,
    showOnDemandInHome,
    mergeOnDemandCategoriesInHome,
    defaultOnDemandOrderLimit,
    showOnDemandBadgeOnHomeCard,
    consignmentBadgeAr,
    consignmentBadgeEn,
    onDemandBadgeAr,
    onDemandBadgeEn,
    consignmentBadgeColorHex,
    onDemandBadgeColorHex,
    updatedAt,
  ];
}