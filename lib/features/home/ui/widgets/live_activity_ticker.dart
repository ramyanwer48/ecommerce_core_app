import 'dart:async';
import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../../../../core/localization/locale_cubit.dart';

class _TickerEntry {
  final String type; // announcement, order_delivered, order_new, review, coupon, welcome
  final String textAr;
  final String textEn;
  final String badgeAr;
  final String badgeEn;

  const _TickerEntry({
    required this.type,
    required this.textAr,
    required this.textEn,
    required this.badgeAr,
    required this.badgeEn,
  });
}

class LiveActivityTicker extends StatefulWidget {
  const LiveActivityTicker({super.key});

  @override
  State<LiveActivityTicker> createState() => _LiveActivityTickerState();
}

class _LiveActivityTickerState extends State<LiveActivityTicker> {
  List<_TickerEntry> _entries = [];
  bool _isTickerEnabled = true;

  int _currentIndex = 0;
  final ScrollController _scrollController = ScrollController();
  bool _isScrollingActive = false;
  final Color brandOrange = const Color(0xFFFF9F0A);
  final Color primaryNavy = const Color(0xFF0D1B2A);

  StreamSubscription<DocumentSnapshot>? _settingsSub;
  StreamSubscription<QuerySnapshot>? _ordersSub;

  String _customAnnouncement = '';
  String _customAnnouncementEn = '';
  bool _showOrders = true;
  bool _showReviews = true;
  bool _showCoupons = true;

  List<_TickerEntry> _orderEntries = [];
  List<_TickerEntry> _reviewEntries = [];
  List<_TickerEntry> _couponEntries = [];

  @override
  void initState() {
    super.initState();
    _initRealtimeFeeds();
    _startScrolling();
  }

  void _initRealtimeFeeds() {
    // 1. الاستماع اللحظي لإعدادات الشريط من لوحة تحكم الأدمن (settings/ticker_settings)
    _settingsSub = FirebaseFirestore.instance
        .collection('settings')
        .doc('ticker_settings')
        .snapshots()
        .listen((doc) {
      if (doc.exists && doc.data() != null) {
        final data = doc.data()!;
        _isTickerEnabled = data['isEnabled'] ?? true;
        _customAnnouncement = (data['customAnnouncement'] ?? '').toString().trim();
        _customAnnouncementEn = (data['customAnnouncementEn'] ?? '').toString().trim();
        _showOrders = data['showOrders'] ?? true;
        _showReviews = data['showReviews'] ?? true;
        _showCoupons = data['showCoupons'] ?? true;
      } else {
        _isTickerEnabled = true;
        _customAnnouncement = '';
        _customAnnouncementEn = '';
        _showOrders = true;
        _showReviews = true;
        _showCoupons = true;
      }
      _rebuildCombinedFeed();
    }, onError: (_) {});

    // 2. الاستماع اللحظي لأحدث الطلبات الحقيقية من جدول orders
    _ordersSub = FirebaseFirestore.instance
        .collection('orders')
        .orderBy('createdAt', descending: true)
        .limit(5)
        .snapshots()
        .listen((snapshot) {
      List<_TickerEntry> tempOrders = [];

      for (var doc in snapshot.docs) {
        final data = doc.data();
        final shipping = data['shippingAddress'] as Map<String, dynamic>?;

        String rawName = (shipping?['fullName'] ?? data['customerName'] ?? '').toString().trim();
        String firstNameAr = (rawName.isEmpty || rawName == 'عميل') ? 'أحد عملائنا' : rawName.split(' ').first;
        String firstNameEn = (rawName.isEmpty || rawName == 'عميل') ? 'A customer' : rawName.split(' ').first;

        String rawAddress = (shipping?['address'] ?? data['address'] ?? '').toString().trim();
        String cityAr = rawAddress.contains('-')
            ? rawAddress.split('-').first.trim()
            : (rawAddress.isNotEmpty ? rawAddress : 'مصر');
        String cityEn = rawAddress.contains('-')
            ? rawAddress.split('-').first.trim()
            : (rawAddress.isNotEmpty ? rawAddress : 'Egypt');

        String productName = '';
        if (data['items'] is List && (data['items'] as List).isNotEmpty) {
          final firstItem = (data['items'] as List).first;
          if (firstItem is Map && firstItem['name'] != null) {
            productName = firstItem['name'].toString();
          }
        }

        String status = (data['status'] ?? 'Pending').toString().toLowerCase();
        String productPart = productName.isNotEmpty ? ' ($productName)' : '';

        if (status == 'delivered' || status == 'completed') {
          tempOrders.add(
            _TickerEntry(
              type: 'order_delivered',
              textAr: '✅ تم توصيل واستلام طلب العميل ($firstNameAr)$productPart في محافظة $cityAr بنجاح!',
              textEn: '✅ Order for ($firstNameEn)$productPart in $cityEn has been delivered successfully!',
              badgeAr: 'تم التسليم',
              badgeEn: 'Delivered',
            ),
          );
        } else {
          tempOrders.add(
            _TickerEntry(
              type: 'order_new',
              textAr: '🛒 قام العميل ($firstNameAr) من محافظة $cityAr بطلب$productPart الآن!',
              textEn: '🛒 ($firstNameEn) from $cityEn just ordered$productPart!',
              badgeAr: 'طلب جديد',
              badgeEn: 'New Order',
            ),
          );
        }
      }

      _orderEntries = tempOrders;
      _rebuildCombinedFeed();
    }, onError: (_) {});

    // 3. سحب التقييمات الحقيقية من Sub-collection (reviews) داخل products
    _fetchRealReviews();

    // 4. سحب الكوبونات النشطة من جدول coupons
    _fetchActiveCoupons();
  }

