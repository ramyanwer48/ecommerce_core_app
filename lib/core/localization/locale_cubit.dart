import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:shared_preferences/shared_preferences.dart';

class LocaleCubit extends Cubit<Locale> {
  static const String _prefKey = 'app_language_code';

  /// متغير ثابت متزامن للأماكن التي لا تحتوي على BuildContext (مثل بانر الإشعارات)
  static bool currentIsArabic = true;

  LocaleCubit() : super(const Locale('ar'));

  bool get isArabic => state.languageCode == 'ar';
  TextDirection get textDirection =>
      isArabic ? TextDirection.rtl : TextDirection.ltr;

  Future<void> loadSavedLanguage() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final savedCode = prefs.getString(_prefKey) ?? 'ar';
      final normalized = savedCode == 'en' ? 'en' : 'ar';
      currentIsArabic = normalized == 'ar';
      emit(Locale(normalized));
    } catch (_) {
      currentIsArabic = true;
      emit(const Locale('ar'));
    }
  }

  Future<void> setLanguage(String languageCode) async {
    final normalized = languageCode == 'en' ? 'en' : 'ar';
    currentIsArabic = normalized == 'ar';
    emit(Locale(normalized));
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_prefKey, normalized);
    } catch (_) {}
  }

  Future<void> toggleLanguage() async {
    await setLanguage(isArabic ? 'en' : 'ar');
  }
}

class AppLanguageHelper {
  static const Map<String, String> _categoryEnToAr = {
    'all': 'الكل',
    'الكل': 'الكل',
    'general': 'عام',
    'uncategorized': 'غير مصنف',
    'cables & adapters': 'كابلات ومحولات',
    'computers & systems': 'كمبيوتر وأنظمة',
    'displays & monitors': 'شاشات عرض',
    'laptop specific parts': 'قطع غيار لابتوب',
    'micro-components & maintenance': 'مكونات دقيقة وصيانة',
    'mobile': 'موبايل',
    'mobile accessories': 'إكسسوارات موبايل',
    'networking': 'شبكات',
    'pc components': 'مكونات كمبيوتر',
    'peripherals & accessories': 'ملحقات وإكسسوارات',
    'playstation': 'بلايستيشن',
    'security camera': 'كاميرات مراقبة',
  };

  static const Map<String, String> _categoryArToEn = {
    'الكل': 'All',
    'عام': 'General',
    'غير مصنف': 'Uncategorized',
  };

  static String translateCategory(String rawName, bool isArabic) {
    final trimmed = rawName.trim();
    if (trimmed.isEmpty) return trimmed;
    final lower = trimmed.toLowerCase();

    if (isArabic) {
      return _categoryEnToAr[lower] ?? trimmed;
    } else {
      return _categoryArToEn[trimmed] ?? trimmed;
    }
  }

  static String formatNumbers(String input, bool isArabic) {
    if (!isArabic) return input;
    const english = ['0', '1', '2', '3', '4', '5', '6', '7', '8', '9'];
    const arabic = ['٠', '١', '٢', '٣', '٤', '٥', '٦', '٧', '٨', '٩'];
    String output = input;
    for (int i = 0; i < english.length; i++) {
      output = output.replaceAll(english[i], arabic[i]);
    }
    return output;
  }
}

extension LocalizationContextExt on BuildContext {
  /// للاستخدام داخل دالة build (يعيد بناء الواجهة تلقائياً عند تغيير اللغة)
  bool get isArabic => watch<LocaleCubit>().isArabic;

  /// للاستخدام داخل onTap / onPressed / initState / النوافذ المنبثقة
  bool get isArabicRead => read<LocaleCubit>().isArabic;

  TextDirection get appDirection =>
      isArabic ? TextDirection.rtl : TextDirection.ltr;

  TextDirection get appDirectionRead =>
      isArabicRead ? TextDirection.rtl : TextDirection.ltr;

  String tr(String ar, String en) => isArabic ? ar : en;

  String trRead(String ar, String en) => isArabicRead ? ar : en;

  /// آمنة للاستخدام داخل build وكذلك داخل الأزرار والـ async والنوافذ بدون أخطاء Provider
  String fmtNum(Object input) =>
      AppLanguageHelper.formatNumbers(input.toString(), isArabicRead);

  String get currency => isArabic ? 'ج.م' : 'EGP';

  String get currencyRead => isArabicRead ? 'ج.م' : 'EGP';
}