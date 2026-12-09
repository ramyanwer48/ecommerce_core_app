import 'dart:io';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:ecommerce_core_app/core/localization/locale_cubit.dart';

// =======================================================
// 1. دوال التحويل الآمن والدقة المحاسبية (صفر أخطاء كسور)
// =======================================================

double odRoundMoney(double value) {
  if (value.isNaN || value.isInfinite) return 0.0;
  return (value * 100).roundToDouble() / 100.0;
}

double odParseDouble(dynamic value, {double defaultValue = 0.0}) {
  if (value == null) return defaultValue;
  if (value is num) return odRoundMoney(value.toDouble());
  final parsed = double.tryParse(value.toString().trim());
  return parsed == null ? defaultValue : odRoundMoney(parsed);
}

int odParseInt(dynamic value, {int defaultValue = 0}) {
  if (value == null) return defaultValue;
  if (value is int) return value;
  if (value is num) return value.toInt();
  final text = value.toString().trim();
  return int.tryParse(text) ?? double.tryParse(text)?.toInt() ?? defaultValue;
}

bool odParseBool(dynamic value, {required bool defaultValue}) {
  if (value == null) return defaultValue;
  if (value is bool) return value;
  if (value is num) return value != 0;
  final text = value.toString().trim().toLowerCase();
  if (text == 'true' || text == '1') return true;
  if (text == 'false' || text == '0') return false;
  return defaultValue;
}

List<String> odParseStringList(dynamic value) {
  if (value is! List) return const <String>[];
  return value
      .where((e) => e != null)
      .map((e) => e.toString().trim())
      .where((e) => e.isNotEmpty)
      .toList();
}

DateTime odParseDate(dynamic value, {DateTime? fallback}) {
  if (value is Timestamp) return value.toDate();
  if (value is DateTime) return value;
  if (value is int) return DateTime.fromMillisecondsSinceEpoch(value);
  if (value is String && value.trim().isNotEmpty) {
    return DateTime.tryParse(value.trim()) ?? fallback ?? DateTime.now();
  }
  return fallback ?? DateTime.now();
}

DateTime? odParseNullableDate(dynamic value) {
  if (value == null) return null;
  if (value is Timestamp) return value.toDate();
  if (value is DateTime) return value;
  if (value is int) return DateTime.fromMillisecondsSinceEpoch(value);
  if (value is String && value.trim().isNotEmpty) {
    return DateTime.tryParse(value.trim());
  }
  return null;
}

// =======================================================
// 2. شجرة الأقسام الديناميكية (الافتراضية + المضافة من المستخدم)
// =======================================================

class OnDemandTaxonomy {
  static const Map<String, List<String>> defaultCategories = {
    'Computers & Systems': [
      'Desktops',
      'Laptops',
      'Servers & Workstations',
    ],
    'PC Components': [
      'Processors / CPUs',
      'Motherboards',
      'Memory / RAM',
      'Storage / HDD / SSD / NVMe',
      'Graphics Cards / GPUs',
      'Power Supplies / PSU',
      'Computer Cases',
      'Cooling Systems',
    ],
    'Displays & Monitors': [
      'Standard Monitors',
      'Gaming Monitors',
    ],
    'Peripherals & Accessories': [
      'Keyboards',
      'Mice & Pointers',
      'Headsets & Audio',
      'Webcams',
      'Mousepads & Stands',
    ],
    'Cables & Adapters': [
      'Video Cables',
      'Data Cables',
      'Power Cables',
      'Adapters & Hubs',
    ],
    'Laptop Specific Parts': [
      'Laptop Chargers',
      'Laptop Batteries',
      'Laptop Screens',
    ],
    'Mobile Accessories': [
      'Mobile Chargers',
      'Screen Protectors',
      'Mobile Cases',
      'Power Banks',
    ],
    'Networking': [
      'Routers & Switches',
      'Network Cables',
    ],
    'Micro-Components & Maintenance': [
      'Sockets & Connectors',
      'ICs & Chips',
      'Jumpers & Screws',
      'Thermal Paste & Cleaning',
    ],
    'Security & Satellite': [
      'CCTV Cameras',
      'DVR / NVR Recorders',
      'Satellite Receivers',
      'Dishes & LNBs',
    ],
    'Uncategorized': ['Uncategorized'],
  };

