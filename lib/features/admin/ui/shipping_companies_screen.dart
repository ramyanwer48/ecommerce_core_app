import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import '../../../core/localization/locale_cubit.dart';

typedef CourierJsonMap = Map<String, dynamic>;
typedef CourierDocList = List<QueryDocumentSnapshot>;

class _ShippingZoneDefinition {
  final String key;
  final String labelAr;
  final String labelEn;
  final double defaultCustomerFee;
  final double defaultCourierFee;

  const _ShippingZoneDefinition({
    required this.key,
    required this.labelAr,
    required this.labelEn,
    required this.defaultCustomerFee,
    required this.defaultCourierFee,
  });
}

class ShippingCompaniesScreen extends StatefulWidget {
  const ShippingCompaniesScreen({super.key});

  @override
  State<ShippingCompaniesScreen> createState() =>
      _ShippingCompaniesScreenState();
}

class _ShippingCompaniesScreenState extends State<ShippingCompaniesScreen> {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  final FirebaseAuth _auth = FirebaseAuth.instance;
  final Color primaryNavy = const Color(0xFF0D1B2A);
  final Color brandOrange = Colors.orange.shade600;
  final Color successGreen = const Color(0xFF10B981);

  static final TextInputFormatter _decimalFormatter =
  FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d{0,2}'));

  static const List<_ShippingZoneDefinition> _shippingZones = [
    _ShippingZoneDefinition(
      key: 'abu_hammad',
      labelAr: 'داخل أبو حماد',
      labelEn: 'Inside Abu Hammad',
      defaultCustomerFee: 25.0,
      defaultCourierFee: 20.0,
    ),
    _ShippingZoneDefinition(
      key: 'sharqia',
      labelAr: 'الشرقية (بلبيس / العاشر / الزقازيق / المراكز)',
      labelEn: 'Sharqia (Bilbeis / 10th of Ramadan / Zagazig)',
      defaultCustomerFee: 45.0,
      defaultCourierFee: 40.0,
    ),
    _ShippingZoneDefinition(
      key: 'cairo_giza',
      labelAr: 'القاهرة والجيزة',
      labelEn: 'Cairo & Giza',
      defaultCustomerFee: 65.0,
      defaultCourierFee: 60.0,
    ),
    _ShippingZoneDefinition(
      key: 'qalyubia',
      labelAr: 'القليوبية',
      labelEn: 'Qalyubia',
      defaultCustomerFee: 65.0,
      defaultCourierFee: 60.0,
    ),
    _ShippingZoneDefinition(
      key: 'canal',
      labelAr: 'مدن القناة (الإسماعيلية / السويس / بورسعيد)',
      labelEn: 'Canal Cities (Ismailia / Suez / Port Said)',
      defaultCustomerFee: 75.0,
      defaultCourierFee: 70.0,
    ),
    _ShippingZoneDefinition(
      key: 'delta',
      labelAr: 'الدلتا (بحري)',
      labelEn: 'Delta Governorates',
      defaultCustomerFee: 75.0,
      defaultCourierFee: 70.0,
    ),
    _ShippingZoneDefinition(
      key: 'alexandria',
      labelAr: 'الإسكندرية',
      labelEn: 'Alexandria',
      defaultCustomerFee: 75.0,
      defaultCourierFee: 70.0,
    ),
    _ShippingZoneDefinition(
      key: 'upper_egypt',
      labelAr: 'الصعيد (قبلي)',
      labelEn: 'Upper Egypt',
      defaultCustomerFee: 95.0,
      defaultCourierFee: 90.0,
    ),
    _ShippingZoneDefinition(
      key: 'border',
      labelAr:
      'المحافظات الحدودية (البحر الأحمر / مطروح / سيناء / الوادي الجديد)',
      labelEn: 'Border & Red Sea Governorates',
      defaultCustomerFee: 120.0,
      defaultCourierFee: 115.0,
    ),
  ];

  String _searchQuery = '';
  String _selectedAdvisorZoneKey = 'sharqia';

  double _toDouble(dynamic value) {
    if (value == null) return 0.0;
    if (value is num) return value.toDouble();
    return double.tryParse(value.toString().trim()) ?? 0.0;
  }

  int _toInt(dynamic value) {
    if (value == null) return 0;
    if (value is num) return value.toInt();
    return int.tryParse(value.toString().trim()) ?? 0;
  }

  double _roundMoney(double value) {
    if (!value.isFinite) return 0.0;
    return (value * 100).round() / 100.0;
  }

  String _formatCleanMoney(double value) {
    final double rounded = _roundMoney(value);
    if (rounded == rounded.toInt()) {
      return rounded.toInt().toString();
    }
    return rounded.toStringAsFixed(2);
  }

  double _extractCourierZoneFee(
      CourierJsonMap courierData,
      String zoneKey,
      ) {
    final double fallbackFee = _toDouble(courierData['defaultFee']);
    final Object? rawRates = courierData['zoneRates'];
    if (rawRates is Map && rawRates[zoneKey] != null) {
      final double parsed = _toDouble(rawRates[zoneKey]);
      if (parsed > 0 || rawRates[zoneKey] == 0 || rawRates[zoneKey] == '0') {
        return _roundMoney(parsed);
      }
    }
    return _roundMoney(fallbackFee);
  }

  double _extractCourierRating(CourierJsonMap courierData) {
    final double raw = _toDouble(courierData['rating']);
    if (raw <= 0) return 4.0;
    return raw.clamp(1.0, 5.0).toDouble();
  }

