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

  /// مفتاح تفعيل/إخفاء وحدة بضاعة الأمانة (مغلق افتراضياً كخيار مؤجل)
  final bool enableConsignmentModule;

  /// شرائح التسعير التلقائي بالحد الأدنى للربح والتقريب الذكي
  final List<PricingTierModel> pricingTiers;

  /// تكاليف التشغيل الخفية وحماية صافي الربح الحقيقي والشحن
  final double orderPackagingCostEgp; // فلاير + بابل + لزق + ستيكر + حبر
  final double orderOverheadPercent; // احتياطي عمولات دفع وتحصيل ومرتجعات RTS (%)
  final double minNetProfitEgp; // أقل صافي ربح حقيقي بعد خصم المصاريف الخفية
  final double freeShippingThresholdEgp; // حد الشحن المجاني (0 = مغلق)
  final bool enforcePrePublishLossGuard; // حارس منع البيع بالخسارة قبل النشر

  /// سياسات العروض والسيريال والشركاء
  final bool allowCouponOnBundles; // السماح بدمج الكوبون مع العروض المجمّعة
  final double serialRequiredThresholdEgp; // سقف السعر للسيريال الإجباري (0 = اختياري)
  final bool shareOnDemandProfitsWithPartners; // إدراج أرباح التوريد في توزيع الشركاء
  final double onDemandPartnerProfitSharePercent; // النسبة الداخلة في التوزيع (%)

  /// الصلاحية المتدرجة حسب القسم بالساعات (Tiered TTL)
  final Map<String, int> categoryTtlHours;
  final int defaultTtlHours;

  /// مؤقت التصعيد التلقائي لرد المورد بالدقائق (يبدأ بعد إرسال الدفعة)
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

  /// إعدادات الظهور الديناميكي على الهوم والشارات الثلاث والألوان (صفر ثوابت)
  final bool showOnDemandInHome;
  final bool mergeOnDemandCategoriesInHome;
  final int defaultOnDemandOrderLimit;
  final bool showOnDemandBadgeOnHomeCard;
  final String ownedStockBadgeAr;
  final String ownedStockBadgeEn;
  final String ownedStockBadgeColorHex;
  final String consignmentBadgeAr;
  final String consignmentBadgeEn;
  final String onDemandBadgeAr;
  final String onDemandBadgeEn;
  final String consignmentBadgeColorHex;
  final String onDemandBadgeColorHex;

  /// نصوص المصداقية وصفحة "كيف نعمل" (ديناميكية 100%)
  final String productTrustNoteAr;
  final String productTrustNoteEn;
  final String howWeWorkPolicyAr;
  final String howWeWorkPolicyEn;

  /// إعدادات نظام الدفعات المجمّعة للموردين (Supplier Inquiry Batching)
  final bool enableSupplierBatching;
  final List<String> defaultBatchSlots; // صيغة 24 ساعة مثل ['13:00', '17:00']
  final double urgentInquiryThresholdEgp;
  final String batchOrderPendingNoteAr;
  final String batchOrderPendingNoteEn;

  /// إعدادات سياسة العربون الذكي والدفع
  final bool enableSmartDeposit;
  final double depositThresholdEgp;
  final String depositType; // 'percent' | 'fixed' | 'shipping'
  final double depositValue;
  final String depositTransferInstructionsAr;
  final bool enablePaymobCheckout;

  /// إعدادات السلة المختلطة (Split Cart)
  final bool defaultCombineMixedCartShipment;
  final bool allowSplitShipmentChoice;
  final double extraSplitShipmentFeeEgp;

  /// قوالب رسائل واتساب الديناميكية
  final String whatsappCustomerConfirmTemplateAr;
  final String whatsappSupplierBatchTemplateAr;

  final DateTime updatedAt;

  static const String defaultOwnedBadgeAr = 'متوفر - شحن فوري';
  static const String defaultOwnedBadgeEn = 'In Stock - Fast Ship';
  static const String defaultConsignmentBadgeAr = 'متوفر - جاهز للتجهيز';
  static const String defaultConsignmentBadgeEn = 'Available - Ready to Pack';
  static const String defaultOnDemandBadgeAr =
      'متاح عند الطلب - تأكيد التوفر قبل الشحن';
  static const String defaultOnDemandBadgeEn =
      'On-Demand - Confirm Before Ship';

  const OnDemandConfigModel({
    required this.isModuleEnabled,
    this.enableConsignmentModule = false,
    required this.pricingTiers,
    this.orderPackagingCostEgp = 20.0,
    this.orderOverheadPercent = 3.0,
    this.minNetProfitEgp = 35.0,
    this.freeShippingThresholdEgp = 0.0,
    this.enforcePrePublishLossGuard = true,
    this.allowCouponOnBundles = false,
    this.serialRequiredThresholdEgp = 1000.0,
    this.shareOnDemandProfitsWithPartners = true,
    this.onDemandPartnerProfitSharePercent = 100.0,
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
    this.ownedStockBadgeAr = defaultOwnedBadgeAr,
    this.ownedStockBadgeEn = defaultOwnedBadgeEn,
    this.ownedStockBadgeColorHex = '#15803D',
    this.consignmentBadgeAr = defaultConsignmentBadgeAr,
    this.consignmentBadgeEn = defaultConsignmentBadgeEn,
    this.onDemandBadgeAr = defaultOnDemandBadgeAr,
    this.onDemandBadgeEn = defaultOnDemandBadgeEn,
    this.consignmentBadgeColorHex = '#0B1E3F',
    this.onDemandBadgeColorHex = '#FF9F0A',
    this.productTrustNoteAr =
    'لا يتم تحصيل أي مبلغ قبل تأكيد توفر المنتج والسعر النهائي معك.',
    this.productTrustNoteEn =
    'No payment is collected before confirming availability and final price with you.',
    this.howWeWorkPolicyAr =
    '• نؤكد توفر المنتج وسعره النهائي معك عبر واتساب قبل أي دفع أو شحن.\n'
        '• لا يوجد أي التزام مالي قبل موافقتك الواضحة على السعر النهائي.\n'
        '• فواتير واضحة تشمل السعر والشحن بدون أي رسوم مخفية.\n'
        '• الاستبدال والاسترجاع متاح خلال 14 يوماً وفق سياسة حماية المستهلك.',
    this.howWeWorkPolicyEn =
    '• We confirm product availability & final price via WhatsApp before payment.\n'
        '• Zero financial commitment prior to your confirmation.\n'
        '• Clear invoices with no hidden fees.\n'
        '• 14-day return & exchange policy.',
    this.enableSupplierBatching = true,
    this.defaultBatchSlots = const ['13:00', '17:00'],
    this.urgentInquiryThresholdEgp = 5000.0,
    this.batchOrderPendingNoteAr =
    'تم استلام طلبك بنجاح ✅ — يتم مراجعة التوفر والسعر النهائي في أقرب جولة تأكيد يومية ({next_batch_time})، وسنتواصل معك فوراً عبر واتساب قبل أي دفع أو شحن.',
    this.batchOrderPendingNoteEn =
    'Order received ✅ — Availability & final price will be checked in our next daily round ({next_batch_time}) and confirmed via WhatsApp before payment.',
    this.enableSmartDeposit = true,
    this.depositThresholdEgp = 2000.0,
    this.depositType = 'percent',
    this.depositValue = 10.0,
    this.depositTransferInstructionsAr =
    'يُطلب عربون جدية فقط بعد تأكيد التوفر الفعلي (عبر إنستا باي أو فودافون كاش)، ويُخصم بالكامل من إجمالي الفاتورة ويُرد وفق سياسة الاسترجاع المعلنة.',
    this.enablePaymobCheckout = false,
    this.defaultCombineMixedCartShipment = true,
    this.allowSplitShipmentChoice = true,
    this.extraSplitShipmentFeeEgp = 65.0,
    this.whatsappCustomerConfirmTemplateAr =
    'أهلاً {customer_name} 👋\nبخصوص طلبك رقم {order_code} من RAMY STORE:\n{items_list}\n✅ تم تأكيد التوفر.\nالسعر النهائي: {total_amount} ج.م (شامل الشحن).\n{deposit_line}\nيرجى الرد بـ "نعم" لتأكيد التنفيذ والشحن.',
    this.whatsappSupplierBatchTemplateAr =
    'السلام عليكم أستاذ {supplier_name}،\nكشف استعلام دفعة ({batch_slot}) — RAMY STORE:\n{items_list}\nيرجى تأكيد المتاح وأي تحديث سعر لنؤكد مع العملاء.',
    required this.updatedAt,
  });

  factory OnDemandConfigModel.defaults() {
    return OnDemandConfigModel(
      isModuleEnabled: true,
      enableConsignmentModule: false,
      orderPackagingCostEgp: 20.0,
      orderOverheadPercent: 3.0,
      minNetProfitEgp: 35.0,
      freeShippingThresholdEgp: 0.0,
      enforcePrePublishLossGuard: true,
      allowCouponOnBundles: false,
      serialRequiredThresholdEgp: 1000.0,
      shareOnDemandProfitsWithPartners: true,
      onDemandPartnerProfitSharePercent: 100.0,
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
      ownedStockBadgeAr: defaultOwnedBadgeAr,
      ownedStockBadgeEn: defaultOwnedBadgeEn,
      ownedStockBadgeColorHex: '#15803D',
      consignmentBadgeAr: defaultConsignmentBadgeAr,
      consignmentBadgeEn: defaultConsignmentBadgeEn,
      onDemandBadgeAr: defaultOnDemandBadgeAr,
      onDemandBadgeEn: defaultOnDemandBadgeEn,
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

  /// حساب التكاليف الخفية للأوردر (فلاير/بابل/طباعة + نسبة احتياطي عمولات ومرتجعات + مصروف إضافي)
  double calculateHiddenOrderCost({
    required double sellingPrice,
    double extraFee = 0.0,
  }) {
    if (sellingPrice <= 0) return odRoundMoney(orderPackagingCostEgp + extraFee);
    final double overhead = sellingPrice * (orderOverheadPercent / 100.0);
    return odRoundMoney(orderPackagingCostEgp + overhead + extraFee);
  }

  /// حساب صافي الربح الحقيقي في جيب المتجر بعد التكلفة الأساسية والتكاليف الخفية
  double calculateTrueNetProfit({
    required double sellingPrice,
    required double baseCost,
    double extraFee = 0.0,
  }) {
    final hidden = calculateHiddenOrderCost(
      sellingPrice: sellingPrice,
      extraFee: extraFee,
    );
    return odRoundMoney(sellingPrice - baseCost - hidden);
  }

  /// هل السعر يحقق خسارة فعلية بعد التكاليف الخفية؟
  bool isSellingAtLoss({
    required double sellingPrice,
    required double baseCost,
    double extraFee = 0.0,
  }) {
    if (sellingPrice <= 0) return true;
    return calculateTrueNetProfit(
      sellingPrice: sellingPrice,
      baseCost: baseCost,
      extraFee: extraFee,
    ) <=
        0;
  }

  /// هل صافي الربح أقل من الحد الأدنى المحدد في الإعدادات؟
  bool isBelowMinNetProfit({
    required double sellingPrice,
    required double baseCost,
    double extraFee = 0.0,
  }) {
    return calculateTrueNetProfit(
      sellingPrice: sellingPrice,
      baseCost: baseCost,
      extraFee: extraFee,
    ) <
        minNetProfitEgp;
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
    double shippingFee = 0.0,
    double otherFees = 0.0,
  }) {
    final double netMargin = odRoundMoney(
      customerSellingPrice -
          backupWholesalePrice -
          runnerFee -
          shippingFee -
          otherFees,
    );
    return netMargin >= minMarginGuardrailEgp;
  }

  /// جلب مدة الصلاحية بالساعات حسب القسم
  int getTtlHoursForCategory(String category) {
    return categoryTtlHours[category] ?? defaultTtlHours;
  }

  /// حساب قيمة العربون الذكي المطلوب (إن انطبقت الشروط)
  double calculateRequiredDeposit({
    required double onDemandTotalEgp,
    double shippingFeeEgp = 0.0,
    bool forceRequired = false,
    bool forceExempt = false,
  }) {
    if (!enableSmartDeposit || forceExempt) return 0.0;
    final bool qualifies =
        forceRequired || onDemandTotalEgp >= depositThresholdEgp;
    if (!qualifies || onDemandTotalEgp <= 0) return 0.0;

    switch (depositType) {
      case 'fixed':
        return odRoundMoney(math.min(depositValue, onDemandTotalEgp));
      case 'shipping':
        final double fee = shippingFeeEgp > 0 ? shippingFeeEgp : depositValue;
        return odRoundMoney(math.min(fee, onDemandTotalEgp));
      case 'percent':
      default:
        final double pct = (onDemandTotalEgp * (depositValue / 100.0));
        final double rounded = (pct / 5.0).ceil() * 5.0;
        return odRoundMoney(math.min(rounded, onDemandTotalEgp));
    }
  }

  /// استخراج أقرب ميعاد جولة تأكيد يومية للعميل بصيغة واضحة
  String getNextBatchSlotLabel({
    List<String>? customSlots,
    DateTime? now,
    bool isArabic = true,
  }) {
    final slots = (customSlots != null && customSlots.isNotEmpty)
        ? List<String>.from(customSlots)
        : List<String>.from(defaultBatchSlots);
    if (slots.isEmpty) {
      return isArabic ? 'أقرب جولة عمل' : 'Next business check';
    }
    slots.sort();
    final current = now ?? DateTime.now();
    final nowMinutes = current.hour * 60 + current.minute;

    String? picked;
    for (final slot in slots) {
      final parts = slot.split(':');
      if (parts.length != 2) continue;
      final h = int.tryParse(parts[0]) ?? 0;
      final m = int.tryParse(parts[1]) ?? 0;
      if ((h * 60 + m) > nowMinutes) {
        picked = slot;
        break;
      }
    }

    final bool isTomorrow = picked == null;
    final String finalSlot = picked ?? slots.first;
    final formatted = formatSlot12Hour(finalSlot, isArabic: isArabic);
    if (isTomorrow) {
      return isArabic ? 'غداً الساعة $formatted' : 'Tomorrow at $formatted';
    }
    return isArabic ? 'اليوم الساعة $formatted' : 'Today at $formatted';
  }

  static String formatSlot12Hour(String slot24, {bool isArabic = true}) {
    final parts = slot24.split(':');
    if (parts.length != 2) return slot24;
    final h = (int.tryParse(parts[0]) ?? 13).clamp(0, 23);
    final m = (int.tryParse(parts[1]) ?? 0).clamp(0, 59);
    final isPm = h >= 12;
    final h12 = h % 12 == 0 ? 12 : h % 12;
    final mStr = m.toString().padLeft(2, '0');
    final suffix = isArabic ? (isPm ? 'م' : 'ص') : (isPm ? 'PM' : 'AM');
    return '$h12:$mStr $suffix';
  }

  /// توليد رسالة تأكيد العميل من القالب الديناميكي
  String buildCustomerConfirmWhatsApp({
    required String customerName,
    required String orderCode,
    required String itemsList,
    required double totalAmount,
    double depositRequired = 0.0,
  }) {
    final depositLine = depositRequired > 0
        ? '💳 مطلوب عربون جدية: ${odRoundMoney(depositRequired).toStringAsFixed(0)} ج.م ($depositTransferInstructionsAr)'
        : '💵 الدفع عند الاستلام (لا يوجد عربون مطلوب).';
    return whatsappCustomerConfirmTemplateAr
        .replaceAll('{customer_name}', customerName)
        .replaceAll('{order_code}', orderCode)
        .replaceAll('{items_list}', itemsList)
        .replaceAll(
        '{total_amount}', odRoundMoney(totalAmount).toStringAsFixed(0))
        .replaceAll('{deposit_line}', depositLine);
  }

  /// توليد رسالة الدفعة المجمعة للمورد من القالب الديناميكي
  String buildSupplierBatchWhatsApp({
    required String supplierName,
    required String batchSlot,
    required String itemsList,
  }) {
    return whatsappSupplierBatchTemplateAr
        .replaceAll('{supplier_name}', supplierName)
        .replaceAll('{batch_slot}', batchSlot)
        .replaceAll('{items_list}', itemsList);
  }

  static bool _isBannedLegacyOnDemandBadge(String raw) {
    final s = raw.toLowerCase();
    return s.contains('24-48') ||
        s.contains('٢٤-٤٨') ||
        s.contains('24 - 48') ||
        s.contains('٢٤ - ٤٨');
  }

  static bool _isBannedLegacyConsignmentBadge(String raw) {
    final s = raw.trim().toLowerCase();
    return s == 'شحن فوري' || s == 'instant ship';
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

    final List<String> parsedSlots = [];
    if (json['defaultBatchSlots'] is List) {
      for (final s in (json['defaultBatchSlots'] as List)) {
        final str = s.toString().trim();
        if (RegExp(r'^\d{2}:\d{2}$').hasMatch(str)) {
          parsedSlots.add(str);
        }
      }
    }

    String readStr(String key, String fallback) {
      final raw = (json[key] ?? '').toString().trim();
      return raw.isNotEmpty ? raw : fallback;
    }

    final rawConsignAr =
    readStr('consignmentBadgeAr', defaults.consignmentBadgeAr);
    final rawConsignEn =
    readStr('consignmentBadgeEn', defaults.consignmentBadgeEn);
    final rawOnDemandAr =
    readStr('onDemandBadgeAr', defaults.onDemandBadgeAr);
    final rawOnDemandEn =
    readStr('onDemandBadgeEn', defaults.onDemandBadgeEn);

    final String safeConsignAr = _isBannedLegacyConsignmentBadge(rawConsignAr)
        ? defaults.consignmentBadgeAr
        : rawConsignAr;
    final String safeConsignEn = _isBannedLegacyConsignmentBadge(rawConsignEn)
        ? defaults.consignmentBadgeEn
        : rawConsignEn;
    final String safeOnDemandAr = _isBannedLegacyOnDemandBadge(rawOnDemandAr)
        ? defaults.onDemandBadgeAr
        : rawOnDemandAr;
    final String safeOnDemandEn = _isBannedLegacyOnDemandBadge(rawOnDemandEn)
        ? defaults.onDemandBadgeEn
        : rawOnDemandEn;

    final int orderLimit = odParseInt(
      json['defaultOnDemandOrderLimit'],
      defaultValue: defaults.defaultOnDemandOrderLimit,
    );

    final rawDepositType = (json['depositType'] ?? 'percent').toString().trim();
    final safeDepositType =
    ['percent', 'fixed', 'shipping'].contains(rawDepositType)
        ? rawDepositType
        : 'percent';

    return OnDemandConfigModel(
      isModuleEnabled: odParseBool(
        json['isModuleEnabled'],
        defaultValue: defaults.isModuleEnabled,
      ),
      enableConsignmentModule: odParseBool(
        json['enableConsignmentModule'],
        defaultValue: defaults.enableConsignmentModule,
      ),
      pricingTiers:
      parsedTiers.isNotEmpty ? parsedTiers : defaults.pricingTiers,
      orderPackagingCostEgp: odParseDouble(
        json['orderPackagingCostEgp'],
        defaultValue: defaults.orderPackagingCostEgp,
      ),
      orderOverheadPercent: odParseDouble(
        json['orderOverheadPercent'],
        defaultValue: defaults.orderOverheadPercent,
      ),
      minNetProfitEgp: odParseDouble(
        json['minNetProfitEgp'],
        defaultValue: defaults.minNetProfitEgp,
      ),
      freeShippingThresholdEgp: odParseDouble(
        json['freeShippingThresholdEgp'],
        defaultValue: defaults.freeShippingThresholdEgp,
      ),
      enforcePrePublishLossGuard: odParseBool(
        json['enforcePrePublishLossGuard'],
        defaultValue: defaults.enforcePrePublishLossGuard,
      ),
      allowCouponOnBundles: odParseBool(
        json['allowCouponOnBundles'],
        defaultValue: defaults.allowCouponOnBundles,
      ),
      serialRequiredThresholdEgp: odParseDouble(
        json['serialRequiredThresholdEgp'],
        defaultValue: defaults.serialRequiredThresholdEgp,
      ),
      shareOnDemandProfitsWithPartners: odParseBool(
        json['shareOnDemandProfitsWithPartners'],
        defaultValue: defaults.shareOnDemandProfitsWithPartners,
      ),
      onDemandPartnerProfitSharePercent: odParseDouble(
        json['onDemandPartnerProfitSharePercent'],
        defaultValue: defaults.onDemandPartnerProfitSharePercent,
      ),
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
      ownedStockBadgeAr:
      readStr('ownedStockBadgeAr', defaults.ownedStockBadgeAr),
      ownedStockBadgeEn:
      readStr('ownedStockBadgeEn', defaults.ownedStockBadgeEn),
      ownedStockBadgeColorHex: readStr(
        'ownedStockBadgeColorHex',
        defaults.ownedStockBadgeColorHex,
      ),
      consignmentBadgeAr: safeConsignAr,
      consignmentBadgeEn: safeConsignEn,
      onDemandBadgeAr: safeOnDemandAr,
      onDemandBadgeEn: safeOnDemandEn,
      consignmentBadgeColorHex: readStr(
        'consignmentBadgeColorHex',
        defaults.consignmentBadgeColorHex,
      ),
      onDemandBadgeColorHex: readStr(
        'onDemandBadgeColorHex',
        defaults.onDemandBadgeColorHex,
      ),
      productTrustNoteAr:
      readStr('productTrustNoteAr', defaults.productTrustNoteAr),
      productTrustNoteEn:
      readStr('productTrustNoteEn', defaults.productTrustNoteEn),
      howWeWorkPolicyAr:
      readStr('howWeWorkPolicyAr', defaults.howWeWorkPolicyAr),
      howWeWorkPolicyEn:
      readStr('howWeWorkPolicyEn', defaults.howWeWorkPolicyEn),
      enableSupplierBatching: odParseBool(
        json['enableSupplierBatching'],
        defaultValue: defaults.enableSupplierBatching,
      ),
      defaultBatchSlots:
      parsedSlots.isNotEmpty ? parsedSlots : defaults.defaultBatchSlots,
      urgentInquiryThresholdEgp: odParseDouble(
        json['urgentInquiryThresholdEgp'],
        defaultValue: defaults.urgentInquiryThresholdEgp,
      ),
      batchOrderPendingNoteAr: readStr(
        'batchOrderPendingNoteAr',
        defaults.batchOrderPendingNoteAr,
      ),
      batchOrderPendingNoteEn: readStr(
        'batchOrderPendingNoteEn',
        defaults.batchOrderPendingNoteEn,
      ),
      enableSmartDeposit: odParseBool(
        json['enableSmartDeposit'],
        defaultValue: defaults.enableSmartDeposit,
      ),
      depositThresholdEgp: odParseDouble(
        json['depositThresholdEgp'],
        defaultValue: defaults.depositThresholdEgp,
      ),
      depositType: safeDepositType,
      depositValue: odParseDouble(
        json['depositValue'],
        defaultValue: defaults.depositValue,
      ),
      depositTransferInstructionsAr: readStr(
        'depositTransferInstructionsAr',
        defaults.depositTransferInstructionsAr,
      ),
      enablePaymobCheckout: odParseBool(
        json['enablePaymobCheckout'],
        defaultValue: defaults.enablePaymobCheckout,
      ),
      defaultCombineMixedCartShipment: odParseBool(
        json['defaultCombineMixedCartShipment'],
        defaultValue: defaults.defaultCombineMixedCartShipment,
      ),
      allowSplitShipmentChoice: odParseBool(
        json['allowSplitShipmentChoice'],
        defaultValue: defaults.allowSplitShipmentChoice,
      ),
      extraSplitShipmentFeeEgp: odParseDouble(
        json['extraSplitShipmentFeeEgp'],
        defaultValue: defaults.extraSplitShipmentFeeEgp,
      ),
      whatsappCustomerConfirmTemplateAr: readStr(
        'whatsappCustomerConfirmTemplateAr',
        defaults.whatsappCustomerConfirmTemplateAr,
      ),
      whatsappSupplierBatchTemplateAr: readStr(
        'whatsappSupplierBatchTemplateAr',
        defaults.whatsappSupplierBatchTemplateAr,
      ),
      updatedAt: odParseDate(json['updatedAt']),
    );
  }

  /// نسخة عامة آمنة تُنسخ تلقائياً إلى settings/store_public_config لقراءة الزوار بدون كشف الأسرار الداخلية
  Map<String, dynamic> toPublicJson() {
    return {
      'isModuleEnabled': isModuleEnabled,
      'enableConsignmentModule': enableConsignmentModule,
      'freeShippingThresholdEgp': odRoundMoney(freeShippingThresholdEgp),
      'allowCouponOnBundles': allowCouponOnBundles,
      'showOnDemandInHome': showOnDemandInHome,
      'mergeOnDemandCategoriesInHome': mergeOnDemandCategoriesInHome,
      'defaultOnDemandOrderLimit': defaultOnDemandOrderLimit,
      'showOnDemandBadgeOnHomeCard': showOnDemandBadgeOnHomeCard,
      'ownedStockBadgeAr': ownedStockBadgeAr,
      'ownedStockBadgeEn': ownedStockBadgeEn,
      'ownedStockBadgeColorHex': ownedStockBadgeColorHex,
      'consignmentBadgeAr': consignmentBadgeAr,
      'consignmentBadgeEn': consignmentBadgeEn,
      'onDemandBadgeAr': onDemandBadgeAr,
      'onDemandBadgeEn': onDemandBadgeEn,
      'consignmentBadgeColorHex': consignmentBadgeColorHex,
      'onDemandBadgeColorHex': onDemandBadgeColorHex,
      'productTrustNoteAr': productTrustNoteAr,
      'productTrustNoteEn': productTrustNoteEn,
      'howWeWorkPolicyAr': howWeWorkPolicyAr,
      'howWeWorkPolicyEn': howWeWorkPolicyEn,
      'enableSupplierBatching': enableSupplierBatching,
      'defaultBatchSlots': defaultBatchSlots,
      'batchOrderPendingNoteAr': batchOrderPendingNoteAr,
      'batchOrderPendingNoteEn': batchOrderPendingNoteEn,
      'enableSmartDeposit': enableSmartDeposit,
      'depositThresholdEgp': odRoundMoney(depositThresholdEgp),
      'depositType': depositType,
      'depositValue': odRoundMoney(depositValue),
      'depositTransferInstructionsAr': depositTransferInstructionsAr,
      'enablePaymobCheckout': enablePaymobCheckout,
      'defaultCombineMixedCartShipment': defaultCombineMixedCartShipment,
      'allowSplitShipmentChoice': allowSplitShipmentChoice,
      'extraSplitShipmentFeeEgp': odRoundMoney(extraSplitShipmentFeeEgp),
      'updatedAt': Timestamp.fromDate(updatedAt),
    };
  }

  Map<String, dynamic> toJson() {
    return {
      'isModuleEnabled': isModuleEnabled,
      'enableConsignmentModule': enableConsignmentModule,
      'pricingTiers': pricingTiers.map((t) => t.toJson()).toList(),
      'orderPackagingCostEgp': odRoundMoney(orderPackagingCostEgp),
      'orderOverheadPercent': odRoundMoney(orderOverheadPercent),
      'minNetProfitEgp': odRoundMoney(minNetProfitEgp),
      'freeShippingThresholdEgp': odRoundMoney(freeShippingThresholdEgp),
      'enforcePrePublishLossGuard': enforcePrePublishLossGuard,
      'allowCouponOnBundles': allowCouponOnBundles,
      'serialRequiredThresholdEgp': odRoundMoney(serialRequiredThresholdEgp),
      'shareOnDemandProfitsWithPartners': shareOnDemandProfitsWithPartners,
      'onDemandPartnerProfitSharePercent':
      odRoundMoney(onDemandPartnerProfitSharePercent),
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
      'ownedStockBadgeAr': ownedStockBadgeAr,
      'ownedStockBadgeEn': ownedStockBadgeEn,
      'ownedStockBadgeColorHex': ownedStockBadgeColorHex,
      'consignmentBadgeAr': consignmentBadgeAr,
      'consignmentBadgeEn': consignmentBadgeEn,
      'onDemandBadgeAr': onDemandBadgeAr,
      'onDemandBadgeEn': onDemandBadgeEn,
      'consignmentBadgeColorHex': consignmentBadgeColorHex,
      'onDemandBadgeColorHex': onDemandBadgeColorHex,
      'productTrustNoteAr': productTrustNoteAr,
      'productTrustNoteEn': productTrustNoteEn,
      'howWeWorkPolicyAr': howWeWorkPolicyAr,
      'howWeWorkPolicyEn': howWeWorkPolicyEn,
      'enableSupplierBatching': enableSupplierBatching,
      'defaultBatchSlots': defaultBatchSlots,
      'urgentInquiryThresholdEgp': odRoundMoney(urgentInquiryThresholdEgp),
      'batchOrderPendingNoteAr': batchOrderPendingNoteAr,
      'batchOrderPendingNoteEn': batchOrderPendingNoteEn,
      'enableSmartDeposit': enableSmartDeposit,
      'depositThresholdEgp': odRoundMoney(depositThresholdEgp),
      'depositType': depositType,
      'depositValue': odRoundMoney(depositValue),
      'depositTransferInstructionsAr': depositTransferInstructionsAr,
      'enablePaymobCheckout': enablePaymobCheckout,
      'defaultCombineMixedCartShipment': defaultCombineMixedCartShipment,
      'allowSplitShipmentChoice': allowSplitShipmentChoice,
      'extraSplitShipmentFeeEgp': odRoundMoney(extraSplitShipmentFeeEgp),
      'whatsappCustomerConfirmTemplateAr': whatsappCustomerConfirmTemplateAr,
      'whatsappSupplierBatchTemplateAr': whatsappSupplierBatchTemplateAr,
      'updatedAt': Timestamp.fromDate(updatedAt),
    };
  }

  OnDemandConfigModel copyWith({
    bool? isModuleEnabled,
    bool? enableConsignmentModule,
    List<PricingTierModel>? pricingTiers,
    double? orderPackagingCostEgp,
    double? orderOverheadPercent,
    double? minNetProfitEgp,
    double? freeShippingThresholdEgp,
    bool? enforcePrePublishLossGuard,
    bool? allowCouponOnBundles,
    double? serialRequiredThresholdEgp,
    bool? shareOnDemandProfitsWithPartners,
    double? onDemandPartnerProfitSharePercent,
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
    String? ownedStockBadgeAr,
    String? ownedStockBadgeEn,
    String? ownedStockBadgeColorHex,
    String? consignmentBadgeAr,
    String? consignmentBadgeEn,
    String? onDemandBadgeAr,
    String? onDemandBadgeEn,
    String? consignmentBadgeColorHex,
    String? onDemandBadgeColorHex,
    String? productTrustNoteAr,
    String? productTrustNoteEn,
    String? howWeWorkPolicyAr,
    String? howWeWorkPolicyEn,
    bool? enableSupplierBatching,
    List<String>? defaultBatchSlots,
    double? urgentInquiryThresholdEgp,
    String? batchOrderPendingNoteAr,
    String? batchOrderPendingNoteEn,
    bool? enableSmartDeposit,
    double? depositThresholdEgp,
    String? depositType,
    double? depositValue,
    String? depositTransferInstructionsAr,
    bool? enablePaymobCheckout,
    bool? defaultCombineMixedCartShipment,
    bool? allowSplitShipmentChoice,
    double? extraSplitShipmentFeeEgp,
    String? whatsappCustomerConfirmTemplateAr,
    String? whatsappSupplierBatchTemplateAr,
    DateTime? updatedAt,
  }) {
    return OnDemandConfigModel(
      isModuleEnabled: isModuleEnabled ?? this.isModuleEnabled,
      enableConsignmentModule:
      enableConsignmentModule ?? this.enableConsignmentModule,
      pricingTiers: pricingTiers ?? this.pricingTiers,
      orderPackagingCostEgp:
      orderPackagingCostEgp ?? this.orderPackagingCostEgp,
      orderOverheadPercent: orderOverheadPercent ?? this.orderOverheadPercent,
      minNetProfitEgp: minNetProfitEgp ?? this.minNetProfitEgp,
      freeShippingThresholdEgp:
      freeShippingThresholdEgp ?? this.freeShippingThresholdEgp,
      enforcePrePublishLossGuard:
      enforcePrePublishLossGuard ?? this.enforcePrePublishLossGuard,
      allowCouponOnBundles: allowCouponOnBundles ?? this.allowCouponOnBundles,
      serialRequiredThresholdEgp:
      serialRequiredThresholdEgp ?? this.serialRequiredThresholdEgp,
      shareOnDemandProfitsWithPartners: shareOnDemandProfitsWithPartners ??
          this.shareOnDemandProfitsWithPartners,
      onDemandPartnerProfitSharePercent: onDemandPartnerProfitSharePercent ??
          this.onDemandPartnerProfitSharePercent,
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
      ownedStockBadgeAr: ownedStockBadgeAr ?? this.ownedStockBadgeAr,
      ownedStockBadgeEn: ownedStockBadgeEn ?? this.ownedStockBadgeEn,
      ownedStockBadgeColorHex:
      ownedStockBadgeColorHex ?? this.ownedStockBadgeColorHex,
      consignmentBadgeAr: consignmentBadgeAr ?? this.consignmentBadgeAr,
      consignmentBadgeEn: consignmentBadgeEn ?? this.consignmentBadgeEn,
      onDemandBadgeAr: onDemandBadgeAr ?? this.onDemandBadgeAr,
      onDemandBadgeEn: onDemandBadgeEn ?? this.onDemandBadgeEn,
      consignmentBadgeColorHex:
      consignmentBadgeColorHex ?? this.consignmentBadgeColorHex,
      onDemandBadgeColorHex:
      onDemandBadgeColorHex ?? this.onDemandBadgeColorHex,
      productTrustNoteAr: productTrustNoteAr ?? this.productTrustNoteAr,
      productTrustNoteEn: productTrustNoteEn ?? this.productTrustNoteEn,
      howWeWorkPolicyAr: howWeWorkPolicyAr ?? this.howWeWorkPolicyAr,
      howWeWorkPolicyEn: howWeWorkPolicyEn ?? this.howWeWorkPolicyEn,
      enableSupplierBatching:
      enableSupplierBatching ?? this.enableSupplierBatching,
      defaultBatchSlots: defaultBatchSlots ?? this.defaultBatchSlots,
      urgentInquiryThresholdEgp:
      urgentInquiryThresholdEgp ?? this.urgentInquiryThresholdEgp,
      batchOrderPendingNoteAr:
      batchOrderPendingNoteAr ?? this.batchOrderPendingNoteAr,
      batchOrderPendingNoteEn:
      batchOrderPendingNoteEn ?? this.batchOrderPendingNoteEn,
      enableSmartDeposit: enableSmartDeposit ?? this.enableSmartDeposit,
      depositThresholdEgp: depositThresholdEgp ?? this.depositThresholdEgp,
      depositType: depositType ?? this.depositType,
      depositValue: depositValue ?? this.depositValue,
      depositTransferInstructionsAr:
      depositTransferInstructionsAr ?? this.depositTransferInstructionsAr,
      enablePaymobCheckout: enablePaymobCheckout ?? this.enablePaymobCheckout,
      defaultCombineMixedCartShipment: defaultCombineMixedCartShipment ??
          this.defaultCombineMixedCartShipment,
      allowSplitShipmentChoice:
      allowSplitShipmentChoice ?? this.allowSplitShipmentChoice,
      extraSplitShipmentFeeEgp:
      extraSplitShipmentFeeEgp ?? this.extraSplitShipmentFeeEgp,
      whatsappCustomerConfirmTemplateAr: whatsappCustomerConfirmTemplateAr ??
          this.whatsappCustomerConfirmTemplateAr,
      whatsappSupplierBatchTemplateAr: whatsappSupplierBatchTemplateAr ??
          this.whatsappSupplierBatchTemplateAr,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  @override
  List<Object?> get props => [
    isModuleEnabled,
    enableConsignmentModule,
    pricingTiers,
    orderPackagingCostEgp,
    orderOverheadPercent,
    minNetProfitEgp,
    freeShippingThresholdEgp,
    enforcePrePublishLossGuard,
    allowCouponOnBundles,
    serialRequiredThresholdEgp,
    shareOnDemandProfitsWithPartners,
    onDemandPartnerProfitSharePercent,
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
    ownedStockBadgeAr,
    ownedStockBadgeEn,
    ownedStockBadgeColorHex,
    consignmentBadgeAr,
    consignmentBadgeEn,
    onDemandBadgeAr,
    onDemandBadgeEn,
    consignmentBadgeColorHex,
    onDemandBadgeColorHex,
    productTrustNoteAr,
    productTrustNoteEn,
    howWeWorkPolicyAr,
    howWeWorkPolicyEn,
    enableSupplierBatching,
    defaultBatchSlots,
    urgentInquiryThresholdEgp,
    batchOrderPendingNoteAr,
    batchOrderPendingNoteEn,
    enableSmartDeposit,
    depositThresholdEgp,
    depositType,
    depositValue,
    depositTransferInstructionsAr,
    enablePaymobCheckout,
    defaultCombineMixedCartShipment,
    allowSplitShipmentChoice,
    extraSplitShipmentFeeEgp,
    whatsappCustomerConfirmTemplateAr,
    whatsappSupplierBatchTemplateAr,
    updatedAt,
  ];
}