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
// 2. شجرة الأقسام الرسمية (مطابقة 100% لـ Cloud Functions)
// =======================================================

class OnDemandTaxonomy {
  static const Map<String, List<String>> categories = {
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

  static List<String> get mainCategories => categories.keys.toList();

  static List<String> subCategoriesFor(String mainCategory) {
    return categories[mainCategory] ?? const ['Uncategorized'];
  }
}

// =======================================================
// 3. الهوية البصرية والمكونات الموحدة لموديول التوريد
// =======================================================

class OnDemandUI {
  // لوحة الألوان الرسمية (مطابقة لـ AppUpdateAdminScreen)
  static const Color navyBg = Color(0xFF0A1422);
  static const Color cardPetrol = Color(0xFF13283F);
  static const Color petrolMid = Color(0xFF173652);
  static const Color petrolLight = Color(0xFF214A6E);
  static const Color borderPetrol = Color(0xFF2B5278);
  static const Color brandOrange = Color(0xFFFF9F0A);
  static const Color successGreen = Color(0xFF22C55E);
  static const Color dangerRed = Color(0xFFEF4444);
  static const Color warningAmber = Color(0xFFF59E0B);
  static const Color infoCyan = Color(0xFF38BDF8);

  static const String fontFamily = 'Cairo';

