import 'dart:io';
import 'dart:math';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:image/image.dart' as img;

class _ImageCompressParams {
  final Uint8List rawBytes;
  final int maxDimension;
  final int quality;
  final int maxOutputBytes;

  const _ImageCompressParams({
    required this.rawBytes,
    required this.maxDimension,
    required this.quality,
    required this.maxOutputBytes,
  });
}

/// نتيجة ضغط الصورة مع بصمتها البصرية (64-bit dHash) لكشف الصور المتطابقة بصرياً
class CompressedImageResult {
  final Uint8List jpegBytes;
  final String visualHash;

  const CompressedImageResult({
    required this.jpegBytes,
    required this.visualHash,
  });
}

/// حساب البصمة البصرية (dHash 64-bit) لصورة بعد تصحيح اتجاهها
String _computeVisualDHash(img.Image processed) {
  final img.Image tiny = img.copyResize(
    processed,
    width: 9,
    height: 8,
    interpolation: img.Interpolation.linear,
  );
  final img.Image gray = img.grayscale(tiny);

  int high32 = 0;
  int low32 = 0;
  int bitIdx = 0;

  for (int y = 0; y < 8; y++) {
    for (int x = 0; x < 8; x++) {
      final num left = gray.getPixel(x, y).r;
      final num right = gray.getPixel(x + 1, y).r;
      final int bit = left > right ? 1 : 0;
      if (bitIdx < 32) {
        high32 = ((high32 << 1) | bit) & 0xFFFFFFFF;
      } else {
        low32 = ((low32 << 1) | bit) & 0xFFFFFFFF;
      }
      bitIdx++;
    }
  }

  return '${high32.toRadixString(16).padLeft(8, '0')}${low32.toRadixString(16).padLeft(8, '0')}';
}

/// ضغط الصورة وتحويلها لـ JPEG وحساب بصمتها البصرية داخل Isolate خلفي
CompressedImageResult _compressAndHashInIsolate(_ImageCompressParams params) {
  final img.Image? decoded = img.decodeImage(params.rawBytes);
  if (decoded == null) {
    throw const FormatException('صيغة الصورة غير صالحة أو غير مدعومة');
  }

  img.Image processed = img.bakeOrientation(decoded);

  // دمج الخلفية الشفافة قبل البصمة والضغط لضمان ثبات النتائج
  if (processed.hasAlpha) {
    final img.Image whiteBg = img.Image(
      width: processed.width,
      height: processed.height,
      numChannels: 3,
    );
    img.fill(whiteBg, color: img.ColorRgb8(255, 255, 255));
    img.compositeImage(whiteBg, processed);
    processed = whiteBg;
  }

  final String visualHash = _computeVisualDHash(processed);

  if (processed.width > params.maxDimension ||
      processed.height > params.maxDimension) {
    if (processed.width >= processed.height) {
      processed = img.copyResize(
        processed,
        width: params.maxDimension,
        interpolation: img.Interpolation.linear,
      );
    } else {
      processed = img.copyResize(
        processed,
        height: params.maxDimension,
        interpolation: img.Interpolation.linear,
      );
    }
  }

  Uint8List encoded = img.encodeJpg(processed, quality: params.quality);

  if (encoded.lengthInBytes > params.maxOutputBytes) {
    final img.Image smaller = processed.width >= processed.height
        ? img.copyResize(
      processed,
      width: min(processed.width, 800),
      interpolation: img.Interpolation.linear,
    )
        : img.copyResize(
      processed,
      height: min(processed.height, 800),
      interpolation: img.Interpolation.linear,
    );
    encoded = img.encodeJpg(smaller, quality: 68);
  }

  return CompressedImageResult(
    jpegBytes: encoded,
    visualHash: visualHash,
  );
}

Uint8List _compressImageInIsolate(_ImageCompressParams params) {
  return _compressAndHashInIsolate(params).jpegBytes;
}

class GoogleImageService {
  static final Random _random = Random();

