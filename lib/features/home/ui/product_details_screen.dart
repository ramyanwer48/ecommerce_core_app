import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../../../core/widgets/custom_bottom_sheet.dart';
import '../../../core/localization/locale_cubit.dart';
import '../data/models/product_model.dart';
import '../../../core/di/dependency_injection.dart';
import '../../cart/logic/cart_cubit.dart';
import '../logic/reviews/reviews_cubit.dart';
import '../logic/reviews/reviews_state.dart';
import '../logic/favorites/favorites_cubit.dart';
import '../logic/favorites/favorites_state.dart';
import '../../on_demand/data/models/on_demand_config_model.dart';
import '../../on_demand/data/repos/on_demand_core_repo.dart';

class ProductDetailsScreen extends StatefulWidget {
  final ProductModel product;

  const ProductDetailsScreen({super.key, required this.product});

  @override
  State<ProductDetailsScreen> createState() => _ProductDetailsScreenState();
}

class _ProductDetailsScreenState extends State<ProductDetailsScreen> {
  int _currentImageIndex = 0;
  String? _selectedVariation;
  bool _isOnDemandProduct = false;
  bool _isConsignmentProduct = false;
  late final Stream<OnDemandConfigModel> _publicConfigStream;

  final Color primaryNavy = const Color(0xFF0D1B2A);
  final Color brandOrange = const Color(0xFFFF9F0A);

  @override
  void initState() {
    super.initState();
    _publicConfigStream = OnDemandCoreRepo().watchPublicConfig();
    if (widget.product.variations.isNotEmpty) {
      _selectedVariation = widget.product.variations.first;
    }
    _detectProductSource();
  }

  Future<void> _detectProductSource() async {
    try {
      final doc = await FirebaseFirestore.instance
          .collection('on_demand_products')
          .doc(widget.product.id)
          .get();
      if (!mounted || !doc.exists || doc.data() == null) return;

      final data = doc.data()!;
      bool hasConsignment = false;
      final offers = data['supplierOffers'];
      if (offers is List) {
        for (final raw in offers) {
          if (raw is Map) {
            final isConsign = raw['isConsignment'] == true;
            final qty =
                int.tryParse((raw['consignmentQty'] ?? 0).toString()) ?? 0;
            final isAvail = raw['isAvailable'] != false;
            final isActive = raw['isSupplierActive'] != false;
            if (isConsign && qty > 0 && isAvail && isActive) {
              hasConsignment = true;
              break;
            }
          }
        }
      }

      if (!mounted) return;
      setState(() {
        _isOnDemandProduct = true;
        _isConsignmentProduct = hasConsignment;
      });
    } catch (_) {}
  }

  String _getProductDescription(bool isArabic) {
    final String desc = widget.product.localizedDescription(isArabic);
    if (desc.trim().isEmpty) {
      return isArabic
          ? 'لا يوجد وصف متاح لهذا المنتج حالياً. المنتج عالي الجودة ومطابق للمواصفات القياسية.'
          : 'No description available for this product yet. High quality and meets standard specifications.';
    }
    return desc;
  }

