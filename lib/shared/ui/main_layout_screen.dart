import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

import '../../../core/di/dependency_injection.dart';
import '../../core/localization/locale_cubit.dart';
import '../../features/home/ui/home_screen.dart';
import '../../features/cart/ui/cart_screen.dart';
import '../../features/profile/ui/profile_screen.dart';
import '../../features/profile/ui/orders_screen.dart';
import '../../features/admin/ui/admin_dashboard_screen.dart';
import '../../features/admin/ui/manage_products_screen.dart';
import '../../features/admin/ui/admin_orders_screen.dart';
import '../../features/admin/ui/staff_permissions_screen.dart';
import '../../features/admin/logic/admin_orders_cubit.dart';
import '../../features/cart/logic/cart_cubit.dart';
import '../../features/cart/logic/cart_state.dart';
import '../../features/purchases/ui/ai_purchase_screen.dart';
import '../../features/profile/logic/order_cubit.dart';

typedef NavKey = GlobalKey<NavigatorState>;

class MainLayoutScreen extends StatefulWidget {
  const MainLayoutScreen({super.key});

  @override
  State<MainLayoutScreen> createState() => _MainLayoutScreenState();
}

class _MainLayoutScreenState extends State<MainLayoutScreen> {
  int _currentIndex = 0;
  bool _isUsersAdmin = false;
  bool _isStaffSuperAdmin = false;
  bool _hasStaffPermissions = false;

  bool get _isAdmin => _isUsersAdmin || _isStaffSuperAdmin;

  StreamSubscription<DocumentSnapshot>? _staffRoleSubscription;

  final Color appPrimaryNavy = const Color(0xFF0D1B2A);
  final Color appSecondaryColor = const Color(0xFFFF9F0A);

  final List<NavKey> _adminNavKeys = List.generate(5, (_) => NavKey());
  final List<NavKey> _customerNavKeys = List.generate(4, (_) => NavKey());
  final NavKey _staffTabNavKey = NavKey();

  @override
  void initState() {
    super.initState();
    _checkUserRole();
    _listenToStaffRoles();
  }

  @override
  void dispose() {
    _staffRoleSubscription?.cancel();
    super.dispose();
  }

  Future<void> _checkUserRole() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;