  static const int _maxRawDownloadBytes = 20 * 1024 * 1024;
  static const Duration _downloadTimeout = Duration(seconds: 10);
  static const Duration _uploadTimeout = Duration(seconds: 20);

  static const Map<String, String> browserHeaders = {
    'User-Agent':
    'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36',
    'Accept': 'image/jpeg,image/png,image/webp,image/*;q=0.8',
    'Accept-Language': 'en-US,en;q=0.9,ar;q=0.8',
  };

  /// دومينات ترجع صفحات تسجيل دخول HTML أو تحجب التحميل المباشر دائماً
  static const List<String> _blockedHosts = [
    'lookaside.fbsbx.com',
    'lookaside.instagram.com',
    'www.facebook.com',
    'm.facebook.com',
    'www.instagram.com',
    'www.tiktok.com',
  ];

  /// امتدادات غير مدعومة في معالج الصور أو غير مناسبة لصور المنتجات
  static const List<String> _unsupportedExtensions = [
    '.svg',
    '.avif',
    '.heic',
    '.heif',
    '.ico',
  ];

  static bool _isUsableImageUrl(String rawUrl) {
    final String clean = rawUrl.trim();
    if (clean.isEmpty) return false;

    final Uri? uri = Uri.tryParse(clean);
    if (uri == null || (!uri.isScheme('http') && !uri.isScheme('https'))) {
      return false;
    }

    final String host = uri.host.toLowerCase();
    if (host.isEmpty) return false;
    for (final String blocked in _blockedHosts) {
      if (host == blocked || host.endsWith('.$blocked')) {
        return false;
      }
    }

    final String path = uri.path.toLowerCase();
    for (final String ext in _unsupportedExtensions) {
      if (path.endsWith(ext)) return false;
    }

    return true;
  }

  static String _uniqueTag() {
    final int ts = DateTime.now().microsecondsSinceEpoch;
    final String rnd = _random.nextInt(99999).toString().padLeft(5, '0');
    return '${ts}_$rnd';
  }

  static String _sanitizeStorageFolder(String rawFolder) {
    final String cleaned = rawFolder
        .trim()
        .replaceAll(RegExp(r'\.\.'), '')
        .replaceAll(RegExp(r'^/+|/+$'), '');
    return cleaned.isEmpty ? 'products_images' : cleaned;
  }

  static int _popCount32(int value) {
    int x = value & 0xFFFFFFFF;
    int count = 0;
    while (x != 0) {
      x &= (x - 1);
      count++;
    }
    return count;
  }

  /// حساب المسافة البصرية (Hamming Distance) بين بصمتين (0 = تطابق تام)
  static int visualHashDistance(String hashA, String hashB) {
    final String a = hashA.trim().toLowerCase();
    final String b = hashB.trim().toLowerCase();
    if (a.length != 16 || b.length != 16) return 64;
    if (a == '0000000000000000' ||
        b == '0000000000000000' ||
        a == 'ffffffffffffffff' ||
        b == 'ffffffffffffffff') {
      return 64;
    }

    final int? aHi = int.tryParse(a.substring(0, 8), radix: 16);
    final int? aLo = int.tryParse(a.substring(8, 16), radix: 16);
    final int? bHi = int.tryParse(b.substring(0, 8), radix: 16);
    final int? bLo = int.tryParse(b.substring(8, 16), radix: 16);
    if (aHi == null || aLo == null || bHi == null || bLo == null) return 64;

    return _popCount32(aHi ^ bHi) + _popCount32(aLo ^ bLo);
  }

  /// هل الصورتان متطابقتان بصرياً (حتى لو اختلف الحجم أو الضغط أو الـ EXIF)؟
  static bool isVisuallySimilar(
      String hashA,
      String hashB, {
        int maxDistance = 4,
      }) {
    return visualHashDistance(hashA, hashB) <= maxDistance;
  }

