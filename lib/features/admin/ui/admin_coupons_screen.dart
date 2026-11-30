import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../../../core/localization/locale_cubit.dart';
import '../logic/admin_coupons_cubit.dart';
import '../data/repos/admin_coupons_repo.dart';

class AdminCouponsScreen extends StatelessWidget {
  const AdminCouponsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return BlocProvider(
      create: (context) => AdminCouponsCubit(AdminCouponsRepo())..fetchCoupons(),
      child: const _AdminCouponsView(),
    );
  }
}

class _AdminCouponsView extends StatelessWidget {
  const _AdminCouponsView();

  void _handleBackNavigation(BuildContext context) {
    if (Navigator.canPop(context)) {
      Navigator.pop(context);
    } else {
      try {
        Navigator.pushReplacementNamed(context, '/admin');
      } catch (_) {}
    }
  }

  @override
  Widget build(BuildContext context) {
    final bool isArabic = context.isArabic;

    return Directionality(
      textDirection: context.appDirection,
      child: Scaffold(
        backgroundColor: const Color(0xFFF5F7FA),
        appBar: AppBar(
          title: Text(
            context.tr('إدارة كوبونات الخصم', 'Promo Coupons'),
            style: const TextStyle(
              fontWeight: FontWeight.bold,
              color: Colors.white,
              fontSize: 18,
              fontFamily: 'Cairo',
            ),
          ),
          centerTitle: true,
          backgroundColor: const Color(0xFF000826),
          iconTheme: const IconThemeData(color: Colors.white),
          elevation: 0,
          automaticallyImplyLeading: false,
          leading: !isArabic
              ? IconButton(
            icon: const Icon(Icons.arrow_back_ios_new_rounded, color: Colors.white, size: 20),
            onPressed: () => _handleBackNavigation(context),
          )
              : null,
          actions: isArabic
              ? [
            IconButton(
              icon: const Icon(Icons.arrow_forward_ios_rounded, color: Colors.white, size: 20),
              onPressed: () => _handleBackNavigation(context),
            ),
            const SizedBox(width: 8),
          ]
              : null,
        ),
        floatingActionButton: FloatingActionButton.extended(
          onPressed: () => _showAddCouponBottomSheet(context),
          backgroundColor: const Color(0xFF000826),
          icon: const Icon(Icons.add, color: Colors.white),
          label: Text(
            context.tr('إضافة كوبون جديد', 'Add New Coupon'),
            style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontFamily: 'Cairo'),
          ),
        ),
        body: BlocConsumer<AdminCouponsCubit, AdminCouponsState>(
          listener: (context, state) {
            if (state is AdminCouponsActionSuccess) {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(content: Text(state.message, style: const TextStyle(fontFamily: 'Cairo')), backgroundColor: Colors.green),
              );
            } else if (state is AdminCouponsError) {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(content: Text(state.error, style: const TextStyle(fontFamily: 'Cairo')), backgroundColor: Colors.red),
              );
            }
          },
          builder: (context, state) {
            if (state is AdminCouponsLoading) {
              return const Center(child: CircularProgressIndicator(color: Color(0xFF000826)));
            }

            if (state is AdminCouponsLoaded) {
              final coupons = state.coupons;
              if (coupons.isEmpty) {
                return Center(
                  child: Text(
                    context.tr('لا توجد كوبونات مضافة حتى الآن 🎟️', 'No coupons added yet 🎟️'),
                    style: const TextStyle(fontSize: 16, color: Colors.grey, fontWeight: FontWeight.bold, fontFamily: 'Cairo'),
                  ),
                );
              }

              return ListView.builder(
                padding: const EdgeInsets.all(16),
                itemCount: coupons.length,
                itemBuilder: (context, index) {
                  final coupon = coupons[index];
                  return Card(
                    elevation: 3,
                    margin: const EdgeInsets.only(bottom: 12),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                    child: ListTile(
                      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                      leading: CircleAvatar(
                        backgroundColor: coupon.isActive ? Colors.green.withValues(alpha: 0.1) : Colors.grey.withValues(alpha: 0.1),
                        child: Icon(
                          Icons.local_offer_rounded,
                          color: coupon.isActive ? Colors.green : Colors.grey,
                        ),
                      ),
                      title: Text(
                        coupon.code,
                        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16, color: Color(0xFF000826)),
                      ),
                      subtitle: Text(
                        isArabic
                            ? 'نسبة الخصم: ${context.fmtNum(coupon.discountPercentage)}%'
                            : 'Discount: ${coupon.discountPercentage}%',
                        style: const TextStyle(color: Colors.black54, fontWeight: FontWeight.w500, fontFamily: 'Cairo'),
                      ),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Switch(
                            value: coupon.isActive,
                            activeThumbColor: Colors.green,
                            onChanged: (val) {
                              context.read<AdminCouponsCubit>().toggleStatus(coupon.id, coupon.isActive);
                            },
                          ),
                          IconButton(
                            icon: const Icon(Icons.delete_outline, color: Colors.red),
                            onPressed: () => _showDeleteConfirmation(context, coupon.id),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              );
            }
            return const SizedBox.shrink();
          },
        ),
      ),
    );
  }

