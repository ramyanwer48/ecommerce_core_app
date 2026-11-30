import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_app_check/firebase_app_check.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'core/theming/colors.dart';
import 'core/services/app_update_service.dart';
import 'core/localization/locale_cubit.dart';
import 'firebase_options.dart';
import 'core/routing/app_router.dart';
import 'core/routing/routes.dart';
import 'core/di/dependency_injection.dart';
import 'features/home/logic/favorites/favorites_cubit.dart';
import 'features/cart/logic/cart_cubit.dart';

Timer? _notificationNavTimer;

@pragma('vm:entry-point')
Future<void> _firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
}

Future<void> _saveFCMTokenToFirestore(String token) async {
  try {
    final user = FirebaseAuth.instance.currentUser;
    if (user != null) {
      await FirebaseFirestore.instance.collection('users').doc(user.uid).set({
        'fcmToken': token,
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
    }
  } catch (_) {}
}

Future<void> _ensureTopicSubscription() async {
  try {
    final token = await FirebaseMessaging.instance.getToken();
    if (token != null) {
      await _saveFCMTokenToFirestore(token);
      await FirebaseMessaging.instance.subscribeToTopic('app_updates');
      debugPrint('✅ Subscribed to app_updates with token');
    }
  } catch (e) {
    debugPrint('⚠️ Topic subscription retry needed: $e');
  }
}

void _showForegroundBanner(RemoteMessage message) {
  final notification = message.notification;
  if (notification == null) return;

  final overlay =
      AppRouter.router.routerDelegate.navigatorKey.currentState?.overlay;
  if (overlay == null) return;

  late OverlayEntry entry;
  bool isRemoved = false;

  void removeEntry() {
    if (!isRemoved) {
      isRemoved = true;
      if (entry.mounted) {
        entry.remove();
      }
    }
  }

  final bool isArabic = LocaleCubit.currentIsArabic;

  entry = OverlayEntry(
    builder: (context) => Positioned(
      top: MediaQuery.of(context).padding.top + 10,
      left: 14,
      right: 14,
      child: Material(
        color: Colors.transparent,
        child: Directionality(
          textDirection: isArabic ? TextDirection.rtl : TextDirection.ltr,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(
              color: const Color(0xFF0B1E3F),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: const Color(0xFFFF9F0A),
                width: 1.6,
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.45),
                  blurRadius: 18,
                  offset: const Offset(0, 6),
                ),
              ],
            ),
            child: Row(
              children: [
                Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    color: const Color(0xFFFF9F0A).withValues(alpha: 0.16),
                    shape: BoxShape.circle,
                    border: Border.all(color: const Color(0xFFFF9F0A)),
                  ),
                  child: const Icon(
                    Icons.notifications_active_rounded,
                    color: Color(0xFFFF9F0A),
                    size: 22,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        notification.title ??
                            (isArabic ? 'إشعار جديد' : 'New Notification'),
                        style: const TextStyle(
                          color: Color(0xFFFF9F0A),
                          fontSize: 13.5,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      if ((notification.body ?? '').isNotEmpty) ...[
                        const SizedBox(height: 3),
                        Text(
                          notification.body!,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 12.5,
                            height: 1.35,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                IconButton(
                  onPressed: removeEntry,
                  icon: const Icon(
                    Icons.close_rounded,
                    color: Colors.white70,
                    size: 20,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );

  overlay.insert(entry);
  Future.delayed(const Duration(seconds: 6), removeEntry);
}

void _handleNotificationClick(RemoteMessage message) {
  final data = message.data;

  if (data.containsKey('type') && data['type'] == 'order_update') {
    _notificationNavTimer?.cancel();
    int attempts = 0;

    _notificationNavTimer = Timer.periodic(
      const Duration(milliseconds: 300),
          (timer) {
        attempts++;
        if (attempts > 30) {
          timer.cancel();
          return;
        }

        final currentPath = AppRouter
            .router.routerDelegate.currentConfiguration.uri
            .toString();

        if (currentPath == Routes.home) {
          timer.cancel();
          AppRouter.router.push(Routes.orders);
        } else if (currentPath == Routes.login ||
            currentPath == Routes.orders) {
          timer.cancel();
        }
      },
    );
  }
}

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  await Firebase.initializeApp(
    options: DefaultFirebaseOptions.currentPlatform,
  );

  // ---------- تفعيل حماية Firebase App Check ----------
  await FirebaseAppCheck.instance.activate(
    androidProvider:
    kReleaseMode ? AndroidProvider.playIntegrity : AndroidProvider.debug,
    appleProvider:
    kReleaseMode ? AppleProvider.appAttest : AppleProvider.debug,
  );
  // ----------------------------------------------------

  FirebaseMessaging.onBackgroundMessage(_firebaseMessagingBackgroundHandler);

  await FirebaseMessaging.instance.requestPermission(
    alert: true,
    badge: true,
    sound: true,
  );

  await FirebaseMessaging.instance.setForegroundNotificationPresentationOptions(
    alert: true,
    badge: true,
    sound: true,
  );

  // 🌟 ضمان الاشتراك في قناة التحديثات بعد جاهزية التوكن وعند تحديثه أو تسجيل الدخول
  unawaited(_ensureTopicSubscription());

  FirebaseMessaging.instance.onTokenRefresh.listen((newToken) async {
    await _saveFCMTokenToFirestore(newToken);
    await FirebaseMessaging.instance.subscribeToTopic('app_updates');
  });

  FirebaseAuth.instance.authStateChanges().listen((user) {
    if (user != null) {
      Future.delayed(const Duration(seconds: 1), _ensureTopicSubscription);
    }
  });

  // 🌟 إظهار بانر مرئي فوري عند وصول الإشعار أثناء فتح التطبيق
  FirebaseMessaging.onMessage.listen((RemoteMessage message) {
    _showForegroundBanner(message);
  });

  FirebaseMessaging.onMessageOpenedApp.listen((RemoteMessage message) {
    _handleNotificationClick(message);
  });

  final RemoteMessage? initialMessage =
  await FirebaseMessaging.instance.getInitialMessage();
  if (initialMessage != null) {
    Future.delayed(const Duration(milliseconds: 500), () {
      _handleNotificationClick(initialMessage);
    });
  }

  await setupGetIt();

  runApp(const EcommerceApp());
}

class EcommerceApp extends StatefulWidget {
  const EcommerceApp({super.key});

  @override
  State<EcommerceApp> createState() => _EcommerceAppState();
}

class _EcommerceAppState extends State<EcommerceApp> {
  Timer? _updateTimer;
  Timer? _updateDelayTimer;

  @override
  void initState() {
    super.initState();
    _checkUpdateWhenReady();
  }

  @override
  void dispose() {
    _updateTimer?.cancel();
    _updateDelayTimer?.cancel();
    super.dispose();
  }

  void _checkUpdateWhenReady() {
    _updateTimer?.cancel();
    _updateDelayTimer?.cancel();

    int attempts = 0;
    int loginStableTicks = 0;

    _updateTimer = Timer.periodic(const Duration(milliseconds: 500), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }

      attempts++;
      if (attempts > 24) {
        timer.cancel();
        return;
      }

      final currentPath = AppRouter
          .router.routerDelegate.currentConfiguration.uri
          .toString();
      final currentUser = FirebaseAuth.instance.currentUser;

      // إذا كان المستخدم مسجلاً للدخول، ننتظر حتى يصل فعلياً إلى الشاشة الرئيسية
      if (currentUser != null && currentPath == Routes.home) {
        timer.cancel();
        _updateDelayTimer?.cancel();
        _updateDelayTimer = Timer(const Duration(milliseconds: 600), () {
          if (!mounted) return;
          final navContext =
              AppRouter.router.routerDelegate.navigatorKey.currentContext;
          if (navContext != null && navContext.mounted) {
            AppUpdateService.checkForUpdate(navContext);
          }
        });
        return;
      }

      // إذا لم يكن مسجلاً للدخول، نتأكد من استقراره في شاشة تسجيل الدخول لمدة ثانيتين
      if (currentUser == null && currentPath == Routes.login) {
        loginStableTicks++;
        if (loginStableTicks >= 4) {
          timer.cancel();
          final navContext =
              AppRouter.router.routerDelegate.navigatorKey.currentContext;
          if (navContext != null && navContext.mounted) {
            AppUpdateService.checkForUpdate(navContext);
          }
        }
      } else {
        loginStableTicks = 0;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return MultiBlocProvider(
      providers: [
        BlocProvider<LocaleCubit>.value(
          value: getIt<LocaleCubit>(),
        ),
        BlocProvider(
          create: (context) => getIt<FavoritesCubit>()..fetchFavorites(),
        ),
        BlocProvider(
          create: (context) => getIt<CartCubit>(),
        ),
      ],
      child: BlocBuilder<LocaleCubit, Locale>(
        builder: (context, locale) {
          final isArabic = locale.languageCode == 'ar';
          return MaterialApp.router(
            title: 'RAMY STORE',
            debugShowCheckedModeBanner: false,
            locale: locale,
            routerConfig: AppRouter.router,
            builder: (context, child) {
              return Directionality(
                textDirection: isArabic ? TextDirection.rtl : TextDirection.ltr,
                child: child ?? const SizedBox.shrink(),
              );
            },
            theme: ThemeData(
              scaffoldBackgroundColor: ColorsManager.mainDarkBlue,
              appBarTheme: const AppBarTheme(
                backgroundColor: ColorsManager.mainDarkBlue,
                elevation: 0,
                iconTheme: IconThemeData(color: ColorsManager.white),
              ),
              fontFamily: 'Cairo',
            ),
          );
        },
      ),
    );
  }
}