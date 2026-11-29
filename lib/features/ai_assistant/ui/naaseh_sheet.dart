// lib/features/ai_assistant/ui/naaseh_sheet.dart
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:speech_to_text/speech_to_text.dart';
import 'package:speech_to_text/speech_recognition_result.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:audioplayers/audioplayers.dart';
import 'package:path_provider/path_provider.dart';
import '../../../core/localization/locale_cubit.dart';

class _ChatMessage {
  final String sender;
  final String text;

  const _ChatMessage({required this.sender, required this.text});
}

class NaasehSheet extends StatefulWidget {
  const NaasehSheet({super.key});

  @override
  State<NaasehSheet> createState() => _NaasehSheetState();
}

class _NaasehSheetState extends State<NaasehSheet> with WidgetsBindingObserver {
  // مستوى صوت ناصح (من 0.0 إلى 1.0 - تم خفضه من 1.0 إلى 0.65 ليكون مريحاً)
  static const double _naasehVoiceVolume = 0.65;

  final TextEditingController _controller = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  final ScrollController _inputScrollController = ScrollController();
  final FocusNode _focusNode = FocusNode();
  final List<_ChatMessage> _messages = [];
  bool _isLoading = false;

  // محرك تحويل الصوت إلى نص (STT) مع وضع الاستماع المستمر للرسائل الطويلة
  final SpeechToText _speech = SpeechToText();
  bool _speechInitialized = false;
  bool _isListening = false;
  bool _userWantsListening = false; // يظل true حتى يضغط المستخدم إيقاف أو إرسال
  bool _isArabicVoice = true; // true = عربي (مصر) | false = إنجليزي
  String _textBeforeListening = '';
  int _listenSessionId = 0; // لمنع أي نتيجة صوتية متأخرة من إعادة ملء الخانة بعد الإرسال
  int _listenCycleId = 0; // لعزل كل دورة استماع تلقائية ومنع تكرار الكلمات
  int _consecutiveEmptyRestarts = 0;
  Timer? _restartTimer;
  List<LocaleName> _availableLocales = [];

  // محرك نطق ردود ناصح صوتياً (TTS المحلي احتياطي + Gemini TTS السحابي أساسي)
  final FlutterTts _tts = FlutterTts();
  final AudioPlayer _audioPlayer = AudioPlayer();
  final Map<int, String> _audioFileCache = {};
  bool _autoSpeak = true;
  int? _speakingIndex;
  int? _loadingAudioIndex;
  int _speakRequestId = 0;

