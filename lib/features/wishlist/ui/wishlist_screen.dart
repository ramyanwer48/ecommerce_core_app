import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import '../../../core/routing/routes.dart';
import '../../../core/theming/colors.dart';
import '../../../core/localization/locale_cubit.dart';
import '../../home/logic/favorites/favorites_cubit.dart';
import '../../home/logic/favorites/favorites_state.dart';
import '../../home/data/models/product_model.dart';

class WishlistScreen extends StatelessWidget {
  const WishlistScreen({super.key});

  // 🌟 دالة ذكية لتنسيق السعر: إذا كان رقم صحيح يعرض بدون عشري، وإذا كان به كسر يعرضه بدقة
  String _formatPrice(num price) {
    if (price % 1 == 0) {
      return price.toInt().toString();
    }
    return price.toString();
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
            context.tr('المفضلة', 'Wishlist'),
            style: const TextStyle(fontWeight: FontWeight.bold, fontFamily: 'Cairo', color: Colors.white, fontSize: 18),
          ),
          centerTitle: true,
          backgroundColor: primaryNavy,
          foregroundColor: Colors.white,
          elevation: 0,
          automaticallyImplyLeading: false,
          leading: isArabic
              ? null
              : IconButton(
            icon: const Icon(Icons.arrow_back_ios_rounded, size: 20),
            onPressed: () => context.pop(),
          ),
          actions: isArabic
              ? [
            IconButton(
              icon: const Icon(Icons.arrow_forward_ios_rounded, size: 20),
              onPressed: () => context.pop(),
            ),
            const SizedBox(width: 8),
          ]
              : null,
        ),
        body: BlocBuilder<FavoritesCubit, FavoritesState>(
          builder: (context, state) {
            if (state is FavoritesLoading) {
              return Center(child: CircularProgressIndicator(color: brandOrange));
            }

            if (state is FavoritesError) {
              return Center(
                child: Text(state.error, style: const TextStyle(color: Colors.red, fontSize: 16, fontFamily: 'Cairo')),
              );
            }

            if (state is FavoritesLoaded) {
              if (state.favoriteProducts.isEmpty) {
                return _buildEmptyWishlist(context, brandOrange);
              }

              return RefreshIndicator(
                color: brandOrange,
                onRefresh: () async {
                  await context.read<FavoritesCubit>().fetchFavorites();
                },
                child: ListView.builder(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.all(16),
                  itemCount: state.favoriteProducts.length,
                  itemBuilder: (context, index) {
                    final item = state.favoriteProducts[index];
                    final bool isActive = item.isActive;

                    return Container(
                      margin: const EdgeInsets.only(bottom: 14),
                      decoration: BoxDecoration(
                        color: isActive ? Colors.white : Colors.grey.shade100,
                        borderRadius: BorderRadius.circular(20),
                        boxShadow: [
                          BoxShadow(
                            color: brandOrange.withValues(alpha: 0.08),
                            blurRadius: 12,
                            offset: const Offset(0, 4),
                          ),
                        ],
                        border: Border.all(color: brandOrange.withValues(alpha: 0.6), width: 1.6),
                      ),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(20),
                        onTap: isActive ? () {
                          HapticFeedback.lightImpact();
                          final tempProduct = ProductModel(
                            id: item.productId,
                            name: item.name,
                            description: context.trRead('جاري تحميل التفاصيل...', 'Loading details...'),
                            price: item.price,
                            imageUrl: item.imageUrl,
                            images: [],
                            variations: [],
                            category: '',
                            inStock: true,
                            isActive: isActive,
                            batches: [
                              ProductBatch(
                                batchId: 'temp_${item.productId}',
                                quantity: 1,
                                costPrice: item.price,
                                dateAdded: DateTime.now(),
                              ),
                            ],
                          );
                          context.push(Routes.productDetails, extra: tempProduct);
                        } : null,
                        child: Padding(
                          padding: const EdgeInsets.all(12.0),
                          child: Row(
                            children: [
                              Opacity(
                                opacity: isActive ? 1.0 : 0.4,
                                child: Container(
                                  decoration: BoxDecoration(
                                    borderRadius: BorderRadius.circular(16),
                                    border: Border.all(color: brandOrange.withValues(alpha: 0.3)),
                                  ),
                                  child: ClipRRect(
                                    borderRadius: BorderRadius.circular(15),
                                    child: Image.network(
                                      item.imageUrl,
                                      width: 80,
                                      height: 80,
                                      fit: BoxFit.cover,
                                      errorBuilder: (context, error, stackTrace) => Container(
                                        width: 80,
                                        height: 80,
                                        color: Colors.grey[200],
                                        child: const Icon(Icons.broken_image_rounded, color: Colors.grey),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 14),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Text(
                                      item.name,
                                      style: TextStyle(
                                        fontSize: 14.5,
                                        fontWeight: FontWeight.bold,
                                        fontFamily: 'Cairo',
                                        decoration: isActive ? TextDecoration.none : TextDecoration.lineThrough,
                                        color: isActive ? primaryNavy : Colors.grey.shade600,
                                        height: 1.3,
                                      ),
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                    const SizedBox(height: 6),
                                    Text(
                                      '${context.fmtNum(_formatPrice(item.price))} ${context.currency}',
                                      style: TextStyle(
                                        fontSize: 16,
                                        fontFamily: 'Cairo',
                                        color: isActive ? brandOrange : Colors.grey.shade500,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                    if (!isActive)
                                      Padding(
                                        padding: const EdgeInsets.only(top: 2.0),
                                        child: Text(
                                          context.tr('غير متوفر حالياً', 'Currently unavailable'),
                                          style: TextStyle(color: Colors.red.shade400, fontSize: 11, fontWeight: FontWeight.bold, fontFamily: 'Cairo'),
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 8),
                              IconButton(
                                onPressed: () {
                                  HapticFeedback.heavyImpact();
                                  final tempProduct = ProductModel(
                                    id: item.productId,
                                    name: item.name,
                                    description: '',
                                    price: item.price,
                                    imageUrl: item.imageUrl,
                                    images: [],
                                    variations: [],
                                    category: '',
                                    inStock: true,
                                    batches: [
                                      ProductBatch(
                                        batchId: 'temp_${item.productId}',
                                        quantity: 1,
                                        costPrice: item.price,
                                        dateAdded: DateTime.now(),
                                      ),
                                    ],
                                  );
                                  context.read<FavoritesCubit>().toggleFavorite(tempProduct);
                                },
                                icon: const Icon(Icons.delete_outline_rounded, color: Colors.redAccent, size: 24),
                                tooltip: context.tr('إزالة من المفضلة', 'Remove from wishlist'),
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),
              );
            }

            return const SizedBox.shrink();
          },
        ),
      ),
    );
  }

  Widget _buildEmptyWishlist(BuildContext context, Color brandOrange) {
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
            child: Icon(Icons.favorite_border_rounded, size: 64, color: brandOrange),
          ),
          const SizedBox(height: 20),
          Text(
            context.tr('قائمة المفضلة فارغة 🤍', 'Your wishlist is empty 🤍'),
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: Color(0xFF0D1B2A), fontFamily: 'Cairo'),
          ),
          const SizedBox(height: 8),
          Text(
            context.tr(
              'تصفح المنتجات واضغط على القلب لإضافتها هنا',
              'Browse products and tap the heart icon to add them here',
            ),
            style: TextStyle(fontSize: 13, color: Colors.grey.shade600, fontFamily: 'Cairo'),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }
}