  static final Map<String, List<String>> _customCategories = {};

  /// دمج الأقسام الافتراضية مع الأقسام الرئيسية والفرعية المضافة ديناميكياً
  static Map<String, List<String>> get categories {
    final Map<String, List<String>> merged = {};
    defaultCategories.forEach((key, value) {
      merged[key] = List<String>.from(value);
    });

    _customCategories.forEach((key, value) {
      final cleanMain = key.trim();
      if (cleanMain.isEmpty) return;
      final list = merged.putIfAbsent(cleanMain, () => <String>[]);
      for (final sub in value) {
        final cleanSub = sub.trim();
        if (cleanSub.isNotEmpty && !list.contains(cleanSub)) {
          list.add(cleanSub);
        }
      }
      if (list.isEmpty) {
        list.add('Uncategorized');
      }
    });

    return merged;
  }

  static List<String> get mainCategories => categories.keys.toList();

  static List<String> subCategoriesFor(String mainCategory) {
    final list = categories[mainCategory];
    if (list == null || list.isEmpty) return const ['Uncategorized'];
    return list;
  }

  static Map<String, List<String>> get customCategoriesSnapshot {
    final Map<String, List<String>> copy = {};
    _customCategories.forEach((k, v) {
      copy[k] = List<String>.from(v);
    });
    return copy;
  }

  static void syncCustomCategories(dynamic raw) {
    _customCategories.clear();
    if (raw is! Map) return;
    raw.forEach((key, value) {
      final cleanMain = key.toString().trim();
      if (cleanMain.isEmpty) return;
      final subs = <String>[];
      if (value is List) {
        for (final item in value) {
          final s = (item ?? '').toString().trim();
          if (s.isNotEmpty && !subs.contains(s)) {
            subs.add(s);
          }
        }
      }
      _customCategories[cleanMain] = subs;
    });
  }

  static void registerCustomCategory({
    required String mainCategory,
    String? subCategory,
  }) {
    final cleanMain = mainCategory.trim();
    if (cleanMain.isEmpty) return;
    final list = _customCategories.putIfAbsent(cleanMain, () => <String>[]);
    final cleanSub = (subCategory ?? '').trim();
    if (cleanSub.isNotEmpty && !list.contains(cleanSub)) {
      list.add(cleanSub);
    }
  }
}

// =======================================================
// 3. الهوية البصرية والمكونات الموحدة لموديول التوريد
// =======================================================

class OnDemandUI {
  // لوحة الألوان الرسمية (كحلي وبرتقالي + خلفية أبيض فاتح نظيفة)
  static const Color brandNavy = Color(0xFF0B1E3F);
  static const Color navyBg = Color(0xFF0A1422);
  static const Color cardPetrol = Color(0xFF13283F);
  static const Color petrolMid = Color(0xFF173652);
  static const Color petrolLight = Color(0xFF214A6E);
  static const Color borderPetrol = Color(0xFF2B5278);
  static const Color brandOrange = Color(0xFFFF9F0A);

  // ألوان الخلفية الفاتحة الجديدة (الأساس لجميع الشاشات المحدثة)
  static const Color lightBg = Color(0xFFF4F6F9);
  static const Color lightCard = Color(0xFFFFFFFF);
  static const Color lightFieldBg = Color(0xFFF8FAFC);
  static const Color lightBorder = Color(0xFFD5DFEC);
  static const Color lightMutedText = Color(0xFF5A6B80);

  // ألوان محفوظة للتوافق مع باقي الشاشات القديمة
  static const Color successGreen = Color(0xFF22C55E);
  static const Color dangerRed = Color(0xFFEF4444);
  static const Color warningAmber = Color(0xFFF59E0B);
  static const Color infoCyan = Color(0xFF38BDF8);

  static const String fontFamily = 'Cairo';

  /// فحص فوري وسريع لتوفر الاتصال بالإنترنت قبل أي عملية AI أو بحث
  static Future<bool> hasInternetConnection({
    Duration timeout = const Duration(seconds: 2),
  }) async {
    for (final host in const ['google.com', 'cloudflare.com']) {
      try {
        final result = await InternetAddress.lookup(host).timeout(timeout);
        if (result.isNotEmpty && result.first.rawAddress.isNotEmpty) {
          return true;
        }
      } catch (_) {}
    }
    return false;
  }