  /// تنسيق المبالغ المالية مع إزالة .00
  static String formatMoney(BuildContext context, double amount,
      {bool shortCurrency = false}) {
    final rounded = odRoundMoney(amount);
    final raw = rounded.toStringAsFixed(2).replaceAll(RegExp(r'\.00$'), '');
    final isArabic = context.isArabicRead;
    final currency =
    isArabic ? (shortCurrency ? 'ج' : 'ج.م') : 'EGP';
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
    final period = context.isArabicRead ? (isPm ? 'م' : 'ص') : (isPm ? 'PM' : 'AM');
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

  /// AppBar موحد لجميع شاشات الموديول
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
      backgroundColor: navyBg,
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
          fontSize: 17,
          fontWeight: FontWeight.bold,
        ),
      ),
      actions: actions.isEmpty ? null : actions,
      bottom: PreferredSize(
        preferredSize: const Size.fromHeight(1),
        child: Container(
          height: 1,
          color: brandOrange.withValues(alpha: 0.25),
        ),
      ),
    );
  }

  /// ستايل حقول الإدخال الموحّد
  static InputDecoration fieldDecoration(
      String label, {
        String? hint,
        Widget? suffixIcon,
        IconData? prefixIcon,
      }) {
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
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: cardPetrol,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: borderPetrol),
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
                    style: const TextStyle(
                      fontFamily: fontFamily,
                      color: Colors.white60,
                      fontSize: 11,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    valueText,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontFamily: fontFamily,
                      color: Colors.white,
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
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const Icon(
              Icons.keyboard_arrow_down_rounded,
              color: brandOrange,
              size: 22,
            ),
          ],
        ),
      ),
    );
  }

  /// نافذة منبثقة موحدة (ثيم كحلي/بترولي + زر X المربع + حماية الكيبورد)
  static Future<T?> showDarkModal<T>({
    required BuildContext context,
    required String title,
    required WidgetBuilder builder,
    double? maxHeightFactor,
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
              color: navyBg,
              borderRadius:
              const BorderRadius.vertical(top: Radius.circular(24)),
              border: Border(
                top: BorderSide(
                  color: brandOrange.withValues(alpha: 0.65),
                  width: 1.6,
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
                    color: borderPetrol,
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
                        style: const TextStyle(
                          fontFamily: fontFamily,
                          color: Colors.white,
                          fontSize: 17,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    buildCloseButton(sheetContext),
                  ],
                ),
                const SizedBox(height: 12),
                Container(
                  height: 1,
                  color: borderPetrol.withValues(alpha: 0.6),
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

  /// نافذة اختيار موحدة (تستبدل جميع القوائم المنسدلة Dropdowns)
  static Future<T?> showOptionPickerModal<T>({
    required BuildContext context,
    required String title,
    required List<OnDemandPickerOption<T>> options,
    T? selectedValue,
  }) {
    return showDarkModal<T>(
      context: context,
      title: title,
      maxHeightFactor: 0.72,
      builder: (sheetContext) {
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: options.map((opt) {
            final bool isSelected = opt.value == selectedValue;
            return Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: InkWell(
                onTap: () => Navigator.of(sheetContext).pop(opt.value),
                borderRadius: BorderRadius.circular(14),
                child: Container(
                  padding:
                  const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                  decoration: BoxDecoration(
                    color: isSelected
                        ? brandOrange.withValues(alpha: 0.14)
                        : cardPetrol,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: isSelected ? brandOrange : borderPetrol,
                      width: isSelected ? 1.5 : 1,
                    ),
                  ),
                  child: Row(
                    children: [
                      if (opt.icon != null) ...[
                        Icon(
                          opt.icon,
                          color: isSelected ? brandOrange : Colors.white70,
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
                                color: isSelected ? brandOrange : Colors.white,
                                fontSize: 14,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            if (opt.subtitle != null &&
                                opt.subtitle!.isNotEmpty) ...[
                              const SizedBox(height: 2),
                              Text(
                                opt.subtitle!,
                                style: const TextStyle(
                                  fontFamily: fontFamily,
                                  color: Colors.white60,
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
          }).toList(),
        );
      },
    );
  }

  /// رسالة الحالة الفخمة (مطابقة تماماً لـ AppUpdateAdminScreen)
  static Future<void> showStatusDialog({
    required BuildContext context,
    required String title,
    String? message,
    bool isError = false,
  }) async {
    final bool isArabic = context.isArabicRead;
    final hasMessage = message != null && message.trim().isNotEmpty;

    const brandNavy = Color(0xFF0B1E3F);
    final bgColors = isError
        ? const [Color(0xFFFFFAFA), Color(0xFFFFECEC)]
        : const [Color(0xFFFFFFFF), Color(0xFFEEF3F9)];
    final accentColor = isError ? const Color(0xFFD32F2F) : brandOrange;
    final titleColor = isError ? const Color(0xFFB71C1C) : brandNavy;

    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      barrierColor: Colors.black.withValues(alpha: 0.72),
      builder: (dialogContext) {
        return Directionality(
          textDirection: isArabic ? TextDirection.rtl : TextDirection.ltr,
          child: Dialog(
            backgroundColor: Colors.transparent,
            elevation: 0,
            insetPadding: const EdgeInsets.symmetric(horizontal: 28),
            child: Container(
              padding: const EdgeInsets.fromLTRB(22, 26, 22, 20),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: bgColors,
                ),
                borderRadius: BorderRadius.circular(22),
                border: Border.all(color: accentColor, width: 1.8),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.45),
                    blurRadius: 24,
                    offset: const Offset(0, 10),
                  ),
                ],
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 64,
                    height: 64,
                    decoration: BoxDecoration(
                      color: accentColor.withValues(alpha: 0.14),
                      shape: BoxShape.circle,
                      border: Border.all(color: accentColor, width: 1.8),
                    ),
                    child: Icon(
                      isError
                          ? Icons.error_outline_rounded
                          : Icons.check_circle_rounded,
                      color: accentColor,
                      size: 38,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    title,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontFamily: fontFamily,
                      color: titleColor,
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  if (hasMessage) ...[
                    const SizedBox(height: 12),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 12,
                      ),
                      decoration: BoxDecoration(
                        color: titleColor.withValues(alpha: 0.06),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: titleColor.withValues(alpha: 0.15),
                        ),
                      ),
                      child: Text(
                        message,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontFamily: fontFamily,
                          color: titleColor,
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                          height: 1.55,
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(height: 22),
                  SizedBox(
                    width: double.infinity,
                    height: 46,
                    child: ElevatedButton(
                      onPressed: () => Navigator.of(dialogContext).pop(),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: isError ? accentColor : brandNavy,
                        foregroundColor: isError ? Colors.white : brandOrange,
                        elevation: 0,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      child: Text(
                        isArabic ? 'حسناً' : 'OK',
                        style: const TextStyle(
                          fontFamily: fontFamily,
                          fontSize: 15,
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