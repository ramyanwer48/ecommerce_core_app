import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:local_auth/local_auth.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../../core/routing/routes.dart';
import '../../../core/localization/locale_cubit.dart';
import '../logic/auth_cubit.dart';
import '../logic/auth_state.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final LocalAuthentication _localAuth = LocalAuthentication();
  bool _isRememberMeChecked = false;
  bool _isGoogleLoading = false;

  @override
  void initState() {
    super.initState();
    _loadSavedEmail();
  }

  Future<void> _loadSavedEmail() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;

    final savedEmail = prefs.getString('saved_email');
    if (savedEmail != null && savedEmail.isNotEmpty) {
      setState(() {
        _isRememberMeChecked = true;
      });
      context.read<AuthCubit>().emailController.text = savedEmail;
    }
  }

  Future<bool> _deviceSupportsBiometrics() async {
    try {
      final canCheck = await _localAuth.canCheckBiometrics;
      final isSupported = await _localAuth.isDeviceSupported();
      if (!canCheck || !isSupported) return false;
      final available = await _localAuth.getAvailableBiometrics();
      return available.isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final bool isArabic = context.isArabic;
    const Color primaryNavy = Color(0xFF0D1B2A);
    final Color brandOrange = Colors.orange.shade600;

    return Directionality(
      textDirection: context.appDirection,
      child: Scaffold(
        backgroundColor: Colors.white,
        body: SafeArea(
          child: BlocConsumer<AuthCubit, AuthState>(
            listener: (context, state) async {
              final bool ar = context.isArabicRead;

              if (state is! AuthLoading && _isGoogleLoading) {
                setState(() => _isGoogleLoading = false);
              }

              if (state is AuthSuccess) {
                final prefs = await SharedPreferences.getInstance();
                final supportsBiometrics = await _deviceSupportsBiometrics();
                if (!mounted) return;

                // لو الجهاز لا يدعم البصمة أو لا توجد بصمة مسجلة، ندخل مباشرة بدون إزعاج العميل
                if (!supportsBiometrics) {
                  await prefs.setBool('isBiometricEnabled', false);
                  await prefs.setBool('has_asked_biometric', true);
                  if (context.mounted) context.go(Routes.mainLayout);
                  return;
                }

                final bool hasAskedBiometric =
                    prefs.getBool('has_asked_biometric') ?? false;

                if (!hasAskedBiometric && context.mounted) {
                  showDialog<void>(
                    context: context,
                    barrierDismissible: false,
                    barrierColor: Colors.black.withValues(alpha: 0.72),
                    builder: (dialogContext) {
                      const Color dialogNavy = Color(0xFF0B1E3F);
                      const Color dialogOrange = Color(0xFFFF9F0A);

                      return Directionality(
                        textDirection: ar ? TextDirection.rtl : TextDirection.ltr,
                        child: Dialog(
                          backgroundColor: Colors.transparent,
                          elevation: 0,
                          insetPadding:
                          const EdgeInsets.symmetric(horizontal: 28),
                          child: Container(
                            padding: const EdgeInsets.fromLTRB(22, 24, 22, 20),
                            decoration: BoxDecoration(
                              gradient: const LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                colors: [Color(0xFFFFFFFF), Color(0xFFEEF3F9)],
                              ),
                              borderRadius: BorderRadius.circular(22),
                              border: Border.all(
                                color: dialogOrange,
                                width: 1.8,
                              ),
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
                                    color: dialogOrange.withValues(alpha: 0.14),
                                    shape: BoxShape.circle,
                                    border: Border.all(
                                      color: dialogOrange,
                                      width: 1.8,
                                    ),
                                  ),
                                  child: const Icon(
                                    Icons.fingerprint_rounded,
                                    color: dialogOrange,
                                    size: 38,
                                  ),
                                ),
                                const SizedBox(height: 14),
                                Text(
                                  ar ? 'تفعيل البصمة' : 'Enable Biometrics',
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(
                                    color: dialogNavy,
                                    fontWeight: FontWeight.bold,
                                    fontSize: 19,
                                    fontFamily: 'Cairo',
                                  ),
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  ar
                                      ? 'دخول أسرع وأكثر أماناً.'
                                      : 'Faster, secure sign-in.',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    color: dialogNavy.withValues(alpha: 0.72),
                                    fontWeight: FontWeight.w600,
                                    fontSize: 13.5,
                                    fontFamily: 'Cairo',
                                  ),
                                ),
                                const SizedBox(height: 20),
                                Row(
                                  children: [
                                    Expanded(
                                      child: SizedBox(
                                        height: 44,
                                        child: ElevatedButton(
                                          style: ElevatedButton.styleFrom(
                                            backgroundColor: dialogNavy,
                                            foregroundColor: dialogOrange,
                                            elevation: 0,
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 8,
                                            ),
                                            shape: RoundedRectangleBorder(
                                              borderRadius:
                                              BorderRadius.circular(12),
                                            ),
                                          ),
                                          onPressed: () async {
                                            bool verified = false;
                                            try {
                                              verified =
                                              await _localAuth.authenticate(
                                                localizedReason: ar
                                                    ? 'قم بتأكيد البصمة لتفعيل الدخول السريع'
                                                    : 'Verify your biometrics to enable quick login',
                                              );
                                            } catch (_) {
                                              verified = false;
                                            }
                                            await prefs.setBool(
                                              'isBiometricEnabled',
                                              verified,
                                            );
                                            await prefs.setBool(
                                              'has_asked_biometric',
                                              true,
                                            );
                                            if (dialogContext.mounted) {
                                              Navigator.pop(dialogContext);
                                            }
                                            if (context.mounted) {
                                              context.go(Routes.mainLayout);
                                            }
                                          },
                                          child: FittedBox(
                                            fit: BoxFit.scaleDown,
                                            child: Text(
                                              ar ? 'تفعيل' : 'Enable',
                                              maxLines: 1,
                                              softWrap: false,
                                              style: const TextStyle(
                                                fontWeight: FontWeight.bold,
                                                fontSize: 14.5,
                                                fontFamily: 'Cairo',
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: SizedBox(
                                        height: 44,
                                        child: OutlinedButton(
                                          style: OutlinedButton.styleFrom(
                                            foregroundColor: dialogNavy,
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 8,
                                            ),
                                            side: BorderSide(
                                              color: dialogNavy.withValues(
                                                alpha: 0.28,
                                              ),
                                              width: 1.2,
                                            ),
                                            shape: RoundedRectangleBorder(
                                              borderRadius:
                                              BorderRadius.circular(12),
                                            ),
                                          ),
                                          onPressed: () async {
                                            await prefs.setBool(
                                              'isBiometricEnabled',
                                              false,
                                            );
                                            await prefs.setBool(
                                              'has_asked_biometric',
                                              true,
                                            );
                                            if (dialogContext.mounted) {
                                              Navigator.pop(dialogContext);
                                            }
                                            if (context.mounted) {
                                              context.go(Routes.mainLayout);
                                            }
                                          },
                                          child: FittedBox(
                                            fit: BoxFit.scaleDown,
                                            child: Text(
                                              ar ? 'لا، شكراً' : 'No, Thanks',
                                              maxLines: 1,
                                              softWrap: false,
                                              style: const TextStyle(
                                                color: dialogNavy,
                                                fontWeight: FontWeight.bold,
                                                fontSize: 14.5,
                                                fontFamily: 'Cairo',
                                              ),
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
                        ),
                      );
                    },
                  );
                } else {
                  if (context.mounted) context.go(Routes.mainLayout);
                }
              } else if (state is AuthFailure) {
                final bool isNetworkError =
                    state.errorMessage.contains('الإنترنت') ||
                        state.errorMessage.toLowerCase().contains('internet') ||
                        state.errorMessage.toLowerCase().contains('network');
                showDialog(
                  context: context,
                  builder: (dialogContext) => Directionality(
                    textDirection: ar ? TextDirection.rtl : TextDirection.ltr,
                    child: Dialog(
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(20),
                      ),
                      backgroundColor: Colors.white,
                      child: Padding(
                        padding: const EdgeInsets.all(24.0),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              padding: const EdgeInsets.all(16),
                              decoration: BoxDecoration(
                                color: Colors.red.shade50,
                                shape: BoxShape.circle,
                              ),
                              child: Icon(
                                isNetworkError
                                    ? Icons.wifi_off_rounded
                                    : Icons.error_outline_rounded,
                                color: Colors.redAccent,
                                size: 48,
                              ),
                            ),
                            const SizedBox(height: 16),
                            Text(
                              ar ? 'تنبيه' : 'Notice',
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                                fontFamily: 'Cairo',
                                fontSize: 20,
                                color: primaryNavy,
                              ),
                            ),
                            const SizedBox(height: 8),
                            Text(
                              state.errorMessage,
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                fontFamily: 'Cairo',
                                fontSize: 14,
                                color: Colors.black87,
                                height: 1.5,
                              ),
                            ),
                            const SizedBox(height: 24),
                            SizedBox(
                              width: double.infinity,
                              child: ElevatedButton(
                                onPressed: () => Navigator.pop(dialogContext),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: primaryNavy,
                                  elevation: 0,
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  padding:
                                  const EdgeInsets.symmetric(vertical: 12),
                                ),
                                child: Text(
                                  ar ? 'حسناً' : 'OK',
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontWeight: FontWeight.bold,
                                    fontFamily: 'Cairo',
                                    fontSize: 16,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                );
              }
            },
            builder: (context, state) {
              final cubit = context.read<AuthCubit>();
              final bool isLoading = state is AuthLoading;

              return Form(
                key: cubit.formKey,
                child: SingleChildScrollView(
                  physics: const BouncingScrollPhysics(),
                  keyboardDismissBehavior:
                  ScrollViewKeyboardDismissBehavior.onDrag,
                  padding: const EdgeInsets.fromLTRB(24.0, 12.0, 24.0, 20.0),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // 🌐 زر تبديل اللغة أعلى شاشة تسجيل الدخول
                      Align(
                        alignment: AlignmentDirectional.topEnd,
                        child: InkWell(
                          borderRadius: BorderRadius.circular(20),
                          onTap: () {
                            HapticFeedback.selectionClick();
                            context.read<LocaleCubit>().toggleLanguage();
                          },
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 6,
                            ),
                            decoration: BoxDecoration(
                              color: primaryNavy.withValues(alpha: 0.08),
                              borderRadius: BorderRadius.circular(20),
                              border: Border.all(
                                color: primaryNavy.withValues(alpha: 0.25),
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(
                                  Icons.language_rounded,
                                  color: primaryNavy,
                                  size: 16,
                                ),
                                const SizedBox(width: 4),
                                Text(
                                  isArabic ? 'EN' : 'عربي',
                                  style: const TextStyle(
                                    color: primaryNavy,
                                    fontSize: 11,
                                    fontWeight: FontWeight.bold,
                                    fontFamily: 'Cairo',
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),

                      Image.asset(
                        'assets/images/RAMY_STORE_ERP_PRIMARY_2400x900.png',
                        height: 100,
                        fit: BoxFit.contain,
                      ),
                      const SizedBox(height: 16),
                      Text(
                        context.tr('مرحباً بك مجدداً', 'Welcome Back'),
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.bold,
                          color: primaryNavy,
                          fontFamily: 'Cairo',
                        ),
                      ),
                      const SizedBox(height: 28),

                      TextFormField(
                        controller: cubit.emailController,
                        style: const TextStyle(
                          color: primaryNavy,
                          fontFamily: 'Cairo',
                        ),
                        keyboardType: TextInputType.emailAddress,
                        validator: (value) {
                          if (value == null || value.trim().isEmpty) {
                            return context.trRead(
                              'الرجاء إدخال رقم الموبايل أو البريد الإلكتروني',
                              'Please enter your phone number or email',
                            );
                          }
                          final trimmed = value.trim();
                          if (!trimmed.contains('@') &&
                              !AuthCubit.isValidEgyptianPhone(trimmed)) {
                            return context.trRead(
                              'الرجاء إدخال رقم موبايل مصري صحيح (11 رقم يبدأ بـ 010 أو 011 أو 012 أو 015)',
                              'Please enter a valid Egyptian mobile number (11 digits starting with 010, 011, 012, or 015)',
                            );
                          }
                          return null;
                        },
                        decoration: InputDecoration(
                          hintText: context.tr(
                            'رقم الموبايل أو البريد الإلكتروني',
                            'Phone number or email',
                          ),
                          hintStyle: const TextStyle(
                            color: Colors.grey,
                            fontFamily: 'Cairo',
                          ),
                          prefixIcon:
                          Icon(Icons.person_outline, color: brandOrange),
                          filled: true,
                          fillColor: Colors.grey.shade50,
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide: BorderSide(
                              color: Colors.grey.shade300,
                              width: 1,
                            ),
                          ),
                          focusedBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide:
                            BorderSide(color: brandOrange, width: 2),
                          ),
                          errorBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide:
                            const BorderSide(color: Colors.red, width: 1),
                          ),
                        ),
                      ),
                      const SizedBox(height: 18),

                      TextFormField(
                        controller: cubit.passwordController,
                        obscureText: true,
                        style: const TextStyle(
                          color: primaryNavy,
                          fontFamily: 'Cairo',
                        ),
                        validator: (value) =>
                        (value == null || value.isEmpty || value.length < 6)
                            ? context.trRead(
                          'كلمة المرور يجب أن تكون 6 أحرف على الأقل',
                          'Password must be at least 6 characters',
                        )
                            : null,
                        decoration: InputDecoration(
                          hintText: context.tr('كلمة المرور', 'Password'),
                          hintStyle: const TextStyle(
                            color: Colors.grey,
                            fontFamily: 'Cairo',
                          ),
                          prefixIcon:
                          Icon(Icons.lock_outline, color: brandOrange),
                          filled: true,
                          fillColor: Colors.grey.shade50,
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide: BorderSide(
                              color: Colors.grey.shade300,
                              width: 1,
                            ),
                          ),
                          focusedBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide:
                            BorderSide(color: brandOrange, width: 2),
                          ),
                          errorBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide:
                            const BorderSide(color: Colors.red, width: 1),
                          ),
                        ),
                      ),

                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Theme(
                            data: ThemeData(
                              unselectedWidgetColor: Colors.grey.shade400,
                            ),
                            child: Checkbox(
                              value: _isRememberMeChecked,
                              activeColor: brandOrange,
                              checkColor: Colors.white,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(4),
                              ),
                              onChanged: (value) {
                                setState(() {
                                  _isRememberMeChecked = value ?? false;
                                });
                              },
                            ),
                          ),
                          Text(
                            context.tr('تذكرني', 'Remember me'),
                            style: const TextStyle(
                              color: primaryNavy,
                              fontWeight: FontWeight.w600,
                              fontFamily: 'Cairo',
                              fontSize: 15,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 18),

                      ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: brandOrange,
                          padding: const EdgeInsets.symmetric(vertical: 15),
                          elevation: 0,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        onPressed: isLoading
                            ? null
                            : () async {
                          if (cubit.formKey.currentState!.validate()) {
                            final String emailToSave =
                            cubit.emailController.text.trim();
                            setState(() => _isGoogleLoading = false);
                            final prefs =
                            await SharedPreferences.getInstance();
                            if (_isRememberMeChecked) {
                              await prefs.setString(
                                'saved_email',
                                emailToSave,
                              );
                            } else {
                              await prefs.remove('saved_email');
                            }
                            if (!mounted) return;
                            cubit.emitLoginStates();
                          }
                        },
                        child: (isLoading && !_isGoogleLoading)
                            ? const SizedBox(
                          height: 24,
                          width: 24,
                          child: CircularProgressIndicator(
                            color: Colors.white,
                            strokeWidth: 2.5,
                          ),
                        )
                            : Text(
                          context.tr('تسجيل الدخول', 'Sign In'),
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                            fontFamily: 'Cairo',
                          ),
                        ),
                      ),

                      const SizedBox(height: 16),

                      // فاصل بين الدخول التقليدي وحساب جوجل
                      Row(
                        children: [
                          Expanded(
                            child: Divider(
                              color: Colors.grey.shade300,
                              thickness: 1,
                            ),
                          ),
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 14),
                            child: Text(
                              context.tr('أو', 'OR'),
                              style: TextStyle(
                                color: Colors.grey.shade600,
                                fontFamily: 'Cairo',
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          Expanded(
                            child: Divider(
                              color: Colors.grey.shade300,
                              thickness: 1,
                            ),
                          ),
                        ],
                      ),

                      const SizedBox(height: 16),

                      // زر المتابعة بحساب جوجل بأيقونة جوجل الرسمية
                      OutlinedButton(
                        style: OutlinedButton.styleFrom(
                          backgroundColor: Colors.white,
                          foregroundColor: primaryNavy,
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          side: BorderSide(
                            color: Colors.grey.shade300,
                            width: 1.2,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        onPressed: isLoading
                            ? null
                            : () {
                          setState(() => _isGoogleLoading = true);
                          cubit.emitGoogleLoginStates();
                        },
                        child: (isLoading && _isGoogleLoading)
                            ? const SizedBox(
                          height: 24,
                          width: 24,
                          child: CircularProgressIndicator(
                            color: primaryNavy,
                            strokeWidth: 2.5,
                          ),
                        )
                            : Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            const _GoogleLogoIcon(size: 22),
                            const SizedBox(width: 12),
                            Text(
                              context.tr(
                                'المتابعة بحساب جوجل',
                                'Continue with Google',
                              ),
                              style: const TextStyle(
                                color: primaryNavy,
                                fontSize: 16,
                                fontWeight: FontWeight.bold,
                                fontFamily: 'Cairo',
                              ),
                            ),
                          ],
                        ),
                      ),

                      const SizedBox(height: 20),

                      Center(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                context.tr(
                                  'ليس لديك حساب؟',
                                  "Don't have an account?",
                                ),
                                style: const TextStyle(
                                  color: Colors.grey,
                                  fontFamily: 'Cairo',
                                  fontSize: 15,
                                ),
                              ),
                              TextButton(
                                style: TextButton.styleFrom(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 6,
                                    vertical: 4,
                                  ),
                                  minimumSize: Size.zero,
                                  tapTargetSize:
                                  MaterialTapTargetSize.shrinkWrap,
                                ),
                                onPressed: () {
                                  context.push(Routes.signUp);
                                },
                                child: Text(
                                  context.tr('إنشاء حساب جديد', 'Sign Up'),
                                  style: TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.bold,
                                    color: brandOrange,
                                    fontFamily: 'Cairo',
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

// أيقونة جوجل الرسمية الملونة مرسومة بدقة بدون الحاجة لملفات صور خارجية
class _GoogleLogoIcon extends StatelessWidget {
  final double size;
  const _GoogleLogoIcon({this.size = 22});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(painter: _GoogleLogoPainter()),
    );
  }
}

class _GoogleLogoPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final double strokeWidth = size.width * 0.21;
    final double radius = (size.width - strokeWidth) / 2;
    final Offset center = Offset(size.width / 2, size.height / 2);
    final Rect rect = Rect.fromCircle(center: center, radius: radius);

    Paint arcPaint(Color color) => Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.butt;

    // الأحمر (أعلى)
    canvas.drawArc(
      rect,
      -150 * math.pi / 180,
      115 * math.pi / 180,
      false,
      arcPaint(const Color(0xFFEA4335)),
    );
    // الأصفر (يسار)
    canvas.drawArc(
      rect,
      148 * math.pi / 180,
      65 * math.pi / 180,
      false,
      arcPaint(const Color(0xFFFBBC05)),
    );
    // الأخضر (أسفل)
    canvas.drawArc(
      rect,
      42 * math.pi / 180,
      108 * math.pi / 180,
      false,
      arcPaint(const Color(0xFF34A853)),
    );
    // الأزرق (يمين)
    canvas.drawArc(
      rect,
      -5 * math.pi / 180,
      50 * math.pi / 180,
      false,
      arcPaint(const Color(0xFF4285F4)),
    );

    // الخط الأفقي الأزرق لحرف G
    final Paint barPaint = Paint()
      ..color = const Color(0xFF4285F4)
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.butt;

    canvas.drawLine(
      Offset(size.width * 0.50, size.height * 0.50),
      Offset(size.width * 0.96, size.height * 0.50),
      barPaint,
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}