import 'dart:io';
import 'package:flutter/material.dart';
import '../../../../core/localization/locale_cubit.dart';
import '../../services/google_image_service.dart';

class GoogleImagePickerDialog extends StatefulWidget {
  final String productName;
  final bool isDarkTheme;
  final String storageFolder;
  final int maxSelection;

  const GoogleImagePickerDialog({
    super.key,
    required this.productName,
    this.isDarkTheme = false,
    this.storageFolder = 'products_images',
    this.maxSelection = 5,
  });

  @override
  State<GoogleImagePickerDialog> createState() =>
      _GoogleImagePickerDialogState();
}

class _GoogleImagePickerDialogState extends State<GoogleImagePickerDialog> {
  static const Color _brandNavy = Color(0xFF0B1E3F);
  static const Color _brandOrange = Color(0xFFFF9F0A);
  static const Color _lightBg = Color(0xFFF4F6F9);
  static const Color _lightCard = Color(0xFFFFFFFF);
  static const Color _lightBorder = Color(0xFFD5DFEC);
  static const Color _lightMuted = Color(0xFF5A6B80);

  static const Color _darkBg = Color(0xFF0A1422);
  static const Color _darkCard = Color(0xFF13283F);
  static const Color _darkBorder = Color(0xFF2B5278);

  late final TextEditingController _queryController;

  List<String> _imageUrls = [];
  final Set<String> _selectedUrls = {};
  final Set<String> _failedUrls = {};