  void _disposeControllersSafely(List<TextEditingController> controllers) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      for (final controller in controllers) {
        try {
          controller.dispose();
        } catch (_) {}
      }
    });
  }

  void _handleBackNavigation(BuildContext context) {
    if (Navigator.canPop(context)) {
      Navigator.pop(context);
    } else {
      Navigator.pushReplacementNamed(context, '/admin');
    }
  }

  void _showSnack(String message, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          message,
          style: const TextStyle(
            fontFamily: 'Cairo',
            fontWeight: FontWeight.bold,
          ),
        ),
        backgroundColor: isError ? Colors.red.shade600 : successGreen,
      ),
    );
  }

  String _treasuryLabelFromKey(String key, bool isArabic) {
    switch (key) {
      case 'cash_drawer':
        return isArabic ? 'الخزينة (كاش الدرج)' : 'Cash Drawer';
      case 'e_wallet':
        return isArabic ? 'المحفظة الإلكترونية' : 'E-Wallet';
      default:
        return isArabic ? 'حساب إنستا باي / البنك' : 'Bank / InstaPay';
    }
  }

  void _showSuccessDialog({String? customTitle, String? customBody}) {
    final bool isArabic = context.isArabicRead;
    showDialog<void>(
      context: context,
      builder: (dialogContext) => Directionality(
        textDirection: isArabic ? TextDirection.rtl : TextDirection.ltr,
        child: AlertDialog(
          shape:
          RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          title: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: Colors.green.withValues(alpha: 0.1),
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.check_circle_rounded,
                  color: Colors.green,
                  size: 28,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  customTitle ??
                      (isArabic ? 'تمت الإضافة بنجاح' : 'Added Successfully'),
                  style: TextStyle(
                    color: primaryNavy,
                    fontWeight: FontWeight.bold,
                    fontFamily: 'Cairo',
                    fontSize: 17,
                  ),
                ),
              ),
            ],
          ),
          content: Text(
            customBody ??
                (isArabic
                    ? 'تم تسجيل جهة الشحن أو المندوب بنجاح وأصبح جاهزاً للاستخدام في البوالص.'
                    : 'The shipping company or courier has been registered and is ready for waybills.'),
            style: const TextStyle(
              fontFamily: 'Cairo',
              fontSize: 14,
              color: Colors.black87,
            ),
          ),
          actions: [
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: primaryNavy,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              onPressed: () => Navigator.pop(dialogContext),
              child: Text(
                isArabic ? 'حسناً' : 'OK',
                style: const TextStyle(
                  color: Colors.white,
                  fontFamily: 'Cairo',
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// نافذة تعديل تسعيرة العملاء حسب المنطقة (settings/shipping_rates)
  Future<void> _openCustomerShippingRatesModal() async {
    final bool isArabic = context.isArabicRead;
    final String currency = isArabic ? 'ج.م' : 'EGP';

    final Map<String, double> loadedFees = {
      for (final z in _shippingZones) z.key: z.defaultCustomerFee,
    };

    try {
      final DocumentSnapshot doc = await _firestore
          .collection('settings')
          .doc('shipping_rates')
          .get();
      if (doc.exists && doc.data() is Map) {
        final CourierJsonMap data = CourierJsonMap.from(doc.data() as Map);
        final Object? rawRates = data['rates'];
        if (rawRates is List) {
          for (final entry in rawRates) {
            if (entry is! Map) continue;
            final String key = (entry['key'] ?? '').toString().trim();
            if (loadedFees.containsKey(key)) {
              loadedFees[key] = _roundMoney(_toDouble(entry['feeEgp']));
            }
          }
        }
      }
    } catch (_) {}

    if (!mounted) return;

    final Map<String, TextEditingController> controllers = {
      for (final z in _shippingZones)
        z.key: TextEditingController(
          text: _formatCleanMoney(loadedFees[z.key] ?? z.defaultCustomerFee),
        ),
    };

    bool isSaving = false;

    final bool? saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (modalCtx) {
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            return Directionality(
              textDirection: isArabic ? TextDirection.rtl : TextDirection.ltr,
              child: Container(
                constraints: BoxConstraints(
                  maxHeight: MediaQuery.of(ctx).size.height * 0.88,
                ),
                padding: EdgeInsets.fromLTRB(
                  20,
                  16,
                  20,
                  MediaQuery.of(ctx).viewInsets.bottom + 20,
                ),
                decoration: const BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Center(
                      child: Container(
                        width: 40,
                        height: 4,
                        decoration: BoxDecoration(
                          color: Colors.grey.shade300,
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Icon(
                          Icons.price_change_rounded,
                          color: brandOrange,
                          size: 24,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            isArabic
                                ? 'تسعيرة الشحن للعملاء في Checkout'
                                : 'Customer Checkout Shipping Rates',
                            style: TextStyle(
                              fontFamily: 'Cairo',
                              fontWeight: FontWeight.bold,
                              fontSize: 15.5,
                              color: primaryNavy,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      isArabic
                          ? 'الأسعار التي تظهر للعميل عند اختيار محافظته أو منطقته (انطلاقاً من أبو حماد).'
                          : 'Rates shown to customers based on their governorate/zone.',
                      style: const TextStyle(
                        fontFamily: 'Cairo',
                        fontSize: 11.5,
                        color: Colors.black54,
                      ),
                    ),
                    const Divider(height: 18),
                    Flexible(
                      child: ListView.separated(
                        shrinkWrap: true,
                        itemCount: _shippingZones.length,
                        separatorBuilder: (_, _) =>
                        const Divider(height: 10, color: Color(0xFFEEEEEE)),
                        itemBuilder: (_, idx) {
                          final zone = _shippingZones[idx];
                          final ctrl = controllers[zone.key]!;
                          return Row(
                            children: [
                              Expanded(
                                flex: 3,
                                child: Text(
                                  isArabic ? zone.labelAr : zone.labelEn,
                                  style: TextStyle(
                                    fontFamily: 'Cairo',
                                    fontWeight: FontWeight.bold,
                                    fontSize: 12.5,
                                    color: primaryNavy,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 10),
                              SizedBox(
                                width: 105,
                                child: TextField(
                                  controller: ctrl,
                                  keyboardType:
                                  const TextInputType.numberWithOptions(
                                    decimal: true,
                                  ),
                                  inputFormatters: [_decimalFormatter],
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    fontFamily: 'Cairo',
                                    fontWeight: FontWeight.bold,
                                    fontSize: 13.5,
                                    color: primaryNavy,
                                  ),
                                  decoration: InputDecoration(
                                    suffixText: currency,
                                    suffixStyle: const TextStyle(
                                      fontFamily: 'Cairo',
                                      fontSize: 11,
                                    ),
                                    isDense: true,
                                    contentPadding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 8,
                                    ),
                                    filled: true,
                                    fillColor: const Color(0xFFF5F7FA),
                                    border: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(10),
                                      borderSide: BorderSide.none,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          );
                        },
                      ),
                    ),
                    const SizedBox(height: 16),
                    ElevatedButton.icon(
                      onPressed: isSaving
                          ? null
                          : () async {
                        setModalState(() => isSaving = true);
                        try {
                          final rateEntries = <CourierJsonMap>[];
                          for (final zone in _shippingZones) {
                            final double fee = _roundMoney(
                              _toDouble(controllers[zone.key]!.text),
                            );
                            rateEntries.add({
                              'key': zone.key,
                              'nameAr': zone.labelAr,
                              'nameEn': zone.labelEn,
                              'feeEgp': fee,
                            });
                          }

                          await _firestore
                              .collection('settings')
                              .doc('shipping_rates')
                              .set({
                            'originCity': 'أبو حماد',
                            'rates': rateEntries,
                            'updatedAt': FieldValue.serverTimestamp(),
                          }, SetOptions(merge: true));

                          if (ctx.mounted) {
                            Navigator.pop(ctx, true);
                          }
                        } catch (e) {
                          if (ctx.mounted) {
                            setModalState(() => isSaving = false);
                            _showSnack(
                              isArabic
                                  ? 'خطأ في حفظ تسعيرة العملاء: $e'
                                  : 'Error saving rates: $e',
                              isError: true,
                            );
                          }
                        }
                      },
                      style: ElevatedButton.styleFrom(
                        backgroundColor: brandOrange,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 13),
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
                          color: Colors.white,
                        ),
                      )
                          : const Icon(Icons.save_rounded),
                      label: Text(
                        isArabic
                            ? 'حفظ ونشر تسعيرة العملاء'
                            : 'Save & Publish Customer Rates',
                        style: const TextStyle(
                          fontFamily: 'Cairo',
                          fontWeight: FontWeight.bold,
                          fontSize: 14,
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

    _disposeControllersSafely(controllers.values.toList());

    if (saved == true) {
      _showSnack(
        isArabic
            ? 'تم تحديث تسعيرة الشحن للعملاء بنجاح ✅'
            : 'Customer shipping rates updated ✅',
      );
    }
  }

  /// نافذة تعديل تسعيرة الـ 9 مناطق وتقييم جودة الشركة داخل كارت الشركة
  Future<void> _openCourierRatesAndEvaluationModal({
    required String courierId,
    required String courierName,
    required CourierJsonMap initialData,
  }) async {
    final bool isArabic = context.isArabicRead;
    final String currency = isArabic ? 'ج.م' : 'EGP';

    final Object? rawZoneRates = initialData['zoneRates'];
    final Map existingRates = rawZoneRates is Map ? rawZoneRates : const {};
    final double fallbackDefaultFee =
    _roundMoney(_toDouble(initialData['defaultFee']));

    final Map<String, TextEditingController> zoneControllers = {
      for (final z in _shippingZones)
        z.key: TextEditingController(
          text: _formatCleanMoney(
            existingRates[z.key] != null
                ? _toDouble(existingRates[z.key])
                : (fallbackDefaultFee > 0
                ? fallbackDefaultFee
                : z.defaultCourierFee),
          ),
        ),
    };

    double currentRating = _extractCourierRating(initialData);
    final TextEditingController damageCountCtrl = TextEditingController(
      text: _toInt(initialData['damageIncidents']).toString(),
    );
    final TextEditingController lossCountCtrl = TextEditingController(
      text: _toInt(initialData['lostIncidents']).toString(),
    );
    final TextEditingController rtsCountCtrl = TextEditingController(
      text: _toInt(initialData['rtsIncidents']).toString(),
    );
    final TextEditingController notesCtrl = TextEditingController(
      text: (initialData['evaluationNotes'] ?? '').toString(),
    );

    bool isSaving = false;

    final bool? updated = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (modalCtx) {
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            return Directionality(
              textDirection: isArabic ? TextDirection.rtl : TextDirection.ltr,
              child: Container(
                constraints: BoxConstraints(
                  maxHeight: MediaQuery.of(ctx).size.height * 0.90,
                ),
                padding: EdgeInsets.fromLTRB(
                  20,
                  16,
                  20,
                  MediaQuery.of(ctx).viewInsets.bottom + 20,
                ),
                decoration: const BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
                ),
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Center(
                        child: Container(
                          width: 40,
                          height: 4,
                          decoration: BoxDecoration(
                            color: Colors.grey.shade300,
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Icon(
                            Icons.tune_rounded,
                            color: brandOrange,
                            size: 24,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              isArabic
                                  ? 'أسعار وتقييم الشركة — $courierName'
                                  : 'Rates & Evaluation — $courierName',
                              style: TextStyle(
                                fontFamily: 'Cairo',
                                fontWeight: FontWeight.bold,
                                fontSize: 15.5,
                                color: primaryNavy,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF5F7FA),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: Colors.grey.shade300),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              isArabic
                                  ? 'تقييم الشركة وسجل الأمان:'
                                  : 'Courier Rating & Safety Log:',
                              style: TextStyle(
                                fontFamily: 'Cairo',
                                fontWeight: FontWeight.bold,
                                fontSize: 13,
                                color: primaryNavy,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: List.generate(5, (i) {
                                final double starVal = i + 1.0;
                                final bool active = currentRating >= starVal;
                                return IconButton(
                                  onPressed: isSaving
                                      ? null
                                      : () => setModalState(
                                        () => currentRating = starVal,
                                  ),
                                  icon: Icon(
                                    active
                                        ? Icons.star_rounded
                                        : Icons.star_outline_rounded,
                                    color: Colors.amber.shade600,
                                    size: 32,
                                  ),
                                );
                              }),
                            ),
                            Center(
                              child: Text(
                                isArabic
                                    ? 'التقييم: ${currentRating.toStringAsFixed(1)} / 5.0'
                                    : 'Rating: ${currentRating.toStringAsFixed(1)} / 5.0',
                                style: TextStyle(
                                  fontFamily: 'Cairo',
                                  fontWeight: FontWeight.bold,
                                  fontSize: 12,
                                  color: primaryNavy,
                                ),
                              ),
                            ),
                            const SizedBox(height: 10),
                            Row(
                              children: [
                                Expanded(
                                  child: TextField(
                                    controller: damageCountCtrl,
                                    keyboardType: TextInputType.number,
                                    inputFormatters: [
                                      FilteringTextInputFormatter.digitsOnly,
                                    ],
                                    textAlign: TextAlign.center,
                                    style: const TextStyle(
                                      fontFamily: 'Cairo',
                                      fontWeight: FontWeight.bold,
                                      fontSize: 13,
                                    ),
                                    decoration: InputDecoration(
                                      labelText:
                                      isArabic ? 'مرات التلف' : 'Damage',
                                      labelStyle: const TextStyle(
                                        fontFamily: 'Cairo',
                                        fontSize: 11,
                                      ),
                                      isDense: true,
                                      filled: true,
                                      fillColor: Colors.white,
                                      border: OutlineInputBorder(
                                        borderRadius: BorderRadius.circular(10),
                                        borderSide: BorderSide.none,
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: TextField(
                                    controller: lossCountCtrl,
                                    keyboardType: TextInputType.number,
                                    inputFormatters: [
                                      FilteringTextInputFormatter.digitsOnly,
                                    ],
                                    textAlign: TextAlign.center,
                                    style: const TextStyle(
                                      fontFamily: 'Cairo',
                                      fontWeight: FontWeight.bold,
                                      fontSize: 13,
                                    ),
                                    decoration: InputDecoration(
                                      labelText:
                                      isArabic ? 'مرات الفقدان' : 'Lost',
                                      labelStyle: const TextStyle(
                                        fontFamily: 'Cairo',
                                        fontSize: 11,
                                      ),
                                      isDense: true,
                                      filled: true,
                                      fillColor: Colors.white,
                                      border: OutlineInputBorder(
                                        borderRadius: BorderRadius.circular(10),
                                        borderSide: BorderSide.none,
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: TextField(
                                    controller: rtsCountCtrl,
                                    keyboardType: TextInputType.number,
                                    inputFormatters: [
                                      FilteringTextInputFormatter.digitsOnly,
                                    ],
                                    textAlign: TextAlign.center,
                                    style: const TextStyle(
                                      fontFamily: 'Cairo',
                                      fontWeight: FontWeight.bold,
                                      fontSize: 13,
                                    ),
                                    decoration: InputDecoration(
                                      labelText:
                                      isArabic ? 'مرتجع RTS' : 'RTS Count',
                                      labelStyle: const TextStyle(
                                        fontFamily: 'Cairo',
                                        fontSize: 11,
                                      ),
                                      isDense: true,
                                      filled: true,
                                      fillColor: Colors.white,
                                      border: OutlineInputBorder(
                                        borderRadius: BorderRadius.circular(10),
                                        borderSide: BorderSide.none,
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 10),
                            TextField(
                              controller: notesCtrl,
                              maxLines: 2,
                              style: const TextStyle(
                                fontFamily: 'Cairo',
                                fontSize: 12.5,
                              ),
                              decoration: InputDecoration(
                                labelText: isArabic
                                    ? 'ملاحظات الأداء (الالتزام، الحفاظ على الطرود، سرعة التوريد)'
                                    : 'Performance notes (care, speed, reliability)',
                                labelStyle: const TextStyle(
                                  fontFamily: 'Cairo',
                                  fontSize: 11.5,
                                ),
                                filled: true,
                                fillColor: Colors.white,
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(10),
                                  borderSide: BorderSide.none,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),
                      Text(
                        isArabic
                            ? 'تكلفة الشحن من أبو حماد حسب المنطقة:'
                            : 'Shipping Cost from Abu Hammad by Zone:',
                        style: TextStyle(
                          fontFamily: 'Cairo',
                          fontWeight: FontWeight.bold,
                          fontSize: 13.5,
                          color: primaryNavy,
                        ),
                      ),
                      const SizedBox(height: 10),
                      ..._shippingZones.map((zone) {
                        final ctrl = zoneControllers[zone.key]!;
                        return Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: Row(
                            children: [
                              Expanded(
                                flex: 3,
                                child: Text(
                                  isArabic ? zone.labelAr : zone.labelEn,
                                  style: TextStyle(
                                    fontFamily: 'Cairo',
                                    fontWeight: FontWeight.bold,
                                    fontSize: 12,
                                    color: primaryNavy,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 10),
                              SizedBox(
                                width: 105,
                                child: TextField(
                                  controller: ctrl,
                                  keyboardType:
                                  const TextInputType.numberWithOptions(
                                    decimal: true,
                                  ),
                                  inputFormatters: [_decimalFormatter],
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    fontFamily: 'Cairo',
                                    fontWeight: FontWeight.bold,
                                    fontSize: 13,
                                    color: primaryNavy,
                                  ),
                                  decoration: InputDecoration(
                                    suffixText: currency,
                                    suffixStyle: const TextStyle(
                                      fontFamily: 'Cairo',
                                      fontSize: 11,
                                    ),
                                    isDense: true,
                                    contentPadding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 8,
                                    ),
                                    filled: true,
                                    fillColor: const Color(0xFFF5F7FA),
                                    border: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(10),
                                      borderSide: BorderSide.none,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        );
                      }),
                      const SizedBox(height: 14),
                      ElevatedButton.icon(
                        onPressed: isSaving
                            ? null
                            : () async {
                          setModalState(() => isSaving = true);
                          try {
                            final zoneRatesMap = <String, double>{};
                            for (final zone in _shippingZones) {
                              zoneRatesMap[zone.key] = _roundMoney(
                                _toDouble(zoneControllers[zone.key]!.text),
                              );
                            }

                            final double sharqiaOrDefault =
                                zoneRatesMap['sharqia'] ??
                                    fallbackDefaultFee;

                            await _firestore
                                .collection('couriers')
                                .doc(courierId)
                                .set({
                              'zoneRates': zoneRatesMap,
                              'defaultFee': sharqiaOrDefault,
                              'rating': currentRating,
                              'damageIncidents':
                              _toInt(damageCountCtrl.text),
                              'lostIncidents': _toInt(lossCountCtrl.text),
                              'rtsIncidents': _toInt(rtsCountCtrl.text),
                              'evaluationNotes': notesCtrl.text.trim(),
                              'updatedAt': FieldValue.serverTimestamp(),
                            }, SetOptions(merge: true));

                            if (ctx.mounted) {
                              Navigator.pop(ctx, true);
                            }
                          } catch (e) {
                            if (ctx.mounted) {
                              setModalState(() => isSaving = false);
                              _showSnack(
                                isArabic
                                    ? 'خطأ في حفظ التعديلات: $e'
                                    : 'Error saving courier updates: $e',
                                isError: true,
                              );
                            }
                          }
                        },
                        style: ElevatedButton.styleFrom(
                          backgroundColor: brandOrange,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(vertical: 13),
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
                            color: Colors.white,
                          ),
                        )
                            : const Icon(Icons.check_circle_rounded),
                        label: Text(
                          isArabic
                              ? 'حفظ أسعار وتقييم الشركة'
                              : 'Save Courier Rates & Rating',
                          style: const TextStyle(
                            fontFamily: 'Cairo',
                            fontWeight: FontWeight.bold,
                            fontSize: 14,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        );
      },
    );

    _disposeControllersSafely([
      ...zoneControllers.values,
      damageCountCtrl,
      lossCountCtrl,
      rtsCountCtrl,
      notesCtrl,
    ]);

    if (updated == true) {
      _showSnack(
        isArabic
            ? 'تم حفظ أسعار وتقييم ($courierName) بنجاح ✅'
            : 'Saved rates and rating for $courierName ✅',
      );
    }
  }

  /// كارت المستشار الذكي لاختيار أرخص وأفضل شركة للمنطقة المحددة من واقع الشركات النشطة
  Widget _buildSmartCourierAdvisorCard({
    required CourierDocList allDocs,
    required bool isArabic,
    required String currency,
  }) {
    final activeCandidates = <CourierJsonMap>[];

    for (final doc in allDocs) {
      final Object? raw = doc.data();
      if (raw is! Map) continue;
      final CourierJsonMap data = CourierJsonMap.from(raw);
      final bool isActive =
          data['isActive'] != false && data['isActive'] != 'false';
      if (!isActive) continue;

      final String name = (data['name'] ?? '').toString().trim();
      if (name.isEmpty) continue;

      final double fee = _extractCourierZoneFee(data, _selectedAdvisorZoneKey);
      final double rating = _extractCourierRating(data);
      final int damage = _toInt(data['damageIncidents']);
      final int lost = _toInt(data['lostIncidents']);
      final int rts = _toInt(data['rtsIncidents']);
      final int riskEvents = damage + lost + rts;

      final double safetyPenalty = (damage * 1.2) + (lost * 1.5) + (rts * 0.4);
      final double effectiveQualityScore =
      (rating - safetyPenalty).clamp(0.5, 5.0).toDouble();

      activeCandidates.add({
        'id': doc.id,
        'name': name,
        'fee': fee,
        'rating': rating,
        'damage': damage,
        'lost': lost,
        'rts': rts,
        'riskEvents': riskEvents,
        'qualityScore': effectiveQualityScore,
      });
    }

    final _ShippingZoneDefinition selectedZone = _shippingZones.firstWhere(
          (z) => z.key == _selectedAdvisorZoneKey,
      orElse: () => _shippingZones.first,
    );

    CourierJsonMap? cheapestCandidate;
    CourierJsonMap? bestOverallCandidate;

    if (activeCandidates.isNotEmpty) {
      final byPrice = [...activeCandidates]..sort((a, b) {
        final int cmp = (a['fee'] as double).compareTo(b['fee'] as double);
        if (cmp != 0) return cmp;
        return (b['qualityScore'] as double)
            .compareTo(a['qualityScore'] as double);
      });
      cheapestCandidate = byPrice.first;

      final bySmartValue = [...activeCandidates]..sort((a, b) {
        final double scoreA = (a['qualityScore'] as double) * 20.0 -
            (a['fee'] as double) * 0.35;
        final double scoreB = (b['qualityScore'] as double) * 20.0 -
            (b['fee'] as double) * 0.35;
        return scoreB.compareTo(scoreA);
      });
      bestOverallCandidate = bySmartValue.first;
    }

    final String bestName =
    bestOverallCandidate != null ? bestOverallCandidate['name'].toString() : '';
    final double bestFee = bestOverallCandidate != null
        ? (bestOverallCandidate['fee'] as double)
        : 0.0;
    final double bestRating = bestOverallCandidate != null
        ? (bestOverallCandidate['rating'] as double)
        : 0.0;

    final String cheapName =
    cheapestCandidate != null ? cheapestCandidate['name'].toString() : '';
    final double cheapFee =
    cheapestCandidate != null ? (cheapestCandidate['fee'] as double) : 0.0;
    final int cheapRisk = cheapestCandidate != null
        ? (cheapestCandidate['riskEvents'] as int)
        : 0;

    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: primaryNavy.withValues(alpha: 0.2),
          width: 1.4,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.auto_awesome_rounded, color: brandOrange, size: 20),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  isArabic
                      ? 'مستشار اختيار الشركة (الأرخص والأفضل)'
                      : 'Smart Courier Advisor (Cheapest & Best)',
                  style: TextStyle(
                    fontFamily: 'Cairo',
                    fontWeight: FontWeight.bold,
                    fontSize: 13.5,
                    color: primaryNavy,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: _shippingZones.map((zone) {
                final bool selected = zone.key == _selectedAdvisorZoneKey;
                return Padding(
                  padding: const EdgeInsetsDirectional.only(end: 6),
                  child: InkWell(
                    onTap: () =>
                        setState(() => _selectedAdvisorZoneKey = zone.key),
                    borderRadius: BorderRadius.circular(10),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: selected ? primaryNavy : const Color(0xFFF4F7FB),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: selected ? brandOrange : Colors.grey.shade300,
                        ),
                      ),
                      child: Text(
                        isArabic
                            ? zone.labelAr.split(' (').first
                            : zone.labelEn.split(' (').first,
                        style: TextStyle(
                          fontFamily: 'Cairo',
                          fontSize: 11.5,
                          fontWeight: FontWeight.bold,
                          color: selected ? Colors.white : primaryNavy,
                        ),
                      ),
                    ),
                  ),
                );
              }).toList(),
            ),
          ),
          const SizedBox(height: 10),
          if (activeCandidates.isEmpty)
            Text(
              isArabic
                  ? 'أضف وفعّل شركة شحن واحدة على الأقل لتظهر المقارنة والترشيح.'
                  : 'Add and enable at least one courier to see recommendations.',
              style: const TextStyle(
                fontFamily: 'Cairo',
                fontSize: 12,
                color: Colors.black54,
              ),
            )
          else ...[
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: Colors.green.shade50,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: Colors.green.shade300),
              ),
              child: Row(
                children: [
                  Icon(
                    Icons.verified_rounded,
                    color: Colors.green.shade700,
                    size: 20,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      isArabic
                          ? 'الأفضل للمنطقة (${selectedZone.labelAr.split(' (').first}): $bestName — السعر ${context.fmtNum(_formatCleanMoney(bestFee))} $currency • تقييم ${bestRating.toStringAsFixed(1)}/5'
                          : 'Best for ${selectedZone.labelEn.split(' (').first}: $bestName — ${_formatCleanMoney(bestFee)} $currency • ${bestRating.toStringAsFixed(1)}/5',
                      style: TextStyle(
                        fontFamily: 'Cairo',
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                        color: Colors.green.shade900,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 6),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: const Color(0xFFFFF8EE),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: brandOrange.withValues(alpha: 0.45)),
              ),
              child: Row(
                children: [
                  Icon(
                    Icons.savings_rounded,
                    color: brandOrange,
                    size: 20,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      isArabic
                          ? 'الأرخص سعراً: $cheapName (${context.fmtNum(_formatCleanMoney(cheapFee))} $currency)${cheapRisk > 0 ? ' — تنبيه: سجل $cheapRisk ملاحظة تلف/فقدان/مرتجع' : ' — سجل أمان نظيف'}'
                          : 'Cheapest option: $cheapName (${_formatCleanMoney(cheapFee)} $currency)',
                      style: TextStyle(
                        fontFamily: 'Cairo',
                        fontSize: 11.8,
                        fontWeight: FontWeight.bold,
                        color: primaryNavy,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  /// نافذة تسوية التحويل البنكي لشركة الشحن (خصم الشحن + فرق الوزن + عمولة COD + خسائر RTS وتحويل الصافي للخزينة)
  Future<void> _openCourierSettlementModal({
    required String courierId,
    required String courierName,
    required double currentCustodyBalance,
    required double defaultShippingFee,
  }) async {
    final bool isArabic = context.isArabicRead;
    final String currency = isArabic ? 'ج.م' : 'EGP';

    var unsettledOrderDocs = <QueryDocumentSnapshot>[];
    double unsettledOrdersCodSum = 0.0;
    try {
      final QuerySnapshot ordersSnap = await _firestore
          .collection('orders')
          .where('courierId', isEqualTo: courierId)
          .where('courierSettled', isEqualTo: false)
          .get();

      for (final doc in ordersSnap.docs) {
        final Object? raw = doc.data();
        if (raw is! Map) continue;
        final String st = (raw['status'] ?? '').toString();
        if (st == 'Delivered' && raw['courierCustodyRecorded'] == true) {
          unsettledOrderDocs.add(doc);
          unsettledOrdersCodSum = _roundMoney(
            unsettledOrdersCodSum +
                _toDouble(
                  raw['courierCodCollected'] ?? raw['remainingCodAmount'],
                ),
          );
        }
      }
    } catch (_) {}

    if (!mounted) return;

    final double suggestedGrossCod = currentCustodyBalance > 0
        ? currentCustodyBalance
        : unsettledOrdersCodSum;
    final double suggestedShipping =
    unsettledOrderDocs.isNotEmpty && defaultShippingFee > 0
        ? _roundMoney(unsettledOrderDocs.length * defaultShippingFee)
        : 0.0;

    final TextEditingController grossCodCtrl = TextEditingController(
      text: suggestedGrossCod > 0 ? _formatCleanMoney(suggestedGrossCod) : '0',
    );
    final TextEditingController shippingCostCtrl = TextEditingController(
      text: suggestedShipping > 0 ? _formatCleanMoney(suggestedShipping) : '0',
    );
    final TextEditingController weightDiffCtrl =
    TextEditingController(text: '0');
    final TextEditingController codCommissionCtrl =
    TextEditingController(text: '0');
    final TextEditingController rtsLossCtrl = TextEditingController(text: '0');
    final TextEditingController refCtrl = TextEditingController();

    String selectedTreasury = 'bank_instapay';
    bool markOrdersSettled = unsettledOrderDocs.isNotEmpty;
    bool isSubmitting = false;

    final bool? settled = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (modalCtx) {
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            final double grossCod = _roundMoney(_toDouble(grossCodCtrl.text));
            final double shippingFee =
            _roundMoney(_toDouble(shippingCostCtrl.text));
            final double weightDiff =
            _roundMoney(_toDouble(weightDiffCtrl.text));
            final double codCommission =
            _roundMoney(_toDouble(codCommissionCtrl.text));
            final double rtsLoss = _roundMoney(_toDouble(rtsLossCtrl.text));

            final double totalDeductions = _roundMoney(
              shippingFee + weightDiff + codCommission + rtsLoss,
            );
            final double netSettlement =
            _roundMoney(grossCod - totalDeductions);

            Widget treasuryChip({
              required String key,
              required String labelAr,
              required String labelEn,
              required IconData icon,
            }) {
              final bool active = selectedTreasury == key;
              return Expanded(
                child: InkWell(
                  onTap: isSubmitting
                      ? null
                      : () => setModalState(() => selectedTreasury = key),
                  borderRadius: BorderRadius.circular(10),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      vertical: 9,
                      horizontal: 6,
                    ),
                    decoration: BoxDecoration(
                      color: active ? primaryNavy : const Color(0xFFF4F7FB),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: active ? brandOrange : Colors.grey.shade300,
                        width: active ? 1.5 : 1,
                      ),
                    ),
                    child: Column(
                      children: [
                        Icon(
                          icon,
                          size: 18,
                          color: active ? brandOrange : primaryNavy,
                        ),
                        const SizedBox(height: 3),
                        Text(
                          isArabic ? labelAr : labelEn,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontFamily: 'Cairo',
                            fontSize: 11,
                            fontWeight: FontWeight.bold,
                            color: active ? Colors.white : primaryNavy,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            }

            return Directionality(
              textDirection: isArabic ? TextDirection.rtl : TextDirection.ltr,
              child: Container(
                constraints: BoxConstraints(
                  maxHeight: MediaQuery.of(ctx).size.height * 0.90,
                ),
                padding: EdgeInsets.fromLTRB(
                  20,
                  16,
                  20,
                  MediaQuery.of(ctx).viewInsets.bottom + 20,
                ),
                decoration: const BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
                ),
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Center(
                        child: Container(
                          width: 40,
                          height: 4,
                          decoration: BoxDecoration(
                            color: Colors.grey.shade300,
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                      ),
                      const SizedBox(height: 14),
                      Row(
                        children: [
                          Icon(
                            Icons.account_balance_rounded,
                            color: brandOrange,
                            size: 26,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              isArabic
                                  ? 'تسوية التحويل البنكي — $courierName'
                                  : 'Bank Settlement — $courierName',
                              style: TextStyle(
                                fontFamily: 'Cairo',
                                fontWeight: FontWeight.bold,
                                fontSize: 15.5,
                                color: primaryNavy,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF4F7FB),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: Colors.grey.shade300),
                        ),
                        child: Text(
                          isArabic
                              ? 'العهدة الحالية المسجلة: ${context.fmtNum(_formatCleanMoney(currentCustodyBalance))} $currency • بوالص بانتظار التسوية: ${context.fmtNum(unsettledOrderDocs.length)}'
                              : 'Current Custody: ${_formatCleanMoney(currentCustodyBalance)} $currency • Unsettled Waybills: ${unsettledOrderDocs.length}',
                          style: TextStyle(
                            fontFamily: 'Cairo',
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                            color: primaryNavy,
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: grossCodCtrl,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        inputFormatters: [_decimalFormatter],
                        onChanged: (_) => setModalState(() {}),
                        style: TextStyle(
                          fontFamily: 'Cairo',
                          fontWeight: FontWeight.bold,
                          fontSize: 15,
                          color: primaryNavy,
                        ),
                        decoration: InputDecoration(
                          labelText: isArabic
                              ? 'إجمالي التحصيل المُسوّى من العهدة (COD)'
                              : 'Gross COD Settled from Custody',
                          labelStyle: const TextStyle(
                            fontFamily: 'Cairo',
                            fontSize: 12.5,
                          ),
                          prefixIcon: Icon(
                            Icons.payments_rounded,
                            color: brandOrange,
                          ),
                          filled: true,
                          fillColor: const Color(0xFFF5F7FA),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide: BorderSide.none,
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: shippingCostCtrl,
                              keyboardType:
                              const TextInputType.numberWithOptions(
                                decimal: true,
                              ),
                              inputFormatters: [_decimalFormatter],
                              onChanged: (_) => setModalState(() {}),
                              style: const TextStyle(
                                fontFamily: 'Cairo',
                                fontWeight: FontWeight.bold,
                              ),
                              decoration: InputDecoration(
                                labelText: isArabic
                                    ? 'مصاريف الشحن الفعلية'
                                    : 'Actual Shipping',
                                labelStyle: const TextStyle(
                                  fontFamily: 'Cairo',
                                  fontSize: 11.5,
                                ),
                                filled: true,
                                fillColor: const Color(0xFFF5F7FA),
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(10),
                                  borderSide: BorderSide.none,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: TextField(
                              controller: weightDiffCtrl,
                              keyboardType:
                              const TextInputType.numberWithOptions(
                                decimal: true,
                              ),
                              inputFormatters: [_decimalFormatter],
                              onChanged: (_) => setModalState(() {}),
                              style: const TextStyle(
                                fontFamily: 'Cairo',
                                fontWeight: FontWeight.bold,
                              ),
                              decoration: InputDecoration(
                                labelText:
                                isArabic ? 'فرق الوزن' : 'Weight Diff',
                                labelStyle: const TextStyle(
                                  fontFamily: 'Cairo',
                                  fontSize: 11.5,
                                ),
                                filled: true,
                                fillColor: const Color(0xFFF5F7FA),
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(10),
                                  borderSide: BorderSide.none,
                                ),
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
                              controller: codCommissionCtrl,
                              keyboardType:
                              const TextInputType.numberWithOptions(
                                decimal: true,
                              ),
                              inputFormatters: [_decimalFormatter],
                              onChanged: (_) => setModalState(() {}),
                              style: const TextStyle(
                                fontFamily: 'Cairo',
                                fontWeight: FontWeight.bold,
                              ),
                              decoration: InputDecoration(
                                labelText: isArabic
                                    ? 'عمولة التحصيل COD'
                                    : 'COD Commission',
                                labelStyle: const TextStyle(
                                  fontFamily: 'Cairo',
                                  fontSize: 11.5,
                                ),
                                filled: true,
                                fillColor: const Color(0xFFF5F7FA),
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(10),
                                  borderSide: BorderSide.none,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: TextField(
                              controller: rtsLossCtrl,
                              keyboardType:
                              const TextInputType.numberWithOptions(
                                decimal: true,
                              ),
                              inputFormatters: [_decimalFormatter],
                              onChanged: (_) => setModalState(() {}),
                              style: const TextStyle(
                                fontFamily: 'Cairo',
                                fontWeight: FontWeight.bold,
                              ),
                              decoration: InputDecoration(
                                labelText: isArabic
                                    ? 'خسائر مرتجع RTS'
                                    : 'RTS Losses',
                                labelStyle: const TextStyle(
                                  fontFamily: 'Cairo',
                                  fontSize: 11.5,
                                ),
                                filled: true,
                                fillColor: const Color(0xFFF5F7FA),
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(10),
                                  borderSide: BorderSide.none,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: refCtrl,
                        style: const TextStyle(
                          fontFamily: 'Cairo',
                          fontSize: 13,
                        ),
                        decoration: InputDecoration(
                          labelText: isArabic
                              ? 'رقم مرجع التحويل البنكي / كشف التسوية (اختياري)'
                              : 'Bank Transfer / Settlement Ref (Optional)',
                          labelStyle: const TextStyle(
                            fontFamily: 'Cairo',
                            fontSize: 12,
                          ),
                          prefixIcon: const Icon(
                            Icons.receipt_long_rounded,
                            size: 19,
                          ),
                          filled: true,
                          fillColor: const Color(0xFFF5F7FA),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(10),
                            borderSide: BorderSide.none,
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      Text(
                        netSettlement >= 0
                            ? (isArabic
                            ? 'الخزينة المستقبِلة لصافي التحويل:'
                            : 'Receiving Treasury Account:')
                            : (isArabic
                            ? 'الخزينة التي يُسدد منها الفرق للشركة:'
                            : 'Treasury Paying Deficit to Courier:'),
                        style: TextStyle(
                          fontFamily: 'Cairo',
                          fontWeight: FontWeight.bold,
                          fontSize: 12.5,
                          color: primaryNavy,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          treasuryChip(
                            key: 'bank_instapay',
                            labelAr: 'بنك / إنستا',
                            labelEn: 'Bank/Insta',
                            icon: Icons.account_balance_rounded,
                          ),
                          const SizedBox(width: 6),
                          treasuryChip(
                            key: 'cash_drawer',
                            labelAr: 'كاش الدرج',
                            labelEn: 'Cash',
                            icon: Icons.payments_outlined,
                          ),
                          const SizedBox(width: 6),
                          treasuryChip(
                            key: 'e_wallet',
                            labelAr: 'محفظة',
                            labelEn: 'Wallet',
                            icon: Icons.account_balance_wallet_outlined,
                          ),
                        ],
                      ),
                      if (unsettledOrderDocs.isNotEmpty) ...[
                        const SizedBox(height: 6),
                        SwitchListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          activeThumbColor: brandOrange,
                          title: Text(
                            isArabic
                                ? 'إقفال البوالص المسلّمة (${context.fmtNum(unsettledOrderDocs.length)}) وتوزيع الشحن والعمولة عليها'
                                : 'Mark ${unsettledOrderDocs.length} delivered waybills settled & allocate fees',
                            style: const TextStyle(
                              fontFamily: 'Cairo',
                              fontSize: 11.5,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          value: markOrdersSettled,
                          onChanged: isSubmitting
                              ? null
                              : (val) =>
                              setModalState(() => markOrdersSettled = val),
                        ),
                      ],
                      const SizedBox(height: 10),
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: netSettlement >= 0
                              ? Colors.green.shade50
                              : Colors.red.shade50,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: netSettlement >= 0
                                ? Colors.green.shade400
                                : Colors.red.shade400,
                            width: 1.4,
                          ),
                        ),
                        child: Column(
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                  isArabic
                                      ? 'إجمالي الاستقطاعات والمصاريف:'
                                      : 'Total Deductions & Fees:',
                                  style: const TextStyle(
                                    fontFamily: 'Cairo',
                                    fontSize: 12,
                                    color: Colors.black87,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                Text(
                                  '- ${context.fmtNum(_formatCleanMoney(totalDeductions))} $currency',
                                  style: TextStyle(
                                    fontFamily: 'Cairo',
                                    fontSize: 13,
                                    color: Colors.red.shade700,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ],
                            ),
                            const Divider(height: 14),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                  netSettlement >= 0
                                      ? (isArabic
                                      ? 'الصافي المحوّل للخزينة:'
                                      : 'Net Posted to Treasury:')
                                      : (isArabic
                                      ? 'صافي مستحق للشركة:'
                                      : 'Net Payable to Courier:'),
                                  style: TextStyle(
                                    fontFamily: 'Cairo',
                                    fontSize: 14,
                                    fontWeight: FontWeight.w900,
                                    color: primaryNavy,
                                  ),
                                ),
                                Text(
                                  '${context.fmtNum(_formatCleanMoney(netSettlement.abs()))} $currency',
                                  style: TextStyle(
                                    fontFamily: 'Cairo',
                                    fontSize: 18,
                                    fontWeight: FontWeight.w900,
                                    color: netSettlement >= 0
                                        ? Colors.green.shade800
                                        : Colors.red.shade800,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton(
                              onPressed: isSubmitting
                                  ? null
                                  : () => Navigator.pop(ctx, false),
                              style: OutlinedButton.styleFrom(
                                padding:
                                const EdgeInsets.symmetric(vertical: 12),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12),
                                ),
                              ),
                              child: Text(
                                isArabic ? 'إلغاء' : 'Cancel',
                                style: const TextStyle(
                                  fontFamily: 'Cairo',
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            flex: 2,
                            child: ElevatedButton.icon(
                              onPressed: isSubmitting
                                  ? null
                                  : () async {
                                if (grossCod <= 0 &&
                                    totalDeductions <= 0) {
                                  _showSnack(
                                    isArabic
                                        ? 'أدخل مبلغ العهدة أو المصاريف أولاً'
                                        : 'Enter settlement amounts first',
                                    isError: true,
                                  );
                                  return;
                                }
                                setModalState(() => isSubmitting = true);
                                try {
                                  await _executeCourierSettlement(
                                    courierId: courierId,
                                    courierName: courierName,
                                    grossCodSettled: grossCod,
                                    actualShippingCost: shippingFee,
                                    weightDiffFee: weightDiff,
                                    codCommission: codCommission,
                                    rtsLossAmount: rtsLoss,
                                    targetTreasuryAccount:
                                    selectedTreasury,
                                    transferReference: refCtrl.text.trim(),
                                    orderIdsToMarkSettled:
                                    markOrdersSettled
                                        ? unsettledOrderDocs
                                        .map((d) => d.id)
                                        .toList()
                                        : const [],
                                  );
                                  if (ctx.mounted) {
                                    Navigator.pop(ctx, true);
                                  }
                                } catch (e) {
                                  if (ctx.mounted) {
                                    setModalState(
                                          () => isSubmitting = false,
                                    );
                                    _showSnack(
                                      e.toString().replaceFirst(
                                        RegExp(r'^Exception:\s*'),
                                        '',
                                      ),
                                      isError: true,
                                    );
                                  }
                                }
                              },
                              style: ElevatedButton.styleFrom(
                                backgroundColor: successGreen,
                                foregroundColor: Colors.white,
                                padding:
                                const EdgeInsets.symmetric(vertical: 12),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12),
                                ),
                              ),
                              icon: isSubmitting
                                  ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.white,
                                ),
                              )
                                  : const Icon(Icons.verified_rounded),
                              label: Text(
                                isArabic
                                    ? 'اعتماد التسوية وترحيل الصافي'
                                    : 'Post Settlement & Net Transfer',
                                style: const TextStyle(
                                  fontFamily: 'Cairo',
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
              ),
            );
          },
        );
      },
    );

    _disposeControllersSafely([
      grossCodCtrl,
      shippingCostCtrl,
      weightDiffCtrl,
      codCommissionCtrl,
      rtsLossCtrl,
      refCtrl,
    ]);

    if (settled == true && mounted) {
      _showSuccessDialog(
        customTitle:
        isArabic ? 'تمت تسوية شركة الشحن بنجاح' : 'Courier Settled',
        customBody: isArabic
            ? 'تم خصم مصاريف الشحن وفرق الوزن وعمولات الـ COD وخسائر الـ RTS وترحيل الصافي للخزينة وتصفية العهدة بنجاح.'
            : 'Shipping fees, weight diff, COD commission, and RTS losses were deducted and net transfer posted to treasury.',
      );
    }
  }

  /// تنفيذ تسوية شركة الشحن داخل Transaction ذرية متوازنة 100%
  Future<void> _executeCourierSettlement({
    required String courierId,
    required String courierName,
    required double grossCodSettled,
    required double actualShippingCost,
    required double weightDiffFee,
    required double codCommission,
    required double rtsLossAmount,
    required String targetTreasuryAccount,
    required String transferReference,
    required List<String> orderIdsToMarkSettled,
  }) async {
    final DocumentReference courierRef =
    _firestore.collection('couriers').doc(courierId);
    final DocumentReference settlementLedgerRef =
    _firestore.collection('ledger_entries').doc();

    final double totalDeductions = _roundMoney(
      actualShippingCost + weightDiffFee + codCommission + rtsLossAmount,
    );
    final double netToTreasury = _roundMoney(grossCodSettled - totalDeductions);
    final String treasuryLabelAr =
    _treasuryLabelFromKey(targetTreasuryAccount, true);
    final String settledBy = _auth.currentUser?.email ?? 'admin';

    await _firestore.runTransaction((tx) async {
      final DocumentSnapshot courierSnap = await tx.get(courierRef);
      if (!courierSnap.exists || courierSnap.data() is! Map) {
        throw Exception('بيانات شركة الشحن غير موجودة');
      }
      final CourierJsonMap courierData =
      CourierJsonMap.from(courierSnap.data() as Map);
      final double currentCustody =
      _roundMoney(_toDouble(courierData['custodyBalance']));
      final int currentPendingCount =
      _toInt(courierData['pendingSettlementOrders']);

      final orderSnaps = <DocumentSnapshot>[];
      final custodyLedgerSnaps = <DocumentSnapshot>[];
      for (final orderId in orderIdsToMarkSettled) {
        orderSnaps.add(await tx.get(_firestore.collection('orders').doc(orderId)));
        custodyLedgerSnaps.add(
          await tx.get(
            _firestore
                .collection('ledger_entries')
                .doc('courier_custody_$orderId'),
          ),
        );
      }

      final Timestamp nowTs = Timestamp.now();

      final entries = <CourierJsonMap>[];
      double totalDebit = 0.0;
      double totalCredit = 0.0;

      if (netToTreasury > 0) {
        entries.add({
          'account': treasuryLabelAr,
          'debit': netToTreasury,
          'credit': 0.0,
        });
        totalDebit = _roundMoney(totalDebit + netToTreasury);
      } else if (netToTreasury < 0) {
        final double outflow = _roundMoney(netToTreasury.abs());
        entries.add({
          'account': treasuryLabelAr,
          'debit': 0.0,
          'credit': outflow,
        });
        totalCredit = _roundMoney(totalCredit + outflow);
      }

      if (actualShippingCost > 0) {
        entries.add({
          'account': 'مصاريف شحن (تسوية شركة الشحن)',
          'debit': actualShippingCost,
          'credit': 0.0,
        });
        totalDebit = _roundMoney(totalDebit + actualShippingCost);
      }
      if (weightDiffFee > 0) {
        entries.add({
          'account': 'فرق وزن شحن (شركات الشحن)',
          'debit': weightDiffFee,
          'credit': 0.0,
        });
        totalDebit = _roundMoney(totalDebit + weightDiffFee);
      }
      if (codCommission > 0) {
        entries.add({
          'account': 'عمولات دفع وتحصيل (COD)',
          'debit': codCommission,
          'credit': 0.0,
        });
        totalDebit = _roundMoney(totalDebit + codCommission);
      }
      if (rtsLossAmount > 0) {
        entries.add({
          'account': 'خسائر مرتجع شحن (RTS)',
          'debit': rtsLossAmount,
          'credit': 0.0,
        });
        totalDebit = _roundMoney(totalDebit + rtsLossAmount);
      }
      if (grossCodSettled > 0) {
        entries.add({
          'account': 'عهدة شركة الشحن: $courierName',
          'debit': 0.0,
          'credit': grossCodSettled,
        });
        totalCredit = _roundMoney(totalCredit + grossCodSettled);
      }

      tx.set(settlementLedgerRef, {
        'id': settlementLedgerRef.id,
        'date': nowTs,
        'timestamp': nowTs,
        'type': 'courier_settlement',
        'transactionType': 'courier_settlement',
        'sourceTrack': 'owned_stock',
        'courierId': courierId,
        'courierName': courierName,
        'partnerId': courierId,
        'partnerName': courierName,
        'treasuryAccount': targetTreasuryAccount,
        'expenseCategory': 'shipping_rts',
        'transferReference': transferReference,
        'settledBy': settledBy,
        'settledOrderIds': orderIdsToMarkSettled,
        'grossCodSettled': grossCodSettled,
        'actualShippingCost': actualShippingCost,
        'weightDiffFee': weightDiffFee,
        'paymentCommission': codCommission,
        'rtsLossAmount': rtsLossAmount,
        'totalDeductions': totalDeductions,
        'amount': netToTreasury,
        'netTransferredToTreasury': netToTreasury,
        'totalDebit': totalDebit,
        'totalCredit': totalCredit,
        'description':
        'تسوية تحويل بنكي لشركة الشحن ($courierName) — صافي للخزينة: ${_formatCleanMoney(netToTreasury)} ج.م${transferReference.isNotEmpty ? ' (مرجع: $transferReference)' : ''}',
        'entries': entries,
      });

      final double newCustodyBalance = _roundMoney(
        (currentCustody - grossCodSettled)
            .clamp(0.0, double.infinity)
            .toDouble(),
      );
      final int newPendingCount =
      currentPendingCount > orderIdsToMarkSettled.length
          ? currentPendingCount - orderIdsToMarkSettled.length
          : 0;

      tx.update(courierRef, {
        'custodyBalance': newCustodyBalance,
        'pendingSettlementOrders': newPendingCount,
        'totalSettledAmount': FieldValue.increment(grossCodSettled),
        'totalNetTransferred': FieldValue.increment(netToTreasury),
        'totalShippingPaid':
        FieldValue.increment(actualShippingCost + weightDiffFee),
        'totalCodCommissions': FieldValue.increment(codCommission),
        'totalRtsLosses': FieldValue.increment(rtsLossAmount),
        'lastSettlementAt': nowTs,
        'updatedAt': nowTs,
      });

      final int validOrdersCount = orderSnaps.where((s) => s.exists).length;
      if (validOrdersCount > 0) {
        final double perOrderShipping = _roundMoney(
          (actualShippingCost + weightDiffFee) / validOrdersCount,
        );
        final double perOrderCommission =
        _roundMoney(codCommission / validOrdersCount);

        for (int i = 0; i < orderSnaps.length; i++) {
          final DocumentSnapshot oSnap = orderSnaps[i];
          if (oSnap.exists) {
            tx.update(oSnap.reference, {
              'courierSettled': true,
              'courierCustodyStatus': 'settled',
              'courierSettlementId': settlementLedgerRef.id,
              'courierSettledAt': nowTs,
              'actualShippingCost': perOrderShipping,
              'paymentCommission': perOrderCommission,
              'updatedAt': nowTs,
            });
          }
          final DocumentSnapshot lSnap = custodyLedgerSnaps[i];
          if (lSnap.exists) {
            tx.update(lSnap.reference, {
              'settled': true,
              'settlementId': settlementLedgerRef.id,
              'settledAt': nowTs,
            });
          }
        }
      }
    });
  }

  // الشاشة السفلية لإضافة جهة الشحن (BottomSheet)
  void _showAddCourierSheet() {
    final bool isArabic = context.isArabicRead;
    final TextEditingController nameCtrl = TextEditingController();
    final TextEditingController phoneCtrl = TextEditingController();
    final TextEditingController feeCtrl = TextEditingController();

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetCtx) => Directionality(
        textDirection: isArabic ? TextDirection.rtl : TextDirection.ltr,
        child: Container(
          padding: EdgeInsets.only(
            top: 20,
            left: 20,
            right: 20,
            bottom: MediaQuery.of(sheetCtx).viewInsets.bottom + 20,
          ),
          decoration: const BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Container(
                    width: 40,
                    height: 5,
                    margin: const EdgeInsets.only(bottom: 20),
                    decoration: BoxDecoration(
                      color: Colors.grey.shade300,
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                ),
                Row(
                  children: [
                    Icon(
                      Icons.local_shipping_rounded,
                      color: primaryNavy,
                      size: 28,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        isArabic
                            ? 'إضافة جهة شحن جديدة'
                            : 'Add New Shipping Courier',
                        style: TextStyle(
                          fontFamily: 'Cairo',
                          fontWeight: FontWeight.bold,
                          color: primaryNavy,
                          fontSize: 18,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 24),
                TextField(
                  controller: nameCtrl,
                  style: const TextStyle(fontFamily: 'Cairo'),
                  decoration: InputDecoration(
                    labelText: isArabic
                        ? 'اسم الشركة / المندوب'
                        : 'Company / Courier Name',
                    labelStyle: const TextStyle(fontFamily: 'Cairo'),
                    filled: true,
                    fillColor: Colors.grey.shade50,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide.none,
                    ),
                    prefixIcon: Icon(Icons.business, color: primaryNavy),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: phoneCtrl,
                  keyboardType: TextInputType.phone,
                  style: const TextStyle(fontFamily: 'Cairo'),
                  decoration: InputDecoration(
                    labelText: isArabic
                        ? 'رقم الهاتف للتواصل'
                        : 'Contact Phone Number',
                    labelStyle: const TextStyle(fontFamily: 'Cairo'),
                    filled: true,
                    fillColor: Colors.grey.shade50,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide.none,
                    ),
                    prefixIcon: Icon(Icons.phone, color: primaryNavy),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: feeCtrl,
                  keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
                  inputFormatters: [_decimalFormatter],
                  style: const TextStyle(fontFamily: 'Cairo'),
                  decoration: InputDecoration(
                    labelText: isArabic
                        ? 'تكلفة الشحن الافتراضية (ج.م)'
                        : 'Default Shipping Fee (EGP)',
                    labelStyle: const TextStyle(fontFamily: 'Cairo'),
                    filled: true,
                    fillColor: Colors.grey.shade50,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide.none,
                    ),
                    prefixIcon:
                    const Icon(Icons.attach_money, color: Colors.green),
                  ),
                ),
                const SizedBox(height: 24),
                Row(
                  children: [
                    Expanded(
                      child: TextButton(
                        onPressed: () => Navigator.pop(sheetCtx),
                        style: TextButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 14),
                        ),
                        child: Text(
                          isArabic ? 'إلغاء' : 'Cancel',
                          style: const TextStyle(
                            fontFamily: 'Cairo',
                            color: Colors.grey,
                            fontWeight: FontWeight.bold,
                            fontSize: 16,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      flex: 2,
                      child: ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: brandOrange,
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        onPressed: () async {
                          final String name = nameCtrl.text.trim();
                          final String phone = phoneCtrl.text.trim();
                          final double defaultFee =
                              double.tryParse(feeCtrl.text) ?? 0.0;
                          final String currentUserId =
                              _auth.currentUser?.uid ?? '';

                          if (name.isEmpty) {
                            _showSnack(
                              isArabic
                                  ? 'برجاء إدخال اسم الشركة أو المندوب أولاً'
                                  : 'Please enter the company or courier name first',
                              isError: true,
                            );
                            return;
                          }

                          showDialog<void>(
                            context: context,
                            barrierDismissible: false,
                            builder: (loadingCtx) => Center(
                              child:
                              CircularProgressIndicator(color: brandOrange),
                            ),
                          );

                          try {
                            final initialZoneRates = <String, double>{
                              for (final z in _shippingZones)
                                z.key: defaultFee > 0
                                    ? _roundMoney(defaultFee)
                                    : z.defaultCourierFee,
                            };

                            await _firestore.collection('couriers').add({
                              'name': name,
                              'phone': phone,
                              'defaultFee': defaultFee,
                              'zoneRates': initialZoneRates,
                              'rating': 4.5,
                              'damageIncidents': 0,
                              'lostIncidents': 0,
                              'rtsIncidents': 0,
                              'evaluationNotes': '',
                              'custodyBalance': 0.0,
                              'pendingSettlementOrders': 0,
                              'totalDeliveredOrders': 0,
                              'totalSettledAmount': 0.0,
                              'isActive': true,
                              'userId': currentUserId,
                              'createdAt': FieldValue.serverTimestamp(),
                            });

                            if (!mounted) return;
                            Navigator.of(context, rootNavigator: true).pop();
                            if (sheetCtx.mounted) {
                              Navigator.pop(sheetCtx);
                            }
                            _showSuccessDialog();
                          } catch (e) {
                            if (!mounted) return;
                            Navigator.of(context, rootNavigator: true).pop();
                            _showSnack(
                              isArabic
                                  ? 'حدث خطأ أثناء الحفظ: $e'
                                  : 'Error while saving: $e',
                              isError: true,
                            );
                          }
                        },
                        child: Text(
                          isArabic ? 'حفظ البيانات' : 'Save Details',
                          style: const TextStyle(
                            fontFamily: 'Cairo',
                            fontWeight: FontWeight.bold,
                            color: Colors.white,
                            fontSize: 16,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    ).whenComplete(
          () => _disposeControllersSafely([nameCtrl, phoneCtrl, feeCtrl]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bool isArabic = context.isArabic;
    final String currency = isArabic ? 'ج.م' : 'EGP';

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
            onPressed: () => _handleBackNavigation(context),
          )
              : null,
          title: Text(
            context.tr('شركات الشحن والعهد', 'Shipping & Custody'),
            style: const TextStyle(
              fontFamily: 'Cairo',
              fontWeight: FontWeight.bold,
              color: Colors.white,
              fontSize: 18,
            ),
          ),
          centerTitle: true,
          backgroundColor: primaryNavy,
          elevation: 0,
          actions: [
            TextButton.icon(
              onPressed: _openCustomerShippingRatesModal,
              icon: Icon(
                Icons.price_change_rounded,
                color: brandOrange,
                size: 18,
              ),
              label: Text(
                context.tr('تسعيرة العملاء', 'Customer Rates'),
                style: const TextStyle(
                  fontFamily: 'Cairo',
                  fontWeight: FontWeight.bold,
                  color: Colors.white,
                  fontSize: 12,
                ),
              ),
            ),
            if (isArabic)
              IconButton(
                icon: const Icon(
                  Icons.arrow_forward_ios_rounded,
                  color: Colors.white,
                  size: 20,
                ),
                onPressed: () => _handleBackNavigation(context),
              ),
            const SizedBox(width: 6),
          ],
        ),
        floatingActionButton: FloatingActionButton.extended(
          backgroundColor: brandOrange,
          onPressed: _showAddCourierSheet,
          icon: const Icon(Icons.add, color: Colors.white),
          label: Text(
            context.tr('إضافة شركة شحن', 'Add Courier'),
            style: const TextStyle(
              fontFamily: 'Cairo',
              fontWeight: FontWeight.bold,
              color: Colors.white,
            ),
          ),
        ),
        body: Column(
          children: [
            Container(
              color: primaryNavy,
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              child: TextField(
                onChanged: (val) =>
                    setState(() => _searchQuery = val.toLowerCase()),
                style: const TextStyle(fontFamily: 'Cairo', fontSize: 14),
                decoration: InputDecoration(
                  hintText: context.tr(
                    'ابحث عن اسم الشركة أو المندوب...',
                    'Search company or courier name...',
                  ),
                  prefixIcon: const Icon(Icons.search, color: Colors.grey),
                  filled: true,
                  fillColor: Colors.white,
                  contentPadding: const EdgeInsets.symmetric(vertical: 0),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
            ),
            Expanded(
              child: StreamBuilder<QuerySnapshot>(
                stream: _firestore
                    .collection('couriers')
                    .orderBy('createdAt', descending: true)
                    .snapshots(),
                builder: (context, snapshot) {
                  if (snapshot.connectionState == ConnectionState.waiting) {
                    return Center(
                      child: CircularProgressIndicator(color: brandOrange),
                    );
                  }
                  if (snapshot.hasError) {
                    return Center(
                      child: Text(
                        context.tr(
                          'غير مسموح بقراءة البيانات، تأكد من الـ Rules',
                          'Permission denied. Please check Firestore Rules',
                        ),
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontFamily: 'Cairo',
                          color: Colors.red,
                        ),
                      ),
                    );
                  }
                  if (!snapshot.hasData || snapshot.data!.docs.isEmpty) {
                    return Center(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            Icons.directions_car_filled_rounded,
                            size: 60,
                            color: Colors.grey.shade300,
                          ),
                          const SizedBox(height: 12),
                          Text(
                            context.tr(
                              'لا توجد جهات شحن مسجلة بعد',
                              'No shipping couriers registered yet',
                            ),
                            style: const TextStyle(
                              fontFamily: 'Cairo',
                              color: Colors.grey,
                              fontSize: 16,
                            ),
                          ),
                        ],
                      ),
                    );
                  }

                  final CourierDocList allDocs = snapshot.data!.docs;
                  double totalAllCustody = 0.0;
                  int totalPendingOrders = 0;
                  for (final doc in allDocs) {
                    final Object? raw = doc.data();
                    if (raw is Map) {
                      totalAllCustody = _roundMoney(
                        totalAllCustody + _toDouble(raw['custodyBalance']),
                      );
                      totalPendingOrders +=
                          _toInt(raw['pendingSettlementOrders']);
                    }
                  }

                  CourierDocList docs = allDocs;
                  if (_searchQuery.isNotEmpty) {
                    docs = docs.where((doc) {
                      final Object? raw = doc.data();
                      final String n = raw is Map
                          ? (raw['name'] ?? '').toString().toLowerCase()
                          : '';
                      return n.contains(_searchQuery);
                    }).toList();
                  }

                  return ListView.builder(
                    padding: const EdgeInsets.fromLTRB(16, 14, 16, 90),
                    itemCount: docs.length + 2,
                    itemBuilder: (context, index) {
                      if (index == 0) {
                        return Container(
                          margin: const EdgeInsets.only(bottom: 12),
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: primaryNavy,
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(
                              color: brandOrange,
                              width: 1.4,
                            ),
                          ),
                          child: Row(
                            children: [
                              Container(
                                padding: const EdgeInsets.all(10),
                                decoration: BoxDecoration(
                                  color: brandOrange.withValues(alpha: 0.16),
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: Icon(
                                  Icons.account_balance_wallet_rounded,
                                  color: brandOrange,
                                  size: 26,
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      context.tr(
                                        'إجمالي عهد شركات الشحن (خارج الخزينة)',
                                        'Total Couriers Custody (Pending Bank)',
                                      ),
                                      style: const TextStyle(
                                        fontFamily: 'Cairo',
                                        fontSize: 11.5,
                                        color: Colors.white70,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      '${context.fmtNum(_formatCleanMoney(totalAllCustody))} $currency',
                                      style: TextStyle(
                                        fontFamily: 'Cairo',
                                        fontSize: 19,
                                        fontWeight: FontWeight.w900,
                                        color: brandOrange,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 5,
                                ),
                                decoration: BoxDecoration(
                                  color: Colors.white.withValues(alpha: 0.12),
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Text(
                                  isArabic
                                      ? '${context.fmtNum(totalPendingOrders)} بوليصة'
                                      : '$totalPendingOrders bills',
                                  style: const TextStyle(
                                    fontFamily: 'Cairo',
                                    color: Colors.white,
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        );
                      }

                      if (index == 1) {
                        return _buildSmartCourierAdvisorCard(
                          allDocs: allDocs,
                          isArabic: isArabic,
                          currency: currency,
                        );
                      }

                      final QueryDocumentSnapshot doc = docs[index - 2];
                      final Object? raw = doc.data();
                      final CourierJsonMap data = raw is Map
                          ? CourierJsonMap.from(raw)
                          : CourierJsonMap();
                      final String docId = doc.id;
                      final String rawName =
                      (data['name'] ?? '').toString().trim();
                      final String name = rawName.isEmpty
                          ? context.tr('غير معروف', 'Unknown')
                          : rawName;
                      final String rawPhone =
                      (data['phone'] ?? '').toString().trim();
                      final String phone = rawPhone.isEmpty
                          ? context.tr('لا يوجد رقم', 'No phone number')
                          : rawPhone;
                      final double fee = _toDouble(data['defaultFee']);
                      final double rating = _extractCourierRating(data);
                      final int damage = _toInt(data['damageIncidents']);
                      final int lost = _toInt(data['lostIncidents']);
                      final int rts = _toInt(data['rtsIncidents']);
                      final double custodyBalance =
                      _roundMoney(_toDouble(data['custodyBalance']));
                      final int pendingCount =
                      _toInt(data['pendingSettlementOrders']);
                      final double totalSettled =
                      _roundMoney(_toDouble(data['totalSettledAmount']));
                      final bool isActive = data['isActive'] != false &&
                          data['isActive'] != 'false';

                      return Card(
                        elevation: 0,
                        margin: const EdgeInsets.only(bottom: 12),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                          side: BorderSide(
                            color: custodyBalance > 0
                                ? brandOrange
                                : Colors.grey.shade300,
                            width: custodyBalance > 0 ? 1.5 : 1.0,
                          ),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.all(14),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Row(
                                children: [
                                  CircleAvatar(
                                    backgroundColor: isActive
                                        ? Colors.blue.shade50
                                        : Colors.grey.shade200,
                                    radius: 24,
                                    child: Icon(
                                      Icons.local_shipping_rounded,
                                      color: isActive
                                          ? Colors.blue.shade700
                                          : Colors.grey,
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                      CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          name,
                                          style: TextStyle(
                                            fontFamily: 'Cairo',
                                            fontWeight: FontWeight.bold,
                                            fontSize: 15,
                                            decoration: isActive
                                                ? null
                                                : TextDecoration.lineThrough,
                                          ),
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          '$phone • ${isArabic ? 'شحن افتراضي: ${context.fmtNum(_formatCleanMoney(fee))} $currency' : 'Default: ${_formatCleanMoney(fee)} $currency'}',
                                          style: const TextStyle(
                                            fontFamily: 'Cairo',
                                            fontSize: 11.5,
                                            color: Colors.black54,
                                          ),
                                        ),
                                        const SizedBox(height: 4),
                                        Row(
                                          children: [
                                            Icon(
                                              Icons.star_rounded,
                                              color: Colors.amber.shade600,
                                              size: 15,
                                            ),
                                            const SizedBox(width: 3),
                                            Text(
                                              '${rating.toStringAsFixed(1)}/5',
                                              style: TextStyle(
                                                fontFamily: 'Cairo',
                                                fontSize: 11.5,
                                                fontWeight: FontWeight.bold,
                                                color: primaryNavy,
                                              ),
                                            ),
                                            const SizedBox(width: 10),
                                            Text(
                                              isArabic
                                                  ? 'تلف: $damage • فقدان: $lost • مرتجع: $rts'
                                                  : 'Dmg: $damage • Lost: $lost • RTS: $rts',
                                              style: TextStyle(
                                                fontFamily: 'Cairo',
                                                fontSize: 10.5,
                                                color: (damage + lost) > 0
                                                    ? Colors.red.shade700
                                                    : Colors.black54,
                                                fontWeight: FontWeight.bold,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ],
                                    ),
                                  ),
                                  Switch(
                                    value: isActive,
                                    activeThumbColor: brandOrange,
                                    onChanged: (val) {
                                      _firestore
                                          .collection('couriers')
                                          .doc(docId)
                                          .update({'isActive': val});
                                    },
                                  ),
                                ],
                              ),
                              const SizedBox(height: 10),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 9,
                                ),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFF4F7FB),
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Row(
                                  mainAxisAlignment:
                                  MainAxisAlignment.spaceBetween,
                                  children: [
                                    Column(
                                      crossAxisAlignment:
                                      CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          isArabic
                                              ? 'عهدة بانتظار التسوية:'
                                              : 'Pending Custody:',
                                          style: const TextStyle(
                                            fontFamily: 'Cairo',
                                            fontSize: 11,
                                            color: Colors.black54,
                                            fontWeight: FontWeight.bold,
                                          ),
                                        ),
                                        Text(
                                          '${context.fmtNum(_formatCleanMoney(custodyBalance))} $currency${pendingCount > 0 ? ' (${context.fmtNum(pendingCount)})' : ''}',
                                          style: TextStyle(
                                            fontFamily: 'Cairo',
                                            fontSize: 14,
                                            fontWeight: FontWeight.w900,
                                            color: custodyBalance > 0
                                                ? Colors.orange.shade800
                                                : Colors.green.shade700,
                                          ),
                                        ),
                                      ],
                                    ),
                                    if (totalSettled > 0)
                                      Column(
                                        crossAxisAlignment:
                                        CrossAxisAlignment.end,
                                        children: [
                                          Text(
                                            isArabic
                                                ? 'إجمالي المُسوّى:'
                                                : 'Total Settled:',
                                            style: const TextStyle(
                                              fontFamily: 'Cairo',
                                              fontSize: 11,
                                              color: Colors.black54,
                                            ),
                                          ),
                                          Text(
                                            '${context.fmtNum(_formatCleanMoney(totalSettled))} $currency',
                                            style: TextStyle(
                                              fontFamily: 'Cairo',
                                              fontSize: 12.5,
                                              fontWeight: FontWeight.bold,
                                              color: primaryNavy,
                                            ),
                                          ),
                                        ],
                                      ),
                                  ],
                                ),
                              ),
                              const SizedBox(height: 10),
                              Row(
                                children: [
                                  Expanded(
                                    child: SizedBox(
                                      height: 40,
                                      child: OutlinedButton.icon(
                                        onPressed: () =>
                                            _openCourierRatesAndEvaluationModal(
                                              courierId: docId,
                                              courierName: name,
                                              initialData: data,
                                            ),
                                        style: OutlinedButton.styleFrom(
                                          foregroundColor: primaryNavy,
                                          side: BorderSide(color: brandOrange),
                                          shape: RoundedRectangleBorder(
                                            borderRadius:
                                            BorderRadius.circular(10),
                                          ),
                                        ),
                                        icon: Icon(
                                          Icons.tune_rounded,
                                          size: 16,
                                          color: brandOrange,
                                        ),
                                        label: Text(
                                          isArabic
                                              ? 'الأسعار والتقييم'
                                              : 'Rates & Rating',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            fontFamily: 'Cairo',
                                            fontSize: 12,
                                            fontWeight: FontWeight.bold,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: SizedBox(
                                      height: 40,
                                      child: ElevatedButton.icon(
                                        onPressed: () =>
                                            _openCourierSettlementModal(
                                              courierId: docId,
                                              courierName: name,
                                              currentCustodyBalance: custodyBalance,
                                              defaultShippingFee: fee,
                                            ),
                                        style: ElevatedButton.styleFrom(
                                          backgroundColor: custodyBalance > 0
                                              ? primaryNavy
                                              : Colors.grey.shade200,
                                          foregroundColor: custodyBalance > 0
                                              ? brandOrange
                                              : primaryNavy,
                                          elevation: 0,
                                          shape: RoundedRectangleBorder(
                                            borderRadius:
                                            BorderRadius.circular(10),
                                          ),
                                        ),
                                        icon: const Icon(
                                          Icons.account_balance_rounded,
                                          size: 16,
                                        ),
                                        label: Text(
                                          isArabic
                                              ? 'تسوية العهدة'
                                              : 'Settle Custody',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            fontFamily: 'Cairo',
                                            fontSize: 12,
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
                      );
                    },
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}