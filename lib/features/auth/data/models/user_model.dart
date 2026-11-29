class UserModel {
  final String uid;
  final String name;
  final String email;
  final String phone; // رقم الموبايل الصافي للعميل (اختياري للتوافق مع الحسابات القديمة)
  final String role; // 👈 بطل القصة النهاردة (customer, admin, accountant, warehouse)

  UserModel({
    required this.uid,
    required this.name,
    required this.email,
    this.phone = '',
    this.role = 'customer', // أي حد بيسجل جديد بياخد دور عميل كافتراضي
  });

  // تحويل البيانات لـ Map عشان تترفع للـ Firestore
  Map<String, dynamic> toMap() {
    return {
      'uid': uid,
      'name': name,
      'email': email,
      'phone': phone,
      'role': role,
      'createdAt': DateTime.now().toIso8601String(),
    };
  }

  // قراءة البيانات من الـ Firestore
  factory UserModel.fromMap(Map<String, dynamic> map, String documentId) {
    return UserModel(
      uid: documentId,
      name: map['name'] ?? '',
      email: map['email'] ?? '',
      phone: map['phone'] ?? '',
      role: map['role'] ?? 'customer',
    );
  }
}