  /// ضغط الصورة وحساب بصمتها البصرية في عملية Isolate واحدة
  static Future<CompressedImageResult> compressAndFingerprint(
      Uint8List rawBytes, {
        int maxDimension = 1280,
        int quality = 82,
        int maxOutputBytes = 4 * 1024 * 1024,
      }) {
    return compute(
      _compressAndHashInIsolate,
      _ImageCompressParams(
        rawBytes: rawBytes,
        maxDimension: maxDimension,
        quality: quality,
        maxOutputBytes: maxOutputBytes,
      ),
    );
  }

  /// ضغط أي صورة خام إلى JPEG خفيف ومناسب للتخزين السحابي داخل Isolate
  static Future<Uint8List> compressToJpegBytes(
      Uint8List rawBytes, {
        int maxDimension = 1000,
        int quality = 82,
        int maxOutputBytes = 4 * 1024 * 1024,
      }) {
    return compute(
      _compressImageInIsolate,
      _ImageCompressParams(
        rawBytes: rawBytes,
        maxDimension: maxDimension,
        quality: quality,
        maxOutputBytes: maxOutputBytes,
      ),
    );
  }

  /// جلب روابط الصور من محرك بحث جوجل عبر Cloud Function الآمنة (Serper) مع فلترة الروابط التالفة
  static Future<List<String>> fetchImageUrls(String productName) async {
    final String cleanedQuery =
    productName.trim().replaceAll(RegExp(r'\s+'), ' ');
    if (cleanedQuery.isEmpty) return const [];

    try {
      final HttpsCallable callable =
      FirebaseFunctions.instance.httpsCallable('searchGoogleImages');
      final HttpsCallableResult<dynamic> result = await callable
          .call({'query': cleanedQuery}).timeout(const Duration(seconds: 15));

      final dynamic rawData = result.data;
      final List<dynamic> imagesData =
      (rawData is Map && rawData['images'] is List)
          ? rawData['images'] as List<dynamic>
          : const [];

      final Set<String> uniqueUrls = {};
      for (final dynamic item in imagesData) {
        if (item is Map) {
          final String link =
          (item['link'] ?? item['imageUrl'] ?? '').toString().trim();
          final String thumb =
          (item['thumbnailUrl'] ?? item['thumbnail'] ?? '')
              .toString()
              .trim();

          if (_isUsableImageUrl(link)) {
            uniqueUrls.add(link);
          } else if (_isUsableImageUrl(thumb)) {
            uniqueUrls.add(thumb);
          }
        }
      }
      return uniqueUrls.toList();
    } on FirebaseFunctionsException catch (e) {
      throw Exception('خطأ في الاتصال بالخادم: ${e.message ?? e.code}');
    } catch (e) {
      throw Exception('تعذر جلب الصور: $e');
    }
  }

  /// تحميل صورة من رابط خارجي، التحقق منها، ضغطها، ورفعها دائماً إلى Firebase Storage
  static Future<String> downloadAndUploadSelectedImage(
      String imageUrl, {
        String folder = 'products_images',
        int maxDimension = 1000,
        int quality = 82,
      }) async {
    final http.Client client = http.Client();
    try {
      final Uri? uri = Uri.tryParse(imageUrl.trim());
      if (uri == null || (!uri.isScheme('http') && !uri.isScheme('https'))) {
        throw Exception('رابط الصورة غير صالح');
      }

      http.Response response = await client
          .get(uri, headers: browserHeaders)
          .timeout(_downloadTimeout);

      // إعادة محاولة واحدة سريعة بـ Referer لنفس الموقع لو الموقع بيمنع Hotlinking
      if (response.statusCode == 403 ||
          response.statusCode == 401 ||
          response.statusCode == 406) {
        final Map<String, String> retryHeaders = {
          ...browserHeaders,
          'Referer': '${uri.scheme}://${uri.host}/',
          'Accept': '*/*',
        };
        response = await client
            .get(uri, headers: retryHeaders)
            .timeout(_downloadTimeout);
      }

      if (response.statusCode != 200) {
        throw Exception(
          'رفض الموقع المصدر تحميل الصورة (${response.statusCode})',
        );
      }

      final String contentType =
      (response.headers['content-type'] ?? '').toLowerCase();
      if (contentType.startsWith('text/') ||
          contentType.contains('html') ||
          contentType.contains('json') ||
          contentType.contains('xml') ||
          contentType.contains('svg')) {
        throw Exception('الرابط يرجع صفحة ويب محمية وليس ملف صورة مباشر');
      }

      final Uint8List rawBytes = response.bodyBytes;
      if (rawBytes.isEmpty) {
        throw Exception('ملف الصورة فارغ');
      }
      if (rawBytes.lengthInBytes > _maxRawDownloadBytes) {
        throw Exception('حجم الصورة الأصلية كبير جداً');
      }

      final Uint8List jpegBytes = await compressToJpegBytes(
        rawBytes,
        maxDimension: maxDimension,
        quality: quality,
      );

      return uploadCompressedJpegBytes(
        jpegBytes,
        folder: folder,
        prefix: 'official',
      );
    } catch (e) {
      final String cleanMsg =
      e.toString().replaceFirst(RegExp(r'^Exception:\s*'), '').trim();
      throw Exception('فشل معالجة ورفع الصورة: $cleanMsg');
    } finally {
      client.close();
    }
  }