  /// رسالة مختصرة وأنيقة عند انقطاع الإنترنت
  static Future<void> showOfflineDialog(BuildContext context) {
    final bool isArabic = context.isArabicRead;
    return showStatusDialog(
      context: context,
      title: isArabic ? 'لا يوجد اتصال بالإنترنت' : 'No Internet Connection',
      message: isArabic
          ? 'الشبكة غير متاحة حالياً — أعد المحاولة فور عودة الإنترنت.'
          : 'You are offline — please retry when your connection is back.',
      isError: true,
      iconOverride: Icons.wifi_off_rounded,
    );
  }

  /// تنسيق المبالغ المالية مع إزالة .00
  static String formatMoney(
      BuildContext context,
      double amount, {
        bool shortCurrency = false,
      }) {
    final rounded = odRoundMoney(amount);
    final raw = rounded.toStringAsFixed(2).replaceAll(RegExp(r'\.00$'), '');
    final isArabic = context.isArabicRead;
    final currency = isArabic ? (shortCurrency ? 'ج' : 'ج.م') : 'EGP';
    return '${context.fmtNum(raw)} $currency';
  }

  /// تنسيق التاريخ بصيغة يوم/شهر/سنة حصراً (RTL للعربية)
  static String formatDate(BuildContext context, DateTime date) {
    final day = date.day.toString().padLeft(2, '0');
    final month = date.month.toString().padLeft(2, '0');
    final year = date.year.toString();
    final formatted = '$day/$month/$year';
    return context.fmtNum(formatted);
  }

  /// تنسيق التاريخ والوقت بصيغة يوم/شهر/سنة
  static String formatDateTime(BuildContext context, DateTime date) {
    final datePart = formatDate(context, date);
    final hour24 = date.hour;
    final isPm = hour24 >= 12;
    final hour12 = (hour24 % 12 == 0 ? 12 : hour24 % 12)
        .toString()
        .padLeft(2, '0');
    final minute = date.minute.toString().padLeft(2, '0');
    final period =
    context.isArabicRead ? (isPm ? 'م' : 'ص') : (isPm ? 'PM' : 'AM');
    return '$datePart - ${context.fmtNum('$hour12:$minute')} $period';
  }

  /// تنسيق تاريخ خام يوم/شهر/سنة للتقارير والـ PDF والرسائل
  static String formatDateRaw(DateTime date) {
    final day = date.day.toString().padLeft(2, '0');
    final month = date.month.toString().padLeft(2, '0');
    return '$day/$month/${date.year}';
  }

  /// فتح أي شاشة بحركة سلسة من تحت لفوق
  static Future<T?> pushSlideUp<T>(BuildContext context, Widget screen) {
    return Navigator.of(context).push<T>(
      PageRouteBuilder<T>(
        pageBuilder: (context, animation, secondaryAnimation) => screen,
        transitionDuration: const Duration(milliseconds: 280),
        reverseTransitionDuration: const Duration(milliseconds: 220),
        transitionsBuilder: (context, animation, secondaryAnimation, child) {
          final curved = CurvedAnimation(
            parent: animation,
            curve: Curves.easeOutCubic,
            reverseCurve: Curves.easeInCubic,
          );
          return SlideTransition(
            position: Tween<Offset>(
              begin: const Offset(0, 1),
              end: Offset.zero,
            ).animate(curved),
            child: child,
          );
        },
      ),
    );
  }