  Future<void> _fetchRealReviews() async {
    try {
      final productsSnap = await FirebaseFirestore.instance
          .collection('products')
          .limit(15)
          .get();

      List<_TickerEntry> tempReviews = [];

      for (var productDoc in productsSnap.docs) {
        final productData = productDoc.data();
        final String productNameAr = (productData['nameAr'] ?? '').toString().trim().isNotEmpty
            ? productData['nameAr'].toString().trim()
            : (productData['name'] ?? '').toString().trim();
        final String productNameEn = (productData['nameEn'] ?? '').toString().trim().isNotEmpty
            ? productData['nameEn'].toString().trim()
            : (productData['name'] ?? '').toString().trim();

        final reviewsSnap = await productDoc.reference
            .collection('reviews')
            .limit(3)
            .get();

        for (var revDoc in reviewsSnap.docs) {
          final data = revDoc.data();
          final String comment = (data['comment'] ?? '').toString().trim();
          final double rating = double.tryParse((data['rating'] ?? '5').toString()) ?? 5.0;
          String rawUserName = (data['userName'] ?? '').toString().trim();
          String userNameAr = rawUserName.isEmpty ? 'عميل موثق' : rawUserName.split(' ').first;
          String userNameEn = rawUserName.isEmpty ? 'Verified Buyer' : rawUserName.split(' ').first;

          if (comment.isNotEmpty) {
            String prodLabelAr = productNameAr.isNotEmpty ? ' على ($productNameAr)' : '';
            String prodLabelEn = productNameEn.isNotEmpty ? ' on ($productNameEn)' : '';
            tempReviews.add(
              _TickerEntry(
                type: 'review',
                textAr: '⭐ تقييم (${rating.toStringAsFixed(1)}/5) من $userNameAr$prodLabelAr: "$comment"',
                textEn: '⭐ (${rating.toStringAsFixed(1)}/5) review from $userNameEn$prodLabelEn: "$comment"',
                badgeAr: 'تقييم عميل',
                badgeEn: 'Review',
              ),
            );
          }
        }
      }

      _reviewEntries = tempReviews;
      _rebuildCombinedFeed();
    } catch (e) {
      debugPrint('Error fetching reviews for ticker: $e');
    }
  }

  Future<void> _fetchActiveCoupons() async {
    try {
      final couponsSnap = await FirebaseFirestore.instance
          .collection('coupons')
          .where('isActive', isEqualTo: true)
          .limit(3)
          .get();

      List<_TickerEntry> tempCoupons = [];

      for (var doc in couponsSnap.docs) {
        final data = doc.data();
        String code = (data['code'] ?? '').toString().trim();
        String discount = (data['discountPercentage'] ?? '').toString().trim();
        if (code.isNotEmpty) {
          tempCoupons.add(
            _TickerEntry(
              type: 'coupon',
              textAr: '🎁 استخدم كود الخصم ($code) الآن واحصل على تخفيض $discount% على طلبك القادم!',
              textEn: '🎁 Use promo code ($code) now and get $discount% off your next order!',
              badgeAr: 'كوبون خصم',
              badgeEn: 'Promo Code',
            ),
          );
        }
      }

      _couponEntries = tempCoupons;
      _rebuildCombinedFeed();
    } catch (_) {}
  }