  final Color primaryNavy = const Color(0xFF0D1B2A);
  final Color brandOrange = const Color(0xFFFF9F0A);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _isArabicVoice = LocaleCubit.currentIsArabic;
    _initTts();
    _messages.add(
      _ChatMessage(
        sender: 'naaseh',
        text: _welcomeText(LocaleCubit.currentIsArabic),
      ),
    );
  }

  String _welcomeText(bool isArabic) {
    return isArabic
        ? 'أهلاً بحضرتك في Ramy Store! أنا "ناصح"، مستشارك الذكي للمبيعات والدعم الفني وخدمة العملاء.\nتحت أمرك، اسألني كتابة أو بالصوت بالعربي أو الإنجليزي وهساعدك فوراً 🚀'
        : 'Welcome to Ramy Store! I am "Naaseh", your smart assistant for sales, tech support, and customer service.\nAsk me by text or voice in Arabic or English and I will help you right away 🚀';
  }

  List<String> _getQuickSuggestions(bool isArabic) {
    if (isArabic) {
      return const [
        'رشحلي أفضل منتج في حدود ميزانيتي 💡',
        'عندي استفسار دعم فني بخصوص جهاز 🛠️',
        'قارن لي بين أفضل خيارين عندكم ⚖️',
      ];
    }
    return const [
      'Recommend the best product for my budget 💡',
      'I have a tech support question 🛠️',
      'Compare your top two options for me ⚖️',
    ];
  }

  void _scrollInputToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_inputScrollController.hasClients) return;
      _inputScrollController.animateTo(
        _inputScrollController.position.maxScrollExtent,
        duration: const Duration(milliseconds: 120),
        curve: Curves.easeOut,
      );
    });
  }

  Future<void> _initTts() async {
    try {
      // ضبط مستوى صوت ناصح السحابي (Gemini TTS)
      await _audioPlayer.setVolume(_naasehVoiceVolume);

      // مستمع انتهاء تشغيل الصوت السحابي (Gemini TTS)
      _audioPlayer.onPlayerComplete.listen((_) {
        if (mounted) {
          setState(() {
            _speakingIndex = null;
            _loadingAudioIndex = null;
          });
        }
      });

      // إعداد المحرك المحلي (flutter_tts) كاحتياطي تلقائي
      await _tts.setVolume(_naasehVoiceVolume);
      await _tts.setPitch(0.92);
      await _tts.setSpeechRate(0.52);

      _tts.setCompletionHandler(() {
        if (mounted) {
          setState(() => _speakingIndex = null);
        }
      });

      _tts.setCancelHandler(() {
        if (mounted) {
          setState(() => _speakingIndex = null);
        }
      });

      _tts.setErrorHandler((msg) {
        debugPrint('TTS Error: $msg');
        if (mounted) {
          setState(() => _speakingIndex = null);
        }
      });
    } catch (e) {
      debugPrint('TTS Init Error: $e');
    }
  }

  // اكتشاف لغة النص تلقائياً لتحديد لغة النطق واتجاه العرض
  bool _isArabicText(String text) {
    int arabicCount = 0;
    int latinCount = 0;
    for (final rune in text.runes) {
      if (rune >= 0x0600 && rune <= 0x06FF) {
        arabicCount++;
      } else if ((rune >= 0x41 && rune <= 0x5A) ||
          (rune >= 0x61 && rune <= 0x7A)) {
        latinCount++;
      }
    }
    return arabicCount >= latinCount;
  }

  // تنظيف النص من الإيموجيز والرموز البرمجية قبل النطق الصوتي
  String _cleanTextForSpeech(String raw) {
    final withoutMarkdown = raw
        .replaceAll('ج.م', ' جنيه مصري ')
        .replaceAll(RegExp(r'[*#_`~|]'), ' ');

    final buffer = StringBuffer();
    for (final rune in withoutMarkdown.runes) {
      final isEmojiOrSymbol =
          (rune >= 0x1F300 && rune <= 0x1FAFF) ||
              (rune >= 0x2600 && rune <= 0x27BF) ||
              (rune >= 0xFE00 && rune <= 0xFE0F) ||
              rune == 0x200D;
      if (!isEmojiOrSymbol) {
        buffer.writeCharCode(rune);
      }
    }

    return buffer.toString().replaceAll(RegExp(r'\s+'), ' ').trim();
  }

  Future<void> _stopSpeaking() async {
    _speakRequestId++;
    try {
      await _audioPlayer.stop();
    } catch (_) {}
    try {
      await _tts.stop();
    } catch (_) {}
    if (mounted && (_speakingIndex != null || _loadingAudioIndex != null)) {
      setState(() {
        _speakingIndex = null;
        _loadingAudioIndex = null;
      });
    }
  }

  Future<void> _speakWithLocalFallback(
      int index,
      String cleaned,
      int reqId,
      ) async {
    if (!mounted || reqId != _speakRequestId) return;
    try {
      final bool isArabic = _isArabicText(cleaned);
      if (isArabic) {
        final bool egAvailable =
            (await _tts.isLanguageAvailable('ar-EG')) == true;
        if (egAvailable) {
          await _tts.setLanguage('ar-EG');
        } else {
          final bool saAvailable =
              (await _tts.isLanguageAvailable('ar-SA')) == true;
          await _tts.setLanguage(saAvailable ? 'ar-SA' : 'ar');
        }
      } else {
        await _tts.setLanguage('en-US');
      }

      if (!mounted || reqId != _speakRequestId) return;
      setState(() {
        _loadingAudioIndex = null;
        _speakingIndex = index;
      });
      await _tts.speak(cleaned);
    } catch (e) {
      debugPrint('Local TTS Fallback Error: $e');
      if (mounted && reqId == _speakRequestId) {
        setState(() {
          _loadingAudioIndex = null;
          _speakingIndex = null;
        });
      }
    }
  }

  Future<void> _speakMessage(int index, String text) async {
    if (_speakingIndex == index || _loadingAudioIndex == index) {
      await _stopSpeaking();
      return;
    }

    if (_isListening || _userWantsListening) {
      await _stopListening();
    }

    final cleaned = _cleanTextForSpeech(text);
    if (cleaned.isEmpty) return;

    await _stopSpeaking();
    final int reqId = ++_speakRequestId;

    try {
      // تشغيل فوري من الكاش لو الرد ده اتسمع قبل كده في نفس الجلسة
      final String? cachedPath = _audioFileCache[index];
      if (cachedPath != null && await File(cachedPath).exists()) {
        if (!mounted || reqId != _speakRequestId) return;
        setState(() {
          _loadingAudioIndex = null;
          _speakingIndex = index;
        });
        await _audioPlayer.play(
          DeviceFileSource(cachedPath),
          volume: _naasehVoiceVolume,
        );
        return;
      }

      if (!mounted || reqId != _speakRequestId) return;
      setState(() => _loadingAudioIndex = index);

      // طلب صوت الشاب من سيرفر Firebase (Gemini TTS)
      final res = await FirebaseFunctions.instance
          .httpsCallable('synthesizeNaasehSpeech')
          .call({'text': cleaned});

      if (!mounted || reqId != _speakRequestId) return;

      final String? audioBase64 = res.data?['audioBase64']?.toString();
      if (audioBase64 == null || audioBase64.isEmpty) {
        throw Exception('Empty Gemini TTS audio');
      }

      final bytes = base64Decode(audioBase64);
      final tempDir = await getTemporaryDirectory();
      final filePath =
          '${tempDir.path}/naaseh_tts_${DateTime.now().millisecondsSinceEpoch}_$index.wav';
      final file = File(filePath);
      await file.writeAsBytes(bytes, flush: true);
      _audioFileCache[index] = filePath;

      if (!mounted || reqId != _speakRequestId) return;
      setState(() {
        _loadingAudioIndex = null;
        _speakingIndex = index;
      });
      await _audioPlayer.play(
        DeviceFileSource(filePath),
        volume: _naasehVoiceVolume,
      );
    } catch (e) {
      debugPrint('Gemini TTS Error (falling back to local TTS): $e');
      await _speakWithLocalFallback(index, cleaned, reqId);
    }
  }

  // اختيار أفضل Locale متاح على الجهاز للعربي أو الإنجليزي
  String _resolveLocaleId() {
    if (_availableLocales.isNotEmpty) {
      if (_isArabicVoice) {
        for (final preferred in ['ar_EG', 'ar-EG', 'ar_SA', 'ar-SA']) {
          final match = _availableLocales.where(
                (l) => l.localeId.toLowerCase() == preferred.toLowerCase(),
          );
          if (match.isNotEmpty) return match.first.localeId;
        }
        final anyAr = _availableLocales.where(
              (l) => l.localeId.toLowerCase().startsWith('ar'),
        );
        if (anyAr.isNotEmpty) return anyAr.first.localeId;
      } else {
        for (final preferred in ['en_US', 'en-US', 'en_GB', 'en-GB']) {
          final match = _availableLocales.where(
                (l) => l.localeId.toLowerCase() == preferred.toLowerCase(),
          );
          if (match.isNotEmpty) return match.first.localeId;
        }
        final anyEn = _availableLocales.where(
              (l) => l.localeId.toLowerCase().startsWith('en'),
        );
        if (anyEn.isNotEmpty) return anyEn.first.localeId;
      }
    }
    return _isArabicVoice ? 'ar_EG' : 'en_US';
  }

  void _scheduleAutoRestart(int sessionId, {int delayMs = 300}) {
    if (!mounted || !_userWantsListening || sessionId != _listenSessionId) {
      return;
    }
    _restartTimer?.cancel();
    _restartTimer = Timer(Duration(milliseconds: delayMs), () async {
      if (!mounted || !_userWantsListening || sessionId != _listenSessionId) {
        return;
      }
      if (_speech.isListening) return;
      await _startSpeechCycle(sessionId);
    });
  }

  Future<void> _startSpeechCycle(int sessionId) async {
    if (!mounted || !_userWantsListening || sessionId != _listenSessionId) {
      return;
    }

    // تثبيت كل الكلام المكتوب حالياً قبل بدء دورة استماع جديدة حتى يكمل الكلام وراءه
    _textBeforeListening = _controller.text.trim();
    final int currentCycle = ++_listenCycleId;
    final localeId = _resolveLocaleId();

    try {
      await _speech.listen(
        onResult: (result) =>
            _onSpeechResult(result, sessionId, currentCycle),
        localeId: localeId,
        listenFor: const Duration(minutes: 3),
        pauseFor: const Duration(seconds: 10),
        listenOptions: SpeechListenOptions(
          partialResults: true,
          cancelOnError: false,
          listenMode: ListenMode.dictation,
        ),
      );
    } catch (e) {
      debugPrint('STT Listen Cycle Error: $e');
      if (_userWantsListening && mounted && sessionId == _listenSessionId) {
        _scheduleAutoRestart(sessionId, delayMs: 500);
      }
    }
  }

  Future<void> _toggleListening() async {
    if (_isLoading) return;

    if (_isListening || _userWantsListening) {
      await _stopListening();
      return;
    }

    final bool wasSpeaking = _speakingIndex != null || _loadingAudioIndex != null;
    await _stopSpeaking();
    if (wasSpeaking) {
      // مهلة بسيطة لتحرير AudioFocus قبل فتح المايكروفون على أندرويد
      await Future.delayed(const Duration(milliseconds: 150));
    }

    _focusNode.unfocus();
    HapticFeedback.mediumImpact();

    if (!_speechInitialized) {
      final available = await _speech.initialize(
        onStatus: (status) {
          debugPrint('STT Status: $status');
          if ((status == 'done' || status == 'notListening') && mounted) {
            if (_userWantsListening) {
              // أندرويد فصل المايك مؤقتاً بين الجمل -> إعادة التشغيل التلقائي فوراً
              _scheduleAutoRestart(_listenSessionId, delayMs: 280);
            } else {
              setState(() => _isListening = false);
            }
          }
        },
        onError: (error) {
          debugPrint('STT Error: ${error.errorMsg}');
          if (!mounted) return;
          final msg = error.errorMsg;
          final bool isSoftError = msg == 'error_speech_timeout' ||
              msg == 'error_no_match' ||
              msg == 'error_busy';

          if (_userWantsListening && isSoftError) {
            _consecutiveEmptyRestarts++;
            if (_consecutiveEmptyRestarts <= 8) {
              _scheduleAutoRestart(_listenSessionId, delayMs: 400);
              return;
            }
          }

          _userWantsListening = false;
          _restartTimer?.cancel();
          setState(() => _isListening = false);
          if (!isSoftError) {
            _showVoiceSnackBar(
              context.trRead(
                'تعذر التعرف على الصوت، تأكد من تفعيل المايكروفون والإنترنت.',
                'Voice recognition failed. Please check microphone and internet connection.',
              ),
            );
          }
        },
      );

      if (!available) {
        if (mounted) {
          _showVoiceSnackBar(
            context.trRead(
              'يرجى السماح بصلاحية المايكروفون لاستخدام البحث الصوتي.',
              'Please allow microphone permission to use voice input.',
            ),
          );
        }
        return;
      }

      _speechInitialized = true;
      try {
        _availableLocales = await _speech.locales();
      } catch (_) {}
    }

    final int currentSession = ++_listenSessionId;
    _userWantsListening = true;
    _consecutiveEmptyRestarts = 0;

    if (mounted) {
      setState(() => _isListening = true);
    }

    await _startSpeechCycle(currentSession);
  }

  void _onSpeechResult(
      SpeechRecognitionResult result,
      int sessionId,
      int cycleId,
      ) {
    if (!mounted ||
        !_userWantsListening ||
        sessionId != _listenSessionId ||
        cycleId != _listenCycleId) {
      return;
    }

    final spoken = result.recognizedWords.trim();
    if (spoken.isNotEmpty) {
      _consecutiveEmptyRestarts = 0;
      final combined = _textBeforeListening.isEmpty
          ? spoken
          : '$_textBeforeListening $spoken';

      setState(() {
        _controller.text = combined;
        _controller.selection = TextSelection.fromPosition(
          TextPosition(offset: _controller.text.length),
        );
      });

      // تحريك خانة الإدخال تلقائياً لأسفل حتى يظهر أحدث كلام دائماً ويصعد القديم للأعلى
      _scrollInputToBottom();
    }

    if (result.finalResult && _userWantsListening) {
      _scheduleAutoRestart(sessionId, delayMs: 280);
    }
  }

  Future<void> _stopListening() async {
    _userWantsListening = false;
    _restartTimer?.cancel();
    _listenSessionId++;
    _listenCycleId++;
    if (mounted) {
      setState(() => _isListening = false);
    }
    try {
      await _speech.stop();
    } catch (_) {}
  }

  Future<void> _cancelListeningOnSend() async {
    _userWantsListening = false;
    _restartTimer?.cancel();
    _listenSessionId++;
    _listenCycleId++;
    _textBeforeListening = '';
    if (mounted && _isListening) {
      setState(() => _isListening = false);
    }
    try {
      await _speech.cancel();
    } catch (_) {}
  }

  Future<void> _switchVoiceLanguage() async {
    HapticFeedback.selectionClick();
    final wasListening = _isListening || _userWantsListening;
    if (wasListening) {
      await _stopListening();
    }
    setState(() {
      _isArabicVoice = !_isArabicVoice;
    });
    if (wasListening) {
      await _toggleListening();
    }
  }

  void _showVoiceSnackBar(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).clearSnackBars();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          message,
          style: const TextStyle(fontFamily: 'Cairo', fontSize: 13),
        ),
        backgroundColor: primaryNavy,
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 2),
      ),
    );
  }

  @override
  void didChangeMetrics() {
    super.didChangeMetrics();
    final bottomInset = View.of(context).viewInsets.bottom;
    if (bottomInset > 0) {
      Future.delayed(const Duration(milliseconds: 120), () {
        if (mounted) _scrollToBottom();
      });
    }
  }

  Future<void> _askNaaseh([String? predefinedPrompt]) async {
    final text = (predefinedPrompt ?? _controller.text).trim();
    if (text.isEmpty || _isLoading) return;

    final bool ar = context.isArabicRead;

    await _cancelListeningOnSend();
    await _stopSpeaking();

    _focusNode.unfocus();
    FocusManager.instance.primaryFocus?.unfocus();
    HapticFeedback.lightImpact();

    setState(() {
      _messages.add(_ChatMessage(sender: 'user', text: text));
      _isLoading = true;
      if (predefinedPrompt == null) {
        _controller.clear();
        _textBeforeListening = '';
      }
    });

    _scrollToBottom();

    try {
      final res = await FirebaseFunctions.instance
          .httpsCallable('askNaaseh')
          .call({'prompt': text});

      final String reply = (res.data['reply'] ??
          (ar
              ? 'عفواً، لم أتمكن من معالجة طلبك حالياً.'
              : 'Sorry, I could not process your request right now.'))
          .toString();

      if (!mounted) return;
      int newMsgIndex = 0;
      setState(() {
        _messages.add(_ChatMessage(sender: 'naaseh', text: reply));
        newMsgIndex = _messages.length - 1;
      });

      if (_autoSpeak) {
        _speakMessage(newMsgIndex, reply);
      }
    } on FirebaseFunctionsException catch (e) {
      debugPrint('Naaseh Cloud Function Error: ${e.code} - ${e.message}');
      if (!mounted) return;
      setState(() {
        _messages.add(
          _ChatMessage(
            sender: 'naaseh',
            text: ar
                ? 'عذراً، حدثت مشكلة مؤقتة أثناء معالجة سؤالك ⚠️، يرجى المحاولة مرة أخرى.'
                : 'Sorry, a temporary issue occurred while processing your question ⚠️. Please try again.',
          ),
        );
      });
    } catch (e) {
      debugPrint('Naaseh General Error: $e');
      if (!mounted) return;
      setState(() {
        _messages.add(
          _ChatMessage(
            sender: 'naaseh',
            text: ar
                ? 'تعذر الاتصال بالخادم حالياً ⚠️، تأكد من الإنترنت وحاول مجدداً.'
                : 'Could not connect to the server right now ⚠️. Check your internet and try again.',
          ),
        );
      });
    } finally {
      if (mounted) {
        setState(() {
          _isLoading = false;
        });
        _scrollToBottom();
      }
    }
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent + 120,
          duration: const Duration(milliseconds: 280),
          curve: Curves.easeOutCubic,
        );
      }
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _userWantsListening = false;
    _restartTimer?.cancel();
    _listenSessionId++;
    _listenCycleId++;
    _speakRequestId++;
    _speech.cancel();
    _audioPlayer.dispose();
    _tts.stop();
    _controller.dispose();
    _scrollController.dispose();
    _inputScrollController.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bool isArabic = context.isArabic;
    if (_messages.length == 1 && _messages.first.sender == 'naaseh') {
      final expectedWelcome = _welcomeText(isArabic);
      if (_messages.first.text != expectedWelcome) {
        _messages[0] = _ChatMessage(sender: 'naaseh', text: expectedWelcome);
      }
    }
    final mediaQuery = MediaQuery.of(context);
    final screenHeight = mediaQuery.size.height;
    final bottomInset = mediaQuery.viewInsets.bottom;
    final quickSuggestions = _getQuickSuggestions(isArabic);

    final TextDirection inputDirection = _controller.text.trim().isEmpty
        ? (_isArabicVoice ? TextDirection.rtl : TextDirection.ltr)
        : (_isArabicText(_controller.text)
        ? TextDirection.rtl
        : TextDirection.ltr);

    return Directionality(
      textDirection: context.appDirection,
      child: AnimatedPadding(
        duration: const Duration(milliseconds: 150),
        curve: Curves.easeOut,
        padding: EdgeInsets.only(bottom: bottomInset),
        child: Container(
          constraints: BoxConstraints(
            maxHeight: (screenHeight - bottomInset) * 0.88,
            minHeight: 320,
          ),
          decoration: const BoxDecoration(
            color: Color(0xFFF5F7FA),
            borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // الهيدر العلوي بهوية المتجر (Navy + Orange)
              Container(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
                decoration: BoxDecoration(
                  color: primaryNavy,
                  borderRadius: const BorderRadius.vertical(
                    top: Radius.circular(26),
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withAlpha(25),
                      blurRadius: 8,
                      offset: const Offset(0, 3),
                    ),
                  ],
                ),
                child: Column(
                  children: [
                    Container(
                      width: 42,
                      height: 4,
                      margin: const EdgeInsets.only(bottom: 12),
                      decoration: BoxDecoration(
                        color: Colors.white24,
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.all(9),
                              decoration: BoxDecoration(
                                color: brandOrange.withAlpha(35),
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: brandOrange,
                                  width: 1.5,
                                ),
                              ),
                              child: Icon(
                                Icons.auto_awesome_rounded,
                                color: brandOrange,
                                size: 22,
                              ),
                            ),
                            const SizedBox(width: 12),
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  context.tr('المهندس ناصح', 'Eng. Naaseh'),
                                  style: const TextStyle(
                                    fontFamily: 'Cairo',
                                    fontSize: 17,
                                    fontWeight: FontWeight.bold,
                                    color: Colors.white,
                                    height: 1.2,
                                  ),
                                ),
                                Row(
                                  children: [
                                    Container(
                                      width: 7,
                                      height: 7,
                                      decoration: const BoxDecoration(
                                        color: Colors.lightGreenAccent,
                                        shape: BoxShape.circle,
                                      ),
                                    ),
                                    const SizedBox(width: 5),
                                    Text(
                                      context.tr(
                                        'مبيعات ودعم فني • صوت وكتابة',
                                        'Sales & Support • Voice & Text',
                                      ),
                                      style: const TextStyle(
                                        fontFamily: 'Cairo',
                                        fontSize: 11,
                                        color: Colors.white70,
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ],
                        ),
                        Row(
                          children: [
                            // زر تفعيل / كتم النطق التلقائي للردود
                            Tooltip(
                              message: _autoSpeak
                                  ? context.tr('إيقاف النطق التلقائي', 'Mute auto-speak')
                                  : context.tr('تفعيل النطق التلقائي', 'Enable auto-speak'),
                              child: InkWell(
                                onTap: () async {
                                  HapticFeedback.selectionClick();
                                  if (_autoSpeak) {
                                    await _stopSpeaking();
                                  }
                                  setState(() => _autoSpeak = !_autoSpeak);
                                },
                                borderRadius: BorderRadius.circular(10),
                                child: Container(
                                  padding: const EdgeInsets.all(6),
                                  decoration: BoxDecoration(
                                    color: _autoSpeak
                                        ? brandOrange.withAlpha(40)
                                        : Colors.white.withAlpha(20),
                                    borderRadius: BorderRadius.circular(10),
                                    border: Border.all(
                                      color: _autoSpeak
                                          ? brandOrange
                                          : Colors.white24,
                                    ),
                                  ),
                                  child: Icon(
                                    _autoSpeak
                                        ? Icons.volume_up_rounded
                                        : Icons.volume_off_rounded,
                                    color: _autoSpeak
                                        ? brandOrange
                                        : Colors.white70,
                                    size: 20,
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            InkWell(
                              onTap: () {
                                _cancelListeningOnSend();
                                _stopSpeaking();
                                Navigator.pop(context);
                              },
                              borderRadius: BorderRadius.circular(10),
                              child: Container(
                                padding: const EdgeInsets.all(6),
                                decoration: BoxDecoration(
                                  color: Colors.white.withAlpha(20),
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(color: Colors.white24),
                                ),
                                child: const Icon(
                                  Icons.close_rounded,
                                  color: Colors.white,
                                  size: 20,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ],
                ),
              ),

              // منطقة المحادثة
              Expanded(
                child: ListView.builder(
                  controller: _scrollController,
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
                  itemCount: _messages.length + (_isLoading ? 1 : 0),
                  itemBuilder: (context, index) {
                    if (_isLoading && index == _messages.length) {
                      return Align(
                        alignment: AlignmentDirectional.centerEnd,
                        child: Container(
                          margin: const EdgeInsets.symmetric(vertical: 6),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 12,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: const BorderRadiusDirectional.only(
                              topStart: Radius.circular(18),
                              topEnd: Radius.circular(18),
                              bottomStart: Radius.circular(18),
                              bottomEnd: Radius.circular(4),
                            ),
                            border: Border.all(
                              color: brandOrange.withAlpha(100),
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: brandOrange,
                                ),
                              ),
                              const SizedBox(width: 10),
                              Text(
                                context.tr(
                                  'ناصح يجهز الرد الآن...',
                                  'Naaseh is preparing a reply...',
                                ),
                                style: TextStyle(
                                  fontFamily: 'Cairo',
                                  fontSize: 13,
                                  fontWeight: FontWeight.bold,
                                  color: primaryNavy,
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    }

                    final msg = _messages[index];
                    final isUser = msg.sender == 'user';
                    final text = msg.text;
                    final isArabicMsg = _isArabicText(text);
                    final isSpeakingThis = _speakingIndex == index;
                    final isLoadingAudioThis = _loadingAudioIndex == index;
                    final isAudioActive = isSpeakingThis || isLoadingAudioThis;

                    return Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Row(
                        mainAxisAlignment: isUser
                            ? MainAxisAlignment.start
                            : MainAxisAlignment.end,
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Flexible(
                            child: GestureDetector(
                              onLongPress: () {
                                Clipboard.setData(ClipboardData(text: text));
                                HapticFeedback.mediumImpact();
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                    content: Text(
                                      context.trRead(
                                        'تم نسخ النص إلى الحافظة ✅',
                                        'Copied to clipboard ✅',
                                      ),
                                      style: const TextStyle(fontFamily: 'Cairo'),
                                    ),
                                    backgroundColor: primaryNavy,
                                    duration: const Duration(seconds: 1),
                                  ),
                                );
                              },
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 15,
                                  vertical: 12,
                                ),
                                decoration: BoxDecoration(
                                  color: isUser ? primaryNavy : Colors.white,
                                  borderRadius: BorderRadiusDirectional.only(
                                    topStart: const Radius.circular(18),
                                    topEnd: const Radius.circular(18),
                                    bottomStart: Radius.circular(
                                      isUser ? 4 : 18,
                                    ),
                                    bottomEnd: Radius.circular(
                                      isUser ? 18 : 4,
                                    ),
                                  ),
                                  border: isUser
                                      ? null
                                      : Border.all(
                                    color: isAudioActive
                                        ? brandOrange
                                        : brandOrange.withAlpha(130),
                                    width: isAudioActive ? 1.8 : 1.2,
                                  ),
                                  boxShadow: [
                                    BoxShadow(
                                      color: Colors.black.withAlpha(10),
                                      blurRadius: 5,
                                      offset: const Offset(0, 2),
                                    ),
                                  ],
                                ),
                                child: Column(
                                  crossAxisAlignment: isArabicMsg == isArabic
                                      ? CrossAxisAlignment.start
                                      : CrossAxisAlignment.end,
                                  children: [
                                    Text(
                                      text,
                                      textDirection: isArabicMsg
                                          ? TextDirection.rtl
                                          : TextDirection.ltr,
                                      style: TextStyle(
                                        fontFamily: 'Cairo',
                                        color: isUser
                                            ? Colors.white
                                            : primaryNavy,
                                        fontSize: 14,
                                        height: 1.55,
                                        fontWeight: isUser
                                            ? FontWeight.w500
                                            : FontWeight.w600,
                                      ),
                                    ),
                                    if (!isUser) ...[
                                      const SizedBox(height: 8),
                                      Align(
                                        alignment:
                                        AlignmentDirectional.centerEnd,
                                        child: InkWell(
                                          onTap: () =>
                                              _speakMessage(index, text),
                                          borderRadius: BorderRadius.circular(
                                            14,
                                          ),
                                          child: Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 10,
                                              vertical: 4,
                                            ),
                                            decoration: BoxDecoration(
                                              color: isAudioActive
                                                  ? brandOrange.withAlpha(35)
                                                  : const Color(0xFFF5F7FA),
                                              borderRadius:
                                              BorderRadius.circular(14),
                                              border: Border.all(
                                                color: isAudioActive
                                                    ? brandOrange
                                                    : Colors.grey.shade300,
                                              ),
                                            ),
                                            child: Row(
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                if (isLoadingAudioThis)
                                                  SizedBox(
                                                    width: 14,
                                                    height: 14,
                                                    child:
                                                    CircularProgressIndicator(
                                                      strokeWidth: 2,
                                                      color: brandOrange,
                                                    ),
                                                  )
                                                else
                                                  Icon(
                                                    isSpeakingThis
                                                        ? Icons
                                                        .stop_circle_rounded
                                                        : Icons
                                                        .volume_up_rounded,
                                                    size: 16,
                                                    color: isSpeakingThis
                                                        ? brandOrange
                                                        : primaryNavy,
                                                  ),
                                                const SizedBox(width: 5),
                                                Text(
                                                  isLoadingAudioThis
                                                      ? context.tr(
                                                    'جاري التجهيز...',
                                                    'Preparing...',
                                                  )
                                                      : (isSpeakingThis
                                                      ? context.tr(
                                                    'إيقاف الصوت',
                                                    'Stop',
                                                  )
                                                      : context.tr(
                                                    'استماع',
                                                    'Listen',
                                                  )),
                                                  style: TextStyle(
                                                    fontFamily: 'Cairo',
                                                    fontSize: 11,
                                                    fontWeight: FontWeight.bold,
                                                    color: isAudioActive
                                                        ? brandOrange
                                                        : primaryNavy,
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                            ),
                          ),
                          if (isUser) ...[
                            const SizedBox(width: 8),
                            CircleAvatar(
                              radius: 15,
                              backgroundColor: primaryNavy,
                              child: const Icon(
                                Icons.person_rounded,
                                color: Colors.white,
                                size: 17,
                              ),
                            ),
                          ],
                          if (!isUser) ...[
                            const SizedBox(width: 8),
                            CircleAvatar(
                              radius: 15,
                              backgroundColor: brandOrange,
                              child: Icon(
                                Icons.auto_awesome_rounded,
                                color: primaryNavy,
                                size: 16,
                              ),
                            ),
                          ],
                        ],
                      ),
                    );
                  },
                ),
              ),

              // شريط اقتراحات سريعة (يظهر في بداية المحادثة)
              if (_messages.length <= 2 && !_isLoading && !_isListening)
                SizedBox(
                  height: 38,
                  child: ListView.separated(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    scrollDirection: Axis.horizontal,
                    itemCount: quickSuggestions.length,
                    separatorBuilder: (context, index) =>
                    const SizedBox(width: 8),
                    itemBuilder: (context, idx) {
                      final suggestion = quickSuggestions[idx];
                      return ActionChip(
                        backgroundColor: Colors.white,
                        side: BorderSide(color: brandOrange, width: 1.1),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(20),
                        ),
                        label: Text(
                          suggestion,
                          style: TextStyle(
                            fontFamily: 'Cairo',
                            fontSize: 11.5,
                            fontWeight: FontWeight.bold,
                            color: primaryNavy,
                          ),
                        ),
                        onPressed: () => _askNaaseh(suggestion),
                      );
                    },
                  ),
                ),

              // شريط حالة الاستماع النشط أثناء التحدث بالمايكروفون
              if (_isListening)
                Container(
                  width: double.infinity,
                  margin: const EdgeInsets.fromLTRB(14, 4, 14, 4),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.red.shade50,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: Colors.redAccent.withAlpha(140),
                    ),
                  ),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.graphic_eq_rounded,
                        color: Colors.redAccent,
                        size: 20,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          _isArabicVoice
                              ? 'جاري الاستماع باللغة العربية... تحدث بحرية'
                              : 'Listening in English... Speak freely',
                          style: TextStyle(
                            fontFamily: 'Cairo',
                            fontSize: 12.5,
                            fontWeight: FontWeight.bold,
                            color: Colors.red.shade800,
                          ),
                        ),
                      ),
                      InkWell(
                        onTap: _stopListening,
                        child: Text(
                          context.tr('إيقاف', 'Stop'),
                          style: TextStyle(
                            fontFamily: 'Cairo',
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                            color: Colors.red.shade900,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),

              const SizedBox(height: 6),

              // شريط الإدخال السفلي
              Container(
                padding: const EdgeInsets.fromLTRB(10, 10, 10, 14),
                decoration: BoxDecoration(
                  color: Colors.white,
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withAlpha(14),
                      blurRadius: 8,
                      offset: const Offset(0, -2),
                    ),
                  ],
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    // زر الإرسال
                    InkWell(
                      onTap: _isLoading ? null : () => _askNaaseh(),
                      borderRadius: BorderRadius.circular(24),
                      child: Container(
                        width: 44,
                        height: 44,
                        decoration: BoxDecoration(
                          color: _isLoading
                              ? Colors.grey.shade400
                              : brandOrange,
                          shape: BoxShape.circle,
                          boxShadow: [
                            BoxShadow(
                              color: brandOrange.withAlpha(80),
                              blurRadius: 6,
                              offset: const Offset(0, 2),
                            ),
                          ],
                        ),
                        child: Icon(
                          Icons.send_rounded,
                          textDirection: TextDirection.ltr,
                          color: primaryNavy,
                          size: 21,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    // زر المايكروفون
                    InkWell(
                      onTap: _isLoading ? null : _toggleListening,
                      borderRadius: BorderRadius.circular(24),
                      child: Container(
                        width: 44,
                        height: 44,
                        decoration: BoxDecoration(
                          color: _isListening ? Colors.redAccent : primaryNavy,
                          shape: BoxShape.circle,
                          boxShadow: [
                            BoxShadow(
                              color: (_isListening
                                  ? Colors.redAccent
                                  : primaryNavy)
                                  .withAlpha(70),
                              blurRadius: 6,
                              offset: const Offset(0, 2),
                            ),
                          ],
                        ),
                        child: Icon(
                          _isListening
                              ? Icons.stop_rounded
                              : Icons.mic_rounded,
                          color: Colors.white,
                          size: 22,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    // خانة النص الموسعة بخط واضح وتمرير تلقائي لآخر الكلام عند الإملاء الطويل
                    Expanded(
                      child: TextField(
                        controller: _controller,
                        scrollController: _inputScrollController,
                        focusNode: _focusNode,
                        textDirection: inputDirection,
                        keyboardType: TextInputType.multiline,
                        textInputAction: TextInputAction.send,
                        minLines: 1,
                        maxLines: 6,
                        cursorColor: primaryNavy,
                        style: const TextStyle(
                          fontFamily: 'Cairo',
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF0A1422),
                          height: 1.45,
                        ),
                        onTap: _scrollToBottom,
                        onSubmitted: (_) => _isLoading ? null : _askNaaseh(),
                        decoration: InputDecoration(
                          hintText: _isArabicVoice
                              ? 'اكتب أو اضغط المايك وتحدث...'
                              : 'Type or tap mic to speak...',
                          hintStyle: TextStyle(
                            fontFamily: 'Cairo',
                            fontSize: 12.5,
                            color: Colors.grey.shade600,
                            fontWeight: FontWeight.w500,
                          ),
                          filled: true,
                          fillColor: Colors.white,
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 11,
                          ),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(22),
                            borderSide: BorderSide(
                              color: _isListening
                                  ? Colors.redAccent
                                  : primaryNavy.withAlpha(80),
                              width: _isListening ? 1.8 : 1.2,
                            ),
                          ),
                          focusedBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(22),
                            borderSide: BorderSide(
                              color: brandOrange,
                              width: 1.8,
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    // زر تبديل لغة التحدث (عربي / EN)
                    Tooltip(
                      message: context.tr(
                        'تبديل لغة المايكروفون (عربي / إنجليزي)',
                        'Switch voice language (AR / EN)',
                      ),
                      child: InkWell(
                        onTap: _isLoading ? null : _switchVoiceLanguage,
                        borderRadius: BorderRadius.circular(18),
                        child: Container(
                          height: 44,
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                          decoration: BoxDecoration(
                            color: _isArabicVoice
                                ? primaryNavy
                                : brandOrange.withAlpha(30),
                            borderRadius: BorderRadius.circular(18),
                            border: Border.all(
                              color: _isArabicVoice ? primaryNavy : brandOrange,
                              width: 1.2,
                            ),
                          ),
                          alignment: Alignment.center,
                          child: Text(
                            _isArabicVoice ? 'عربي' : 'EN',
                            style: TextStyle(
                              fontFamily: 'Cairo',
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                              color: _isArabicVoice
                                  ? Colors.white
                                  : primaryNavy,
                            ),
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
    );
  }
}