  Widget _buildStars(double rating, {double size = 16}) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: List.generate(5, (index) {
        if (index < rating.floor()) {
          return Icon(
            Icons.star_rounded,
            color: Colors.amber.shade600,
            size: size,
          );
        } else if (index < rating && rating % 1 != 0) {
          return Icon(
            Icons.star_half_rounded,
            color: Colors.amber.shade600,
            size: size,
          );
        } else {
          return Icon(
            Icons.star_outline_rounded,
            color: Colors.amber.shade400,
            size: size,
          );
        }
      }),
    );
  }

  Color _parseHexColor(String hex, Color fallback) {
    final clean = hex.trim().replaceFirst('#', '');
    if (clean.length == 6 || clean.length == 8) {
      final fullHex = clean.length == 6 ? 'FF$clean' : clean;
      final parsed = int.tryParse(fullHex, radix: 16);
      if (parsed != null) return Color(parsed);
    }
    return fallback;
  }

  Widget? _buildProductAvailabilityBadge(
      OnDemandConfigModel config,
      bool isArabic, {
        required bool isInStock,
      }) {
    if (!config.showOnDemandBadgeOnHomeCard) return null;

    String label;
    Color badgeColor;
    IconData icon;

    if (_isOnDemandProduct) {
      if (_isConsignmentProduct) {
        label =
        isArabic ? config.consignmentBadgeAr : config.consignmentBadgeEn;
        badgeColor =
            _parseHexColor(config.consignmentBadgeColorHex, primaryNavy);
        icon = Icons.inventory_2_rounded;
      } else {
        label = isArabic ? config.onDemandBadgeAr : config.onDemandBadgeEn;
        badgeColor = _parseHexColor(config.onDemandBadgeColorHex, brandOrange);
        icon = Icons.schedule_send_rounded;
      }
    } else if (isInStock) {
      label = isArabic ? config.ownedStockBadgeAr : config.ownedStockBadgeEn;
      badgeColor = _parseHexColor(
        config.ownedStockBadgeColorHex,
        Colors.green.shade700,
      );
      icon = Icons.verified_rounded;
    } else {
      return null;
    }

    if (label.trim().isEmpty) return null;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: badgeColor.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: badgeColor.withValues(alpha: 0.65)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: badgeColor),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              label,
              style: TextStyle(
                fontFamily: 'Cairo',
                fontSize: 11.5,
                fontWeight: FontWeight.bold,
                color: badgeColor == brandOrange
                    ? Colors.orange.shade900
                    : badgeColor,
              ),
            ),
          ),
        ],
      ),
    );
  }

  void _showHowItWorksModal(OnDemandConfigModel config, bool isArabic) {
    final String bodyText =
    isArabic ? config.howWeWorkPolicyAr : config.howWeWorkPolicyEn;
    final String nextSlot = config.getNextBatchSlotLabel(isArabic: isArabic);

    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (sheetCtx) {
        return Directionality(
          textDirection: isArabic ? TextDirection.rtl : TextDirection.ltr,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Container(
                    width: 44,
                    height: 4,
                    decoration: BoxDecoration(
                      color: Colors.grey.shade300,
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Icon(Icons.verified_user_rounded, color: brandOrange),
                    const SizedBox(width: 8),
                    Text(
                      isArabic ? 'كيف نعمل؟' : 'How We Work',
                      style: TextStyle(
                        fontFamily: 'Cairo',
                        fontSize: 17,
                        fontWeight: FontWeight.bold,
                        color: primaryNavy,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Text(
                  bodyText,
                  style: const TextStyle(
                    fontFamily: 'Cairo',
                    fontSize: 13,
                    color: Colors.black87,
                    height: 1.55,
                  ),
                ),
                if (config.enableSupplierBatching && nextSlot.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFFF8EE),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: brandOrange.withValues(alpha: 0.45),
                      ),
                    ),
                    child: Text(
                      isArabic
                          ? 'أقرب جولة تأكيد يومية: $nextSlot'
                          : 'Next daily confirmation round: $nextSlot',
                      style: TextStyle(
                        fontFamily: 'Cairo',
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                        color: Colors.orange.shade900,
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 16),
                ElevatedButton(
                  onPressed: () => Navigator.pop(sheetCtx),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: primaryNavy,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                    padding: const EdgeInsets.symmetric(vertical: 12),
                  ),
                  child: Text(
                    isArabic ? 'فهمت' : 'Got it',
                    style: const TextStyle(
                      fontFamily: 'Cairo',
                      fontWeight: FontWeight.bold,
                      color: Colors.white,
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  void _showCenterDialog(
      String title,
      String message, {
        bool isSuccess = false,
        VoidCallback? onDismiss,
      }) {
    final bool isArabic = context.isArabicRead;
    showDialog(
      context: context,
      barrierDismissible: !isSuccess,
      builder: (dialogContext) => Directionality(
        textDirection: isArabic ? TextDirection.rtl : TextDirection.ltr,
        child: Dialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
          child: Padding(
            padding: const EdgeInsets.all(24.0),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: isSuccess
                        ? brandOrange.withValues(alpha: 0.1)
                        : primaryNavy.withValues(alpha: 0.1),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    isSuccess
                        ? Icons.check_circle_rounded
                        : Icons.info_outline_rounded,
                    color: isSuccess ? brandOrange : primaryNavy,
                    size: 48,
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  title,
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontFamily: 'Cairo',
                    fontSize: 20,
                    color: primaryNavy,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  message,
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
                    onPressed: () {
                      Navigator.pop(dialogContext);
                      if (onDismiss != null) onDismiss();
                    },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: primaryNavy,
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                      padding: const EdgeInsets.symmetric(vertical: 12),
                    ),
                    child: Text(
                      isArabic ? 'حسناً' : 'OK',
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

  void _showAddReviewDialog(BuildContext context, ReviewsCubit cubit) {
    final bool isArabic = context.isArabicRead;
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      _showCenterDialog(
        isArabic ? 'تنبيه' : 'Notice',
        isArabic
            ? 'يجب تسجيل الدخول أولاً لإضافة تقييم ومراجعة 🔒'
            : 'Please sign in first to add a rating and review 🔒',
      );
      return;
    }

    double selectedRating = 5.0;

    final List<String> quickOptions = isArabic
        ? [
      'منتج ممتاز وخامات',
      'توصيل سريع',
      'أنصح به وبقوة',
      'يطابق الوصف',
      'جودة وسعر رائع',
      'أصلي ومضمون',
    ]
        : [
      'Excellent quality',
      'Fast delivery',
      'Highly recommended',
      'Matches description',
      'Great value',
      'Original & genuine',
    ];

    final List<IconData> optionIcons = [
      Icons.verified_rounded,
      Icons.local_shipping_rounded,
      Icons.thumb_up_rounded,
      Icons.check_circle_outline_rounded,
      Icons.star_rate_rounded,
      Icons.security_rounded,
    ];

    final Set<String> selectedComments = {quickOptions[0]};

    CustomBottomSheet.show(
      context: context,
      title: isArabic ? 'تقييم المنتج' : 'Rate Product',
      child: StatefulBuilder(
        builder: (context, setStateSheet) {
          return Directionality(
            textDirection: isArabic ? TextDirection.rtl : TextDirection.ltr,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: List.generate(5, (index) {
                      final double starValue = index + 1.0;
                      final bool isFull = selectedRating >= starValue;
                      final bool isHalf = selectedRating == starValue - 0.5;

                      return GestureDetector(
                        onTap: () {
                          HapticFeedback.lightImpact();
                          setStateSheet(() {
                            if (selectedRating == starValue) {
                              selectedRating = starValue - 0.5;
                            } else {
                              selectedRating = starValue;
                            }
                          });
                        },
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 4.0),
                          child: Icon(
                            isFull
                                ? Icons.star_rounded
                                : (isHalf
                                ? Icons.star_half_rounded
                                : Icons.star_outline_rounded),
                            color: Colors.amber.shade600,
                            size: 38,
                          ),
                        ),
                      );
                    }),
                  ),
                ),
                const SizedBox(height: 8),
                Center(
                  child: Text(
                    isArabic
                        ? 'التقييم الحالي: ${AppLanguageHelper.formatNumbers(selectedRating.toStringAsFixed(1), true)} من ${AppLanguageHelper.formatNumbers('5', true)}'
                        : 'Current rating: ${selectedRating.toStringAsFixed(1)} of 5',
                    style: TextStyle(
                      fontFamily: 'Cairo',
                      fontSize: 13,
                      fontWeight: FontWeight.bold,
                      color: primaryNavy,
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  isArabic
                      ? 'اختر تعليقات سريعة (يمكن اختيار أكثر من خيار):'
                      : 'Select quick comments (you can choose multiple):',
                  style: const TextStyle(
                    fontFamily: 'Cairo',
                    fontWeight: FontWeight.bold,
                    fontSize: 13,
                    color: Color(0xFF0D1B2A),
                  ),
                ),
                const SizedBox(height: 10),
                GridView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  itemCount: quickOptions.length,
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 2,
                    crossAxisSpacing: 8,
                    mainAxisSpacing: 8,
                    childAspectRatio: 3.2,
                  ),
                  itemBuilder: (context, index) {
                    final String text = quickOptions[index];
                    final IconData iconData = optionIcons[index];
                    final bool isSelected = selectedComments.contains(text);

                    return GestureDetector(
                      onTap: () {
                        HapticFeedback.selectionClick();
                        setStateSheet(() {
                          if (isSelected) {
                            selectedComments.remove(text);
                          } else {
                            selectedComments.add(text);
                          }
                        });
                      },
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 200),
                        alignment: Alignment.center,
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        decoration: BoxDecoration(
                          color: isSelected
                              ? brandOrange.withValues(alpha: 0.12)
                              : Colors.grey.shade50,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: isSelected
                                ? brandOrange
                                : Colors.grey.shade300,
                            width: isSelected ? 1.5 : 1,
                          ),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(
                              iconData,
                              size: 16,
                              color: isSelected
                                  ? brandOrange
                                  : Colors.grey.shade600,
                            ),
                            const SizedBox(width: 6),
                            Flexible(
                              child: Text(
                                text,
                                textAlign: TextAlign.center,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontFamily: 'Cairo',
                                  fontSize: 12,
                                  color: isSelected
                                      ? primaryNavy
                                      : Colors.black87,
                                  fontWeight: isSelected
                                      ? FontWeight.bold
                                      : FontWeight.normal,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
                const SizedBox(height: 24),
                SizedBox(
                  width: double.infinity,
                  height: 50,
                  child: ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: brandOrange,
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    onPressed: () {
                      HapticFeedback.heavyImpact();
                      final String userName = user.displayName ??
                          user.email?.split('@').first ??
                          (isArabic ? 'عميل مميز' : 'Valued Customer');
                      final String finalComment = selectedComments.isNotEmpty
                          ? selectedComments.join(' - ')
                          : (isArabic ? 'تقييم ممتاز' : 'Great product');

                      cubit.addReview(
                        productId: widget.product.id,
                        userName: userName,
                        rating: selectedRating,
                        comment: finalComment,
                      );
                      Navigator.pop(context);
                    },
                    child: Text(
                      isArabic ? 'إرسال التقييم' : 'Submit Review',
                      style: const TextStyle(
                        fontSize: 15,
                        color: Colors.white,
                        fontWeight: FontWeight.bold,
                        fontFamily: 'Cairo',
                      ),
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _buildFavoriteButton() {
    return BlocConsumer<FavoritesCubit, FavoritesState>(
      listener: (context, state) {
        if (state is FavoritesError) {
          _showCenterError(state.error);
        }
      },
      builder: (context, state) {
        bool isFavorite = false;
        if (state is FavoritesLoaded) {
          isFavorite = state.favoriteIds.contains(widget.product.id);
        }
        return IconButton(
          icon: Icon(
            isFavorite ? Icons.favorite_rounded : Icons.favorite_border_rounded,
            color: isFavorite ? Colors.red : Colors.white,
            size: 26,
          ),
          onPressed: () {
            HapticFeedback.lightImpact();
            context.read<FavoritesCubit>().toggleFavorite(widget.product);
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final bool isArabic = context.isArabic;

    final List<String> displayImages = [];
    if (widget.product.imageUrl.isNotEmpty) {
      displayImages.add(widget.product.imageUrl);
    }
    if (widget.product.images.isNotEmpty) {
      for (final img in widget.product.images) {
        if (!displayImages.contains(img)) {
          displayImages.add(img);
        }
      }
    }

    return BlocProvider(
      create: (context) =>
      getIt<ReviewsCubit>()..fetchReviews(widget.product.id),
      child: Builder(
        builder: (context) {
          final reviewsCubit = context.read<ReviewsCubit>();

          return Directionality(
            textDirection: context.appDirection,
            child: StreamBuilder<OnDemandConfigModel>(
              stream: _publicConfigStream,
              initialData: OnDemandConfigModel.defaults(),
              builder: (context, configSnap) {
                final storeConfig =
                    configSnap.data ?? OnDemandConfigModel.defaults();
                final bool isInStock = widget.product.stockQuantity > 0;
                final Widget? statusBadge = _buildProductAvailabilityBadge(
                  storeConfig,
                  isArabic,
                  isInStock: isInStock,
                );
                final String trustLine = isArabic
                    ? storeConfig.productTrustNoteAr
                    : storeConfig.productTrustNoteEn;
                final String nextBatchSlot = storeConfig.getNextBatchSlotLabel(
                  isArabic: isArabic,
                );

                return Scaffold(
                  backgroundColor: Colors.white,
                  appBar: AppBar(
                    title: Text(
                      context.tr('تفاصيل المنتج', 'Product Details'),
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        fontFamily: 'Cairo',
                        color: Colors.white,
                      ),
                    ),
                    centerTitle: true,
                    backgroundColor: primaryNavy,
                    elevation: 0,
                    leading: isArabic
                        ? _buildFavoriteButton()
                        : IconButton(
                      icon: const Icon(
                        Icons.arrow_back_ios_rounded,
                        color: Colors.white,
                        size: 20,
                      ),
                      onPressed: () => Navigator.pop(context),
                    ),
                    actions: isArabic
                        ? [
                      IconButton(
                        icon: const Icon(
                          Icons.arrow_forward_ios_rounded,
                          color: Colors.white,
                          size: 20,
                        ),
                        onPressed: () => Navigator.pop(context),
                      ),
                      const SizedBox(width: 8),
                    ]
                        : [
                      _buildFavoriteButton(),
                      const SizedBox(width: 4),
                    ],
                  ),
                  body: LayoutBuilder(
                    builder: (context, constraints) {
                      return SingleChildScrollView(
                        child: ConstrainedBox(
                          constraints:
                          BoxConstraints(minHeight: constraints.maxHeight),
                          child: IntrinsicHeight(
                            child: Column(
                              children: [
                                Container(
                                  width: double.infinity,
                                  height: 220,
                                  color: const Color(0xFFF5F7FA),
                                  child: displayImages.isEmpty
                                      ? const Center(
                                    child: Icon(
                                      Icons.image_not_supported_outlined,
                                      size: 60,
                                      color: Colors.grey,
                                    ),
                                  )
                                      : Stack(
                                    alignment: Alignment.bottomCenter,
                                    children: [
                                      PageView.builder(
                                        itemCount: displayImages.length,
                                        onPageChanged: (index) {
                                          setState(() {
                                            _currentImageIndex = index;
                                          });
                                        },
                                        itemBuilder: (context, index) {
                                          return Image.network(
                                            displayImages[index],
                                            fit: BoxFit.contain,
                                          );
                                        },
                                      ),
                                      PositionedDirectional(
                                        top: 12,
                                        end: 12,
                                        child: Container(
                                          padding:
                                          const EdgeInsets.symmetric(
                                            horizontal: 8,
                                            vertical: 2,
                                          ),
                                          decoration: BoxDecoration(
                                            color: Colors.red.shade600,
                                            borderRadius:
                                            BorderRadius.circular(6),
                                          ),
                                          child: Text(
                                            context.tr('جديد', 'New'),
                                            style: const TextStyle(
                                              color: Colors.white,
                                              fontWeight: FontWeight.bold,
                                              fontFamily: 'Cairo',
                                              fontSize: 10,
                                            ),
                                          ),
                                        ),
                                      ),
                                      if (displayImages.length > 1)
                                        Positioned(
                                          bottom: 10,
                                          child: Row(
                                            mainAxisAlignment:
                                            MainAxisAlignment.center,
                                            children: List.generate(
                                              displayImages.length,
                                                  (index) =>
                                                  AnimatedContainer(
                                                    duration: const Duration(
                                                      milliseconds: 300,
                                                    ),
                                                    margin: const EdgeInsets
                                                        .symmetric(
                                                      horizontal: 3,
                                                    ),
                                                    width:
                                                    _currentImageIndex ==
                                                        index
                                                        ? 16
                                                        : 6,
                                                    height: 6,
                                                    decoration: BoxDecoration(
                                                      color:
                                                      _currentImageIndex ==
                                                          index
                                                          ? brandOrange
                                                          : Colors
                                                          .grey
                                                          .shade400,
                                                      borderRadius:
                                                      BorderRadius
                                                          .circular(3),
                                                    ),
                                                  ),
                                            ),
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                                Expanded(
                                  child: Container(
                                    padding: const EdgeInsets.all(16.0),
                                    decoration: const BoxDecoration(
                                      color: Colors.white,
                                      borderRadius: BorderRadius.only(
                                        topLeft: Radius.circular(20),
                                        topRight: Radius.circular(20),
                                      ),
                                    ),
                                    child: Column(
                                      crossAxisAlignment:
                                      CrossAxisAlignment.start,
                                      children: [
                                        Row(
                                          crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                          mainAxisAlignment:
                                          MainAxisAlignment.spaceBetween,
                                          children: [
                                            Expanded(
                                              child: Text(
                                                widget.product
                                                    .localizedName(isArabic),
                                                style: TextStyle(
                                                  fontSize: 18,
                                                  fontWeight: FontWeight.bold,
                                                  fontFamily: 'Cairo',
                                                  color: primaryNavy,
                                                ),
                                              ),
                                            ),
                                            const SizedBox(width: 12),
                                            Text(
                                              '${context.fmtNum(widget.product.price)} ${context.currency}',
                                              style: TextStyle(
                                                fontSize: 18,
                                                fontWeight: FontWeight.bold,
                                                color: brandOrange,
                                                fontFamily: 'Cairo',
                                              ),
                                            ),
                                          ],
                                        ),
                                        if (statusBadge != null) ...[
                                          const SizedBox(height: 8),
                                          statusBadge,
                                        ],
                                        const SizedBox(height: 6),
                                        BlocBuilder<ReviewsCubit, ReviewsState>(
                                          builder: (context, state) {
                                            double avg = 0.0;
                                            int count = 0;
                                            if (state is ReviewsLoaded) {
                                              avg = state.averageRating;
                                              count = state.reviews.length;
                                            }
                                            return Row(
                                              children: [
                                                _buildStars(avg, size: 14),
                                                const SizedBox(width: 6),
                                                Text(
                                                  count > 0
                                                      ? (isArabic
                                                      ? '${context.fmtNum(avg.toStringAsFixed(1))} (${context.fmtNum(count)} مراجعة)'
                                                      : '${avg.toStringAsFixed(1)} ($count reviews)')
                                                      : context.tr(
                                                    'بدون مراجعات بعد',
                                                    'No reviews yet',
                                                  ),
                                                  style: TextStyle(
                                                    color: Colors.grey.shade600,
                                                    fontWeight: FontWeight.bold,
                                                    fontFamily: 'Cairo',
                                                    fontSize: 11,
                                                  ),
                                                ),
                                              ],
                                            );
                                          },
                                        ),
                                        const SizedBox(height: 8),
                                        Row(
                                          children: [
                                            Icon(
                                              isInStock
                                                  ? (_isOnDemandProduct &&
                                                  !_isConsignmentProduct
                                                  ? Icons
                                                  .schedule_send_rounded
                                                  : Icons
                                                  .check_circle_rounded)
                                                  : Icons.cancel_rounded,
                                              color: isInStock
                                                  ? (_isOnDemandProduct &&
                                                  !_isConsignmentProduct
                                                  ? brandOrange
                                                  : Colors.green)
                                                  : Colors.red,
                                              size: 16,
                                            ),
                                            const SizedBox(width: 6),
                                            Expanded(
                                              child: Text(
                                                !isInStock
                                                    ? context.tr(
                                                  'نفذت الكمية',
                                                  'Out of Stock',
                                                )
                                                    : (_isOnDemandProduct &&
                                                    !_isConsignmentProduct
                                                    ? (isArabic
                                                    ? 'متاح عند الطلب — تأكيد التوفر قبل الشحن'
                                                    : 'Available on-demand — confirmed before shipping')
                                                    : context.tr(
                                                  'متوفر في المخزن',
                                                  'In Stock',
                                                )),
                                                style: TextStyle(
                                                  color: isInStock
                                                      ? (_isOnDemandProduct &&
                                                      !_isConsignmentProduct
                                                      ? Colors
                                                      .orange.shade900
                                                      : Colors.green)
                                                      : Colors.red,
                                                  fontWeight: FontWeight.bold,
                                                  fontFamily: 'Cairo',
                                                  fontSize: 12,
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                        if (trustLine.trim().isNotEmpty) ...[
                                          const SizedBox(height: 10),
                                          Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 10,
                                              vertical: 8,
                                            ),
                                            decoration: BoxDecoration(
                                              color: const Color(0xFFF8F9FA),
                                              borderRadius:
                                              BorderRadius.circular(10),
                                              border: Border.all(
                                                color: Colors.grey.shade200,
                                              ),
                                            ),
                                            child: Column(
                                              crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                              children: [
                                                Row(
                                                  children: [
                                                    Icon(
                                                      Icons.shield_outlined,
                                                      size: 16,
                                                      color: primaryNavy,
                                                    ),
                                                    const SizedBox(width: 8),
                                                    Expanded(
                                                      child: Text(
                                                        trustLine,
                                                        style: const TextStyle(
                                                          fontFamily: 'Cairo',
                                                          fontSize: 11.5,
                                                          color: Colors.black87,
                                                        ),
                                                      ),
                                                    ),
                                                    TextButton(
                                                      onPressed: () =>
                                                          _showHowItWorksModal(
                                                            storeConfig,
                                                            isArabic,
                                                          ),
                                                      style:
                                                      TextButton.styleFrom(
                                                        padding:
                                                        const EdgeInsets
                                                            .symmetric(
                                                          horizontal: 6,
                                                        ),
                                                        minimumSize: Size.zero,
                                                        tapTargetSize:
                                                        MaterialTapTargetSize
                                                            .shrinkWrap,
                                                      ),
                                                      child: Text(
                                                        isArabic
                                                            ? 'كيف نعمل؟'
                                                            : 'How we work',
                                                        style: TextStyle(
                                                          fontFamily: 'Cairo',
                                                          fontSize: 11,
                                                          fontWeight:
                                                          FontWeight.bold,
                                                          color: brandOrange,
                                                        ),
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                                if (_isOnDemandProduct &&
                                                    !_isConsignmentProduct &&
                                                    storeConfig
                                                        .enableSupplierBatching &&
                                                    nextBatchSlot
                                                        .isNotEmpty) ...[
                                                  const SizedBox(height: 4),
                                                  Text(
                                                    isArabic
                                                        ? 'أقرب جولة تأكيد يومية: $nextBatchSlot'
                                                        : 'Next daily confirmation round: $nextBatchSlot',
                                                    style: TextStyle(
                                                      fontFamily: 'Cairo',
                                                      fontSize: 11,
                                                      fontWeight:
                                                      FontWeight.bold,
                                                      color: Colors
                                                          .orange.shade900,
                                                    ),
                                                  ),
                                                ],
                                              ],
                                            ),
                                          ),
                                        ],
                                        const Divider(height: 16),
                                        if (widget
                                            .product.variations.isNotEmpty) ...[
                                          Text(
                                            context.tr(
                                              'الخيارات المتاحة:',
                                              'Available Options:',
                                            ),
                                            style: TextStyle(
                                              fontSize: 14,
                                              fontWeight: FontWeight.bold,
                                              fontFamily: 'Cairo',
                                              color: primaryNavy,
                                            ),
                                          ),
                                          const SizedBox(height: 6),
                                          Wrap(
                                            spacing: 6,
                                            runSpacing: 6,
                                            children: widget.product.variations
                                                .map((variation) {
                                              final isSelected =
                                                  _selectedVariation ==
                                                      variation;
                                              return GestureDetector(
                                                onTap: () {
                                                  setState(() {
                                                    _selectedVariation =
                                                        variation;
                                                  });
                                                },
                                                child: AnimatedContainer(
                                                  duration: const Duration(
                                                    milliseconds: 200,
                                                  ),
                                                  padding: const EdgeInsets
                                                      .symmetric(
                                                    horizontal: 12,
                                                    vertical: 6,
                                                  ),
                                                  decoration: BoxDecoration(
                                                    color: isSelected
                                                        ? brandOrange
                                                        : Colors.white,
                                                    borderRadius:
                                                    BorderRadius.circular(
                                                      8,
                                                    ),
                                                    border: Border.all(
                                                      color: isSelected
                                                          ? brandOrange
                                                          : Colors
                                                          .grey.shade300,
                                                    ),
                                                  ),
                                                  child: Text(
                                                    variation,
                                                    style: TextStyle(
                                                      color: isSelected
                                                          ? Colors.white
                                                          : Colors.black87,
                                                      fontWeight: isSelected
                                                          ? FontWeight.bold
                                                          : FontWeight.normal,
                                                      fontFamily: 'Cairo',
                                                      fontSize: 12,
                                                    ),
                                                  ),
                                                ),
                                              );
                                            }).toList(),
                                          ),
                                          const Divider(height: 16),
                                        ],
                                        Text(
                                          context.tr('الوصف:', 'Description:'),
                                          style: TextStyle(
                                            fontSize: 14,
                                            fontWeight: FontWeight.bold,
                                            fontFamily: 'Cairo',
                                            color: primaryNavy,
                                          ),
                                        ),
                                        const SizedBox(height: 4),
                                        Text(
                                          _getProductDescription(isArabic),
                                          style: const TextStyle(
                                            fontSize: 13,
                                            color: Colors.black87,
                                            height: 1.4,
                                            fontFamily: 'Cairo',
                                          ),
                                        ),
                                        const Divider(height: 20),
                                        Row(
                                          mainAxisAlignment:
                                          MainAxisAlignment.spaceBetween,
                                          children: [
                                            Text(
                                              context.tr(
                                                'آراء العملاء (المراجعات)',
                                                'Customer Reviews',
                                              ),
                                              style: TextStyle(
                                                fontSize: 14,
                                                fontWeight: FontWeight.bold,
                                                fontFamily: 'Cairo',
                                                color: primaryNavy,
                                              ),
                                            ),
                                            TextButton.icon(
                                              onPressed: () =>
                                                  _showAddReviewDialog(
                                                    context,
                                                    reviewsCubit,
                                                  ),
                                              icon: Icon(
                                                Icons.star_rate_rounded,
                                                size: 16,
                                                color: brandOrange,
                                              ),
                                              label: Text(
                                                context.tr(
                                                  'أضف تقييمك',
                                                  'Add Review',
                                                ),
                                                style: TextStyle(
                                                  fontWeight: FontWeight.bold,
                                                  color: brandOrange,
                                                  fontFamily: 'Cairo',
                                                  fontSize: 12,
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                  bottomNavigationBar: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 12,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.05),
                          blurRadius: 10,
                          offset: const Offset(0, -5),
                        ),
                      ],
                    ),
                    child: SizedBox(
                      height: 50,
                      child: ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor:
                          isInStock ? brandOrange : Colors.grey.shade400,
                          elevation: 0,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        onPressed: () {
                          final bool ar = context.isArabicRead;
                          if (!isInStock) {
                            HapticFeedback.heavyImpact();
                            _showCenterDialog(
                              ar ? 'نفذت الكمية' : 'Out of Stock',
                              ar
                                  ? 'عذراً، هذا المنتج غير متوفر في المخزون حالياً ولا يمكن إضافته إلى السلة.'
                                  : 'Sorry, this product is currently out of stock and cannot be added to the cart.',
                              isSuccess: false,
                            );
                            return;
                          }

                          final String finalName = _selectedVariation != null
                              ? '${widget.product.name} ($_selectedVariation)'
                              : widget.product.name;
                          final String finalNameAr =
                          widget.product.nameAr.trim().isNotEmpty
                              ? (_selectedVariation != null
                              ? '${widget.product.nameAr} ($_selectedVariation)'
                              : widget.product.nameAr)
                              : '';
                          final String finalNameEn =
                          widget.product.nameEn.trim().isNotEmpty
                              ? (_selectedVariation != null
                              ? '${widget.product.nameEn} ($_selectedVariation)'
                              : widget.product.nameEn)
                              : '';

                          final productToAdd = ProductModel(
                            id: widget.product.id,
                            name: finalName,
                            nameAr: finalNameAr,
                            nameEn: finalNameEn,
                            description: widget.product.description,
                            descriptionAr: widget.product.descriptionAr,
                            descriptionEn: widget.product.descriptionEn,
                            price: widget.product.price,
                            imageUrl: widget.product.imageUrl,
                            images: widget.product.images,
                            variations: widget.product.variations,
                            category: widget.product.category,
                            inStock: widget.product.inStock,
                            isActive: widget.product.isActive,
                            batches: widget.product.batches,
                          );

                          final cartCubit = getIt<CartCubit>();
                          final currentQtyInCart =
                          cartCubit.getQuantity(productToAdd);

                          if (currentQtyInCart >=
                              widget.product.stockQuantity) {
                            HapticFeedback.heavyImpact();
                            _showCenterDialog(
                              ar ? 'تنبيه للمخزون' : 'Stock Alert',
                              ar
                                  ? 'عذراً، أقصى كمية متوفرة هي ${AppLanguageHelper.formatNumbers(widget.product.stockQuantity.toString(), true)} فقط وقد وصلت إليها بالفعل.'
                                  : 'Sorry, the maximum available quantity is ${widget.product.stockQuantity} and you have already reached it.',
                              isSuccess: false,
                            );
                            return;
                          }

                          cartCubit.addToCart(productToAdd);

                          _showCenterDialog(
                            ar ? 'تمت الإضافة بنجاح' : 'Added Successfully',
                            ar
                                ? 'تم إضافة المنتج إلى السلة بنجاح 🛒'
                                : 'Product added to cart successfully 🛒',
                            isSuccess: true,
                          );
                        },
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(
                              isInStock
                                  ? Icons.shopping_cart_checkout_rounded
                                  : Icons.block_rounded,
                              color: Colors.white,
                              size: 20,
                            ),
                            const SizedBox(width: 8),
                            Text(
                              isInStock
                                  ? context.tr('أضف للسلة', 'Add to Cart')
                                  : context.tr('نفذت الكمية', 'Out of Stock'),
                              style: const TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.bold,
                                color: Colors.white,
                                fontFamily: 'Cairo',
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          );
        },
      ),
    );
  }

  void _showCenterError(String error) {
    _showCenterDialog(context.trRead('تنبيه', 'Notice'), error);
  }
}