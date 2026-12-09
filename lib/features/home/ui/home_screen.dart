import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:shimmer/shimmer.dart';
import 'package:firebase_auth/firebase_auth.dart';

import '../../../core/routing/routes.dart';
import '../../../core/localization/locale_cubit.dart';
import '../logic/home_cubit.dart';
import '../logic/home_state.dart';
import '../logic/favorites/favorites_cubit.dart';
import '../logic/favorites/favorites_state.dart';
import '../../cart/logic/cart_cubit.dart';
import '../../cart/logic/cart_state.dart';
import '../../ai_assistant/ui/naaseh_sheet.dart';
import '../data/models/product_model.dart';
import '../data/models/category_model.dart';
import 'widgets/live_activity_ticker.dart';
import '../../on_demand/data/models/on_demand_config_model.dart';
import '../../on_demand/data/repos/on_demand_core_repo.dart';

const Color _softCardSurface = Color(0xFFE8EEF5);

String toArabicNumbers(String input) {
  const english = ['0', '1', '2', '3', '4', '5', '6', '7', '8', '9'];
  const arabic = ['٠', '١', '٢', '٣', '٤', '٥', '٦', '٧', '٨', '٩'];
  for (int i = 0; i < english.length; i++) {
    input = input.replaceAll(english[i], arabic[i]);
  }
  return input;
}

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final TextEditingController _searchController = TextEditingController();
  final FocusNode _searchFocusNode = FocusNode();

  final Color primaryNavy = const Color(0xFF0D1B2A);
  final Color brandOrange = Colors.orange.shade600;
  final Color pureWhiteBackground = Colors.white;

  final Stream<QuerySnapshot> _bannersStream =
  FirebaseFirestore.instance.collection('banners').snapshots();
  late final Stream<OnDemandConfigModel> _publicConfigStream;

  final PageController _pageController =
  PageController(initialPage: 0, viewportFraction: 0.92);
  int _currentPage = 0;
  int _totalBanners = 1;
  Timer? _timer;

  bool _isFilterActive = false;

  @override
  void initState() {
    super.initState();
    _publicConfigStream = OnDemandCoreRepo().watchPublicConfig();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _startAutoPlay();
    });
  }

  void _startAutoPlay() {
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(milliseconds: 4500), (Timer timer) {
      if (_pageController.hasClients && _totalBanners > 0) {
        _pageController.nextPage(
          duration: const Duration(milliseconds: 700),
          curve: Curves.easeInOutCubic,
        );
      }
    });
  }

  void _stopAutoPlay() {
    _timer?.cancel();
  }

  @override
  void dispose() {
    _searchController.dispose();
    _searchFocusNode.dispose();
    _pageController.dispose();
    _stopAutoPlay();
    super.dispose();
  }

  Widget _buildBannerShimmer() {
    return Shimmer.fromColors(
      baseColor: Colors.grey.shade300,
      highlightColor: Colors.grey.shade100,
      child: Container(
        height: 160,
        margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
        ),
      ),
    );
  }

  IconData _iconForCategory(CategoryModel cat) {
    final raw = '${cat.id} ${cat.name} ${cat.nameEn}'.toLowerCase();
    if (raw == 'all' || cat.name == 'الكل' || raw.contains('all')) {
      return Icons.grid_view_rounded;
    }
    if (raw.contains('laptop') ||
        raw.contains('desktop') ||
        raw.contains('computer') ||
        raw.contains('workstation')) {
      return Icons.laptop_mac_rounded;
    }
    if (raw.contains('gpu') ||
        raw.contains('cpu') ||
        raw.contains('ram') ||
        raw.contains('ssd') ||
        raw.contains('component') ||
        raw.contains('pc')) {
      return Icons.memory_rounded;
    }
    if (raw.contains('monitor') || raw.contains('display')) {
      return Icons.desktop_windows_rounded;
    }
    if (raw.contains('mobile') ||
        raw.contains('phone') ||
        raw.contains('charger')) {
      return Icons.smartphone_rounded;
    }
    if (raw.contains('cable') ||
        raw.contains('adapter') ||
        raw.contains('hub')) {
      return Icons.cable_rounded;
    }
    if (raw.contains('network') ||
        raw.contains('router') ||
        raw.contains('switch')) {
      return Icons.router_rounded;
    }
    if (raw.contains('cctv') ||
        raw.contains('camera') ||
        raw.contains('satellite') ||
        raw.contains('security')) {
      return Icons.videocam_rounded;
    }
    if (raw.contains('keyboard') ||
        raw.contains('mouse') ||
        raw.contains('headset') ||
        raw.contains('peripheral')) {
      return Icons.headphones_rounded;
    }
    return Icons.category_rounded;
  }

  @override
  Widget build(BuildContext context) {
    final bool isArabic = context.isArabic;

    return GestureDetector(
      onTap: () => FocusScope.of(context).unfocus(),
      child: StreamBuilder<OnDemandConfigModel>(
        stream: _publicConfigStream,
        initialData: OnDemandConfigModel.defaults(),
        builder: (context, configSnap) {
          final storeConfig =
              configSnap.data ?? OnDemandConfigModel.defaults();

          return Scaffold(
            backgroundColor: const Color(0xFFF8F9FA),
            appBar: AppBar(
              backgroundColor: pureWhiteBackground,
              elevation: 0,
              titleSpacing: 12,
              title: Image.asset(
                'assets/images/RAMY_STORE_ERP_PRIMARY_2400x900.png',
                height: 34,
                fit: BoxFit.contain,
              ),
              actions: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    InkWell(
                      borderRadius: BorderRadius.circular(20),
                      onTap: () {
                        HapticFeedback.selectionClick();
                        context.read<LocaleCubit>().toggleLanguage();
                      },
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 5,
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
                            Icon(
                              Icons.language_rounded,
                              color: primaryNavy,
                              size: 16,
                            ),
                            const SizedBox(width: 4),
                            Text(
                              isArabic ? 'EN' : 'عربي',
                              style: TextStyle(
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
                    const SizedBox(width: 4),
                    BlocBuilder<FavoritesCubit, FavoritesState>(
                      builder: (context, favState) {
                        int favCount = 0;
                        if (favState is FavoritesLoaded) {
                          favCount = favState.favoriteIds.length;
                        }
                        return Stack(
                          clipBehavior: Clip.none,
                          children: [
                            IconButton(
                              constraints: const BoxConstraints(
                                minWidth: 38,
                                minHeight: 38,
                              ),
                              padding: EdgeInsets.zero,
                              icon: Icon(
                                Icons.favorite_border,
                                color: primaryNavy,
                                size: 25,
                              ),
                              onPressed: () => context.push(Routes.wishlist),
                            ),
                            if (favCount > 0)
                              Positioned(
                                right: 0,
                                top: 0,
                                child: Container(
                                  padding: const EdgeInsets.all(4),
                                  decoration: const BoxDecoration(
                                    color: Colors.red,
                                    shape: BoxShape.circle,
                                  ),
                                  constraints: const BoxConstraints(
                                    minWidth: 20,
                                    minHeight: 20,
                                  ),
                                  child: Center(
                                    child: Text(
                                      context.fmtNum(favCount),
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 11,
                                        fontWeight: FontWeight.w900,
                                        fontFamily: 'Cairo',
                                      ),
                                      textAlign: TextAlign.center,
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        );
                      },
                    ),
                    if (FirebaseAuth.instance.currentUser != null)
                      StreamBuilder<DocumentSnapshot>(
                        stream: FirebaseFirestore.instance
                            .collection('users')
                            .doc(FirebaseAuth.instance.currentUser!.uid)
                            .snapshots(),
                        builder: (context, userSnapshot) {
                          final userData = userSnapshot.data?.data()
                          as Map<String, dynamic>?;
                          final bool isAdmin = userData?['role'] == 'admin';

                          if (!isAdmin) return const SizedBox.shrink();

                          return BlocBuilder<CartCubit, CartState>(
                            builder: (context, cartState) {
                              final int cartCount =
                                  context.read<CartCubit>().totalUnitsCount;
                              return Stack(
                                clipBehavior: Clip.none,
                                children: [
                                  IconButton(
                                    constraints: const BoxConstraints(
                                      minWidth: 38,
                                      minHeight: 38,
                                    ),
                                    padding: EdgeInsets.zero,
                                    icon: Icon(
                                      Icons.shopping_cart_outlined,
                                      color: primaryNavy,
                                      size: 25,
                                    ),
                                    onPressed: () => context.push(Routes.cart),
                                  ),
                                  if (cartCount > 0)
                                    Positioned(
                                      right: 0,
                                      top: 0,
                                      child: Container(
                                        padding: const EdgeInsets.all(4),
                                        decoration: BoxDecoration(
                                          color: brandOrange,
                                          shape: BoxShape.circle,
                                        ),
                                        constraints: const BoxConstraints(
                                          minWidth: 20,
                                          minHeight: 20,
                                        ),
                                        child: Center(
                                          child: Text(
                                            context.fmtNum(cartCount),
                                            style: const TextStyle(
                                              color: Colors.white,
                                              fontSize: 11,
                                              fontWeight: FontWeight.w900,
                                              fontFamily: 'Cairo',
                                            ),
                                            textAlign: TextAlign.center,
                                          ),
                                        ),
                                      ),
                                    ),
                                ],
                              );
                            },
                          );
                        },
                      ),
                    IconButton(
                      constraints: const BoxConstraints(
                        minWidth: 38,
                        minHeight: 38,
                      ),
                      padding: EdgeInsets.zero,
                      icon: Icon(
                        Icons.person_outline,
                        color: primaryNavy,
                        size: 26,
                      ),
                      onPressed: () => context.push(Routes.profile),
                    ),
                    const SizedBox(width: 6),
                  ],
                ),
              ],
            ),
            floatingActionButton: Container(
              margin: const EdgeInsets.only(bottom: 12),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  FloatingActionButton(
                    backgroundColor: brandOrange,
                    elevation: 4,
                    shape: const CircleBorder(),
                    clipBehavior: Clip.antiAlias,
                    onPressed: () {
                      HapticFeedback.heavyImpact();
                      showModalBottomSheet(
                        context: context,
                        isScrollControlled: true,
                        builder: (context) => const NaasehSheet(),
                      );
                    },
                    child: Image.asset(
                      'assets/images/naaseh_avatar.jpg',
                      width: 60,
                      height: 60,
                      fit: BoxFit.cover,
                      errorBuilder: (context, error, stackTrace) => const Icon(
                        Icons.psychology_alt_rounded,
                        color: Colors.white,
                        size: 30,
                      ),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: primaryNavy,
                      borderRadius: BorderRadius.circular(12),
                      boxShadow: [
                        BoxShadow(
                          color: primaryNavy.withValues(alpha: 0.3),
                          blurRadius: 4,
                          offset: const Offset(0, 2),
                        ),
                      ],
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Icons.auto_awesome,
                          color: Colors.amber,
                          size: 14,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          context.tr('اسأل ناصح', 'Ask Naaseh'),
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 11,
                            fontWeight: FontWeight.w900,
                            fontFamily: 'Cairo',
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            floatingActionButtonLocation: FloatingActionButtonLocation.startFloat,
            body: RefreshIndicator(
              color: brandOrange,
              onRefresh: () async {
                setState(() => _isFilterActive = false);
                await context.read<HomeCubit>().fetchProducts();
              },
              child: CustomScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                slivers: [
                  const SliverToBoxAdapter(
                    child: Padding(
                      padding: EdgeInsets.only(top: 6, bottom: 2),
                      child: LiveActivityTicker(),
                    ),
                  ),
                  SliverToBoxAdapter(
                    child: Container(
                      color: pureWhiteBackground,
                      padding: const EdgeInsets.only(
                        top: 8,
                        left: 16,
                        right: 16,
                        bottom: 12,
                      ),
                      child: Directionality(
                        textDirection: context.appDirection,
                        child: Row(
                          children: [
                            Expanded(
                              child: SizedBox(
                                height: 44,
                                child: TextField(
                                  controller: _searchController,
                                  onChanged: (value) => context
                                      .read<HomeCubit>()
                                      .searchProducts(value),
                                  decoration: InputDecoration(
                                    hintText: context.tr(
                                      'ابحث عن منتج...',
                                      'Search for a product...',
                                    ),
                                    hintStyle: const TextStyle(
                                      color: Colors.grey,
                                      fontSize: 13,
                                      fontFamily: 'Cairo',
                                    ),
                                    prefixIcon: Icon(
                                      Icons.search,
                                      color: brandOrange,
                                      size: 22,
                                    ),
                                    filled: true,
                                    fillColor: const Color(0xFFF5F7FA),
                                    contentPadding: const EdgeInsets.symmetric(
                                      vertical: 0,
                                      horizontal: 16,
                                    ),
                                    enabledBorder: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(30),
                                      borderSide: BorderSide(
                                        color: Colors.orange.shade800,
                                        width: 1.3,
                                      ),
                                    ),
                                    focusedBorder: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(30),
                                      borderSide: BorderSide(
                                        color: Colors.orange.shade900,
                                        width: 2.0,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 12),
                            GestureDetector(
                              onTap: () async {
                                HapticFeedback.selectionClick();
                                final homeCubit = context.read<HomeCubit>();

                                final isActive =
                                await showModalBottomSheet<bool>(
                                  context: context,
                                  isScrollControlled: true,
                                  backgroundColor: Colors.transparent,
                                  builder: (sheetContext) => BlocProvider.value(
                                    value: homeCubit,
                                    child: const AdvancedFilterSheet(),
                                  ),
                                );

                                if (isActive != null) {
                                  setState(() => _isFilterActive = isActive);
                                }
                              },
                              child: Stack(
                                clipBehavior: Clip.none,
                                children: [
                                  Container(
                                    height: 44,
                                    width: 44,
                                    decoration: BoxDecoration(
                                      color: brandOrange,
                                      borderRadius: BorderRadius.circular(14),
                                      boxShadow: [
                                        BoxShadow(
                                          color: brandOrange.withValues(
                                            alpha: 0.3,
                                          ),
                                          blurRadius: 8,
                                          offset: const Offset(0, 4),
                                        ),
                                      ],
                                    ),
                                    child: const Icon(
                                      Icons.tune_rounded,
                                      color: Colors.white,
                                      size: 24,
                                    ),
                                  ),
                                  if (_isFilterActive)
                                    Positioned(
                                      top: -2,
                                      right: -2,
                                      child: Container(
                                        width: 14,
                                        height: 14,
                                        decoration: BoxDecoration(
                                          color: Colors.red,
                                          shape: BoxShape.circle,
                                          border: Border.all(
                                            color: Colors.white,
                                            width: 2,
                                          ),
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  SliverToBoxAdapter(
                    child: StreamBuilder<QuerySnapshot>(
                      stream: _bannersStream,
                      builder: (context, snapshot) {
                        if (snapshot.connectionState ==
                            ConnectionState.waiting) {
                          return _buildBannerShimmer();
                        }

                        List displayAds = [];
                        if (snapshot.hasData &&
                            snapshot.data!.docs.isNotEmpty) {
                          displayAds = snapshot.data!.docs
                              .map((doc) => doc.data() as Map<String, dynamic>)
                              .where((data) => data['isActive'] != false)
                              .toList();
                        }

                        if (displayAds.isEmpty) {
                          displayAds = [
                            {
                              'title': 'أقوى عروض المتجر',
                              'titleEn': 'Best Store Deals',
                              'subtitle': 'خصومات حصرية على المنتجات',
                              'subtitleEn':
                              'Exclusive discounts on top products',
                            },
                            {
                              'title': 'وصل حديثاً!',
                              'titleEn': 'New Arrivals!',
                              'subtitle': 'تصفح أحدث المنتجات التقنية الآن',
                              'subtitleEn':
                              'Browse the latest tech products now',
                            },
                          ];
                        }

                        WidgetsBinding.instance.addPostFrameCallback((_) {
                          if (_totalBanners != displayAds.length && mounted) {
                            setState(() => _totalBanners = displayAds.length);
                          }
                        });

                        final int activeIndex = displayAds.isEmpty
                            ? 0
                            : _currentPage % displayAds.length;

                        return Column(
                          children: [
                            SizedBox(
                              height: 160,
                              child: Listener(
                                onPointerDown: (_) => _stopAutoPlay(),
                                onPointerUp: (_) => _startAutoPlay(),
                                onPointerCancel: (_) => _startAutoPlay(),
                                child: PageView.builder(
                                  controller: _pageController,
                                  onPageChanged: (index) =>
                                      setState(() => _currentPage = index),
                                  itemBuilder: (context, index) {
                                    if (displayAds.isEmpty) {
                                      return const SizedBox.shrink();
                                    }

                                    final actualIndex =
                                        index % displayAds.length;
                                    final data = displayAds[actualIndex]
                                    as Map<String, dynamic>;

                                    final String rawTitle =
                                    (data['title'] ?? '').toString();
                                    final String rawTitleAr =
                                    (data['titleAr'] ?? '').toString();
                                    final String rawTitleEn =
                                    (data['titleEn'] ?? '').toString();
                                    final String title = isArabic
                                        ? (rawTitleAr.isNotEmpty
                                        ? rawTitleAr
                                        : rawTitle)
                                        : (rawTitleEn.isNotEmpty
                                        ? rawTitleEn
                                        : rawTitle);

                                    final String rawSub =
                                    (data['subtitle'] ?? '').toString();
                                    final String rawSubAr =
                                    (data['subtitleAr'] ?? '').toString();
                                    final String rawSubEn =
                                    (data['subtitleEn'] ?? '').toString();
                                    final String subtitle = isArabic
                                        ? (rawSubAr.isNotEmpty
                                        ? rawSubAr
                                        : rawSub)
                                        : (rawSubEn.isNotEmpty
                                        ? rawSubEn
                                        : rawSub);

                                    final String imageUrl =
                                    (data['imageUrl'] ?? '').toString();

                                    final bool isActivePage =
                                        index == _currentPage;

                                    return AnimatedContainer(
                                      duration:
                                      const Duration(milliseconds: 400),
                                      curve: Curves.easeOutCubic,
                                      margin: EdgeInsets.symmetric(
                                        horizontal: 6,
                                        vertical: isActivePage ? 2 : 10,
                                      ),
                                      decoration: BoxDecoration(
                                        gradient: imageUrl.isEmpty
                                            ? LinearGradient(
                                          colors: [
                                            primaryNavy,
                                            const Color(0xFF1B263B),
                                          ],
                                          begin: Alignment.topRight,
                                          end: Alignment.bottomLeft,
                                        )
                                            : null,
                                        borderRadius: BorderRadius.circular(16),
                                        boxShadow: isActivePage
                                            ? [
                                          BoxShadow(
                                            color: Colors.black
                                                .withValues(alpha: 0.1),
                                            blurRadius: 8,
                                            offset: const Offset(0, 4),
                                          ),
                                        ]
                                            : [],
                                      ),
                                      child: ClipRRect(
                                        borderRadius: BorderRadius.circular(16),
                                        child: imageUrl.isEmpty
                                            ? Stack(
                                          children: [
                                            PositionedDirectional(
                                              end: -20,
                                              bottom: -20,
                                              child: CircleAvatar(
                                                radius: 60,
                                                backgroundColor:
                                                brandOrange
                                                    .withValues(
                                                  alpha: 0.15,
                                                ),
                                              ),
                                            ),
                                            Padding(
                                              padding:
                                              const EdgeInsets.all(
                                                20.0,
                                              ),
                                              child: Directionality(
                                                textDirection:
                                                context.appDirection,
                                                child: Column(
                                                  crossAxisAlignment:
                                                  CrossAxisAlignment
                                                      .start,
                                                  mainAxisAlignment:
                                                  MainAxisAlignment
                                                      .center,
                                                  children: [
                                                    Text(
                                                      title,
                                                      style:
                                                      const TextStyle(
                                                        color:
                                                        Colors.white,
                                                        fontSize: 18,
                                                        fontWeight:
                                                        FontWeight
                                                            .bold,
                                                        fontFamily:
                                                        'Cairo',
                                                      ),
                                                      maxLines: 1,
                                                    ),
                                                    const SizedBox(
                                                      height: 8,
                                                    ),
                                                    Text(
                                                      subtitle,
                                                      style:
                                                      const TextStyle(
                                                        color: Colors
                                                            .white70,
                                                        fontSize: 13,
                                                        fontFamily:
                                                        'Cairo',
                                                      ),
                                                      maxLines: 2,
                                                    ),
                                                  ],
                                                ),
                                              ),
                                            ),
                                          ],
                                        )
                                            : Image.network(
                                          imageUrl,
                                          fit: BoxFit.cover,
                                          loadingBuilder: (
                                              context,
                                              child,
                                              loadingProgress,
                                              ) {
                                            if (loadingProgress == null) {
                                              return child;
                                            }
                                            return _buildBannerShimmer();
                                          },
                                          errorBuilder: (
                                              context,
                                              error,
                                              stackTrace,
                                              ) =>
                                          const Icon(
                                            Icons.broken_image,
                                            color: Colors.grey,
                                            size: 50,
                                          ),
                                        ),
                                      ),
                                    );
                                  },
                                ),
                              ),
                            ),
                            const SizedBox(height: 12),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: List.generate(
                                displayAds.length,
                                    (index) => AnimatedContainer(
                                  duration: const Duration(milliseconds: 300),
                                  margin:
                                  const EdgeInsets.symmetric(horizontal: 4),
                                  height: 6,
                                  width: activeIndex == index ? 24 : 8,
                                  decoration: BoxDecoration(
                                    color: activeIndex == index
                                        ? brandOrange
                                        : Colors.grey.shade300,
                                    borderRadius: BorderRadius.circular(4),
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(height: 8),
                          ],
                        );
                      },
                    ),
                  ),
                  SliverToBoxAdapter(
                    child: BlocBuilder<HomeCubit, HomeState>(
                      builder: (context, state) {
                        if (state is HomeLoaded &&
                            state.categories.isNotEmpty) {
                          final categories = state.categories;
                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Padding(
                                padding: const EdgeInsetsDirectional.only(
                                  start: 16,
                                  end: 16,
                                  top: 4,
                                  bottom: 10,
                                ),
                                child: Row(
                                  mainAxisAlignment:
                                  MainAxisAlignment.spaceBetween,
                                  children: [
                                    Text(
                                      context.tr(
                                        'تسوق حسب القسم',
                                        'Shop by Category',
                                      ),
                                      style: const TextStyle(
                                        fontSize: 16,
                                        fontWeight: FontWeight.bold,
                                        fontFamily: 'Cairo',
                                        color: Colors.black87,
                                      ),
                                    ),
                                    Text(
                                      context.fmtNum('${categories.length}'),
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.bold,
                                        fontFamily: 'Cairo',
                                        color: brandOrange,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              Directionality(
                                textDirection: context.appDirection,
                                child: SizedBox(
                                  height: 86,
                                  child: ListView.builder(
                                    scrollDirection: Axis.horizontal,
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 14,
                                    ),
                                    itemCount: categories.length,
                                    itemBuilder: (context, index) {
                                      final cat = categories[index];
                                      final currentCat = context
                                          .read<HomeCubit>()
                                          .currentCategory;
                                      final isSelected = (cat.name == 'الكل' &&
                                          (currentCat == null ||
                                              currentCat == 'الكل')) ||
                                          currentCat == cat.name;

                                      return GestureDetector(
                                        onTap: () {
                                          HapticFeedback.selectionClick();
                                          context
                                              .read<HomeCubit>()
                                              .applyAdvancedFilters(
                                            category: cat.name,
                                          );
                                          setState(() {
                                            _isFilterActive =
                                                cat.name != 'الكل';
                                          });
                                        },
                                        child: Container(
                                          width: 96,
                                          margin:
                                          const EdgeInsetsDirectional.only(
                                            end: 10,
                                          ),
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 8,
                                            vertical: 8,
                                          ),
                                          decoration: BoxDecoration(
                                            color: isSelected
                                                ? primaryNavy
                                                : _softCardSurface,
                                            borderRadius:
                                            BorderRadius.circular(14),
                                            border: Border.all(
                                              color: isSelected
                                                  ? brandOrange
                                                  : brandOrange.withValues(
                                                alpha: 0.45,
                                              ),
                                              width: isSelected ? 1.8 : 1.1,
                                            ),
                                            boxShadow: [
                                              BoxShadow(
                                                color: Colors.black.withValues(
                                                  alpha: 0.04,
                                                ),
                                                blurRadius: 6,
                                                offset: const Offset(0, 2),
                                              ),
                                            ],
                                          ),
                                          child: Column(
                                            mainAxisAlignment:
                                            MainAxisAlignment.center,
                                            children: [
                                              Container(
                                                width: 34,
                                                height: 34,
                                                decoration: BoxDecoration(
                                                  color: brandOrange.withValues(
                                                    alpha:
                                                    isSelected ? 0.2 : 0.14,
                                                  ),
                                                  borderRadius:
                                                  BorderRadius.circular(
                                                    10,
                                                  ),
                                                ),
                                                child: Icon(
                                                  _iconForCategory(cat),
                                                  color: isSelected
                                                      ? brandOrange
                                                      : primaryNavy,
                                                  size: 19,
                                                ),
                                              ),
                                              const SizedBox(height: 6),
                                              Text(
                                                cat.localizedName(isArabic),
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                textAlign: TextAlign.center,
                                                style: TextStyle(
                                                  color: isSelected
                                                      ? Colors.white
                                                      : primaryNavy,
                                                  fontWeight: FontWeight.bold,
                                                  fontSize: 11,
                                                  fontFamily: 'Cairo',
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
                            ],
                          );
                        }
                        return const SizedBox.shrink();
                      },
                    ),
                  ),
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsetsDirectional.only(
                        start: 16,
                        top: 20,
                        bottom: 12,
                      ),
                      child: Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: Text(
                          context.tr('وصل حديثاً', 'New Arrivals'),
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                            fontFamily: 'Cairo',
                            color: Colors.black87,
                          ),
                        ),
                      ),
                    ),
                  ),
                  BlocBuilder<HomeCubit, HomeState>(
                    builder: (context, state) {
                      if (state is HomeLoading) {
                        return const SliverToBoxAdapter(
                          child: Center(child: CircularProgressIndicator()),
                        );
                      }

                      if (state is HomeLoaded) {
                        final products = state.products;
                        return SliverPadding(
                          padding: const EdgeInsets.only(
                            left: 12,
                            right: 12,
                            bottom: 140,
                          ),
                          sliver: SliverGrid(
                            gridDelegate:
                            const SliverGridDelegateWithFixedCrossAxisCount(
                              crossAxisCount: 2,
                              childAspectRatio: 0.70,
                              crossAxisSpacing: 10,
                              mainAxisSpacing: 10,
                            ),
                            delegate: SliverChildBuilderDelegate(
                                  (context, index) => InteractiveProductCard(
                                key: ValueKey(products[index].id),
                                product: products[index],
                                storeConfig: storeConfig,
                              ),
                              childCount: products.length,
                              addAutomaticKeepAlives: true,
                              addRepaintBoundaries: true,
                            ),
                          ),
                        );
                      }
                      return const SliverToBoxAdapter(child: SizedBox.shrink());
                    },
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

class _CardBadgeData {
  final String label;
  final Color color;
  final IconData icon;

  const _CardBadgeData({
    required this.label,
    required this.color,
    required this.icon,
  });
}

class InteractiveProductCard extends StatelessWidget {
  final ProductModel product;
  final OnDemandConfigModel? storeConfig;

  const InteractiveProductCard({
    super.key,
    required this.product,
    this.storeConfig,
  });

  Color _parseBadgeHex(String hex, Color fallback) {
    final cleaned = hex.trim().replaceFirst('#', '');
    if (cleaned.length == 6) {
      final val = int.tryParse('FF$cleaned', radix: 16);
      if (val != null) return Color(val);
    } else if (cleaned.length == 8) {
      final val = int.tryParse(cleaned, radix: 16);
      if (val != null) return Color(val);
    }
    return fallback;
  }

  int _resolveMaxOrderableQty(ProductModel prod, OnDemandConfigModel cfg) {
    int rawStock = 0;
    try {
      rawStock = ((prod as dynamic).stockQuantity ?? 0).toInt();
    } catch (_) {
      rawStock = 0;
    }

    if (prod.isOnDemand) {
      if (rawStock > 0) return rawStock;
      return prod.inStock ? cfg.defaultOnDemandOrderLimit : 0;
    }

    if (rawStock > 0) return rawStock;
    return prod.inStock ? 999 : 0;
  }

  _CardBadgeData? _resolveDynamicBadge({
    required OnDemandConfigModel cfg,
    required bool isArabic,
    required bool isOutOfStock,
    required Color primaryNavy,
    required Color brandOrange,
  }) {
    if (!cfg.showOnDemandBadgeOnHomeCard || !product.showAvailabilityBadge) {
      return null;
    }

    if (product.isOnDemand) {
      final rawLabel = product.localizedAvailabilityBadge(isArabic).trim();
      if (product.isConsignment) {
        final lower = rawLabel.toLowerCase();
        final isBanned = lower == 'شحن فوري' || lower == 'instant ship';
        final label = (rawLabel.isNotEmpty && !isBanned)
            ? rawLabel
            : (isArabic ? cfg.consignmentBadgeAr : cfg.consignmentBadgeEn);
        final hex = product.availabilityBadgeColorHex.trim().isNotEmpty
            ? product.availabilityBadgeColorHex
            : cfg.consignmentBadgeColorHex;
        return _CardBadgeData(
          label: label,
          color: _parseBadgeHex(hex, primaryNavy),
          icon: Icons.bolt_rounded,
        );
      } else {
        final lower = rawLabel.toLowerCase();
        final isBanned = lower.contains('24-48') ||
            lower.contains('٢٤-٤٨') ||
            lower.contains('24 - 48') ||
            lower.contains('٢٤ - ٤٨');
        final label = (rawLabel.isNotEmpty && !isBanned)
            ? rawLabel
            : (isArabic ? cfg.onDemandBadgeAr : cfg.onDemandBadgeEn);
        final hex = product.availabilityBadgeColorHex.trim().isNotEmpty
            ? product.availabilityBadgeColorHex
            : cfg.onDemandBadgeColorHex;
        return _CardBadgeData(
          label: label,
          color: _parseBadgeHex(hex, brandOrange),
          icon: Icons.schedule_send_rounded,
        );
      }
    }

    if (!isOutOfStock) {
      final label = isArabic ? cfg.ownedStockBadgeAr : cfg.ownedStockBadgeEn;
      if (label.trim().isNotEmpty) {
        return _CardBadgeData(
          label: label.trim(),
          color: _parseBadgeHex(
            cfg.ownedStockBadgeColorHex,
            Colors.green.shade700,
          ),
          icon: Icons.verified_rounded,
        );
      }
    }

    return null;
  }

  @override
  Widget build(BuildContext context) {
    final bool isArabic = context.isArabic;
    final cfg = storeConfig ?? OnDemandConfigModel.defaults();
    final String displayImage =
    product.images.isNotEmpty ? product.images.first : product.imageUrl;
    final brandOrange = Colors.orange.shade600;
    final primaryNavy = const Color(0xFF0D1B2A);

    final int maxOrderableQty = _resolveMaxOrderableQty(product, cfg);
    final bool isOutOfStock = maxOrderableQty <= 0 && !product.inStock;

    int sales = 0;
    try {
      sales = ((product as dynamic).salesCount ?? 0).toInt();
    } catch (_) {}
    final bool isBestSeller = sales >= 10;

    double oldPrice = 0;
    try {
      oldPrice = (product as dynamic).oldPrice ?? 0;
    } catch (_) {}
    final bool hasDiscount = oldPrice > product.price;
    final int discountPerc = hasDiscount
        ? (((oldPrice - product.price) / oldPrice) * 100).toInt()
        : 0;

    double actualRating = 0.0;
    int actualReviewsCount = 0;
    try {
      actualRating =
          double.tryParse((product as dynamic).rating?.toString() ?? '0') ?? 0.0;
    } catch (_) {}
    try {
      actualReviewsCount =
          int.tryParse((product as dynamic).reviewsCount?.toString() ?? '0') ??
              0;
    } catch (_) {}

    final bool hasReviews = actualRating > 0 && actualReviewsCount > 0;
    final bool isNewProduct = !hasReviews && !isBestSeller;

    final dynamicBadge = _resolveDynamicBadge(
      cfg: cfg,
      isArabic: isArabic,
      isOutOfStock: isOutOfStock,
      primaryNavy: primaryNavy,
      brandOrange: brandOrange,
    );

    return GestureDetector(
      onTap: () {
        HapticFeedback.lightImpact();
        context.push(Routes.productDetails, extra: product);
      },
      child: Container(
        decoration: BoxDecoration(
          color: _softCardSurface,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: brandOrange.withValues(alpha: 0.65),
            width: 1.3,
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.04),
              blurRadius: 4,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: Stack(
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: Container(
                    width: double.infinity,
                    padding: const EdgeInsets.only(top: 12, bottom: 4),
                    decoration: const BoxDecoration(
                      color: _softCardSurface,
                      borderRadius: BorderRadius.vertical(
                        top: Radius.circular(12),
                      ),
                    ),
                    child: displayImage.isNotEmpty
                        ? Image.network(
                      displayImage,
                      fit: BoxFit.contain,
                      alignment: Alignment.center,
                      errorBuilder: (context, error, stackTrace) =>
                      const Icon(
                        Icons.broken_image,
                        color: Colors.grey,
                      ),
                    )
                        : const Icon(Icons.image, color: Colors.grey, size: 40),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
                  child: Directionality(
                    textDirection: context.appDirection,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          product.localizedName(isArabic),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            color: primaryNavy,
                            fontFamily: 'Cairo',
                            fontSize: 12,
                            height: 1.2,
                          ),
                        ),
                        const SizedBox(height: 4),
                        if (hasReviews)
                          Row(
                            children: [
                              Icon(
                                Icons.star_rounded,
                                color: Colors.amber.shade600,
                                size: 14,
                              ),
                              const SizedBox(width: 2),
                              Text(
                                context.fmtNum(actualRating.toStringAsFixed(1)),
                                style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 11,
                                ),
                              ),
                              Text(
                                context.fmtNum(' ($actualReviewsCount)'),
                                style: const TextStyle(
                                  color: Colors.grey,
                                  fontSize: 10,
                                ),
                              ),
                            ],
                          )
                        else
                          Row(
                            children: [
                              Icon(
                                Icons.star_outline_rounded,
                                color: Colors.grey.shade400,
                                size: 14,
                              ),
                              const SizedBox(width: 2),
                              Text(
                                context.tr('بدون تقييمات', 'No reviews'),
                                style: TextStyle(
                                  color: Colors.grey.shade500,
                                  fontSize: 10,
                                  fontFamily: 'Cairo',
                                ),
                              ),
                            ],
                          ),
                        const SizedBox(height: 6),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '${context.fmtNum(product.price)} ${context.currency}',
                                    style: const TextStyle(
                                      color: Colors.black,
                                      fontWeight: FontWeight.bold,
                                      fontFamily: 'Cairo',
                                      fontSize: 14,
                                    ),
                                  ),
                                  if (hasDiscount)
                                    Row(
                                      children: [
                                        Text(
                                          '${context.fmtNum(oldPrice)} ${context.currency}',
                                          style: const TextStyle(
                                            color: Colors.grey,
                                            fontSize: 10,
                                            decoration:
                                            TextDecoration.lineThrough,
                                          ),
                                        ),
                                        const SizedBox(width: 4),
                                        Text(
                                          context.tr(
                                            '${context.fmtNum(discountPerc)}% خصم',
                                            '$discountPerc% OFF',
                                          ),
                                          style: TextStyle(
                                            color: Colors.green.shade600,
                                            fontSize: 10,
                                            fontWeight: FontWeight.bold,
                                          ),
                                        ),
                                      ],
                                    )
                                  else
                                    const SizedBox(height: 14),
                                ],
                              ),
                            ),
                            const SizedBox(width: 32),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
            if (dynamicBadge != null && dynamicBadge.label.isNotEmpty)
              Builder(
                builder: (_) {
                  final badgeBg = dynamicBadge.color;
                  final bool isLightBg = badgeBg.computeLuminance() > 0.55;
                  final Color badgeFg = isLightBg ? primaryNavy : Colors.white;

                  return PositionedDirectional(
                    top: 0,
                    start: 0,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 132),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: badgeBg,
                          borderRadius: const BorderRadiusDirectional.only(
                            topStart: Radius.circular(12),
                            bottomEnd: Radius.circular(12),
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              dynamicBadge.icon,
                              color: badgeFg,
                              size: 11,
                            ),
                            const SizedBox(width: 3),
                            Flexible(
                              child: Text(
                                dynamicBadge.label,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: badgeFg,
                                  fontSize: 8.8,
                                  fontWeight: FontWeight.bold,
                                  fontFamily: 'Cairo',
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              )
            else if (isBestSeller)
              PositionedDirectional(
                top: 0,
                start: 0,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  decoration: const BoxDecoration(
                    color: Color(0xFF0056D2),
                    borderRadius: BorderRadiusDirectional.only(
                      topStart: Radius.circular(12),
                      bottomEnd: Radius.circular(12),
                    ),
                  ),
                  child: Text(
                    context.tr('الأكثر مبيعاً', 'Best Seller'),
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 9,
                      fontWeight: FontWeight.bold,
                      fontFamily: 'Cairo',
                    ),
                  ),
                ),
              )
            else if (isNewProduct)
                PositionedDirectional(
                  top: 0,
                  start: 0,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.red.shade600,
                      borderRadius: const BorderRadiusDirectional.only(
                        topStart: Radius.circular(12),
                        bottomEnd: Radius.circular(12),
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Icons.local_fire_department_rounded,
                          color: Colors.white,
                          size: 10,
                        ),
                        const SizedBox(width: 2),
                        Text(
                          context.tr('جديد', 'New'),
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 9,
                            fontWeight: FontWeight.bold,
                            fontFamily: 'Cairo',
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            PositionedDirectional(
              top: 6,
              end: 6,
              child: RepaintBoundary(
                child: BlocSelector<FavoritesCubit, FavoritesState, bool>(
                  selector: (state) {
                    if (state is FavoritesLoaded) {
                      return state.favoriteIds.contains(product.id);
                    }
                    return false;
                  },
                  builder: (context, isFavorite) {
                    return GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () {
                        HapticFeedback.selectionClick();
                        context.read<FavoritesCubit>().toggleFavorite(product);
                      },
                      child: CircleAvatar(
                        backgroundColor: brandOrange.withValues(alpha: 0.15),
                        radius: 16,
                        child: Icon(
                          isFavorite
                              ? Icons.favorite_rounded
                              : Icons.favorite_border_rounded,
                          color: brandOrange,
                          size: 18,
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
            PositionedDirectional(
              bottom: 8,
              end: 8,
              child: BlocBuilder<CartCubit, CartState>(
                builder: (context, cartState) {
                  final cartCubit = context.read<CartCubit>();
                  final int currentQty = cartCubit.getQuantity(product);
                  final bool canAddMore =
                      !isOutOfStock && currentQty < maxOrderableQty;

                  return AnimatedSwitcher(
                    duration: const Duration(milliseconds: 250),
                    child: currentQty == 0
                        ? GestureDetector(
                      key: const ValueKey('addBtn'),
                      onTap: isOutOfStock
                          ? null
                          : () {
                        HapticFeedback.heavyImpact();
                        cartCubit.addToCart(product);
                      },
                      child: Container(
                        width: 30,
                        height: 30,
                        decoration: BoxDecoration(
                          color: isOutOfStock
                              ? Colors.grey.shade100
                              : Colors.white,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: Colors.grey.shade300),
                        ),
                        child: Icon(
                          isOutOfStock ? Icons.block : Icons.add,
                          color: isOutOfStock
                              ? Colors.grey.shade400
                              : Colors.black87,
                          size: 18,
                        ),
                      ),
                    )
                        : Container(
                      key: const ValueKey('qtyBtn'),
                      height: 30,
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      decoration: BoxDecoration(
                        color: brandOrange,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          GestureDetector(
                            onTap: () {
                              HapticFeedback.selectionClick();
                              cartCubit.decreaseQuantity(product);
                            },
                            child: Icon(
                              currentQty == 1
                                  ? Icons.delete_outline
                                  : Icons.remove,
                              color: Colors.white,
                              size: 18,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            context.fmtNum(currentQty),
                            style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.bold,
                              fontSize: 14,
                            ),
                          ),
                          const SizedBox(width: 8),
                          GestureDetector(
                            onTap: canAddMore
                                ? () {
                              HapticFeedback.selectionClick();
                              cartCubit.increaseQuantity(product);
                            }
                                : null,
                            child: Icon(
                              Icons.add,
                              color: canAddMore
                                  ? Colors.white
                                  : Colors.white38,
                              size: 18,
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class AdvancedFilterSheet extends StatefulWidget {
  const AdvancedFilterSheet({super.key});

  @override
  State<AdvancedFilterSheet> createState() => _AdvancedFilterSheetState();
}

class _AdvancedFilterSheetState extends State<AdvancedFilterSheet> {
  String? _selectedCategory;
  RangeValues _priceRange = const RangeValues(0, 100000);
  String _selectedSort = 'الأحدث';
  bool _discountOnly = false;
  int _selectedRating = 0;

  final List<String> _sortOptions = [
    'الأحدث',
    'الأقل سعراً',
    'الأعلى سعراً',
    'الأكثر مبيعاً',
  ];

  @override
  void initState() {
    super.initState();
    final cubit = context.read<HomeCubit>();
    _selectedCategory = cubit.currentCategory;
    _priceRange = RangeValues(cubit.currentMinPrice, cubit.currentMaxPrice);
    _selectedSort = cubit.currentSortBy;
    _discountOnly = cubit.currentDiscountOnly;
    _selectedRating = cubit.currentRating;
  }

  bool get _isFilterActive {
    final bool catActive =
        _selectedCategory != null && _selectedCategory != 'الكل';
    final bool priceActive = _priceRange.start > 0 || _priceRange.end < 100000;
    final bool sortActive = _selectedSort != 'الأحدث';
    final bool ratingActive = _selectedRating > 0;
    return catActive ||
        priceActive ||
        sortActive ||
        _discountOnly ||
        ratingActive;
  }

  String _sortLabel(String option, bool isArabic) {
    if (isArabic) return option;
    switch (option) {
      case 'الأحدث':
        return 'Newest';
      case 'الأقل سعراً':
        return 'Price: Low to High';
      case 'الأعلى سعراً':
        return 'Price: High to Low';
      case 'الأكثر مبيعاً':
        return 'Best Selling';
      default:
        return option;
    }
  }

  Widget _buildRatingChip(
      String label,
      int value,
      Color primaryNavy,
      Color brandOrange,
      ) {
    final isSelected = _selectedRating == value;
    return ChoiceChip(
      label: Text(
        label,
        style: TextStyle(
          fontFamily: 'Cairo',
          fontWeight: FontWeight.bold,
          fontSize: 13,
          color: isSelected ? Colors.white : primaryNavy,
        ),
      ),
      selected: isSelected,
      selectedColor: brandOrange,
      backgroundColor: Colors.grey.shade100,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: isSelected ? brandOrange : Colors.grey.shade300),
      ),
      onSelected: (selected) {
        if (selected) setState(() => _selectedRating = value);
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final bool isArabic = context.isArabic;
    final Color brandOrange = Colors.orange.shade600;
    final Color primaryNavy = const Color(0xFF0D1B2A);

    return Directionality(
      textDirection: context.appDirection,
      child: Container(
        padding: const EdgeInsets.only(
          top: 24,
          left: 24,
          right: 24,
          bottom: 16,
        ),
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(30)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                margin: const EdgeInsets.only(bottom: 24),
                decoration: BoxDecoration(
                  color: Colors.grey.shade300,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            Row(
              children: [
                Icon(Icons.tune_rounded, color: primaryNavy, size: 28),
                const SizedBox(width: 12),
                Text(
                  context.tr('تصفية متقدمة', 'Advanced Filter'),
                  style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.bold,
                    fontFamily: 'Cairo',
                    color: primaryNavy,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 24),
            Flexible(
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      context.tr('القسم', 'Category'),
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.bold,
                        fontFamily: 'Cairo',
                        color: Colors.grey.shade800,
                      ),
                    ),
                    const SizedBox(height: 12),
                    BlocBuilder<HomeCubit, HomeState>(
                      builder: (context, state) {
                        if (state is HomeLoaded &&
                            state.categories.isNotEmpty) {
                          return SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            physics: const BouncingScrollPhysics(),
                            child: Row(
                              children: state.categories.map((cat) {
                                final isSelected =
                                    _selectedCategory == cat.name ||
                                        (_selectedCategory == null &&
                                            cat.name == 'الكل');
                                return Padding(
                                  padding: const EdgeInsetsDirectional.only(
                                    end: 8.0,
                                  ),
                                  child: ChoiceChip(
                                    label: Text(
                                      cat.localizedName(isArabic),
                                      style: TextStyle(
                                        fontFamily: 'Cairo',
                                        fontWeight: FontWeight.bold,
                                        fontSize: 13,
                                        color: isSelected
                                            ? Colors.white
                                            : primaryNavy,
                                      ),
                                    ),
                                    selected: isSelected,
                                    selectedColor: brandOrange,
                                    backgroundColor: Colors.grey.shade100,
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(20),
                                      side: BorderSide(
                                        color: isSelected
                                            ? brandOrange
                                            : Colors.grey.shade300,
                                      ),
                                    ),
                                    onSelected: (selected) {
                                      setState(
                                            () => _selectedCategory =
                                        selected ? cat.name : null,
                                      );
                                    },
                                  ),
                                );
                              }).toList(),
                            ),
                          );
                        }
                        return Text(
                          context.tr(
                            'جاري تحميل الأقسام...',
                            'Loading categories...',
                          ),
                          style: const TextStyle(
                            fontFamily: 'Cairo',
                            color: Colors.grey,
                          ),
                        );
                      },
                    ),
                    const Divider(height: 32, thickness: 1),
                    Text(
                      context.tr('الترتيب حسب', 'Sort by'),
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.bold,
                        fontFamily: 'Cairo',
                        color: Colors.grey.shade800,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: _sortOptions.map((option) {
                        final isSelected = _selectedSort == option;
                        return ChoiceChip(
                          label: Text(
                            _sortLabel(option, isArabic),
                            style: TextStyle(
                              fontFamily: 'Cairo',
                              fontWeight: FontWeight.bold,
                              fontSize: 13,
                              color: isSelected ? Colors.white : primaryNavy,
                            ),
                          ),
                          selected: isSelected,
                          selectedColor: primaryNavy,
                          backgroundColor: Colors.grey.shade100,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(20),
                            side: BorderSide(
                              color: isSelected
                                  ? primaryNavy
                                  : Colors.grey.shade300,
                            ),
                          ),
                          onSelected: (selected) {
                            if (selected) setState(() => _selectedSort = option);
                          },
                        );
                      }).toList(),
                    ),
                    const Divider(height: 32, thickness: 1),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          context.tr('نطاق السعر', 'Price Range'),
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.bold,
                            fontFamily: 'Cairo',
                            color: Colors.grey.shade800,
                          ),
                        ),
                        Text(
                          '${context.fmtNum(_priceRange.start.round())} - ${context.fmtNum(_priceRange.end.round())} ${context.currency}',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.bold,
                            fontFamily: 'Cairo',
                            color: brandOrange,
                          ),
                        ),
                      ],
                    ),
                    RangeSlider(
                      values: _priceRange,
                      min: 0,
                      max: 100000,
                      divisions: 100,
                      activeColor: brandOrange,
                      inactiveColor: Colors.grey.shade300,
                      onChanged: (RangeValues values) {
                        setState(() => _priceRange = values);
                      },
                    ),
                    const Divider(height: 24, thickness: 1),
                    Text(
                      context.tr('التقييم', 'Rating'),
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.bold,
                        fontFamily: 'Cairo',
                        color: Colors.grey.shade800,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        _buildRatingChip(
                          context.tr('الكل', 'All'),
                          0,
                          primaryNavy,
                          brandOrange,
                        ),
                        _buildRatingChip(
                          context.tr('4 نجوم فأكثر ⭐', '4+ Stars ⭐'),
                          4,
                          primaryNavy,
                          brandOrange,
                        ),
                        _buildRatingChip(
                          context.tr('3 نجوم فأكثر ⭐', '3+ Stars ⭐'),
                          3,
                          primaryNavy,
                          brandOrange,
                        ),
                      ],
                    ),
                    const Divider(height: 32, thickness: 1),
                    SwitchListTile(
                      title: Text(
                        context.tr('عرض التخفيضات فقط', 'Discounts Only'),
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.bold,
                          fontFamily: 'Cairo',
                          color: Colors.grey.shade800,
                        ),
                      ),
                      contentPadding: EdgeInsets.zero,
                      activeThumbColor: brandOrange,
                      value: _discountOnly,
                      onChanged: (value) =>
                          setState(() => _discountOnly = value),
                    ),
                    const SizedBox(height: 16),
                  ],
                ),
              ),
            ),
            Row(
              children: [
                Expanded(
                  child: ElevatedButton(
                    onPressed: () {
                      HapticFeedback.heavyImpact();

                      context.read<HomeCubit>().applyAdvancedFilters(
                        category: _selectedCategory,
                        minPrice: _priceRange.start,
                        maxPrice: _priceRange.end,
                        sortBy: _selectedSort,
                        discountOnly: _discountOnly,
                        rating: _selectedRating,
                      );

                      Navigator.pop(context, _isFilterActive);
                    },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: brandOrange,
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                      elevation: 0,
                    ),
                    child: Text(
                      context.tr('إظهار النتائج', 'Show Results'),
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                        fontFamily: 'Cairo',
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: OutlinedButton(
                    onPressed: () {
                      HapticFeedback.lightImpact();
                      setState(() {
                        _selectedCategory = null;
                        _priceRange = const RangeValues(0, 100000);
                        _selectedSort = 'الأحدث';
                        _discountOnly = false;
                        _selectedRating = 0;
                      });

                      context.read<HomeCubit>().applyAdvancedFilters(
                        category: null,
                        minPrice: 0,
                        maxPrice: 100000,
                        sortBy: 'الأحدث',
                        discountOnly: false,
                        rating: 0,
                      );

                      Navigator.pop(context, false);
                    },
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      side: BorderSide(color: Colors.grey.shade300, width: 2),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    child: Text(
                      context.tr('إعادة ضبط', 'Reset'),
                      style: TextStyle(
                        color: Colors.grey.shade700,
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                        fontFamily: 'Cairo',
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}