import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import '../../../core/localization/locale_cubit.dart';
import '../logic/auth_cubit.dart';
import '../logic/auth_state.dart';

class SignUpScreen extends StatelessWidget {
  const SignUpScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final bool isArabic = context.isArabic;
    const Color primaryNavy = Color(0xFF0D1B2A);
    final Color brandOrange = Colors.orange.shade600;

    final Widget backButton = Directionality(
      textDirection: TextDirection.ltr,
      child: IconButton(
        icon: const Icon(Icons.arrow_back_ios_new_rounded, color: primaryNavy, size: 22),
        onPressed: () => Navigator.pop(context),
      ),
    );

    return Directionality(
      textDirection: context.appDirection,
      child: Scaffold(
        backgroundColor: Colors.white,
        appBar: AppBar(
          backgroundColor: Colors.transparent,
          elevation: 0,
          automaticallyImplyLeading: false,
          iconTheme: const IconThemeData(color: primaryNavy),
          leading: isArabic ? null : backButton,
          actions: isArabic
              ? [
            backButton,
            const SizedBox(width: 8),
          ]
              : null,
        ),
        body: SafeArea(
          child: BlocConsumer<AuthCubit, AuthState>(
            listener: (context, state) {
              final bool ar = context.isArabicRead;
              if (state is AuthSuccess) {
                context.pop();
              } else if (state is AuthFailure) {
                bool isNetworkError = state.errorMessage.contains('الإنترنت') ||
                    state.errorMessage.toLowerCase().contains('internet') ||
                    state.errorMessage.toLowerCase().contains('network');
                showDialog(
                  context: context,
                  builder: (dialogContext) => Directionality(
                    textDirection: ar ? TextDirection.rtl : TextDirection.ltr,
                    child: Dialog(
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
                      backgroundColor: Colors.white,
                      child: Padding(
                        padding: const EdgeInsets.all(24.0),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              padding: const EdgeInsets.all(16),
                              decoration: BoxDecoration(color: Colors.red.shade50, shape: BoxShape.circle),
                              child: Icon(
                                isNetworkError ? Icons.wifi_off_rounded : Icons.error_outline_rounded,
                                color: Colors.redAccent,
                                size: 48,
                              ),
                            ),
                            const SizedBox(height: 16),
                            Text(
                              ar ? 'تنبيه' : 'Notice',
                              style: const TextStyle(fontWeight: FontWeight.bold, fontFamily: 'Cairo', fontSize: 20, color: primaryNavy),
                            ),
                            const SizedBox(height: 8),
                            Text(
                              state.errorMessage,
                              textAlign: TextAlign.center,
                              style: const TextStyle(fontFamily: 'Cairo', fontSize: 14, color: Colors.black87, height: 1.5),
                            ),
                            const SizedBox(height: 24),
                            SizedBox(
                              width: double.infinity,
                              child: ElevatedButton(
                                onPressed: () => Navigator.pop(dialogContext),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: primaryNavy,
                                  elevation: 0,
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                                  padding: const EdgeInsets.symmetric(vertical: 12),
                                ),
                                child: Text(
                                  ar ? 'حسناً' : 'OK',
                                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontFamily: 'Cairo', fontSize: 16),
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
              return Form(
                key: cubit.formKey,
                child: SingleChildScrollView(
                  physics: const BouncingScrollPhysics(),
                  keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                  padding: const EdgeInsets.fromLTRB(24.0, 10.0, 24.0, 24.0),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Image.asset(
                        'assets/images/RAMY_STORE_ERP_PRIMARY_2400x900.png',
                        height: 110,
                        fit: BoxFit.contain,
                      ),
                      const SizedBox(height: 20),
                      Text(
                        context.tr('إنشاء حساب جديد', 'Create New Account'),
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.bold,
                          color: primaryNavy,
                          fontFamily: 'Cairo',
                        ),
                      ),
                      const SizedBox(height: 40),

                      TextFormField(
                        controller: cubit.nameController,
                        style: const TextStyle(color: primaryNavy, fontFamily: 'Cairo'),
                        validator: (value) => (value == null || value.trim().isEmpty)
                            ? context.trRead('الرجاء إدخال الاسم', 'Please enter your name')
                            : null,
                        decoration: InputDecoration(
                          hintText: context.tr('الاسم بالكامل', 'Full Name'),
                          hintStyle: const TextStyle(color: Colors.grey, fontFamily: 'Cairo'),
                          prefixIcon: Icon(Icons.person_outline, color: brandOrange),
                          filled: true,
                          fillColor: Colors.grey.shade50,
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide: BorderSide(color: Colors.grey.shade300, width: 1),
                          ),
                          focusedBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide: BorderSide(color: brandOrange, width: 2),
                          ),
                          errorBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide: const BorderSide(color: Colors.red, width: 1),
                          ),
                        ),
                      ),
                      const SizedBox(height: 24),

                      TextFormField(
                        controller: cubit.emailController,
                        style: const TextStyle(color: primaryNavy, fontFamily: 'Cairo'),
                        keyboardType: TextInputType.emailAddress,
                        validator: (value) {
                          if (value == null || value.trim().isEmpty) {
                            return context.trRead(
                              'الرجاء إدخال رقم الموبايل أو البريد الإلكتروني',
                              'Please enter your phone number or email',
                            );
                          }
                          final trimmed = value.trim();
                          if (trimmed.contains('@')) {
                            if (!AuthCubit.isValidEmail(trimmed)) {
                              return context.trRead(
                                'الرجاء إدخال بريد إلكتروني صحيح',
                                'Please enter a valid email address',
                              );
                            }
                          } else {
                            if (!AuthCubit.isValidEgyptianPhone(trimmed)) {
                              return context.trRead(
                                'الرجاء إدخال رقم موبايل مصري صحيح (11 رقم يبدأ بـ 010 أو 011 أو 012 أو 015)',
                                'Please enter a valid Egyptian mobile number (11 digits starting with 010, 011, 012, or 015)',
                              );
                            }
                          }
                          return null;
                        },
                        decoration: InputDecoration(
                          hintText: context.tr('رقم الموبايل أو البريد الإلكتروني', 'Phone number or email'),
                          hintStyle: const TextStyle(color: Colors.grey, fontFamily: 'Cairo'),
                          prefixIcon: Icon(Icons.contact_phone_outlined, color: brandOrange),
                          filled: true,
                          fillColor: Colors.grey.shade50,
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide: BorderSide(color: Colors.grey.shade300, width: 1),
                          ),
                          focusedBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide: BorderSide(color: brandOrange, width: 2),
                          ),
                          errorBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide: const BorderSide(color: Colors.red, width: 1),
                          ),
                        ),
                      ),
                      const SizedBox(height: 24),

                      TextFormField(
                        controller: cubit.passwordController,
                        obscureText: true,
                        style: const TextStyle(color: primaryNavy, fontFamily: 'Cairo'),
                        validator: (value) => (value == null || value.isEmpty || value.length < 6)
                            ? context.trRead(
                          'كلمة المرور يجب أن تكون 6 أحرف على الأقل',
                          'Password must be at least 6 characters',
                        )
                            : null,
                        decoration: InputDecoration(
                          hintText: context.tr('كلمة المرور', 'Password'),
                          hintStyle: const TextStyle(color: Colors.grey, fontFamily: 'Cairo'),
                          prefixIcon: Icon(Icons.lock_outline, color: brandOrange),
                          filled: true,
                          fillColor: Colors.grey.shade50,
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide: BorderSide(color: Colors.grey.shade300, width: 1),
                          ),
                          focusedBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide: BorderSide(color: brandOrange, width: 2),
                          ),
                          errorBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide: const BorderSide(color: Colors.red, width: 1),
                          ),
                        ),
                      ),
                      const SizedBox(height: 40),

                      ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: brandOrange,
                          padding: const EdgeInsets.symmetric(vertical: 16),
                          elevation: 0,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        onPressed: state is AuthLoading
                            ? null
                            : () {
                          if (cubit.formKey.currentState!.validate()) {
                            cubit.emitSignUpStates();
                          }
                        },
                        child: state is AuthLoading
                            ? const SizedBox(
                          height: 24,
                          width: 24,
                          child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2.5),
                        )
                            : Text(
                          context.tr('تسجيل حساب', 'Sign Up'),
                          style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold, fontFamily: 'Cairo'),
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