  void _showAddCouponBottomSheet(BuildContext context) {
    final bool isArabic = context.isArabicRead;
    final codeController = TextEditingController();
    final discountController = TextEditingController();
    final formKey = GlobalKey<FormState>();
    final cubitInstance = context.read<AdminCouponsCubit>();

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheetContext) {
        return Padding(
          padding: EdgeInsets.only(
            bottom: MediaQuery.of(sheetContext).viewInsets.bottom + 20,
            top: 20,
            left: 20,
            right: 20,
          ),
          child: Directionality(
            textDirection: isArabic ? TextDirection.rtl : TextDirection.ltr,
            child: Form(
              key: formKey,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Center(
                    child: Text(
                      isArabic ? 'إضافة كوبون خصم جديد' : 'Add New Promo Coupon',
                      style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold, fontFamily: 'Cairo'),
                    ),
                  ),
                  const SizedBox(height: 20),
                  TextFormField(
                    controller: codeController,
                    decoration: InputDecoration(
                      labelText: isArabic ? 'كود الكوبون (مثال: RAMY20)' : 'Coupon Code (e.g., RAMY20)',
                      labelStyle: const TextStyle(fontFamily: 'Cairo'),
                      border: const OutlineInputBorder(),
                    ),
                    validator: (val) => val == null || val.isEmpty
                        ? (isArabic ? 'يرجى إدخال كود الكوبون' : 'Please enter coupon code')
                        : null,
                  ),
                  const SizedBox(height: 16),
                  TextFormField(
                    controller: discountController,
                    keyboardType: TextInputType.number,
                    decoration: InputDecoration(
                      labelText: isArabic ? 'نسبة الخصم % (مثال: 15)' : 'Discount % (e.g., 15)',
                      labelStyle: const TextStyle(fontFamily: 'Cairo'),
                      border: const OutlineInputBorder(),
                    ),
                    validator: (val) {
                      if (val == null || val.isEmpty) {
                        return isArabic ? 'يرجى إدخال نسبة الخصم' : 'Please enter discount percentage';
                      }
                      if (double.tryParse(val) == null) {
                        return isArabic ? 'يرجى إدخال رقم صحيح' : 'Please enter a valid number';
                      }
                      return null;
                    },
                  ),
                  const SizedBox(height: 24),
                  SizedBox(
                    width: double.infinity,
                    height: 50,
                    child: ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF000826),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                      ),
                      onPressed: () {
                        if (formKey.currentState!.validate()) {
                          final code = codeController.text.trim();
                          final discount = double.parse(discountController.text);

                          cubitInstance.addCoupon(code, discount);
                          Navigator.pop(sheetContext);
                        }
                      },
                      child: Text(
                        isArabic ? 'حفظ وإضافة الكوبون' : 'Save & Add Coupon',
                        style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold, fontFamily: 'Cairo'),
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

  void _showDeleteConfirmation(BuildContext context, String couponId) {
    final bool isArabic = context.isArabicRead;
    final cubitInstance = context.read<AdminCouponsCubit>();

    showDialog(
      context: context,
      builder: (dialogContext) => Directionality(
        textDirection: isArabic ? TextDirection.rtl : TextDirection.ltr,
        child: AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          title: Text(
            isArabic ? 'تأكيد الحذف' : 'Confirm Deletion',
            style: const TextStyle(fontWeight: FontWeight.bold, fontFamily: 'Cairo'),
          ),
          content: Text(
            isArabic
                ? 'هل أنت متأكد من رغبتك في حذف هذا الكوبون نهائياً؟'
                : 'Are you sure you want to permanently delete this coupon?',
            style: const TextStyle(fontFamily: 'Cairo'),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: Text(
                isArabic ? 'تراجع' : 'Cancel',
                style: const TextStyle(color: Colors.grey, fontFamily: 'Cairo'),
              ),
            ),
            ElevatedButton(
              onPressed: () {
                Navigator.pop(dialogContext);
                cubitInstance.deleteCoupon(couponId);
              },
              style: ElevatedButton.styleFrom(backgroundColor: Colors.red),
              child: Text(
                isArabic ? 'حذف' : 'Delete',
                style: const TextStyle(color: Colors.white, fontFamily: 'Cairo'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}