  void _rebuildCombinedFeed() {
    if (!mounted) return;

    List<_TickerEntry> combined = [];

    if (_customAnnouncement.isNotEmpty || _customAnnouncementEn.isNotEmpty) {
      combined.add(
        _TickerEntry(
          type: 'announcement',
          textAr: '📢 ${_customAnnouncement.isNotEmpty ? _customAnnouncement : _customAnnouncementEn}',
          textEn: '📢 ${_customAnnouncementEn.isNotEmpty ? _customAnnouncementEn : _customAnnouncement}',
          badgeAr: 'إعلان هام',
          badgeEn: 'Announcement',
        ),
      );
    }

    if (_showOrders && _orderEntries.isNotEmpty) {
      combined.addAll(_orderEntries);
    }

    if (_showReviews && _reviewEntries.isNotEmpty) {
      combined.addAll(_reviewEntries);
    }

    if (_showCoupons && _couponEntries.isNotEmpty) {
      combined.addAll(_couponEntries);
    }

    if (combined.isEmpty) {
      combined = const [
        _TickerEntry(
          type: 'welcome',
          textAr: '🔥 أهلاً بك في متجرنا.. تصفح أحدث المنتجات والعروض الحصرية الآن!',
          textEn: '🔥 Welcome to our store.. Browse the latest products and exclusive deals now!',
          badgeAr: 'أهلاً بك',
          badgeEn: 'Welcome',
        ),
      ];
    }

    setState(() {
      _entries = combined;
      if (_currentIndex >= _entries.length) {
        _currentIndex = 0;
      }
    });
  }

  void _startScrolling() {
    if (_isScrollingActive) return;
    _isScrollingActive = true;

    Future.doWhile(() async {
      await Future.delayed(const Duration(milliseconds: 800));
      if (!mounted) {
        _isScrollingActive = false;
        return false;
      }

      if (_entries.isEmpty) return true;

      if (_scrollController.hasClients) {
        final maxScroll = _scrollController.position.maxScrollExtent;
        if (maxScroll > 0) {
          final int durationSeconds = (maxScroll / 35).clamp(4, 12).toInt();
          await _scrollController.animateTo(
            maxScroll,
            duration: Duration(seconds: durationSeconds),
            curve: Curves.linear,
          );
          await Future.delayed(const Duration(milliseconds: 900));
        } else {
          await Future.delayed(const Duration(seconds: 4));
        }

        if (!mounted) {
          _isScrollingActive = false;
          return false;
        }

        if (_entries.isNotEmpty) {
          setState(() {
            _currentIndex = (_currentIndex + 1) % _entries.length;
          });
          if (_scrollController.hasClients) {
            _scrollController.jumpTo(0);
          }
        }
      }
      return true;
    });
  }

  @override
  void dispose() {
    _settingsSub?.cancel();
    _ordersSub?.cancel();
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_isTickerEnabled || _entries.isEmpty) return const SizedBox.shrink();

    final bool isArabic = context.isArabic;
    final int safeIndex = _currentIndex % _entries.length;
    final _TickerEntry entry = _entries[safeIndex];
    final String currentText = isArabic ? entry.textAr : entry.textEn;
    final String currentBadge = isArabic ? entry.badgeAr : entry.badgeEn;

    Color dynamicColor = brandOrange;
    if (entry.type == 'order_new' || entry.type == 'order_delivered') {
      dynamicColor = const Color(0xFF0056D2);
    } else if (entry.type == 'coupon') {
      dynamicColor = const Color(0xFF2E7D32);
    } else if (entry.type == 'review') {
      dynamicColor = const Color(0xFFD97706);
    } else if (entry.type == 'announcement') {
      dynamicColor = Colors.red.shade600;
    }

    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            primaryNavy,
            const Color(0xFF1B263B),
          ],
          begin: isArabic ? Alignment.centerRight : Alignment.centerLeft,
          end: isArabic ? Alignment.centerLeft : Alignment.centerRight,
        ),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: dynamicColor, width: 1.8),
        boxShadow: [
          BoxShadow(
            color: dynamicColor.withValues(alpha: 0.3),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Directionality(
        textDirection: context.appDirection,
        child: Row(
          children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 500),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: dynamicColor,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.campaign_rounded,
                    color: Colors.white,
                    size: 16,
                  ),
                  const SizedBox(width: 4),
                  Text(
                    currentBadge,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                      fontFamily: 'Cairo',
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: SizedBox(
                height: 26,
                child: ListView(
                  controller: _scrollController,
                  scrollDirection: Axis.horizontal,
                  physics: const NeverScrollableScrollPhysics(),
                  children: [
                    Center(
                      child: Text(
                        currentText,
                        style: const TextStyle(
                          color: Colors.white,
                          fontFamily: 'Cairo',
                          fontSize: 13.5,
                          fontWeight: FontWeight.bold,
                          letterSpacing: 0.3,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 10),
            Container(
              width: 10,
              height: 10,
              decoration: BoxDecoration(
                color: dynamicColor,
                shape: BoxShape.circle,
              ),
            ),
          ],
        ),
      ),
    );
  }
}