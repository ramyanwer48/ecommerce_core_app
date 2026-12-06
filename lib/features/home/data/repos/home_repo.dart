import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:ecommerce_core_app/features/on_demand/data/models/on_demand_config_model.dart';
import 'package:ecommerce_core_app/features/on_demand/data/models/on_demand_product_model.dart';
import 'package:ecommerce_core_app/features/on_demand/data/repos/on_demand_core_repo.dart';
import '../models/product_model.dart';
import '../models/category_model.dart';

class HomeRepo {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;

  Future<OnDemandConfigModel> _getOnDemandConfigSafe() async {
    try {
      final snap = await _firestore
          .collection(OnDemandCollections.settings)
          .doc(OnDemandCollections.mainConfigDoc)
          .get();
      if (!snap.exists || snap.data() == null) {
        return OnDemandConfigModel.defaults();
      }
      return OnDemandConfigModel.fromJson(snap.data()!);
    } catch (_) {
      return OnDemandConfigModel.defaults();
    }
  }

  Future<List<OnDemandProductModel>> _getActiveOnDemandRaw(
      OnDemandConfigModel config,
      ) async {
    if (!config.isModuleEnabled || !config.showOnDemandInHome) {
      return const [];
    }
    try {
      final snap = await _firestore
          .collection(OnDemandCollections.products)
          .where('isActive', isEqualTo: true)
          .where('isArchived', isEqualTo: false)
          .where('isFrozen', isEqualTo: false)
          .get();

      return snap.docs
          .map((d) => OnDemandProductModel.fromJson(d.data(), d.id))
          .where((p) => p.isOrderable(config))
          .toList();
    } catch (_) {
      return const [];
    }
  }

  /// جلب الأقسام من Firestore مع دمج أقسام منتجات التوريد النشطة تلقائياً حسب الإعدادات
  Future<List<CategoryModel>> getCategories() async {
    final snapshot = await _firestore.collection('categories').get();

    final List<CategoryModel> categories = snapshot.docs.map((doc) {
      final Map<String, dynamic> data = Map<String, dynamic>.from(doc.data());
      data['name'] = data['name'] ?? doc.id;
      return CategoryModel.fromJson(data, doc.id);
    }).toList();

    final config = await _getOnDemandConfigSafe();
    if (config.isModuleEnabled &&
        config.showOnDemandInHome &&
        config.mergeOnDemandCategoriesInHome) {
      final onDemandItems = await _getActiveOnDemandRaw(config);
      final existingNames =
      categories.map((c) => c.name.trim().toLowerCase()).toSet();

      int extraOrder = categories.length + 10;
      for (final item in onDemandItems) {
        final catName = item.category.trim();
        if (catName.isEmpty ||
            catName == 'Uncategorized' ||
            existingNames.contains(catName.toLowerCase())) {
          continue;
        }
        existingNames.add(catName.toLowerCase());
        categories.add(
          CategoryModel(
            id: 'od_cat_${catName.toLowerCase().replaceAll(RegExp(r'\s+'), '_')}',
            name: catName,
            nameAr: catName,
            nameEn: catName,
            imageUrl: '',
            isActive: true,
            orderIndex: extraOrder++,
          ),
        );
      }
    }

    return categories;
  }

  /// جلب المنتجات العادية + دمج منتجات التوريد والأمانة المعتمدة تلقائياً
  Future<List<ProductModel>> getProducts() async {
    try {
      final results = await Future.wait([
        _firestore
            .collection('products')
            .where('isActive', isEqualTo: true)
            .get(),
        _getOnDemandConfigSafe(),
      ]);

      final QuerySnapshot snapshot = results[0] as QuerySnapshot;
      final OnDemandConfigModel config = results[1] as OnDemandConfigModel;

      final List<ProductModel> products = snapshot.docs.map((doc) {
        return ProductModel.fromJson(
          doc.data() as Map<String, dynamic>,
          doc.id,
        );
      }).toList();

      final onDemandRaw = await _getActiveOnDemandRaw(config);
      if (onDemandRaw.isNotEmpty) {
        final existingIds = products.map((p) => p.id).toSet();
        for (final odItem in onDemandRaw) {
          if (existingIds.contains(odItem.id)) continue;
          products.add(odItem.toStoreProductModel(config));
        }
      }

      // ترتيب الأحدث أولاً ليظهر كل منتج معتمد جديد في صدارة "وصل حديثاً"
      products.sort((a, b) {
        final aDate = a.updatedAt ?? DateTime.fromMillisecondsSinceEpoch(0);
        final bDate = b.updatedAt ?? DateTime.fromMillisecondsSinceEpoch(0);
        return bDate.compareTo(aDate);
      });

      return products;
    } catch (e) {
      throw Exception('فشل في جلب المنتجات: $e');
    }
  }
}