  bool _isLoading = true;
  bool _isUploading = false;
  bool _isOffline = false;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _queryController = TextEditingController(text: widget.productName.trim());
    _fetchImages(_queryController.text, isInitial: true);
  }

  @override
  void dispose() {
    _queryController.dispose();
    super.dispose();
  }

  Future<bool> _hasInternetConnection() async {
    for (final String host in const ['google.com', 'cloudflare.com']) {
      try {
        final List<InternetAddress> result = await InternetAddress.lookup(host)
            .timeout(const Duration(seconds: 2));
        if (result.isNotEmpty && result.first.rawAddress.isNotEmpty) {
          return true;
        }
      } catch (_) {}
    }
    return false;
  }

  String _fmtCount(int value, bool isArabic) {
    final String s = value.toString();
    if (!isArabic) return s;
    const List<String> western = ['0', '1', '2', '3', '4', '5', '6', '7', '8', '9'];
    const List<String> arabic = ['٠', '١', '٢', '٣', '٤', '٥', '٦', '٧', '٨', '٩'];
    String out = s;
    for (int i = 0; i < 10; i++) {
      out = out.replaceAll(western[i], arabic[i]);
    }
    return out;
  }

  Future<void> _fetchImages(String rawQuery, {bool isInitial = false}) async {
    final String query = rawQuery.trim();
    if (query.isEmpty) {
      if (isInitial) {
        _isLoading = false;
        _isOffline = false;
        _imageUrls = [];
        _errorMessage = null;
      } else if (mounted) {
        setState(() {
          _isLoading = false;
          _isOffline = false;
          _imageUrls = [];
          _errorMessage = null;
        });
      }
      return;
    }

    if (!isInitial) {
      FocusManager.instance.primaryFocus?.unfocus();
      setState(() {
        _isLoading = true;
        _isOffline = false;
        _errorMessage = null;
        _imageUrls = [];
        _selectedUrls.clear();
        _failedUrls.clear();
      });
    }

    final bool online = await _hasInternetConnection();
    if (!mounted) return;
    if (!online) {
      setState(() {
        _isLoading = false;
        _isOffline = true;
        _errorMessage = null;
      });
      return;
    }

    try {
      final List<String> urls = await GoogleImageService.fetchImageUrls(query);
      if (!mounted) return;
      setState(() {
        _imageUrls = urls;
        _isLoading = false;
        _isOffline = false;
      });
    } catch (e) {
      if (!mounted) return;
      final String clean =
      e.toString().replaceFirst(RegExp(r'^Exception:\s*'), '').trim();
      setState(() {
        _errorMessage = clean;
        _isLoading = false;
      });
    }
  }

  Future<void> _uploadSelectedImages() async {
    if (_selectedUrls.isEmpty || _isUploading) return;
    FocusManager.instance.primaryFocus?.unfocus();

    final bool isArabic = context.isArabicRead;
    final bool online = await _hasInternetConnection();
    if (!mounted) return;
    if (!online) {
      setState(() {
        _isUploading = false;
        _errorMessage = isArabic
            ? 'لا يوجد اتصال بالإنترنت — أعد المحاولة عند عودة الشبكة'
            : 'No internet connection — retry when online';
      });
      return;
    }

    setState(() {
      _isUploading = true;
      _errorMessage = null;
    });

    bool succeeded = false;
    List<String> firebaseStorageUrls = const [];

    try {
      firebaseStorageUrls =
      await GoogleImageService.downloadAndUploadMultipleImages(
        _selectedUrls.toList(),
        folder: widget.storageFolder,
      );
      succeeded = true;
    } catch (e) {
      if (mounted) {
        final String clean =
        e.toString().replaceFirst(RegExp(r'^Exception:\s*'), '').trim();
        setState(() {
          _errorMessage = clean.isNotEmpty
              ? clean
              : (isArabic
              ? 'تعذر حفظ الصور، جرّب صوراً أخرى'
              : 'Failed to save images, try others');
        });
      }
    } finally {
      if (mounted) {
        setState(() => _isUploading = false);
      }
    }

    if (succeeded && mounted) {
      FocusManager.instance.primaryFocus?.unfocus();
      Navigator.pop(context, firebaseStorageUrls);
    }
  }

  void _toggleSelection(String url) {
    if (_failedUrls.contains(url) || _isUploading) return;
    final bool isArabic = context.isArabicRead;
    setState(() {
      if (_selectedUrls.contains(url)) {
        _selectedUrls.remove(url);
      } else {
        if (_selectedUrls.length >= widget.maxSelection) {
          _errorMessage = isArabic
              ? 'الحد الأقصى ${_fmtCount(widget.maxSelection, isArabic)} صور'
              : 'Max ${widget.maxSelection} images';
          return;
        }
        _errorMessage = null;
        _selectedUrls.add(url);
      }
    });
  }

  void _markUrlFailed(String url) {
    if (_failedUrls.contains(url)) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      setState(() {
        _failedUrls.add(url);
        _selectedUrls.remove(url);
      });
    });
  }

  Future<void> _openZoomPreview(String url) async {
    FocusManager.instance.primaryFocus?.unfocus();
    final bool isArabic = context.isArabicRead;
    final TextDirection dir = Directionality.of(context);
    final bool currentlySelected = _selectedUrls.contains(url);

    await showDialog<void>(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.85),
      builder: (previewCtx) {
        return Directionality(
          textDirection: dir,
          child: Dialog(
            backgroundColor: Colors.transparent,
            insetPadding: const EdgeInsets.all(14),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: IconButton(
                    onPressed: () => Navigator.pop(previewCtx),
                    style: IconButton.styleFrom(
                      backgroundColor: _brandNavy,
                      foregroundColor: _brandOrange,
                    ),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ),
                const SizedBox(height: 6),
                Flexible(
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(14),
                    child: Container(
                      color: Colors.white,
                      constraints: BoxConstraints(
                        maxHeight: MediaQuery.of(previewCtx).size.height * 0.65,
                      ),
                      child: InteractiveViewer(
                        minScale: 0.8,
                        maxScale: 4.0,
                        child: Image.network(
                          url,
                          headers: GoogleImageService.browserHeaders,
                          fit: BoxFit.contain,
                          errorBuilder: (_, _, _) => const SizedBox(
                            height: 220,
                            child: Center(
                              child: Icon(
                                Icons.broken_image_rounded,
                                size: 48,
                                color: _lightMuted,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  height: 44,
                  child: currentlySelected
                      ? OutlinedButton.icon(
                    onPressed: () {
                      Navigator.pop(previewCtx);
                      _toggleSelection(url);
                    },
                    style: OutlinedButton.styleFrom(
                      backgroundColor: _lightCard,
                      foregroundColor: _brandNavy,
                      side: const BorderSide(
                        color: _brandOrange,
                        width: 1.4,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    icon: const Icon(
                      Icons.remove_circle_outline_rounded,
                      color: _brandOrange,
                    ),
                    label: Text(
                      isArabic ? 'إلغاء الاختيار' : 'Deselect',
                      style: const TextStyle(
                        fontFamily: 'Cairo',
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  )
                      : ElevatedButton.icon(
                    onPressed: () {
                      Navigator.pop(previewCtx);
                      _toggleSelection(url);
                    },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: _brandOrange,
                      foregroundColor: _brandNavy,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    icon: const Icon(Icons.check_circle_outline_rounded),
                    label: Text(
                      isArabic ? 'اختيار الصورة' : 'Select Image',
                      style: const TextStyle(
                        fontFamily: 'Cairo',
                        fontWeight: FontWeight.bold,
                      ),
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

  @override
  Widget build(BuildContext context) {
    final bool isArabic = context.isArabic;
    final bool dark = widget.isDarkTheme;

    final Color bgColor = dark ? _darkBg : _lightBg;
    final Color cardColor = dark ? _darkCard : _lightCard;
    final Color borderColor = dark ? _darkBorder : _lightBorder;
    final Color textColor = dark ? Colors.white : _brandNavy;
    final Color subTextColor = dark ? Colors.white60 : _lightMuted;

    final List<String> visibleUrls =
    _imageUrls.where((u) => !_failedUrls.contains(u)).toList();

    final double maxDialogHeight = MediaQuery.of(context).size.height * 0.82;

    return Directionality(
      textDirection: context.appDirection,
      child: Dialog(
        backgroundColor: bgColor,
        insetPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 20),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: const BorderSide(color: _brandOrange, width: 1.5),
        ),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: maxDialogHeight,
            maxWidth: 520,
          ),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // العنوان وزر الإغلاق المربع الموحّد
                Row(
                  children: [
                    Container(
                      width: 34,
                      height: 34,
                      decoration: BoxDecoration(
                        color: _brandNavy,
                        borderRadius: BorderRadius.circular(9),
                      ),
                      child: const Icon(
                        Icons.image_search_rounded,
                        color: _brandOrange,
                        size: 20,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        isArabic
                            ? 'اختر صور نظيفة من جوجل'
                            : 'Pick Clean Images from Google',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 15,
                          fontFamily: 'Cairo',
                          fontWeight: FontWeight.bold,
                          color: textColor,
                        ),
                      ),
                    ),
                    InkWell(
                      onTap: _isUploading
                          ? null
                          : () {
                        FocusManager.instance.primaryFocus?.unfocus();
                        Navigator.pop(context);
                      },
                      borderRadius: BorderRadius.circular(8),
                      child: Container(
                        width: 34,
                        height: 34,
                        decoration: BoxDecoration(
                          color: _brandNavy,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: _brandOrange, width: 1.3),
                        ),
                        child: const Icon(
                          Icons.close_rounded,
                          color: _brandOrange,
                          size: 18,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),

                // شريط بحث قابل للتعديل المباشر
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _queryController,
                        enabled: !_isUploading,
                        textInputAction: TextInputAction.search,
                        onSubmitted: (q) => _fetchImages(q),
                        style: TextStyle(
                          fontFamily: 'Cairo',
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: textColor,
                        ),
                        decoration: InputDecoration(
                          isDense: true,
                          filled: true,
                          fillColor: cardColor,
                          hintText: isArabic
                              ? 'اسم المنتج أو الموديل...'
                              : 'Product name or model...',
                          hintStyle: TextStyle(
                            fontFamily: 'Cairo',
                            fontSize: 12,
                            color: subTextColor,
                          ),
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 10,
                          ),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(11),
                            borderSide: BorderSide(color: borderColor),
                          ),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(11),
                            borderSide: BorderSide(color: borderColor),
                          ),
                          focusedBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(11),
                            borderSide: const BorderSide(
                              color: _brandOrange,
                              width: 1.5,
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    SizedBox(
                      height: 42,
                      child: ElevatedButton(
                        onPressed: (_isLoading || _isUploading)
                            ? null
                            : () => _fetchImages(_queryController.text),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: _brandOrange,
                          foregroundColor: _brandNavy,
                          elevation: 0,
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(11),
                          ),
                        ),
                        child: const Icon(Icons.search_rounded, size: 20),
                      ),
                    ),
                  ],
                ),

                if (_errorMessage != null && _errorMessage!.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: cardColor,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: _brandOrange),
                    ),
                    child: Text(
                      _errorMessage!,
                      style: TextStyle(
                        color: textColor,
                        fontFamily: 'Cairo',
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],

                const SizedBox(height: 10),

                // المحتوى: تحميل / أوفلاين / رفع / شبكة الصور
                Expanded(
                  child: _isLoading
                      ? Center(
                    child: SingleChildScrollView(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: 54,
                            height: 54,
                            padding: const EdgeInsets.all(11),
                            decoration: BoxDecoration(
                              color: cardColor,
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: _brandOrange,
                                width: 1.4,
                              ),
                            ),
                            child: const CircularProgressIndicator(
                              strokeWidth: 2.8,
                              color: _brandOrange,
                            ),
                          ),
                          const SizedBox(height: 12),
                          Text(
                            isArabic
                                ? 'جاري البحث عن الصور...'
                                : 'Searching images...',
                            style: TextStyle(
                              fontFamily: 'Cairo',
                              fontSize: 13,
                              fontWeight: FontWeight.bold,
                              color: textColor,
                            ),
                          ),
                        ],
                      ),
                    ),
                  )
                      : _isOffline
                      ? Center(
                    child: SingleChildScrollView(
                      child: Container(
                        padding: const EdgeInsets.all(18),
                        decoration: BoxDecoration(
                          color: cardColor,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: _brandOrange),
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              width: 52,
                              height: 52,
                              decoration: BoxDecoration(
                                color: _brandOrange
                                    .withValues(alpha: 0.14),
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: _brandOrange,
                                ),
                              ),
                              child: const Icon(
                                Icons.wifi_off_rounded,
                                color: _brandNavy,
                                size: 26,
                              ),
                            ),
                            const SizedBox(height: 10),
                            Text(
                              isArabic
                                  ? 'لا يوجد اتصال بالإنترنت'
                                  : 'No Internet Connection',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontFamily: 'Cairo',
                                fontSize: 14,
                                fontWeight: FontWeight.bold,
                                color: textColor,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              isArabic
                                  ? 'أعد المحاولة عند عودة الشبكة'
                                  : 'Retry once connection is back',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontFamily: 'Cairo',
                                fontSize: 12,
                                color: subTextColor,
                              ),
                            ),
                            const SizedBox(height: 12),
                            ElevatedButton.icon(
                              onPressed: () =>
                                  _fetchImages(_queryController.text),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: _brandNavy,
                                foregroundColor: _brandOrange,
                                elevation: 0,
                                shape: RoundedRectangleBorder(
                                  borderRadius:
                                  BorderRadius.circular(10),
                                ),
                              ),
                              icon: const Icon(
                                Icons.refresh_rounded,
                                size: 18,
                              ),
                              label: Text(
                                isArabic ? 'إعادة المحاولة' : 'Retry',
                                style: const TextStyle(
                                  fontFamily: 'Cairo',
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  )
                      : _isUploading
                      ? Center(
                    child: SingleChildScrollView(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: 54,
                            height: 54,
                            padding: const EdgeInsets.all(11),
                            decoration: BoxDecoration(
                              color: cardColor,
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: _brandOrange,
                                width: 1.4,
                              ),
                            ),
                            child:
                            const CircularProgressIndicator(
                              strokeWidth: 2.8,
                              color: _brandOrange,
                            ),
                          ),
                          const SizedBox(height: 14),
                          Text(
                            isArabic
                                ? 'جاري حفظ ${_fmtCount(_selectedUrls.length, isArabic)} صورة...'
                                : 'Saving ${_selectedUrls.length} images...',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              fontFamily: 'Cairo',
                              fontSize: 13,
                              color: textColor,
                            ),
                          ),
                        ],
                      ),
                    ),
                  )
                      : visibleUrls.isEmpty
                      ? Center(
                    child: SingleChildScrollView(
                      child: Text(
                        context.tr(
                          'لا توجد صور متاحة — عدّل كلمة البحث بالأعلى',
                          'No available images — refine the search above',
                        ),
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontFamily: 'Cairo',
                          fontSize: 13,
                          color: subTextColor,
                        ),
                      ),
                    ),
                  )
                      : GridView.builder(
                    gridDelegate:
                    const SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: 2,
                      crossAxisSpacing: 10,
                      mainAxisSpacing: 10,
                      childAspectRatio: 1,
                    ),
                    itemCount: visibleUrls.length,
                    itemBuilder: (context, index) {
                      final String url = visibleUrls[index];
                      final bool isSelected =
                      _selectedUrls.contains(url);

                      return GestureDetector(
                        key: ValueKey(url),
                        onTap: () => _toggleSelection(url),
                        child: Container(
                          decoration: BoxDecoration(
                            color: Colors.white,
                            border: Border.all(
                              color: isSelected
                                  ? _brandOrange
                                  : borderColor,
                              width: isSelected ? 2.8 : 1.1,
                            ),
                            borderRadius:
                            BorderRadius.circular(12),
                          ),
                          child: Stack(
                            fit: StackFit.expand,
                            children: [
                              ClipRRect(
                                borderRadius:
                                BorderRadius.circular(10),
                                child: Image.network(
                                  url,
                                  headers: GoogleImageService
                                      .browserHeaders,
                                  fit: BoxFit.contain,
                                  loadingBuilder: (
                                      context,
                                      child,
                                      loadingProgress,
                                      ) {
                                    if (loadingProgress ==
                                        null) {
                                      return child;
                                    }
                                    return const Center(
                                      child:
                                      CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: _brandOrange,
                                      ),
                                    );
                                  },
                                  errorBuilder: (_, _, _) {
                                    _markUrlFailed(url);
                                    return const SizedBox
                                        .shrink();
                                  },
                                ),
                              ),
                              if (isSelected)
                                Container(
                                  decoration: BoxDecoration(
                                    color: _brandNavy
                                        .withValues(
                                      alpha: 0.38,
                                    ),
                                    borderRadius:
                                    BorderRadius.circular(
                                      10,
                                    ),
                                  ),
                                  child: Center(
                                    child: Container(
                                      padding:
                                      const EdgeInsets
                                          .all(6),
                                      decoration:
                                      const BoxDecoration(
                                        color: _brandNavy,
                                        shape:
                                        BoxShape.circle,
                                      ),
                                      child: const Icon(
                                        Icons.check_rounded,
                                        color: _brandOrange,
                                        size: 28,
                                      ),
                                    ),
                                  ),
                                ),
                              Positioned(
                                top: 6,
                                left: 6,
                                child: GestureDetector(
                                  onTap: () =>
                                      _openZoomPreview(url),
                                  child: Container(
                                    padding:
                                    const EdgeInsets.all(
                                      5,
                                    ),
                                    decoration: BoxDecoration(
                                      color: _brandNavy
                                          .withValues(
                                        alpha: 0.85,
                                      ),
                                      shape: BoxShape.circle,
                                      border: Border.all(
                                        color: _brandOrange,
                                        width: 0.8,
                                      ),
                                    ),
                                    child: const Icon(
                                      Icons.zoom_in_rounded,
                                      color: _brandOrange,
                                      size: 16,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ),

                const SizedBox(height: 12),

                // أزرار التحكم بألوان الهوية فقط (كحلي وبرتقالي)
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: _isUploading
                            ? null
                            : () {
                          FocusManager.instance.primaryFocus?.unfocus();
                          Navigator.pop(context);
                        },
                        style: OutlinedButton.styleFrom(
                          backgroundColor: cardColor,
                          foregroundColor: textColor,
                          side: BorderSide(color: borderColor),
                          padding: const EdgeInsets.symmetric(vertical: 11),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(11),
                          ),
                        ),
                        child: Text(
                          context.tr('إلغاء', 'Cancel'),
                          style: const TextStyle(
                            fontFamily: 'Cairo',
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      flex: 2,
                      child: ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: _brandOrange,
                          foregroundColor: _brandNavy,
                          disabledBackgroundColor:
                          _brandOrange.withValues(alpha: 0.30),
                          disabledForegroundColor:
                          _brandNavy.withValues(alpha: 0.55),
                          elevation: 0,
                          padding: const EdgeInsets.symmetric(vertical: 11),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(11),
                          ),
                        ),
                        onPressed: (_selectedUrls.isEmpty || _isUploading)
                            ? null
                            : _uploadSelectedImages,
                        icon: const Icon(Icons.cloud_upload_rounded, size: 18),
                        label: Text(
                          isArabic
                              ? 'حفظ واعتماد (${_fmtCount(_selectedUrls.length, isArabic)})'
                              : 'Save (${_selectedUrls.length})',
                          style: const TextStyle(
                            fontFamily: 'Cairo',
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}