    try {
      final doc = await FirebaseFirestore.instance
          .collection('users')
          .doc(user.uid)
          .get();

      if (!mounted) return;
      if (!doc.exists) return;

      final Map<String, dynamic> data =
      Map<String, dynamic>.from((doc.data() as Map?) ?? const {});
      final String role = (data['role'] ?? '').toString().trim().toLowerCase();

      if (role == 'admin') {
        setState(() => _isUsersAdmin = true);
      }
    } catch (e) {
      debugPrint('Error fetching role: $e');
    }
  }

  void _listenToStaffRoles() {
    final user = FirebaseAuth.instance.currentUser;
    final String? email = user?.email?.trim();
    if (email == null || email.isEmpty) return;

    _staffRoleSubscription?.cancel();
    _staffRoleSubscription = FirebaseFirestore.instance
        .collection('staff_roles')
        .doc(email)
        .snapshots()
        .listen(
          (doc) {
        if (!mounted) return;

        final dynamic rawData = doc.data();
        if (!doc.exists || rawData is! Map) {
          setState(() {
            _isStaffSuperAdmin = false;
            _hasStaffPermissions = false;
            final int activeLength = _isUsersAdmin ? 5 : 4;
            if (_currentIndex >= activeLength) {
              _currentIndex = 0;
            }
          });
          return;
        }

        final Map<String, dynamic> data = Map<String, dynamic>.from(rawData);
        final dynamic rawIsAdmin = data['isAdmin'];
        final bool staffAdmin = rawIsAdmin == true ||
            rawIsAdmin?.toString().trim().toLowerCase() == 'true';

        final dynamic rawAllowed = data['allowedScreens'];
        final List<dynamic> allowed =
        rawAllowed is List ? rawAllowed : const [];
        final bool hasAllowedScreens = allowed.any(
              (item) => item != null && item.toString().trim().isNotEmpty,
        );

        setState(() {
          _isStaffSuperAdmin = staffAdmin;
          _hasStaffPermissions = hasAllowedScreens;
          final int activeLength =
          _isAdmin ? 5 : (_hasStaffPermissions ? 5 : 4);
          if (_currentIndex >= activeLength) {
            _currentIndex = 0;
          }
        });
      },
      onError: (e) {
        debugPrint('Error listening to staff_roles: $e');
      },
    );
  }

  late final List<Widget> _customerScreens = [
    const HomeScreen(),
    BlocProvider(
      create: (context) => getIt<OrderCubit>()..fetchOrders(),
      child: const OrdersScreen(),
    ),
    const CartScreen(),
    const ProfileScreen(),
  ];

  late final Widget _staffPermissionsScreen = const StaffPermissionsScreen();

  late final List<Widget> _adminScreens = [
    const HomeScreen(),
    const AiPurchaseScreen(),
    const AdminDashboardScreen(),
    const ManageProductsScreen(),
    BlocProvider(
      create: (context) => getIt<AdminOrdersCubit>(),
      child: const AdminOrdersScreen(),
    ),
  ];

  List<NavKey> get _activeNavKeys {
    if (_isAdmin) return _adminNavKeys;
    if (_hasStaffPermissions) {
      return [
        _customerNavKeys[0],
        _customerNavKeys[1],
        _customerNavKeys[2],
        _staffTabNavKey,
        _customerNavKeys[3],
      ];
    }
    return _customerNavKeys;
  }

  List<Widget> get _activeScreens {
    if (_isAdmin) return _adminScreens;
    if (_hasStaffPermissions) {
      return [
        _customerScreens[0],
        _customerScreens[1],
        _customerScreens[2],
        _staffPermissionsScreen,
        _customerScreens[3],
      ];
    }
    return _customerScreens;
  }

  void _onItemTapped(int index) {
    final currentNavKeys = _activeNavKeys;
    if (index < 0 || index >= currentNavKeys.length) return;

    HapticFeedback.selectionClick();

    if (_currentIndex == index) {
      currentNavKeys[index].currentState?.popUntil((route) => route.isFirst);
    } else {
      setState(() => _currentIndex = index);
    }
  }

  Widget _buildOffstageNavigator(
      int index,
      int safeCurrentIndex,
      Widget screen,
      NavKey key,
      ) {
    return Offstage(
      offstage: safeCurrentIndex != index,
      child: Navigator(
        key: key,
        onGenerateRoute: (routeSettings) {
          return MaterialPageRoute(builder: (context) => screen);
        },
      ),
    );
  }

  Widget _buildCartIconWithBadge(bool isActive, bool isArabic) {
    return BlocBuilder<CartCubit, CartState>(
      builder: (context, state) {
        int badgeCount = 0;
        if (state is CartUpdated) badgeCount = state.totalQuantity;

        return Stack(
          clipBehavior: Clip.none,
          children: [
            Icon(
              Icons.shopping_cart_rounded,
              color: isActive ? appSecondaryColor : Colors.white70,
            ),
            if (badgeCount > 0)
              Positioned(
                right: -6,
                top: -6,
                child: Container(
                  padding: const EdgeInsets.all(4),
                  decoration: const BoxDecoration(
                    color: Colors.red,
                    shape: BoxShape.circle,
                  ),
                  constraints:
                  const BoxConstraints(minWidth: 16, minHeight: 16),
                  child: Text(
                    AppLanguageHelper.formatNumbers(
                      badgeCount.toString(),
                      isArabic,
                    ),
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 10,
                      fontWeight: FontWeight.bold,
                    ),
                    textAlign: TextAlign.center,
                  ),
                ),
              ),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final bool isArabic = context.isArabic;
    final currentNavKeys = _activeNavKeys;
    final currentScreens = _activeScreens;

    final int safeIndex =
    (_currentIndex < 0 || _currentIndex >= currentScreens.length)
        ? 0
        : _currentIndex;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) return;

        final currentNavigator = currentNavKeys[safeIndex].currentState;

        if (currentNavigator != null && currentNavigator.canPop()) {
          currentNavigator.pop();
        } else {
          if (safeIndex != 0) {
            setState(() => _currentIndex = 0);
          } else {
            SystemNavigator.pop();
          }
        }
      },
      child: Directionality(
        textDirection: context.appDirection,
        child: Scaffold(
          backgroundColor: const Color(0xFFF8F9FA),
          body: Stack(
            children: List.generate(currentScreens.length, (index) {
              return _buildOffstageNavigator(
                index,
                safeIndex,
                currentScreens[index],
                currentNavKeys[index],
              );
            }),
          ),
          bottomNavigationBar: Container(
            decoration: BoxDecoration(
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.1),
                  blurRadius: 10,
                  offset: const Offset(0, -2),
                ),
              ],
            ),
            child: BottomNavigationBar(
              currentIndex: safeIndex,
              onTap: _onItemTapped,
              backgroundColor: appPrimaryNavy,
              selectedItemColor: appSecondaryColor,
              unselectedItemColor: Colors.white70,
              selectedLabelStyle: const TextStyle(
                fontFamily: 'Cairo',
                fontWeight: FontWeight.bold,
                fontSize: 11,
              ),
              unselectedLabelStyle: const TextStyle(
                fontFamily: 'Cairo',
                fontWeight: FontWeight.normal,
                fontSize: 10,
              ),
              type: BottomNavigationBarType.fixed,
              items: _isAdmin
                  ? [
                BottomNavigationBarItem(
                  icon: const Icon(Icons.storefront_rounded),
                  label: context.tr('المتجر', 'Store'),
                ),
                BottomNavigationBarItem(
                  icon: const Icon(Icons.document_scanner_rounded),
                  label: context.tr('فاتورة AI ✨', 'AI Invoice ✨'),
                ),
                BottomNavigationBarItem(
                  icon: const Icon(Icons.dashboard_rounded),
                  label: context.tr('اللوحة', 'Dashboard'),
                ),
                BottomNavigationBarItem(
                  icon: const Icon(Icons.inventory_2_rounded),
                  label: context.tr('المخزون', 'Inventory'),
                ),
                BottomNavigationBarItem(
                  icon: const Icon(Icons.local_shipping_rounded),
                  label: context.tr('الطلبات', 'Orders'),
                ),
              ]
                  : [
                BottomNavigationBarItem(
                  icon: const Icon(Icons.home_rounded),
                  label: context.tr('الرئيسية', 'Home'),
                ),
                BottomNavigationBarItem(
                  icon: const Icon(Icons.local_shipping_rounded),
                  label: context.tr('طلباتي', 'Orders'),
                ),
                BottomNavigationBarItem(
                  icon: _buildCartIconWithBadge(
                    safeIndex == 2,
                    isArabic,
                  ),
                  label: context.tr('السلة', 'Cart'),
                ),
                if (_hasStaffPermissions)
                  BottomNavigationBarItem(
                    icon: const Icon(Icons.admin_panel_settings_rounded),
                    label: context.tr('صلاحياتي', 'Access'),
                  ),
                BottomNavigationBarItem(
                  icon: const Icon(Icons.person_rounded),
                  label: context.tr('حسابي', 'Profile'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}