  /// زر الرجوع الرسمي للشاشات
  static Widget buildBackButton(BuildContext context, {VoidCallback? onTap}) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      child: IconButton(
        onPressed: onTap ?? () => Navigator.of(context).pop(),
        style: IconButton.styleFrom(
          backgroundColor: cardPetrol,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
            side: BorderSide(
              color: brandOrange.withValues(alpha: 0.45),
            ),
          ),
        ),
        icon: const Icon(
          Icons.chevron_left,
          color: brandOrange,
          size: 26,
          textDirection: TextDirection.ltr,
        ),
      ),
    );
  }

  /// زر الإغلاق X الموحّد داخل مربع مستدير بإطار واضح
  static Widget buildCloseButton(
      BuildContext context, {
        VoidCallback? onTap,
        Color borderColor = brandOrange,
        Color iconColor = Colors.white,
        Color bgColor = petrolMid,
      }) {
    return InkWell(
      onTap: onTap ?? () => Navigator.of(context).pop(),
      borderRadius: BorderRadius.circular(8),
      child: Container(
        width: 34,
        height: 34,
        decoration: BoxDecoration(
          color: bgColor,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: borderColor, width: 1.4),
        ),
        child: Icon(
          Icons.close_rounded,
          color: iconColor,
          size: 18,
        ),
      ),
    );
  }

  /// AppBar موحد لجميع شاشات الموديول (كحلي + برتقالي)
  static PreferredSizeWidget buildAppBar(
      BuildContext context, {
        required String title,
        List<Widget>? extraActions,
        VoidCallback? onBack,
      }) {
    final bool isArabic = context.isArabic;
    final backBtn = buildBackButton(context, onTap: onBack);
    final List<Widget> actions = [];
    if (extraActions != null) {
      actions.addAll(extraActions);
    }
    if (isArabic) {
      actions.add(backBtn);
    }

    return AppBar(
      backgroundColor: brandNavy,
      elevation: 0,
      scrolledUnderElevation: 0,
      automaticallyImplyLeading: false,
      centerTitle: true,
      leadingWidth: !isArabic ? 64 : null,
      leading: !isArabic ? backBtn : null,
      title: Text(
        title,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(
          fontFamily: fontFamily,
          color: Colors.white,
          fontSize: 16.5,
          fontWeight: FontWeight.bold,
        ),
      ),
      actions: actions.isEmpty ? null : actions,
      bottom: PreferredSize(
        preferredSize: const Size.fromHeight(1.5),
        child: Container(
          height: 1.5,
          color: brandOrange.withValues(alpha: 0.45),
        ),
      ),
    );
  }

  /// ستايل حقول الإدخال الموحّد (يدعم الوضع الفاتح الجديد والداكن القديم)
  static InputDecoration fieldDecoration(
      String label, {
        String? hint,
        Widget? suffixIcon,
        IconData? prefixIcon,
        bool isLight = false,
      }) {
    if (isLight) {
      return InputDecoration(
        labelText: label,
        hintText: hint,
        labelStyle: const TextStyle(
          fontFamily: fontFamily,
          color: lightMutedText,
          fontSize: 13,
        ),
        hintStyle: TextStyle(
          fontFamily: fontFamily,
          color: lightMutedText.withValues(alpha: 0.65),
          fontSize: 12,
        ),
        floatingLabelStyle: const TextStyle(
          fontFamily: fontFamily,
          color: brandNavy,
          fontSize: 13,
          fontWeight: FontWeight.bold,
        ),
        filled: true,
        fillColor: lightCard,
        prefixIcon: prefixIcon != null
            ? Icon(
          prefixIcon,
          color: brandOrange,
          size: 20,
        )
            : null,
        suffixIcon: suffixIcon,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 14,
          vertical: 12,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: lightBorder),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: lightBorder),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: brandOrange, width: 1.6),
        ),
      );
    }

    return InputDecoration(
      labelText: label,
      hintText: hint,
      labelStyle: const TextStyle(
        fontFamily: fontFamily,
        color: Colors.white70,
        fontSize: 13,
      ),
      hintStyle: const TextStyle(
        fontFamily: fontFamily,
        color: Colors.white38,
        fontSize: 12,
      ),
      floatingLabelStyle: const TextStyle(
        fontFamily: fontFamily,
        color: brandOrange,
        fontSize: 13,
        fontWeight: FontWeight.w600,
      ),
      filled: true,
      fillColor: cardPetrol,
      prefixIcon: prefixIcon != null
          ? Icon(
        prefixIcon,
        color: brandOrange.withValues(alpha: 0.85),
        size: 20,
      )
          : null,
      suffixIcon: suffixIcon,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: borderPetrol),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: borderPetrol),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: brandOrange, width: 1.6),
      ),
    );
  }

  /// كارت الاختيار التفاعلي (البديل الرسمي للـ Dropdown في كل الشاشات)
  static Widget buildModalSelectorField({
    required String label,
    required String valueText,
    required IconData icon,
    required VoidCallback onTap,
    String? subtitle,
    bool isLight = false,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: isLight ? lightCard : cardPetrol,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: isLight ? lightBorder : borderPetrol),
        ),
        child: Row(
          children: [
            Icon(icon, color: brandOrange, size: 20),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label,
                    style: TextStyle(
                      fontFamily: fontFamily,
                      color: isLight ? lightMutedText : Colors.white60,
                      fontSize: 11,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    valueText,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: fontFamily,
                      color: isLight ? brandNavy : Colors.white,
                      fontSize: 14,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  if (subtitle != null && subtitle.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontFamily: fontFamily,
                        color: brandOrange,
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            Icon(
              Icons.keyboard_arrow_down_rounded,
              color: isLight ? brandNavy : brandOrange,
              size: 22,
            ),
          ],
        ),
      ),
    );
  }

  /// نافذة منبثقة موحدة (تدعم الخلفية البيضاء الفاتحة والداكنة + زر X المربع + حماية الكيبورد)
  static Future<T?> showDarkModal<T>({
    required BuildContext context,
    required String title,
    required WidgetBuilder builder,
    double? maxHeightFactor,
    bool isLight = false,
  }) {
    final bool isArabic = context.isArabicRead;
    return showModalBottomSheet<T>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) {
        final maxHeight = maxHeightFactor != null
            ? MediaQuery.of(sheetContext).size.height * maxHeightFactor
            : MediaQuery.of(sheetContext).size.height * 0.88;

        return Directionality(
          textDirection: isArabic ? TextDirection.rtl : TextDirection.ltr,
          child: Container(
            constraints: BoxConstraints(maxHeight: maxHeight),
            padding: EdgeInsets.only(
              bottom: MediaQuery.of(sheetContext).viewInsets.bottom + 18,
              left: 18,
              right: 18,
              top: 14,
            ),
            decoration: BoxDecoration(
              color: isLight ? lightBg : navyBg,
              borderRadius:
              const BorderRadius.vertical(top: Radius.circular(24)),
              border: Border(
                top: BorderSide(
                  color: brandOrange.withValues(alpha: isLight ? 0.9 : 0.65),
                  width: 1.8,
                ),
              ),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 42,
                  height: 4,
                  margin: const EdgeInsets.only(bottom: 14),
                  decoration: BoxDecoration(
                    color: isLight ? lightBorder : borderPetrol,
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: fontFamily,
                          color: isLight ? brandNavy : Colors.white,
                          fontSize: 17,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    buildCloseButton(
                      sheetContext,
                      bgColor: isLight ? brandNavy : petrolMid,
                      iconColor: isLight ? brandOrange : Colors.white,
                      borderColor: brandOrange,
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Container(
                  height: 1,
                  color: isLight
                      ? lightBorder
                      : borderPetrol.withValues(alpha: 0.6),
                ),
                const SizedBox(height: 14),
                Flexible(
                  child: SingleChildScrollView(
                    child: builder(sheetContext),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  /// نافذة اختيار موحدة (تستبدل جميع القوائم المنسدلة Dropdowns وتدعم زر إضافة علوي)
  static Future<T?> showOptionPickerModal<T>({
    required BuildContext context,
    required String title,
    required List<OnDemandPickerOption<T>> options,
    T? selectedValue,
    bool isLight = false,
    Widget? topAction,
  }) {
    return showDarkModal<T>(
      context: context,
      title: title,
      maxHeightFactor: 0.76,
      isLight: isLight,
      builder: (sheetContext) {
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (topAction != null) ...[
              topAction,
              const SizedBox(height: 12),
            ],
            ...options.map((opt) {
              final bool isSelected = opt.value == selectedValue;
              return Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: InkWell(
                  onTap: () => Navigator.of(sheetContext).pop(opt.value),
                  borderRadius: BorderRadius.circular(14),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 12,
                    ),
                    decoration: BoxDecoration(
                      color: isLight
                          ? (isSelected
                          ? brandOrange.withValues(alpha: 0.12)
                          : lightCard)
                          : (isSelected
                          ? brandOrange.withValues(alpha: 0.14)
                          : cardPetrol),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: isSelected
                            ? brandOrange
                            : (isLight ? lightBorder : borderPetrol),
                        width: isSelected ? 1.6 : 1,
                      ),
                    ),
                    child: Row(
                      children: [
                        if (opt.icon != null) ...[
                          Icon(
                            opt.icon,
                            color: isSelected
                                ? brandOrange
                                : (isLight ? brandNavy : Colors.white70),
                            size: 20,
                          ),
                          const SizedBox(width: 12),
                        ],
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                opt.label,
                                style: TextStyle(
                                  fontFamily: fontFamily,
                                  color: isLight
                                      ? brandNavy
                                      : (isSelected
                                      ? brandOrange
                                      : Colors.white),
                                  fontSize: 14,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              if (opt.subtitle != null &&
                                  opt.subtitle!.isNotEmpty) ...[
                                const SizedBox(height: 2),
                                Text(
                                  opt.subtitle!,
                                  style: TextStyle(
                                    fontFamily: fontFamily,
                                    color: isLight
                                        ? lightMutedText
                                        : Colors.white60,
                                    fontSize: 11,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                        if (isSelected)
                          const Icon(
                            Icons.check_circle_rounded,
                            color: brandOrange,
                            size: 22,
                          ),
                      ],
                    ),
                  ),
                ),
              );
            }),
          ],
        );
      },
    );
  }

  /// رسالة الحالة الموحّدة بالهوية (أبيض فاتح + كحلي وبرتقالي فقط)
  static Future<void> showStatusDialog({
    required BuildContext context,
    required String title,
    String? message,
    bool isError = false,
    IconData? iconOverride,
  }) async {
    if (!context.mounted) return;
    final bool isArabic = context.isArabicRead;
    final hasMessage = message != null && message.trim().isNotEmpty;

    final IconData iconData = iconOverride ??
        (isError ? Icons.info_outline_rounded : Icons.check_circle_rounded);

    await showDialog<void>(
      context: context,
      useRootNavigator: false,
      barrierDismissible: false,
      barrierColor: Colors.black.withValues(alpha: 0.65),
      builder: (dialogContext) {
        return Directionality(
          textDirection: isArabic ? TextDirection.rtl : TextDirection.ltr,
          child: Dialog(
            backgroundColor: Colors.transparent,
            elevation: 0,
            insetPadding: const EdgeInsets.symmetric(horizontal: 28),
            child: Container(
              padding: const EdgeInsets.fromLTRB(22, 24, 22, 18),
              decoration: BoxDecoration(
                color: lightCard,
                borderRadius: BorderRadius.circular(22),
                border: Border.all(color: brandOrange, width: 1.8),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.30),
                    blurRadius: 22,
                    offset: const Offset(0, 8),
                  ),
                ],
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 60,
                    height: 60,
                    decoration: BoxDecoration(
                      color: brandOrange.withValues(alpha: 0.14),
                      shape: BoxShape.circle,
                      border: Border.all(color: brandOrange, width: 1.8),
                    ),
                    child: Icon(
                      iconData,
                      color: isError ? brandNavy : brandOrange,
                      size: 34,
                    ),
                  ),
                  const SizedBox(height: 14),
                  Text(
                    title,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontFamily: fontFamily,
                      color: brandNavy,
                      fontSize: 17.5,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  if (hasMessage) ...[
                    const SizedBox(height: 10),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 11,
                      ),
                      decoration: BoxDecoration(
                        color: lightBg,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: lightBorder),
                      ),
                      child: Text(
                        message,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontFamily: fontFamily,
                          color: brandNavy,
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                          height: 1.5,
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(height: 20),
                  SizedBox(
                    width: double.infinity,
                    height: 44,
                    child: ElevatedButton(
                      onPressed: () => Navigator.of(dialogContext).pop(),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: brandNavy,
                        foregroundColor: brandOrange,
                        elevation: 0,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      child: Text(
                        isArabic ? 'حسناً' : 'OK',
                        style: const TextStyle(
                          fontFamily: fontFamily,
                          fontSize: 14.5,
                          fontWeight: FontWeight.bold,
                        ),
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
  }
}

class OnDemandPickerOption<T> {
  final T value;
  final String label;
  final String? subtitle;
  final IconData? icon;

  const OnDemandPickerOption({
    required this.value,
    required this.label,
    this.subtitle,
    this.icon,
  });
}