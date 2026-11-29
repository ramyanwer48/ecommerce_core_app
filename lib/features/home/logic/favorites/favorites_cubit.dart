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

  // 🔄 جلب المفضلة مع مزامنة البيانات الحية من المخزن
  Future<void> fetchFavorites() async {
    final user = _auth.currentUser;
    if (user == null) {
      emit(FavoritesError('يجب تسجيل الدخول لعرض المفضلة'));
      return;
    }

    // ملاحظة: لا نقوم بعمل emit(FavoritesLoading()) إذا كانت البيانات محملة مسبقاً لمنع أي وميض (Flash)
    if (state is! FavoritesLoaded) {
      emit(FavoritesLoading());
    }

    try {
      final snapshot = await _firestore
          .collection('users')
          .doc(user.uid)
          .collection('favorites')
          .get();

      List<FavoriteModel> freshFavorites = [];

      for (var doc in snapshot.docs) {
        final favoriteData = doc.data();
        final productId = doc.id;

        final productDoc = await _firestore.collection('products').doc(productId).get();

        if (productDoc.exists) {
          final productData = productDoc.data()!;
          freshFavorites.add(
              FavoriteModel(
                productId: productId,
                name: productData['name'] ?? favoriteData['name'],
                price: (productData['price'] ?? favoriteData['price']).toDouble(),
                imageUrl: favoriteData['imageUrl'],
                isActive: productData['isActive'] ?? true,
              )
          );
        } else {
          freshFavorites.add(
              FavoriteModel(
                productId: productId,
                name: favoriteData['name'],
                price: favoriteData['price'].toDouble(),
                imageUrl: favoriteData['imageUrl'],
                isActive: false,
              )
          );
        }
      }

      final favoriteIds = freshFavorites.map((e) => e.productId).toList();
      emit(FavoritesLoaded(freshFavorites, favoriteIds));
    } catch (e) {
      emit(FavoritesError('حدث خطأ أثناء جلب المفضلة: $e'));
    }
  }

  // ⚡ إضافة أو إزالة منتج من المفضلة فورياً (Optimistic UI Update) لمنع أي تأخير أو فلاش
  // ⚡ إضافة أو إزالة منتج من المفضلة فورياً (Optimistic UI Update) لمنع أي تأخير أو فلاش
  Future<void> toggleFavorite(ProductModel product) async {
    final user = _auth.currentUser;
    if (user == null) {
      emit(FavoritesError('يجب تسجيل الدخول لإضافة المنتجات للمفضلة'));
      return;
    }

    // 1. الاحتفاظ بالحالة الحالية لتحديث الواجهة فوراً (أو البدء بقائمة فارغة إذا لم تكن محملة بعد)
    final List<FavoriteModel> currentFavorites = state is FavoritesLoaded
        ? List<FavoriteModel>.from((state as FavoritesLoaded).favoriteProducts)
        : [];
    final List<String> currentIds = state is FavoritesLoaded
        ? List<String>.from((state as FavoritesLoaded).favoriteIds)
        : [];

    final bool isAlreadyFavorite = currentIds.contains(product.id);

    if (isAlreadyFavorite) {
      currentIds.remove(product.id);
      currentFavorites.removeWhere((element) => element.productId == product.id);
    } else {
      currentIds.add(product.id);
      final imageUrl = (product.images != null && product.images!.isNotEmpty)
          ? product.images!.first
          : product.imageUrl;
      currentFavorites.add(
        FavoriteModel(
          productId: product.id,
          name: product.name,
          price: product.price,
          imageUrl: imageUrl,
          isActive: true,
        ),
      );
    }

    // 🚀 تحديث الواجهة فوراً (فقط للزر والكارد الخاص بيه من غير أي Loading أو فلاش)
    emit(FavoritesLoaded(currentFavorites, currentIds));

    // 2. تنفيذ التعديل في الخلفية مع فايرستور بصمت
    try {
      final docRef = _firestore
          .collection('users')
          .doc(user.uid)
          .collection('favorites')
          .doc(product.id);

      final docSnapshot = await docRef.get();

      if (docSnapshot.exists) {
        await docRef.delete();
      } else {
        final imageUrl = (product.images != null && product.images!.isNotEmpty)
            ? product.images!.first
            : product.imageUrl;
        final favoriteItem = FavoriteModel(
          productId: product.id,
          name: product.name,
          price: product.price,
          imageUrl: imageUrl,
          isActive: true,
        );
        await docRef.set(favoriteItem.toJson());
      }
    } catch (e) {
      // في حالة حدوث خطأ فادح في الشبكة، نعيد مزامنة القائمة الحقيقية
      await fetchFavorites();
    }
  }
}