import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:image_picker/image_picker.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../../core/routing/routes.dart';
import '../../../core/localization/locale_cubit.dart';
import '../../auth/data/repos/auth_repo.dart';

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key});

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  bool _isUploading = false;

  final Color primaryNavy = const Color(0xFF000826);
  final Color brandOrange = Colors.orange.shade600;

  Future<void> _logout(BuildContext context) async {
    await AuthRepo.signOutGoogle();
    await FirebaseAuth.instance.signOut();
    final prefs = await SharedPreferences.getInstance();
    final savedLang = prefs.getString('app_language_code');
    await prefs.clear();
    if (savedLang != null) {
      await prefs.setString('app_language_code', savedLang);
    }
    if (context.mounted) {
      context.go(Routes.login);
    }
  }

  Future<void> _pickAndUploadImage(ImageSource source) async {
    final bool isArabic = context.isArabicRead;
    try {
      final picker = ImagePicker();
      final pickedFile = await picker.pickImage(source: source, imageQuality: 70);

      if (pickedFile == null) return;

      setState(() => _isUploading = true);

      final file = File(pickedFile.path);
      final user = FirebaseAuth.instance.currentUser;

      if (user == null) {
        throw Exception(isArabic ? 'المستخدم غير مسجل الدخول' : 'User is not signed in');
      }

      final storageRef = FirebaseStorage.instance.ref().child('user_profiles/${user.uid}.jpg');
      await storageRef.putFile(file);
      final downloadUrl = await storageRef.getDownloadURL();

      await user.updatePhotoURL(downloadUrl);

      setState(() => _isUploading = false);

      if (mounted) {
        ScaffoldMessenger.of(context).clearSnackBars();
        ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Icon(Icons.verified_rounded, color: Colors.white, size: 20),
                  const SizedBox(width: 8),
                  Text(
                    isArabic ? 'تم تحديث صورتك' : 'Profile photo updated',
                    style: const TextStyle(fontFamily: 'Cairo', fontSize: 13, fontWeight: FontWeight.bold),
                  ),
                ],
              ),
              backgroundColor: const Color(0xFF10B981),
              behavior: SnackBarBehavior.floating,
              elevation: 0,
              margin: const EdgeInsets.only(bottom: 24, left: 60, right: 60),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(30)),
              duration: const Duration(milliseconds: 1500),
            )
        );
      }
    } catch (e) {
      setState(() => _isUploading = false);
      if (mounted) {
        ScaffoldMessenger.of(context).clearSnackBars();
        ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Icon(Icons.error_outline_rounded, color: Colors.white, size: 20),
                  const SizedBox(width: 8),
                  Text(
                    isArabic ? 'حدث خطأ، حاول مرة أخرى' : 'An error occurred, please try again',
                    style: const TextStyle(fontFamily: 'Cairo', fontSize: 13, fontWeight: FontWeight.bold),
                  ),
                ],
              ),
              backgroundColor: Colors.red.shade700,
              behavior: SnackBarBehavior.floating,
              elevation: 0,
              margin: const EdgeInsets.only(bottom: 24, left: 60, right: 60),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(30)),
              duration: const Duration(milliseconds: 2000),
            )
        );
      }
    }
  }

  void _showImageSourceDialog() {
    final bool isArabic = context.isArabicRead;
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (context) => Directionality(
        textDirection: isArabic ? TextDirection.rtl : TextDirection.ltr,
        child: Container(
          padding: const EdgeInsets.all(20),
          decoration: const BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(width: 40, height: 5, decoration: BoxDecoration(color: Colors.grey.shade300, borderRadius: BorderRadius.circular(10))),
              const SizedBox(height: 20),
              Text(
                isArabic ? 'تغيير الصورة الشخصية' : 'Change Profile Photo',
                style: const TextStyle(fontFamily: 'Cairo', fontSize: 18, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 20),
              ListTile(
                leading: Container(padding: const EdgeInsets.all(8), decoration: BoxDecoration(color: brandOrange.withValues(alpha: 0.1), shape: BoxShape.circle), child: Icon(Icons.camera_alt_rounded, color: brandOrange)),
                title: Text(
                  isArabic ? 'التقاط صورة بالكاميرا' : 'Take Photo with Camera',
                  style: const TextStyle(fontFamily: 'Cairo', fontWeight: FontWeight.bold),
                ),
                onTap: () {
                  Navigator.pop(context);
                  _pickAndUploadImage(ImageSource.camera);
                },
              ),
              ListTile(
                leading: Container(padding: const EdgeInsets.all(8), decoration: BoxDecoration(color: primaryNavy.withValues(alpha: 0.1), shape: BoxShape.circle), child: Icon(Icons.photo_library_rounded, color: primaryNavy)),
                title: Text(
                  isArabic ? 'اختيار من الاستوديو' : 'Choose from Gallery',
                  style: const TextStyle(fontFamily: 'Cairo', fontWeight: FontWeight.bold),
                ),
                onTap: () {
                  Navigator.pop(context);
                  _pickAndUploadImage(ImageSource.gallery);
                },
              ),
              const SizedBox(height: 20),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildBackButton(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.ltr,
      child: IconButton(
        icon: const Icon(Icons.arrow_back_ios_new, color: Colors.white, size: 22),
        onPressed: () {
          if (Navigator.canPop(context)) {
            Navigator.pop(context);
          } else {
            Navigator.of(context, rootNavigator: true).maybePop();
          }
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bool isArabic = context.isArabic;
    final user = FirebaseAuth.instance.currentUser;

    return Directionality(
      textDirection: context.appDirection,
      child: Scaffold(
        backgroundColor: const Color(0xFFF5F7FA),
        appBar: AppBar(
          title: Text(
            context.tr('حسابي', 'My Profile'),
            style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.white, fontFamily: 'Cairo', fontSize: 18),
          ),
          centerTitle: true,
          backgroundColor: primaryNavy,
          elevation: 0,
          automaticallyImplyLeading: false,
          leading: isArabic ? null : _buildBackButton(context),
          actions: isArabic
              ? [
            _buildBackButton(context),
            const SizedBox(width: 8),
          ]
              : null,
        ),
        body: SingleChildScrollView(
          padding: const EdgeInsets.all(20.0),
          child: Column(
            children: [
              const SizedBox(height: 20),

              Stack(
                alignment: AlignmentDirectional.bottomEnd,
                children: [
                  Container(
                    padding: const EdgeInsets.all(4),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(color: brandOrange.withValues(alpha: 0.5), width: 2),
                    ),
                    child: CircleAvatar(
                      radius: 50,
                      backgroundColor: Colors.white,
                      backgroundImage: user?.photoURL != null ? NetworkImage(user!.photoURL!) : null,
                      child: _isUploading
                          ? CircularProgressIndicator(color: brandOrange)
                          : user?.photoURL == null
                          ? Icon(Icons.person_rounded, size: 50, color: primaryNavy.withValues(alpha: 0.5))
                          : null,
                    ),
                  ),
                  PositionedDirectional(
                    bottom: 0,
                    end: 0,
                    child: InkWell(
                      onTap: () {
                        HapticFeedback.selectionClick();
                        _showImageSourceDialog();
                      },
                      child: Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: brandOrange,
                          shape: BoxShape.circle,
                          border: Border.all(color: Colors.white, width: 2),
                        ),
                        child: const Icon(Icons.camera_alt_rounded, size: 18, color: Colors.white),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),

              Text(
                user?.email ?? context.tr('مستخدم غير معروف', 'Unknown User'),
                textDirection: user?.email != null ? TextDirection.ltr : context.appDirection,
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: primaryNavy, fontFamily: 'Cairo'),
              ),
              const SizedBox(height: 40),

              ListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 4),
                leading: Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(color: brandOrange.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(10)),
                  child: Icon(Icons.receipt_long_rounded, color: brandOrange),
                ),
                title: Text(
                  context.tr('سجل الطلبات', 'Order History'),
                  style: const TextStyle(fontWeight: FontWeight.bold, fontFamily: 'Cairo', fontSize: 15),
                ),
                trailing: const Icon(Icons.chevron_right, size: 22, color: Colors.grey),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: BorderSide(color: Colors.grey.shade200)),
                tileColor: Colors.white,
                onTap: () => context.push(Routes.orders),
              ),

              const SizedBox(height: 16),

              ListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 4),
                leading: Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(color: primaryNavy.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(10)),
                  child: Icon(Icons.location_on_rounded, color: primaryNavy),
                ),
                title: Text(
                  context.tr('عناويني المحفوظة', 'Saved Addresses'),
                  style: const TextStyle(fontWeight: FontWeight.bold, fontFamily: 'Cairo', fontSize: 15),
                ),
                trailing: const Icon(Icons.chevron_right, size: 22, color: Colors.grey),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: BorderSide(color: Colors.grey.shade200)),
                tileColor: Colors.white,
                onTap: () => context.push('/addresses'),
              ),

              const SizedBox(height: 40),

              SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: brandOrange,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    elevation: 0,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                  ),
                  icon: const Icon(Icons.logout_rounded, color: Colors.white),
                  label: Text(
                    context.tr('تسجيل الخروج', 'Sign Out'),
                    style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Colors.white, fontFamily: 'Cairo'),
                  ),
                  onPressed: () => _logout(context),
                ),
              ),
              const SizedBox(height: 20),
            ],
          ),
        ),
      ),
    );
  }
}