  /// رفع ملف صورة محلي (مثل صورة بعد قص لوجو المورد) مضغوطاً بصيغة JPEG إلى Storage
  static Future<String> uploadCompressedImageFile(
      File file, {
        String folder = 'products_images',
        String prefix = 'clean',
        int maxDimension = 1000,
        int quality = 82,
      }) async {
    final Uint8List rawBytes = await file.readAsBytes();
    final Uint8List jpegBytes = await compressToJpegBytes(
      rawBytes,
      maxDimension: maxDimension,
      quality: quality,
    );
    return uploadCompressedJpegBytes(
      jpegBytes,
      folder: folder,
      prefix: prefix,
    );
  }

  /// رفع بايتات JPEG جاهزة مباشرة إلى Firebase Storage مع metadata متوافقة مع storage.rules
  static Future<String> uploadCompressedJpegBytes(
      Uint8List jpegBytes, {
        String folder = 'products_images',
        String prefix = 'official',
      }) async {
    final String cleanFolder = _sanitizeStorageFolder(folder);
    final String fileName = '$cleanFolder/${prefix}_${_uniqueTag()}.jpg';
    final Reference ref = FirebaseStorage.instance.ref().child(fileName);

    final TaskSnapshot snapshot = await ref
        .putData(
      jpegBytes,
      SettableMetadata(
        contentType: 'image/jpeg',
        cacheControl: 'public, max-age=31536000',
      ),
    )
        .timeout(_uploadTimeout);

    return snapshot.ref.getDownloadURL().timeout(_uploadTimeout);
  }

  /// معالجة ورفع مجموعة صور (Multi-Upload) دفعة واحدة مع تنبيه واضح عند فشل الكل
  static Future<List<String>> downloadAndUploadMultipleImages(
      List<String> imageUrls, {
        String folder = 'products_images',
      }) async {
    final List<String> uniqueUrls = imageUrls
        .map((u) => u.trim())
        .where((u) => u.isNotEmpty)
        .toSet()
        .toList();

    if (uniqueUrls.isEmpty) return const [];

    final List<String> uploadedUrls = [];
    String? lastError;

    for (final String url in uniqueUrls) {
      try {
        final String finalUrl = await downloadAndUploadSelectedImage(
          url,
          folder: folder,
        );
        uploadedUrls.add(finalUrl);
      } catch (e) {
        lastError =
            e.toString().replaceFirst(RegExp(r'^Exception:\s*'), '').trim();
        debugPrint(
          'GoogleImageService: تخطي صورة فشل رفعها ($url) -> $lastError',
        );
      }
    }

    if (uploadedUrls.isEmpty) {
      throw Exception(
        lastError ?? 'تعذر تحميل ورفع الصور المحددة، جرّب اختيار صور أخرى',
      );
    }

    return uploadedUrls;
  }
}