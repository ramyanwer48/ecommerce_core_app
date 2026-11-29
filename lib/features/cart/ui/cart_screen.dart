import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import '../../../core/routing/routes.dart';
import '../../../core/localization/locale_cubit.dart';
import '../logic/cart_cubit.dart';
import '../logic/cart_state.dart';

class CartScreen extends StatelessWidget {
  const CartScreen({super.key});

  void _showCenterErrorDialog(BuildContext context, String message) {
    final bool isArabic = context.isArabicRead;
    final Color primaryNavy = const Color(0xFF0D1B2A);
    final Color brandOrange = const Color(0xFFFF9F0A);

    showDialog(
      context: context,
      builder: (dialogContext) => Directionality(
        textDirection: isArabic ? TextDirection.rtl : TextDirection.ltr,
        child: Dialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          child: Padding(
            padding: const EdgeInsets.all(24.0),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: brandOrange.withValues(alpha: 0.1),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    Icons.info_outline_rounded,
                    color: brandOrange,
                    size: 48,
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  isArabic ? 'تنبيه للمخزون' : 'Stock Alert',
                  style: TextStyle(fontWeight: FontWeight.bold, fontFamily: 'Cairo', fontSize: 20, color: primaryNavy),
                ),
                const SizedBox(height: 8),
                Text(
                  message,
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
                      isArabic ? 'حسناً' : 'OK',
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

  @override
  Widget build(BuildContext context) {
    final bool isArabic = context.isArabic;
    final Color primaryNavy = const Color(0xFF0D1B2A);
    final Color brandOrange = const Color(0xFFFF9F0A);

    return Directionality(
      textDirection: context.appDirection,
      child: Scaffold(
        backgroundColor: const Color(0xFFF8FAFC),
        appBar: AppBar(
          title: Text(
            context.tr('سلة المشتريات', 'Shopping Cart'),
            style: const TextStyle(fontWeight: FontWeight.bold, fontFamily: 'Cairo', color: Colors.white, fontSize: 18),
          ),
          centerTitle: true,
          backgroundColor: primaryNavy,
          foregroundColor: Colors.white,
          elevation: 0,
          automaticallyImplyLeading: false,
          actions: const [],
        ),
        body: BlocListener<CartCubit, CartState>(
          listener: (context, state) {
            if (state is CartError) {
              _showCenterErrorDialog(context, state.error);
            }
          },
          child: BlocBuilder<CartCubit, CartState>(
            builder: (context, state) {
              final cubit = context.read<CartCubit>();

              if (state is CartLoading) {
                return Center(child: CircularProgressIndicator(color: brandOrange));
              }

              if (state is CartInitial || (state is CartUpdated && state.cartItems.isEmpty)) {
                return Center(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Container(
                        padding: const EdgeInsets.all(24),
                        decoration: BoxDecoration(
                          color: brandOrange.withValues(alpha: 0.1),
                          shape: BoxShape.circle,
                        ),
                        child: Icon(Icons.shopping_cart_outlined, size: 64, color: brandOrange),
                      ),
                      const SizedBox(height: 20),
                      Text(
                        context.tr('سلة المشتريات فارغة حالياً 🛒', 'Your cart is currently empty 🛒'),
                        style: const TextStyle(fontSize: 18, color: Color(0xFF0D1B2A), fontWeight: FontWeight.bold, fontFamily: 'Cairo'),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        context.tr('أضف منتجاتك المفضلة وابدأ التسوق الآن بكل سهولة', 'Add your favorite products and start shopping easily'),
                        style: const TextStyle(fontSize: 13, color: Colors.grey, fontFamily: 'Cairo'),
                      ),
                    ],
                  ),
                );
              }

              if (state is CartUpdated) {
                return Column(
                  children: [
                    Expanded(
                      child: ListView.builder(
                        padding: const EdgeInsets.all(16),
                        itemCount: state.cartItems.length,
                        itemBuilder: (context, index) {
                          final item = state.cartItems[index];
                          final quantity = cubit.getQuantity(item);

                          final String imageUrl = item.imageUrl.isNotEmpty
                              ? item.imageUrl
                              : (item.images.isNotEmpty ? item.images.first : '');

                          return Container(
                            margin: const EdgeInsets.only(bottom: 14),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(20),
                              boxShadow: [
                                BoxShadow(
                                  color: brandOrange.withValues(alpha: 0.1),
                                  blurRadius: 10,
                                  offset: const Offset(0, 4),
                                ),
                              ],
                              border: Border.all(color: brandOrange.withValues(alpha: 0.8), width: 1.8),
                            ),
                            child: Padding(
                              padding: const EdgeInsets.all(12.0),
                              child: Row(
                                children: [
                                  Container(
                                    decoration: BoxDecoration(
                                      borderRadius: BorderRadius.circular(16),
                                      border: Border.all(color: brandOrange.withValues(alpha: 0.4)),
                                    ),
                                    child: ClipRRect(
                                      borderRadius: BorderRadius.circular(15),
                                      child: imageUrl.isNotEmpty
                                          ? Image.network(imageUrl, width: 80, height: 80, fit: BoxFit.cover,
                                          errorBuilder: (context, error, stackTrace) {
                                            return Container(width: 80, height: 80, color: Colors.grey.shade100, child: const Icon(Icons.broken_image_rounded, color: Colors.grey));
                                          })
                                          : Container(width: 80, height: 80, color: Colors.grey.shade100, child: Icon(Icons.image_rounded, color: Colors.grey.shade400, size: 30)),
                                    ),
                                  ),
                                  const SizedBox(width: 14),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      mainAxisAlignment: MainAxisAlignment.center,
                                      children: [
                                        Text(
                                          item.localizedName(isArabic),
                                          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5, fontFamily: 'Cairo', color: primaryNavy, height: 1.25),
                                          maxLines: 3,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                        const SizedBox(height: 6),
                                        Text(
                                          '${context.fmtNum(item.price)} ${context.currency}',
                                          style: TextStyle(color: brandOrange, fontWeight: FontWeight.bold, fontFamily: 'Cairo', fontSize: 15),
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Column(
                                    crossAxisAlignment: CrossAxisAlignment.end,
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      Row(
                                        children: [
                                          InkWell(
                                            onTap: () {
                                              HapticFeedback.selectionClick();
                                              cubit.decreaseQuantity(item);
                                            },
                                            borderRadius: BorderRadius.circular(8),
                                            child: Container(
                                              padding: const EdgeInsets.all(6),
                                              decoration: BoxDecoration(color: Colors.grey.shade100, borderRadius: BorderRadius.circular(8)),
                                              child: const Icon(Icons.remove, size: 16, color: Colors.black87),
                                            ),
                                          ),
                                          Padding(
                                            padding: const EdgeInsets.symmetric(horizontal: 10),
                                            child: Text(
                                              context.fmtNum(quantity),
                                              style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, fontFamily: 'Cairo', color: primaryNavy),
                                            ),
                                          ),
                                          InkWell(
                                            onTap: () {
                                              HapticFeedback.selectionClick();
                                              cubit.increaseQuantity(item);
                                            },
                                            borderRadius: BorderRadius.circular(8),
                                            child: Container(
                                              padding: const EdgeInsets.all(6),
                                              decoration: BoxDecoration(color: brandOrange, borderRadius: BorderRadius.circular(8)),
                                              child: const Icon(Icons.add, size: 16, color: Colors.white),
                                            ),
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 6),
                                      TextButton.icon(
                                        onPressed: () {
                                          HapticFeedback.heavyImpact();
                                          cubit.removeFromCart(item);
                                        },
                                        icon: const Icon(Icons.delete_outline_rounded, color: Colors.redAccent, size: 16),
                                        label: Text(
                                          context.tr('حذف', 'Remove'),
                                          style: const TextStyle(color: Colors.redAccent, fontSize: 12, fontFamily: 'Cairo', fontWeight: FontWeight.bold),
                                        ),
                                        style: TextButton.styleFrom(padding: EdgeInsets.zero, minimumSize: const Size(50, 28)),
                                      )
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
                    ),

                    Container(
                      padding: const EdgeInsets.all(20),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: const BorderRadius.only(topLeft: Radius.circular(30), topRight: Radius.circular(30)),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.06),
                            blurRadius: 15,
                            offset: const Offset(0, -5),
                          ),
                        ],
                      ),
                      child: Column(
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                            decoration: BoxDecoration(
                              color: brandOrange.withValues(alpha: 0.1),
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(color: brandOrange.withValues(alpha: 0.4)),
                            ),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                  context.tr('إجمالي الطلب:', 'Order Total:'),
                                  style: const TextStyle(color: Color(0xFF0D1B2A), fontSize: 15, fontFamily: 'Cairo', fontWeight: FontWeight.bold),
                                ),
                                Text(
                                  '${context.fmtNum(state.totalPrice)} ${context.currency}',
                                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: brandOrange, fontFamily: 'Cairo'),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 16),
                          SizedBox(
                            width: double.infinity,
                            child: ElevatedButton(
                              style: ElevatedButton.styleFrom(
                                backgroundColor: brandOrange,
                                padding: const EdgeInsets.symmetric(vertical: 16),
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                                elevation: 0,
                              ),
                              onPressed: () {
                                HapticFeedback.heavyImpact();
                                context.push('/checkout', extra: state.totalPrice);
                              },
                              child: Text(
                                context.tr('إتمام الطلب', 'Checkout'),
                                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Colors.white, fontFamily: 'Cairo'),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                );
              }
              return const SizedBox.shrink();
            },
          ),
        ),
      ),
    );
  }
}