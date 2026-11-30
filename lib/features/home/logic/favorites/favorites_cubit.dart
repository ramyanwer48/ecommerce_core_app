import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import '../../data/models/product_model.dart';
import '../../data/models/favorite_model.dart';
import 'favorites_state.dart';

class FavoritesCubit extends Cubit<FavoritesState> {
  FavoritesCubit() : super(FavoritesInitial());

  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  final FirebaseAuth _auth = FirebaseAuth.instance;

  // لتسلسل التعديلات لكل منتج ومنع تضارب الضغطات السريعة
  final Map<String, bool> _pendingDesiredState = {};
  final Set<String> _syncingProductIds = {};

  double _toDouble(dynamic value) {
    if (value == null) return 0.0;
    if (value is num) return value.toDouble();
    return double.tryParse(value.toString()) ?? 0.0;
  }

  String _resolveProductImage(ProductModel product) {
    return product.images.isNotEmpty ? product.images.first : product.imageUrl;
  }

  // 🔄 جلب المفضلة مع مزامنة البيانات الحية من المخزن
  Future<void> fetchFavorites() async {
    final user = _auth.currentUser;
    if (user == null) {
      if (!isClosed) emit(FavoritesError('يجب تسجيل الدخول لعرض المفضلة'));
      return;
    }

    // لا نطلق FavoritesLoading إذا كانت البيانات محملة مسبقاً لمنع أي وميض (Flash)
    if (state is! FavoritesLoaded) {
      if (!isClosed) emit(FavoritesLoading());
    }

    try {
      final snapshot = await _firestore
          .collection('users')
          .doc(user.uid)
          .collection('favorites')
          .get();

      final List<FavoriteModel> freshFavorites = [];

      for (final doc in snapshot.docs) {
        final favoriteData = doc.data();
        final productId = doc.id;

        final productDoc =
        await _firestore.collection('products').doc(productId).get();

        if (productDoc.exists) {
          final productData = productDoc.data() ?? const <String, dynamic>{};
          freshFavorites.add(
            FavoriteModel(
              productId: productId,
              name: (productData['name'] ?? favoriteData['name'] ?? '')
                  .toString(),
              price: _toDouble(productData['price'] ?? favoriteData['price']),
              imageUrl: (favoriteData['imageUrl'] ?? '').toString(),
              isActive: productData['isActive'] == true ||
                  productData['isActive'] == null,
            ),
          );
        } else {
          freshFavorites.add(
            FavoriteModel(
              productId: productId,
              name: (favoriteData['name'] ?? '').toString(),
              price: _toDouble(favoriteData['price']),
              imageUrl: (favoriteData['imageUrl'] ?? '').toString(),
              isActive: false,
            ),
          );
        }
      }

      if (isClosed) return;
      final favoriteIds = freshFavorites.map((e) => e.productId).toList();
      emit(FavoritesLoaded(freshFavorites, favoriteIds));
    } catch (e) {
      if (!isClosed) {
        emit(FavoritesError('حدث خطأ أثناء جلب المفضلة: $e'));
      }
    }
  }

  // ⚡ إضافة أو إزالة منتج من المفضلة فورياً مع مزامنة ذرية (Transaction) ضد تضارب الضغطات السريعة
  Future<void> toggleFavorite(ProductModel product) async {
    final user = _auth.currentUser;
    if (user == null) {
      if (!isClosed) {
        emit(FavoritesError('يجب تسجيل الدخول لإضافة المنتجات للمفضلة'));
      }
      return;
    }

    final List<FavoriteModel> currentFavorites = state is FavoritesLoaded
        ? List<FavoriteModel>.from((state as FavoritesLoaded).favoriteProducts)
        : [];
    final List<String> currentIds = state is FavoritesLoaded
        ? List<String>.from((state as FavoritesLoaded).favoriteIds)
        : [];

    final bool isAlreadyFavorite = currentIds.contains(product.id);
    final bool shouldAdd = !isAlreadyFavorite;
    final String imageUrl = _resolveProductImage(product);

    if (shouldAdd) {
      currentIds.add(product.id);
      currentFavorites.add(
        FavoriteModel(
          productId: product.id,
          name: product.name,
          price: product.price,
          imageUrl: imageUrl,
          isActive: true,
        ),
      );
    } else {
      currentIds.remove(product.id);
      currentFavorites
          .removeWhere((element) => element.productId == product.id);
    }

    // تحديث الواجهة فوراً بدون Loading أو فلاش
    if (!isClosed) {
      emit(FavoritesLoaded(currentFavorites, currentIds));
    }

    // تسجيل آخر حالة مطلوبة لهذا المنتج
    _pendingDesiredState[product.id] = shouldAdd;

    // إذا كان هناك طلب مزامنة نشط لنفس المنتج، سيلتقط الحالة الأحدث تلقائياً بعد انتهائه
    if (_syncingProductIds.contains(product.id)) {
      return;
    }

    _syncingProductIds.add(product.id);
    try {
      final docRef = _firestore
          .collection('users')
          .doc(user.uid)
          .collection('favorites')
          .doc(product.id);

      while (_pendingDesiredState.containsKey(product.id)) {
        final bool targetState = _pendingDesiredState.remove(product.id)!;

        await _firestore.runTransaction((tx) async {
          final snapshot = await tx.get(docRef);

          if (targetState) {
            if (!snapshot.exists) {
              final favoriteItem = FavoriteModel(
                productId: product.id,
                name: product.name,
                price: product.price,
                imageUrl: imageUrl,
                isActive: true,
              );
              tx.set(docRef, favoriteItem.toJson());
            }
          } else {
            if (snapshot.exists) {
              tx.delete(docRef);
            }
          }
        });
      }
    } catch (e) {
      _pendingDesiredState.remove(product.id);
      // في حالة حدوث خطأ في الشبكة نعيد مزامنة القائمة الحقيقية من السيرفر
      await fetchFavorites();
    } finally {
      _syncingProductIds.remove(product.id);
    }
  }
}