import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_contacts/flutter_contacts.dart';
import 'package:ecommerce_core_app/core/localization/locale_cubit.dart';
import 'package:ecommerce_core_app/features/on_demand/core/on_demand_ui.dart';
import 'package:ecommerce_core_app/features/on_demand/data/models/on_demand_config_model.dart';
import 'package:ecommerce_core_app/features/on_demand/data/models/on_demand_ledger_model.dart';
import 'package:ecommerce_core_app/features/on_demand/data/models/on_demand_runner_model.dart';
import 'package:ecommerce_core_app/features/on_demand/data/models/on_demand_supplier_model.dart';
import 'package:ecommerce_core_app/features/on_demand/logic/on_demand_cubit.dart';
import 'package:ecommerce_core_app/features/on_demand/logic/on_demand_state.dart';
import 'package:ecommerce_core_app/features/partners/ui/supplier_ledger_screen.dart';

class _MainPartnerOption {
  final String id;
  final String name;
  final String phone;
  final double balance;
  final String sourceCollection;

  const _MainPartnerOption({
    required this.id,
    required this.name,
    required this.phone,
    required this.balance,
    required this.sourceCollection,
  });
}

class OnDemandSuppliersScreen extends StatefulWidget {
  const OnDemandSuppliersScreen({super.key});

  @override
  State<OnDemandSuppliersScreen> createState() =>
      _OnDemandSuppliersScreenState();
}

class _OnDemandSuppliersScreenState extends State<OnDemandSuppliersScreen> {
  final TextEditingController _searchController = TextEditingController();
  String _searchQuery = '';
  bool _onlyActiveFilter = false;
  int _lastHandledNonce = -1;
  bool _suppressListenerFeedback = false;

  static final TextInputFormatter _decimalFormatter =
  FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d{0,2}'));

  @override
  void initState() {
    super.initState();
    _lastHandledNonce = context.read<OnDemandCubit>().state.feedbackNonce;
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  String _cleanNum(double value) {
    return odRoundMoney(value)
        .toStringAsFixed(2)
        .replaceAll(RegExp(r'\.00$'), '');
  }

  String _sanitizePhone(String raw) {
    return raw
        .replaceAll(RegExp(r'[\u200E\u200F\u202A-\u202E\s\-\(\)]'), '')
        .trim();
  }

  void _disposeResourcesSafe(
      List<TextEditingController> ctrls, [
        List<FocusNode> nodes = const [],
      ]) {
    Future<void>.delayed(const Duration(milliseconds: 500), () {
      for (final c in ctrls) {
        c.dispose();
      }
      for (final n in nodes) {
        n.dispose();
      }
    });
  }

  void _hideKeyboardWithNode(BuildContext ctx, FocusNode unfocusNode) {
    FocusScope.of(ctx).requestFocus(unfocusNode);
    SystemChannels.textInput.invokeMethod('TextInput.hide');
  }

  Future<void> _openUnifiedSupplierLedger(
      BuildContext context,
      OnDemandSupplierModel sup,
      ) async {
    double stockBalance = 0.0;
    String? stockDocId;

    if (sup.linkedPartnerId.trim().isNotEmpty) {
      stockDocId = sup.linkedPartnerId.trim();
      try {
        final doc = await FirebaseFirestore.instance
            .collection('suppliers')
            .doc(stockDocId)
            .get();
        if (doc.exists && doc.data() != null) {
          final rawBal = doc.data()!['balance'];
          if (rawBal is num) {
            stockBalance = rawBal.toDouble();
          } else {
            stockBalance = double.tryParse(rawBal?.toString() ?? '') ?? 0.0;
          }
        }
      } catch (_) {}
    }

    if (!context.mounted) return;
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => PartnerLedgerScreen(
          partnerId: stockDocId ?? sup.id,
          partnerName: sup.name,
          partnerType: 'supplier',
          currentBalance: stockBalance,
          stockSupplierId: stockDocId,
          onDemandSupplierId: sup.id,
        ),
      ),
    );
  }

  /// فتح جهات اتصال الهاتف لاختيار رقم الهاتف أو الواتساب
  Future<void> _pickPhoneFromContacts({
    required BuildContext sheetCtx,
    required FocusNode unfocusNode,
    required TextEditingController targetCtrl,
    TextEditingController? autoFillNameCtrl,
    TextEditingController? autoFillSecondaryPhoneCtrl,
    required bool isArabic,
  }) async {
    _hideKeyboardWithNode(sheetCtx, unfocusNode);

    try {
      final granted = await FlutterContacts.requestPermission(readonly: true);
      if (!granted) {
        if (!sheetCtx.mounted) return;
        await OnDemandUI.showStatusDialog(
          context: sheetCtx,
          title: isArabic ? 'صلاحية جهات الاتصال' : 'Contacts Permission',
          message: isArabic
              ? 'يرجى السماح للتطبيق بالوصول لجهات الاتصال لاختيار الرقم.'
              : 'Please allow contacts permission to pick a phone number.',
          isError: true,
        );
        return;
      }

      Contact? contact = await FlutterContacts.openExternalPick();
      if (contact == null) return;

      if (contact.phones.isEmpty && contact.id.isNotEmpty) {
        contact = await FlutterContacts.getContact(
          contact.id,
          withProperties: true,
        );
      }

      if (contact == null || contact.phones.isEmpty) {
        if (!sheetCtx.mounted) return;
        await OnDemandUI.showStatusDialog(
          context: sheetCtx,
          title: isArabic ? 'تنبيه' : 'Notice',
          message: isArabic
              ? 'جهة الاتصال المختارة لا تحتوي على رقم هاتف.'
              : 'Selected contact has no phone number.',
          isError: true,
        );
        return;
      }

      final uniquePhones = <String>[];
      for (final p in contact.phones) {
        final cleaned = _sanitizePhone(p.number);
        if (cleaned.isNotEmpty && !uniquePhones.contains(cleaned)) {
          uniquePhones.add(cleaned);
        }
      }

      if (uniquePhones.isEmpty) return;

      String? chosenPhone = uniquePhones.first;
      if (uniquePhones.length > 1 && sheetCtx.mounted) {
        chosenPhone = await OnDemandUI.showOptionPickerModal<String>(
          context: sheetCtx,
          title: isArabic
              ? 'اختر الرقم — ${contact.displayName}'
              : 'Select Number — ${contact.displayName}',
          options: uniquePhones
              .map(
                (numStr) => OnDemandPickerOption<String>(
              value: numStr,
              label: numStr,
              icon: Icons.phone_rounded,
            ),
          )
              .toList(),
        );
      }

      if (chosenPhone != null && chosenPhone.isNotEmpty) {
        targetCtrl.text = chosenPhone;
        if (autoFillNameCtrl != null &&
            autoFillNameCtrl.text.trim().isEmpty &&
            contact.displayName.trim().isNotEmpty) {
          autoFillNameCtrl.text = contact.displayName.trim();
        }
        if (autoFillSecondaryPhoneCtrl != null &&
            autoFillSecondaryPhoneCtrl.text.trim().isEmpty) {
          autoFillSecondaryPhoneCtrl.text = chosenPhone;
        }
      }
    } catch (e) {
      if (!sheetCtx.mounted) return;
      await OnDemandUI.showStatusDialog(
        context: sheetCtx,
        title: isArabic ? 'تنبيه' : 'Notice',
        message: isArabic
            ? 'تعذر فتح جهات الاتصال: $e'
            : 'Could not open contacts: $e',
        isError: true,
      );
    } finally {
      if (sheetCtx.mounted) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (sheetCtx.mounted) _hideKeyboardWithNode(sheetCtx, unfocusNode);
        });
      }
    }
  }

  String _runnerSubtitle(OnDemandRunnerModel r, bool isArabic) {
    final parts = <String>[
      if (r.phone.isNotEmpty) r.phone,
      if (r.assignedAreas.isNotEmpty) r.assignedAreas.join('، '),
      isArabic
          ? 'عهدة: ${context.fmtNum(_cleanNum(r.custodyBalance))} ج'
          : 'Custody: ${r.custodyBalance} EGP',
    ];
    return parts.join(' • ');
  }

  /// جلب الموردين المسجلين في الدفتر الرئيسي (suppliers / partners) للربط المالي الموحد
  Future<List<_MainPartnerOption>> _loadMainPartnerOptions() async {
    final db = FirebaseFirestore.instance;
    final Map<String, _MainPartnerOption> merged = {};

    try {
      final supSnap = await db.collection('suppliers').get();
      for (final doc in supSnap.docs) {
        final data = doc.data();
        final name =
        (data['name'] ?? data['companyName'] ?? '').toString().trim();
        if (name.isEmpty) continue;
        final rawBal = data['balance'];
        final bal = rawBal is num
            ? rawBal.toDouble()
            : (double.tryParse(rawBal?.toString() ?? '') ?? 0.0);
        merged[doc.id] = _MainPartnerOption(
          id: doc.id,
          name: name,
          phone: (data['phone'] ?? '').toString().trim(),
          balance: bal,
          sourceCollection: 'suppliers',
        );
      }
    } catch (_) {}

    try {
      final partnerSnap = await db.collection('partners').get();
      for (final doc in partnerSnap.docs) {
        if (merged.containsKey(doc.id)) continue;
        final data = doc.data();
        final name =
        (data['name'] ?? data['companyName'] ?? '').toString().trim();
        if (name.isEmpty) continue;
        final rawBal = data['balance'];
        final bal = rawBal is num
            ? rawBal.toDouble()
            : (double.tryParse(rawBal?.toString() ?? '') ?? 0.0);
        merged[doc.id] = _MainPartnerOption(
          id: doc.id,
          name: name,
          phone: (data['phone'] ?? '').toString().trim(),
          balance: bal,
          sourceCollection: 'partners',
        );
      }
    } catch (_) {}

    final list = merged.values.toList()
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    return list;
  }

  /// نافذة Modal لاختيار المورد الرئيسي المربوط محاسبياً (بدون Dropdowns)
  Future<_MainPartnerOption?> _openPartnerLinkPickerModal({
    required BuildContext parentCtx,
    required String currentLinkedId,
    required bool isArabic,
  }) async {
    final options = await _loadMainPartnerOptions();
    if (!parentCtx.mounted) return null;

    const clearSentinel = '__clear_link__';
    final picked = await OnDemandUI.showDarkModal<dynamic>(
      context: parentCtx,
      title: isArabic
          ? 'ربط بدفتر الموردين الرئيسي'
          : 'Link to Main Supplier Ledger',
      maxHeightFactor: 0.72,
      builder: (modalCtx) {
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              isArabic
                  ? 'اربط مورد التوريد بسجله في دفتر الموردين الرئيسي لتوحيد الذمة المالية ومنع تكرار الحسابات.'
                  : 'Link this on-demand supplier to their main supplier ledger to unify balances.',
              style: const TextStyle(
                fontFamily: OnDemandUI.fontFamily,
                color: Colors.white60,
                fontSize: 12,
                height: 1.45,
              ),
            ),
            const SizedBox(height: 12),
            InkWell(
              onTap: () => Navigator.of(modalCtx).pop(clearSentinel),
              borderRadius: BorderRadius.circular(12),
              child: Container(
                margin: const EdgeInsets.only(bottom: 10),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: currentLinkedId.isEmpty
                      ? OnDemandUI.brandOrange.withValues(alpha: 0.14)
                      : OnDemandUI.navyBg,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: currentLinkedId.isEmpty
                        ? OnDemandUI.brandOrange
                        : OnDemandUI.borderPetrol,
                  ),
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.link_off_rounded,
                      color: currentLinkedId.isEmpty
                          ? OnDemandUI.brandOrange
                          : Colors.white54,
                      size: 20,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        isArabic
                            ? 'بدون ربط (حساب توريد مستقل)'
                            : 'Not linked (Standalone On-Demand account)',
                        style: const TextStyle(
                          fontFamily: OnDemandUI.fontFamily,
                          color: Colors.white,
                          fontSize: 13,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            if (options.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 18),
                child: Text(
                  isArabic
                      ? 'لا يوجد موردون مسجلون في دفتر الموردين الرئيسي حالياً.'
                      : 'No main suppliers found in Firestore yet.',
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontFamily: OnDemandUI.fontFamily,
                    color: Colors.white54,
                    fontSize: 12.5,
                  ),
                ),
              )
            else
              ...options.map((opt) {
                final isSelected = currentLinkedId == opt.id;
                return InkWell(
                  onTap: () => Navigator.of(modalCtx).pop(opt),
                  borderRadius: BorderRadius.circular(12),
                  child: Container(
                    margin: const EdgeInsets.only(bottom: 8),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: isSelected
                          ? OnDemandUI.successGreen.withValues(alpha: 0.14)
                          : OnDemandUI.navyBg,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: isSelected
                            ? OnDemandUI.successGreen
                            : OnDemandUI.borderPetrol,
                      ),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          isSelected
                              ? Icons.check_circle_rounded
                              : Icons.store_mall_directory_rounded,
                          color: isSelected
                              ? OnDemandUI.successGreen
                              : OnDemandUI.brandOrange,
                          size: 20,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                opt.name,
                                style: const TextStyle(
                                  fontFamily: OnDemandUI.fontFamily,
                                  color: Colors.white,
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              if (opt.phone.isNotEmpty)
                                Text(
                                  opt.phone,
                                  style: const TextStyle(
                                    fontFamily: OnDemandUI.fontFamily,
                                    color: Colors.white60,
                                    fontSize: 11.5,
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              }),
          ],
        );
      },
    );

    if (picked == null) return null;
    if (picked == clearSentinel) {
      return const _MainPartnerOption(
        id: '',
        name: '',
        phone: '',
        balance: 0.0,
        sourceCollection: 'suppliers',
      );
    }
    if (picked is _MainPartnerOption) return picked;
    return null;
  }

  /// نافذة إضافة أو تعديل مورد توريد عند الطلب (بدون أي Dropdowns)
  Future<void> _openSupplierFormModal({OnDemandSupplierModel? existing}) async {
    FocusManager.instance.primaryFocus?.unfocus();
    final bool isArabic = context.isArabicRead;
    final cubit = context.read<OnDemandCubit>();
    final globalConfig = cubit.state.config;
    final runners = cubit.state.runners
        .where((r) => r.isActive && !r.isArchived)
        .toList();

    final unfocusNode = FocusNode();
    final nameCtrl = TextEditingController(text: existing?.name ?? '');
    final phoneCtrl = TextEditingController(text: existing?.phone ?? '');
    final whatsappCtrl =
    TextEditingController(text: existing?.whatsappNumber ?? '');
    final pickupAreaCtrl =
    TextEditingController(text: existing?.pickupArea ?? '');
    final addressCtrl = TextEditingController(text: existing?.address ?? '');
    final tgChatCtrl =
    TextEditingController(text: existing?.telegramChatId ?? '');
    final tgChannelCtrl =
    TextEditingController(text: existing?.telegramSourceChannelId ?? '');
    final sheetUrlCtrl =
    TextEditingController(text: existing?.googleSheetUrl ?? '');
    final customPercentCtrl = TextEditingController(
      text: existing?.customProfitPercent != null
          ? _cleanNum(existing!.customProfitPercent!)
          : '',
    );
    final customFloorCtrl = TextEditingController(
      text: existing?.customMinProfitFloorEgp != null
          ? _cleanNum(existing!.customMinProfitFloorEgp!)
          : '',
    );
    final urgentThresholdCtrl = TextEditingController(
      text: existing?.urgentThresholdEgp != null
          ? _cleanNum(existing!.urgentThresholdEgp!)
          : '',
    );
    final notesCtrl = TextEditingController(text: existing?.notes ?? '');

    CatalogSourceType sourceType =
        existing?.catalogSourceType ?? CatalogSourceType.telegramForward;
    SupplierContactChannel contactChannel =
        existing?.contactChannel ?? SupplierContactChannel.both;
    String selectedRunnerId = existing?.assignedRunnerId ?? '';
    String selectedRunnerName = existing?.assignedRunnerName ?? '';
    String linkedPartnerId = existing?.linkedPartnerId ?? '';
    String linkedPartnerLabel = existing?.linkedPartnerId.isNotEmpty == true
        ? (isArabic
        ? 'مربوط بحساب مخزون (${existing!.linkedPartnerId})'
        : 'Linked (${existing!.linkedPartnerId})')
        : '';
    bool useBatchInquiry = existing?.useBatchInquiry ?? true;
    final List<String> batchSlots =
    List<String>.from(existing?.batchScheduleSlots ?? const []);
    bool isActive = existing?.isActive ?? true;
    bool autoSyncEnabled = existing?.autoSyncEnabled ?? true;

    _suppressListenerFeedback = true;

    final savedMessage = await OnDemandUI.showDarkModal<String>(
      context: context,
      title: existing == null
          ? (isArabic ? 'إضافة مورد توريد جديد' : 'Add On-Demand Supplier')
          : (isArabic ? 'تعديل بيانات المورد' : 'Edit Supplier'),
      maxHeightFactor: 0.92,
      builder: (sheetCtx) {
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            final inheritedSlotsLabel = globalConfig.defaultBatchSlots
                .map((s) =>
                OnDemandConfigModel.formatSlot12Hour(s, isArabic: isArabic))
                .join(' • ');

            return Focus(
              focusNode: unfocusNode,
              child: GestureDetector(
                behavior: HitTestBehavior.translucent,
                onTap: () => _hideKeyboardWithNode(sheetCtx, unfocusNode),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    TextField(
                      controller: nameCtrl,
                      style: const TextStyle(
                        fontFamily: OnDemandUI.fontFamily,
                        color: Colors.white,
                      ),
                      decoration: OnDemandUI.fieldDecoration(
                        isArabic ? 'اسم المورد *' : 'Supplier Name *',
                        prefixIcon: Icons.storefront_rounded,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: phoneCtrl,
                            keyboardType: TextInputType.phone,
                            style: const TextStyle(
                              fontFamily: OnDemandUI.fontFamily,
                              color: Colors.white,
                              fontSize: 13,
                            ),
                            decoration: OnDemandUI.fieldDecoration(
                              isArabic ? 'رقم الهاتف' : 'Phone',
                              prefixIcon: Icons.phone_rounded,
                              suffixIcon: IconButton(
                                tooltip: isArabic
                                    ? 'اختيار من جهات الاتصال'
                                    : 'Pick from Contacts',
                                onPressed: () => _pickPhoneFromContacts(
                                  sheetCtx: sheetCtx,
                                  unfocusNode: unfocusNode,
                                  targetCtrl: phoneCtrl,
                                  autoFillNameCtrl: nameCtrl,
                                  autoFillSecondaryPhoneCtrl: whatsappCtrl,
                                  isArabic: isArabic,
                                ),
                                icon: const Icon(
                                  Icons.contacts_rounded,
                                  color: OnDemandUI.brandOrange,
                                  size: 20,
                                ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: TextField(
                            controller: whatsappCtrl,
                            keyboardType: TextInputType.phone,
                            style: const TextStyle(
                              fontFamily: OnDemandUI.fontFamily,
                              color: Colors.white,
                              fontSize: 13,
                            ),
                            decoration: OnDemandUI.fieldDecoration(
                              isArabic ? 'واتساب الحجز' : 'WhatsApp',
                              prefixIcon: Icons.chat_rounded,
                              suffixIcon: IconButton(
                                tooltip: isArabic
                                    ? 'اختيار من جهات الاتصال'
                                    : 'Pick from Contacts',
                                onPressed: () => _pickPhoneFromContacts(
                                  sheetCtx: sheetCtx,
                                  unfocusNode: unfocusNode,
                                  targetCtrl: whatsappCtrl,
                                  autoFillNameCtrl: nameCtrl,
                                  isArabic: isArabic,
                                ),
                                icon: const Icon(
                                  Icons.contacts_rounded,
                                  color: OnDemandUI.brandOrange,
                                  size: 20,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: pickupAreaCtrl,
                            style: const TextStyle(
                              fontFamily: OnDemandUI.fontFamily,
                              color: Colors.white,
                            ),
                            decoration: OnDemandUI.fieldDecoration(
                              isArabic ? 'منطقة الاستلام' : 'Pickup Area',
                              prefixIcon: Icons.location_on_outlined,
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: TextField(
                            controller: addressCtrl,
                            style: const TextStyle(
                              fontFamily: OnDemandUI.fontFamily,
                              color: Colors.white,
                            ),
                            decoration: OnDemandUI.fieldDecoration(
                              isArabic ? 'العنوان التفصيلي' : 'Address',
                              prefixIcon: Icons.home_work_outlined,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),

                    // ربط المورد بدفتر الموردين الرئيسي لتوحيد الذمة المالية
                    OnDemandUI.buildModalSelectorField(
                      label: isArabic
                          ? 'الربط بدفتر الموردين الرئيسي (مخزون + توريد)'
                          : 'Main Supplier Ledger Link',
                      valueText: linkedPartnerId.isNotEmpty
                          ? (linkedPartnerLabel.isNotEmpty
                          ? linkedPartnerLabel
                          : (isArabic
                          ? 'مربوط بنجاح ✅ ($linkedPartnerId)'
                          : 'Linked ✅ ($linkedPartnerId)'))
                          : (isArabic
                          ? 'غير مربوط (توريد بدون مخزون)'
                          : 'Not linked (On-Demand Only)'),
                      icon: Icons.account_balance_rounded,
                      onTap: () async {
                        _hideKeyboardWithNode(sheetCtx, unfocusNode);
                        final pickedOpt = await _openPartnerLinkPickerModal(
                          parentCtx: sheetCtx,
                          currentLinkedId: linkedPartnerId,
                          isArabic: isArabic,
                        );
                        if (sheetCtx.mounted) {
                          _hideKeyboardWithNode(sheetCtx, unfocusNode);
                        }
                        if (pickedOpt != null) {
                          setModalState(() {
                            linkedPartnerId = pickedOpt.id;
                            linkedPartnerLabel = pickedOpt.id.isNotEmpty
                                ? '${pickedOpt.name} (${isArabic ? 'مخزون + توريد' : 'Hybrid'})'
                                : '';
                          });
                        }
                      },
                    ),
                    const SizedBox(height: 10),

                    OnDemandUI.buildModalSelectorField(
                      label: isArabic
                          ? 'مصدر تحديث الكتالوج (أتمتة)'
                          : 'Catalog Sync Source',
                      valueText: sourceType.label(isArabic),
                      icon: Icons.sync_alt_rounded,
                      onTap: () async {
                        _hideKeyboardWithNode(sheetCtx, unfocusNode);
                        final picked = await OnDemandUI
                            .showOptionPickerModal<CatalogSourceType>(
                          context: sheetCtx,
                          title: isArabic
                              ? 'اختر مصدر الكتالوج'
                              : 'Select Catalog Source',
                          selectedValue: sourceType,
                          options: CatalogSourceType.values
                              .map(
                                (s) => OnDemandPickerOption(
                              value: s,
                              label: s.label(isArabic),
                              icon: Icons.cloud_sync_rounded,
                            ),
                          )
                              .toList(),
                        );
                        if (sheetCtx.mounted) {
                          _hideKeyboardWithNode(sheetCtx, unfocusNode);
                        }
                        if (picked != null) {
                          setModalState(() => sourceType = picked);
                        }
                      },
                    ),
                    const SizedBox(height: 10),

                    OnDemandUI.buildModalSelectorField(
                      label: isArabic
                          ? 'قناة تأكيد الأوردرات مع المورد'
                          : 'Order Confirmation Channel',
                      valueText: contactChannel.label(isArabic),
                      icon: Icons.smart_toy_rounded,
                      onTap: () async {
                        _hideKeyboardWithNode(sheetCtx, unfocusNode);
                        final picked = await OnDemandUI
                            .showOptionPickerModal<SupplierContactChannel>(
                          context: sheetCtx,
                          title: isArabic
                              ? 'اختر قناة التأكيد'
                              : 'Select Confirmation Channel',
                          selectedValue: contactChannel,
                          options: SupplierContactChannel.values
                              .map(
                                (c) => OnDemandPickerOption(
                              value: c,
                              label: c.label(isArabic),
                              icon:
                              c == SupplierContactChannel.whatsappDirect
                                  ? Icons.chat_rounded
                                  : Icons.bolt_rounded,
                            ),
                          )
                              .toList(),
                        );
                        if (sheetCtx.mounted) {
                          _hideKeyboardWithNode(sheetCtx, unfocusNode);
                        }
                        if (picked != null) {
                          setModalState(() => contactChannel = picked);
                        }
                      },
                    ),
                    const SizedBox(height: 10),

                    // قسم نظام الدفعات المجمّعة للمورد (بدون إزعاج)
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: OnDemandUI.cardPetrol,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: useBatchInquiry
                              ? OnDemandUI.brandOrange.withValues(alpha: 0.65)
                              : OnDemandUI.borderPetrol,
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          SwitchListTile(
                            contentPadding: EdgeInsets.zero,
                            dense: true,
                            title: Text(
                              isArabic
                                  ? 'تجميع الاستعلام في دفعات يومية (بدون إزعاج)'
                                  : 'Group Inquiries into Daily Batches',
                              style: const TextStyle(
                                fontFamily: OnDemandUI.fontFamily,
                                color: Colors.white,
                                fontSize: 12.5,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            subtitle: Text(
                              useBatchInquiry
                                  ? (isArabic
                                  ? 'المواعيد الموروثة عند الترك فارغاً: $inheritedSlotsLabel'
                                  : 'Default slots if empty: $inheritedSlotsLabel')
                                  : (isArabic
                                  ? 'إرسال فوري مع كل طلب بدون انتظار الدفعة'
                                  : 'Instant inquiry on every order'),
                              style: const TextStyle(
                                fontFamily: OnDemandUI.fontFamily,
                                color: Colors.white60,
                                fontSize: 11,
                              ),
                            ),
                            value: useBatchInquiry,
                            activeThumbColor: OnDemandUI.brandOrange,
                            activeTrackColor:
                            OnDemandUI.brandOrange.withValues(alpha: 0.35),
                            onChanged: (v) {
                              _hideKeyboardWithNode(sheetCtx, unfocusNode);
                              setModalState(() => useBatchInquiry = v);
                            },
                          ),
                          if (useBatchInquiry) ...[
                            const SizedBox(height: 8),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                  isArabic
                                      ? 'مواعيد خاصة لهذا المورد (اختياري):'
                                      : 'Custom Batch Slots (Optional):',
                                  style: const TextStyle(
                                    fontFamily: OnDemandUI.fontFamily,
                                    color: Colors.white70,
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                InkWell(
                                  onTap: () async {
                                    _hideKeyboardWithNode(
                                      sheetCtx,
                                      unfocusNode,
                                    );
                                    final picked = await showTimePicker(
                                      context: sheetCtx,
                                      initialTime:
                                      const TimeOfDay(hour: 13, minute: 0),
                                    );
                                    if (sheetCtx.mounted) {
                                      _hideKeyboardWithNode(
                                        sheetCtx,
                                        unfocusNode,
                                      );
                                    }
                                    if (picked == null) return;
                                    final formatted =
                                        '${picked.hour.toString().padLeft(2, '0')}:${picked.minute.toString().padLeft(2, '0')}';
                                    if (!batchSlots.contains(formatted)) {
                                      setModalState(() {
                                        batchSlots.add(formatted);
                                        batchSlots.sort();
                                      });
                                    }
                                  },
                                  borderRadius: BorderRadius.circular(8),
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 4,
                                    ),
                                    decoration: BoxDecoration(
                                      color: OnDemandUI.brandOrange
                                          .withValues(alpha: 0.16),
                                      borderRadius: BorderRadius.circular(8),
                                      border: Border.all(
                                        color: OnDemandUI.brandOrange,
                                      ),
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        const Icon(
                                          Icons.add_alarm_rounded,
                                          size: 14,
                                          color: OnDemandUI.brandOrange,
                                        ),
                                        const SizedBox(width: 4),
                                        Text(
                                          isArabic ? 'إضافة ميعاد' : 'Add Slot',
                                          style: const TextStyle(
                                            fontFamily: OnDemandUI.fontFamily,
                                            color: OnDemandUI.brandOrange,
                                            fontSize: 11,
                                            fontWeight: FontWeight.bold,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            if (batchSlots.isEmpty)
                              Text(
                                isArabic
                                    ? 'يستخدم المواعيد العامة للإعدادات تلقائياً ($inheritedSlotsLabel)'
                                    : 'Inheriting global slots ($inheritedSlotsLabel)',
                                style: const TextStyle(
                                  fontFamily: OnDemandUI.fontFamily,
                                  color: OnDemandUI.infoCyan,
                                  fontSize: 11,
                                ),
                              )
                            else
                              Wrap(
                                spacing: 6,
                                runSpacing: 6,
                                children: batchSlots.map((slot) {
                                  return Chip(
                                    backgroundColor: OnDemandUI.navyBg,
                                    side: const BorderSide(
                                      color: OnDemandUI.brandOrange,
                                    ),
                                    label: Text(
                                      OnDemandConfigModel.formatSlot12Hour(
                                        slot,
                                        isArabic: isArabic,
                                      ),
                                      style: const TextStyle(
                                        fontFamily: OnDemandUI.fontFamily,
                                        color: Colors.white,
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                    deleteIcon: const Icon(
                                      Icons.close_rounded,
                                      size: 14,
                                      color: OnDemandUI.dangerRed,
                                    ),
                                    onDeleted: () => setModalState(
                                          () => batchSlots.remove(slot),
                                    ),
                                  );
                                }).toList(),
                              ),
                            const SizedBox(height: 10),
                            TextField(
                              controller: urgentThresholdCtrl,
                              keyboardType:
                              const TextInputType.numberWithOptions(
                                decimal: true,
                              ),
                              inputFormatters: [_decimalFormatter],
                              style: const TextStyle(
                                fontFamily: OnDemandUI.fontFamily,
                                color: OnDemandUI.brandOrange,
                                fontSize: 13,
                              ),
                              decoration: OnDemandUI.fieldDecoration(
                                isArabic
                                    ? 'حد الاستعلام الفوري الخاص (ج) — اتركه فارغاً للعام (${_cleanNum(globalConfig.urgentInquiryThresholdEgp)})'
                                    : 'Custom Urgent Limit (EGP) — Optional',
                                prefixIcon: Icons.flash_on_rounded,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: 10),

                    if (contactChannel !=
                        SupplierContactChannel.whatsappDirect) ...[
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: tgChatCtrl,
                              textDirection: TextDirection.ltr,
                              style: const TextStyle(
                                fontFamily: OnDemandUI.fontFamily,
                                color: OnDemandUI.infoCyan,
                                fontSize: 13,
                              ),
                              decoration: OnDemandUI.fieldDecoration(
                                isArabic
                                    ? 'Telegram Chat ID (للبوت)'
                                    : 'Telegram Chat ID',
                                prefixIcon: Icons.telegram,
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: TextField(
                              controller: tgChannelCtrl,
                              textDirection: TextDirection.ltr,
                              style: const TextStyle(
                                fontFamily: OnDemandUI.fontFamily,
                                color: Colors.white,
                                fontSize: 13,
                              ),
                              decoration: OnDemandUI.fieldDecoration(
                                isArabic ? 'معرف القناة / الشات' : 'Channel ID',
                                prefixIcon: Icons.tag_rounded,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                    ],

                    if (sourceType == CatalogSourceType.googleSheet ||
                        sheetUrlCtrl.text.trim().isNotEmpty) ...[
                      TextField(
                        controller: sheetUrlCtrl,
                        textDirection: TextDirection.ltr,
                        style: const TextStyle(
                          fontFamily: OnDemandUI.fontFamily,
                          color: Colors.white,
                          fontSize: 12.5,
                        ),
                        decoration: OnDemandUI.fieldDecoration(
                          isArabic
                              ? 'رابط ملف Google Sheet'
                              : 'Google Sheet CSV/Published URL',
                          prefixIcon: Icons.table_chart_rounded,
                        ),
                      ),
                      const SizedBox(height: 10),
                    ],

                    OnDemandUI.buildModalSelectorField(
                      label: isArabic
                          ? 'مندوب التجميع الافتراضي للمورد'
                          : 'Default Pickup Runner',
                      valueText: selectedRunnerName.isNotEmpty
                          ? selectedRunnerName
                          : (isArabic ? 'غير محدد بعد' : 'Not assigned yet'),
                      icon: Icons.delivery_dining_rounded,
                      onTap: () async {
                        _hideKeyboardWithNode(sheetCtx, unfocusNode);
                        const noRunnerSentinel = '__none__';
                        final options = <OnDemandPickerOption<String>>[
                          OnDemandPickerOption<String>(
                            value: noRunnerSentinel,
                            label: isArabic
                                ? 'بدون مندوب ثابت'
                                : 'No fixed runner',
                            icon: Icons.remove_circle_outline_rounded,
                          ),
                          ...runners.map(
                                (r) => OnDemandPickerOption<String>(
                              value: r.id,
                              label: r.name,
                              subtitle: _runnerSubtitle(r, isArabic),
                              icon: Icons.person_pin_circle_rounded,
                            ),
                          ),
                        ];
                        final pickedId =
                        await OnDemandUI.showOptionPickerModal<String>(
                          context: sheetCtx,
                          title: isArabic
                              ? 'اختر مندوب التجميع'
                              : 'Select Pickup Runner',
                          selectedValue: selectedRunnerId.isEmpty
                              ? noRunnerSentinel
                              : selectedRunnerId,
                          options: options,
                        );
                        if (sheetCtx.mounted) {
                          _hideKeyboardWithNode(sheetCtx, unfocusNode);
                        }
                        if (pickedId == null) return;
                        if (pickedId == noRunnerSentinel) {
                          setModalState(() {
                            selectedRunnerId = '';
                            selectedRunnerName = '';
                          });
                        } else {
                          final matched = runners.firstWhere(
                                (r) => r.id == pickedId,
                          );
                          setModalState(() {
                            selectedRunnerId = matched.id;
                            selectedRunnerName = matched.name;
                          });
                        }
                      },
                    ),
                    const SizedBox(height: 10),

                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: customPercentCtrl,
                            keyboardType: const TextInputType.numberWithOptions(
                              decimal: true,
                            ),
                            inputFormatters: [_decimalFormatter],
                            style: const TextStyle(
                              fontFamily: OnDemandUI.fontFamily,
                              color: OnDemandUI.brandOrange,
                            ),
                            decoration: OnDemandUI.fieldDecoration(
                              isArabic
                                  ? 'نسبة ربح خاصة % (اختياري)'
                                  : 'Custom Profit %',
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: TextField(
                            controller: customFloorCtrl,
                            keyboardType: const TextInputType.numberWithOptions(
                              decimal: true,
                            ),
                            inputFormatters: [_decimalFormatter],
                            style: const TextStyle(
                              fontFamily: OnDemandUI.fontFamily,
                              color: OnDemandUI.successGreen,
                            ),
                            decoration: OnDemandUI.fieldDecoration(
                              isArabic
                                  ? 'حد أدنى خاص (ج) (اختياري)'
                                  : 'Custom Floor (EGP)',
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),

                    TextField(
                      controller: notesCtrl,
                      maxLines: 2,
                      style: const TextStyle(
                        fontFamily: OnDemandUI.fontFamily,
                        color: Colors.white,
                      ),
                      decoration: OnDemandUI.fieldDecoration(
                        isArabic
                            ? 'ملاحظات المورد / مواعيد العمل'
                            : 'Supplier Notes & Hours',
                        prefixIcon: Icons.notes_rounded,
                      ),
                    ),
                    const SizedBox(height: 10),

                    Container(
                      decoration: BoxDecoration(
                        color: OnDemandUI.cardPetrol,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: OnDemandUI.borderPetrol),
                      ),
                      child: Column(
                        children: [
                          SwitchListTile(
                            dense: true,
                            title: Text(
                              isArabic
                                  ? 'تفعيل المزامنة التلقائية مع البوت / الشيت'
                                  : 'Enable Auto-Sync via Bot / Sheet',
                              style: const TextStyle(
                                fontFamily: OnDemandUI.fontFamily,
                                color: Colors.white,
                                fontSize: 13,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            value: autoSyncEnabled,
                            activeThumbColor: OnDemandUI.brandOrange,
                            activeTrackColor:
                            OnDemandUI.brandOrange.withValues(alpha: 0.35),
                            onChanged: (v) {
                              _hideKeyboardWithNode(sheetCtx, unfocusNode);
                              setModalState(() => autoSyncEnabled = v);
                            },
                          ),
                          const Divider(
                            color: OnDemandUI.borderPetrol,
                            height: 1,
                          ),
                          SwitchListTile(
                            dense: true,
                            title: Text(
                              isArabic
                                  ? 'المورد نشط ومسموح له باستقبال الأوردرات'
                                  : 'Supplier Active (Kill Switch)',
                              style: const TextStyle(
                                fontFamily: OnDemandUI.fontFamily,
                                color: Colors.white,
                                fontSize: 13,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            value: isActive,
                            activeThumbColor: OnDemandUI.successGreen,
                            activeTrackColor:
                            OnDemandUI.successGreen.withValues(alpha: 0.35),
                            onChanged: (v) {
                              _hideKeyboardWithNode(sheetCtx, unfocusNode);
                              setModalState(() => isActive = v);
                            },
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),

                    SizedBox(
                      height: 48,
                      child: ElevatedButton.icon(
                        onPressed: () async {
                          _hideKeyboardWithNode(sheetCtx, unfocusNode);
                          if (nameCtrl.text.trim().isEmpty) {
                            await OnDemandUI.showStatusDialog(
                              context: sheetCtx,
                              title: isArabic ? 'تنبيه' : 'Notice',
                              message: isArabic
                                  ? 'برجاء إدخال اسم المورد أولاً'
                                  : 'Please enter supplier name',
                              isError: true,
                            );
                            return;
                          }

                          final double? customPct =
                          customPercentCtrl.text.trim().isEmpty
                              ? null
                              : odParseDouble(customPercentCtrl.text);
                          final double? customFlr =
                          customFloorCtrl.text.trim().isEmpty
                              ? null
                              : odParseDouble(customFloorCtrl.text);
                          final double? customUrgent =
                          urgentThresholdCtrl.text.trim().isEmpty
                              ? null
                              : odParseDouble(urgentThresholdCtrl.text);

                          final now = DateTime.now();
                          final model = OnDemandSupplierModel(
                            id: existing?.id ?? '',
                            name: nameCtrl.text.trim(),
                            phone: phoneCtrl.text.trim(),
                            whatsappNumber: whatsappCtrl.text.trim().isNotEmpty
                                ? whatsappCtrl.text.trim()
                                : phoneCtrl.text.trim(),
                            pickupArea: pickupAreaCtrl.text.trim(),
                            address: addressCtrl.text.trim(),
                            notes: notesCtrl.text.trim(),
                            linkedPartnerId: linkedPartnerId,
                            useBatchInquiry: useBatchInquiry,
                            batchScheduleSlots: batchSlots,
                            urgentThresholdEgp: customUrgent,
                            catalogSourceType: sourceType,
                            contactChannel: contactChannel,
                            telegramChatId: tgChatCtrl.text.trim(),
                            telegramSourceChannelId: tgChannelCtrl.text.trim(),
                            googleSheetUrl: sheetUrlCtrl.text.trim(),
                            autoSyncEnabled: autoSyncEnabled,
                            lastSyncAt: existing?.lastSyncAt,
                            lastMessageHash: existing?.lastMessageHash ?? '',
                            assignedRunnerId: selectedRunnerId,
                            assignedRunnerName: selectedRunnerName,
                            customProfitPercent: customPct,
                            customMinProfitFloorEgp: customFlr,
                            totalOrdersAssigned:
                            existing?.totalOrdersAssigned ?? 0,
                            totalOrdersConfirmed:
                            existing?.totalOrdersConfirmed ?? 0,
                            totalOrdersRejected:
                            existing?.totalOrdersRejected ?? 0,
                            totalOrdersTimedOut:
                            existing?.totalOrdersTimedOut ?? 0,
                            pendingBalance: existing?.pendingBalance ?? 0.0,
                            payableBalance: existing?.payableBalance ?? 0.0,
                            totalPaidHistorically:
                            existing?.totalPaidHistorically ?? 0.0,
                            isActive: isActive,
                            isArchived: existing?.isArchived ?? false,
                            createdAt: existing?.createdAt ?? now,
                            updatedAt: now,
                          );

                          final ok = await cubit.saveSupplier(model);
                          final errMsg = cubit.state.errorMessage;
                          final okMsg = cubit.state.successMessage;
                          _lastHandledNonce = cubit.state.feedbackNonce;
                          cubit.clearFeedback();

                          if (ok) {
                            if (linkedPartnerId.trim().isNotEmpty &&
                                existing != null &&
                                existing.id.isNotEmpty) {
                              await FirebaseFirestore.instance
                                  .collection('suppliers')
                                  .doc(linkedPartnerId.trim())
                                  .set({
                                'linkedOnDemandSupplierId': existing.id,
                                'supplierMode': 'hybrid',
                                'updatedAt': FieldValue.serverTimestamp(),
                              }, SetOptions(merge: true)).catchError((_) {});                          }

                          if (sheetCtx.mounted) {
                          Navigator.of(sheetCtx).pop(
                          okMsg ??
                          (isArabic
                          ? 'تم حفظ بيانات المورد'
                              : 'Supplier saved'),
                          );
                          }
                          } else if (sheetCtx.mounted) {
                          await OnDemandUI.showStatusDialog(
                          context: sheetCtx,
                          title: isArabic ? 'تنبيه' : 'Notice',
                          message: errMsg ??
                          (isArabic
                          ? 'تعذر حفظ بيانات المورد'
                              : 'Failed to save supplier'),
                          isError: true,
                          );
                          }
                        },
                        style: ElevatedButton.styleFrom(
                          backgroundColor: OnDemandUI.brandOrange,
                          foregroundColor: OnDemandUI.navyBg,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        icon: const Icon(Icons.save_rounded),
                        label: Text(
                          isArabic ? 'حفظ بيانات المورد' : 'Save Supplier',
                          style: const TextStyle(
                            fontFamily: OnDemandUI.fontFamily,
                            fontSize: 15,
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
      },
    );

    _suppressListenerFeedback = false;

    _disposeResourcesSafe(
      [
        nameCtrl,
        phoneCtrl,
        whatsappCtrl,
        pickupAreaCtrl,
        addressCtrl,
        tgChatCtrl,
        tgChannelCtrl,
        sheetUrlCtrl,
        customPercentCtrl,
        customFloorCtrl,
        urgentThresholdCtrl,
        notesCtrl,
      ],
      [unfocusNode],
    );

    if (savedMessage != null && savedMessage.isNotEmpty && mounted) {
      await OnDemandUI.showStatusDialog(
        context: context,
        title: isArabic ? 'تم بنجاح' : 'Success',
        message: savedMessage,
      );
    }
  }

  /// نافذة تسوية / سداد رصيد مورد بقيد محاسبي مقاوم للتكرار
  Future<void> _openSettlementModal(OnDemandSupplierModel supplier) async {
    FocusManager.instance.primaryFocus?.unfocus();
    final bool isArabic = context.isArabicRead;
    final cubit = context.read<OnDemandCubit>();
    final unfocusNode = FocusNode();
    final amountCtrl = TextEditingController(
      text: supplier.payableBalance > 0
          ? _cleanNum(supplier.payableBalance)
          : '',
    );
    final notesCtrl = TextEditingController();
    String paymentMethod = isArabic ? 'نقدي / كاش' : 'Cash';
    bool allowDeductFromPending = false;

    _suppressListenerFeedback = true;

    final savedMessage = await OnDemandUI.showDarkModal<String>(
      context: context,
      title: isArabic
          ? 'تسوية وسداد — ${supplier.name}'
          : 'Settle Balance — ${supplier.name}',
      maxHeightFactor: 0.78,
      builder: (sheetCtx) {
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            return Focus(
              focusNode: unfocusNode,
              child: GestureDetector(
                behavior: HitTestBehavior.translucent,
                onTap: () => _hideKeyboardWithNode(sheetCtx, unfocusNode),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: OnDemandUI.cardPetrol,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: OnDemandUI.borderPetrol),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: _balanceStatBox(
                              label: isArabic ? 'مستحق معلق' : 'Pending',
                              amountText: OnDemandUI.formatMoney(
                                context,
                                supplier.pendingBalance,
                              ),
                              color: OnDemandUI.warningAmber,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: _balanceStatBox(
                              label: isArabic ? 'واجب السداد' : 'Payable',
                              amountText: OnDemandUI.formatMoney(
                                context,
                                supplier.payableBalance,
                              ),
                              color: OnDemandUI.brandOrange,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: amountCtrl,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      inputFormatters: [_decimalFormatter],
                      style: const TextStyle(
                        fontFamily: OnDemandUI.fontFamily,
                        color: OnDemandUI.brandOrange,
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                      ),
                      decoration: OnDemandUI.fieldDecoration(
                        isArabic
                            ? 'مبلغ السداد (ج.م)'
                            : 'Settlement Amount (EGP)',
                        prefixIcon: Icons.payments_rounded,
                      ),
                    ),
                    const SizedBox(height: 10),
                    OnDemandUI.buildModalSelectorField(
                      label: isArabic ? 'طريقة السداد' : 'Payment Method',
                      valueText: paymentMethod,
                      icon: Icons.account_balance_wallet_rounded,
                      onTap: () async {
                        _hideKeyboardWithNode(sheetCtx, unfocusNode);
                        final methods = isArabic
                            ? [
                          'نقدي / كاش',
                          'إنستا باي',
                          'تحويل بنكي',
                          'محفظة إلكترونية',
                        ]
                            : [
                          'Cash',
                          'InstaPay',
                          'Bank Transfer',
                          'E-Wallet',
                        ];
                        final picked =
                        await OnDemandUI.showOptionPickerModal<String>(
                          context: sheetCtx,
                          title: isArabic
                              ? 'اختر طريقة السداد'
                              : 'Payment Method',
                          selectedValue: paymentMethod,
                          options: methods
                              .map(
                                (m) => OnDemandPickerOption(
                              value: m,
                              label: m,
                              icon: Icons.check_circle_outline_rounded,
                            ),
                          )
                              .toList(),
                        );
                        if (sheetCtx.mounted) {
                          _hideKeyboardWithNode(sheetCtx, unfocusNode);
                        }
                        if (picked != null) {
                          setModalState(() => paymentMethod = picked);
                        }
                      },
                    ),
                    const SizedBox(height: 10),
                    if (supplier.pendingBalance > 0) ...[
                      Container(
                        decoration: BoxDecoration(
                          color: OnDemandUI.cardPetrol,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: OnDemandUI.borderPetrol),
                        ),
                        child: SwitchListTile(
                          dense: true,
                          title: Text(
                            isArabic
                                ? 'خصم الفارق من المستحق المعلق عند الحاجة'
                                : 'Deduct excess from pending balance if needed',
                            style: const TextStyle(
                              fontFamily: OnDemandUI.fontFamily,
                              color: Colors.white,
                              fontSize: 12.5,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          value: allowDeductFromPending,
                          activeThumbColor: OnDemandUI.brandOrange,
                          activeTrackColor:
                          OnDemandUI.brandOrange.withValues(alpha: 0.35),
                          onChanged: (v) {
                            _hideKeyboardWithNode(sheetCtx, unfocusNode);
                            setModalState(() => allowDeductFromPending = v);
                          },
                        ),
                      ),
                      const SizedBox(height: 10),
                    ],
                    TextField(
                      controller: notesCtrl,
                      style: const TextStyle(
                        fontFamily: OnDemandUI.fontFamily,
                        color: Colors.white,
                      ),
                      decoration: OnDemandUI.fieldDecoration(
                        isArabic
                            ? 'بيان / رقم مرجعي (اختياري)'
                            : 'Reference / Notes',
                        prefixIcon: Icons.receipt_long_rounded,
                      ),
                    ),
                    const SizedBox(height: 16),
                    SizedBox(
                      height: 48,
                      child: ElevatedButton.icon(
                        onPressed: () async {
                          _hideKeyboardWithNode(sheetCtx, unfocusNode);
                          final amt = odParseDouble(amountCtrl.text);
                          if (amt <= 0) {
                            await OnDemandUI.showStatusDialog(
                              context: sheetCtx,
                              title: isArabic ? 'تنبيه' : 'Notice',
                              message: isArabic
                                  ? 'برجاء إدخال مبلغ صحيح أكبر من صفر'
                                  : 'Enter an amount greater than zero',
                              isError: true,
                            );
                            return;
                          }
                          final ok = await cubit.settleSupplierBalance(
                            supplierId: supplier.id,
                            amount: amt,
                            paymentMethod: paymentMethod,
                            notes: notesCtrl.text,
                            allowDeductFromPendingIfNeeded:
                            allowDeductFromPending,
                          );
                          final errMsg = cubit.state.errorMessage;
                          final okMsg = cubit.state.successMessage;
                          _lastHandledNonce = cubit.state.feedbackNonce;
                          cubit.clearFeedback();

                          if (ok) {
                            if (sheetCtx.mounted) {
                              Navigator.of(sheetCtx).pop(
                                okMsg ??
                                    (isArabic
                                        ? 'تم تسجيل السداد'
                                        : 'Settlement recorded'),
                              );
                            }
                          } else if (sheetCtx.mounted) {
                            await OnDemandUI.showStatusDialog(
                              context: sheetCtx,
                              title: isArabic ? 'تنبيه' : 'Notice',
                              message: errMsg ??
                                  (isArabic
                                      ? 'تعذر تسجيل السداد'
                                      : 'Failed to settle balance'),
                              isError: true,
                            );
                          }
                        },
                        style: ElevatedButton.styleFrom(
                          backgroundColor: OnDemandUI.successGreen,
                          foregroundColor: OnDemandUI.navyBg,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        icon: const Icon(Icons.check_circle_rounded),
                        label: Text(
                          isArabic
                              ? 'تأكيد التسوية والقيد'
                              : 'Confirm Settlement',
                          style: const TextStyle(
                            fontFamily: OnDemandUI.fontFamily,
                            fontSize: 15,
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
      },
    );

    _suppressListenerFeedback = false;
    _disposeResourcesSafe([amountCtrl, notesCtrl], [unfocusNode]);

    if (savedMessage != null && savedMessage.isNotEmpty && mounted) {
      await OnDemandUI.showStatusDialog(
        context: context,
        title: isArabic ? 'تم بنجاح' : 'Success',
        message: savedMessage,
      );
    }
  }

  /// نافذة كشف حركات التوريد فقط (مع إمكانية الانتقال المباشر لكشف الحساب الموحّد الشامل)
  Future<void> _openSupplierLedgerModal(OnDemandSupplierModel supplier) async {
    FocusManager.instance.primaryFocus?.unfocus();
    final bool isArabic = context.isArabicRead;
    DateTime? filterStart;
    DateTime? filterEnd;

    await OnDemandUI.showDarkModal<void>(
      context: context,
      title: isArabic
          ? 'حركات التوريد — ${supplier.name}'
          : 'On-Demand Ledger — ${supplier.name}',
      maxHeightFactor: 0.88,
      builder: (sheetCtx) {
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            final rangeLabel = (filterStart != null && filterEnd != null)
                ? '${OnDemandUI.formatDate(context, filterStart!)} - ${OnDemandUI.formatDate(context, filterEnd!)}'
                : (isArabic ? 'كل الفترات' : 'All Dates');

            return BlocBuilder<OnDemandCubit, OnDemandState>(
              builder: (context, state) {
                final liveSupplier = state.suppliers.firstWhere(
                      (s) => s.id == supplier.id,
                  orElse: () => supplier,
                );

                final entries = state.ledgerEntries.where((e) {
                  if (e.entityType != OnDemandLedgerEntityType.supplier) {
                    return false;
                  }
                  if (e.entityId != supplier.id) return false;
                  if (filterStart != null && filterEnd != null) {
                    final s = DateTime(
                      filterStart!.year,
                      filterStart!.month,
                      filterStart!.day,
                    );
                    final end = DateTime(
                      filterEnd!.year,
                      filterEnd!.month,
                      filterEnd!.day,
                      23,
                      59,
                      59,
                    );
                    if (e.timestamp.isBefore(s) || e.timestamp.isAfter(end)) {
                      return false;
                    }
                  }
                  return true;
                }).toList();

                return Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: _balanceStatBox(
                            label: isArabic ? 'مستحق معلق' : 'Pending',
                            amountText: OnDemandUI.formatMoney(
                              context,
                              liveSupplier.pendingBalance,
                            ),
                            color: OnDemandUI.warningAmber,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: _balanceStatBox(
                            label: isArabic ? 'واجب السداد' : 'Payable',
                            amountText: OnDemandUI.formatMoney(
                              context,
                              liveSupplier.payableBalance,
                            ),
                            color: OnDemandUI.brandOrange,
                          ),
                        ),
                        const SizedBox(width: 8),
                        InkWell(
                          onTap: () async {
                            final picked = await showDateRangePicker(
                              context: sheetCtx,
                              firstDate: DateTime(2024, 1, 1),
                              lastDate: DateTime(2035, 12, 31),
                              initialDateRange:
                              (filterStart != null && filterEnd != null)
                                  ? DateTimeRange(
                                start: filterStart!,
                                end: filterEnd!,
                              )
                                  : null,
                            );
                            if (picked != null) {
                              setModalState(() {
                                filterStart = picked.start;
                                filterEnd = picked.end;
                              });
                            }
                          },
                          borderRadius: BorderRadius.circular(10),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 10,
                            ),
                            decoration: BoxDecoration(
                              color: OnDemandUI.petrolMid,
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: OnDemandUI.brandOrange
                                    .withValues(alpha: 0.6),
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(
                                  Icons.date_range_rounded,
                                  color: OnDemandUI.brandOrange,
                                  size: 17,
                                ),
                                const SizedBox(width: 4),
                                Text(
                                  rangeLabel,
                                  style: const TextStyle(
                                    fontFamily: OnDemandUI.fontFamily,
                                    color: Colors.white,
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                if (filterStart != null) ...[
                                  const SizedBox(width: 4),
                                  GestureDetector(
                                    onTap: () => setModalState(() {
                                      filterStart = null;
                                      filterEnd = null;
                                    }),
                                    child: const Icon(
                                      Icons.close_rounded,
                                      color: OnDemandUI.dangerRed,
                                      size: 15,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    OutlinedButton.icon(
                      onPressed: () {
                        Navigator.of(sheetCtx).pop();
                        _openUnifiedSupplierLedger(context, liveSupplier);
                      },
                      style: OutlinedButton.styleFrom(
                        foregroundColor: OnDemandUI.brandOrange,
                        side: const BorderSide(color: OnDemandUI.brandOrange),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                      icon: const Icon(Icons.account_balance_rounded, size: 17),
                      label: Text(
                        isArabic
                            ? 'فتح كشف الحساب الموحّد الشامل (مخزون + توريد)'
                            : 'Open Full Unified Ledger (Stock + On-Demand)',
                        style: const TextStyle(
                          fontFamily: OnDemandUI.fontFamily,
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    if (entries.isEmpty)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 28),
                        child: Text(
                          isArabic
                              ? 'لا توجد حركات محاسبية مسجلة لهذا المورد في الفترة المحددة'
                              : 'No ledger transactions found for this period',
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            fontFamily: OnDemandUI.fontFamily,
                            color: Colors.white60,
                            fontSize: 13,
                          ),
                        ),
                      )
                    else
                      ...entries.map((entry) {
                        final isDebit = entry.debit > 0;
                        final badgeColor = entry.isReversal
                            ? OnDemandUI.dangerRed
                            : (isDebit
                            ? OnDemandUI.successGreen
                            : OnDemandUI.brandOrange);

                        return Container(
                          margin: const EdgeInsets.only(bottom: 10),
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: OnDemandUI.cardPetrol,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: entry.isReversal
                                  ? OnDemandUI.dangerRed.withValues(alpha: 0.5)
                                  : OnDemandUI.borderPetrol,
                            ),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                mainAxisAlignment:
                                MainAxisAlignment.spaceBetween,
                                children: [
                                  Expanded(
                                    child: Text(
                                      entry.txType.label(isArabic),
                                      style: TextStyle(
                                        fontFamily: OnDemandUI.fontFamily,
                                        color: badgeColor,
                                        fontSize: 13,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                  ),
                                  Text(
                                    OnDemandUI.formatMoney(
                                      context,
                                      entry.amount.abs(),
                                    ),
                                    style: TextStyle(
                                      fontFamily: OnDemandUI.fontFamily,
                                      color: badgeColor,
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ],
                              ),
                              if (entry.notes.isNotEmpty) ...[
                                const SizedBox(height: 4),
                                Text(
                                  entry.notes,
                                  style: const TextStyle(
                                    fontFamily: OnDemandUI.fontFamily,
                                    color: Colors.white70,
                                    fontSize: 11.5,
                                  ),
                                ),
                              ],
                              const SizedBox(height: 6),
                              Row(
                                mainAxisAlignment:
                                MainAxisAlignment.spaceBetween,
                                children: [
                                  Text(
                                    entry.orderNumber != null
                                        ? 'OD-${context.fmtNum(entry.orderNumber!)}'
                                        : entry.paymentMethod,
                                    style: const TextStyle(
                                      fontFamily: OnDemandUI.fontFamily,
                                      color: Colors.white54,
                                      fontSize: 11,
                                    ),
                                  ),
                                  Text(
                                    OnDemandUI.formatDate(
                                      context,
                                      entry.timestamp,
                                    ),
                                    style: const TextStyle(
                                      fontFamily: OnDemandUI.fontFamily,
                                      color: Colors.white60,
                                      fontSize: 11,
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        );
                      }),
                  ],
                );
              },
            );
          },
        );
      },
    );
  }

  Widget _balanceStatBox({
    required String label,
    required String amountText,
    required Color color,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: OnDemandUI.navyBg,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withValues(alpha: 0.55)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontFamily: OnDemandUI.fontFamily,
              color: Colors.white60,
              fontSize: 10.5,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            amountText,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontFamily: OnDemandUI.fontFamily,
              color: color,
              fontSize: 12.5,
              fontWeight: FontWeight.bold,
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bool isArabic = context.isArabic;

    return Directionality(
      textDirection: context.appDirection,
      child: BlocConsumer<OnDemandCubit, OnDemandState>(
        listener: (context, state) async {
          if (state.feedbackNonce != _lastHandledNonce) {
            _lastHandledNonce = state.feedbackNonce;
            if (_suppressListenerFeedback) return;

            final cubit = context.read<OnDemandCubit>();
            final String? err = state.errorMessage;
            final String? okMsg = state.successMessage;

            if (err != null && err.isNotEmpty) {
              cubit.clearFeedback();
              await OnDemandUI.showStatusDialog(
                context: context,
                title: isArabic ? 'تنبيه' : 'Notice',
                message: err,
                isError: true,
              );
            } else if (okMsg != null && okMsg.isNotEmpty) {
              cubit.clearFeedback();
              await OnDemandUI.showStatusDialog(
                context: context,
                title: isArabic ? 'تم بنجاح' : 'Success',
                message: okMsg,
              );
            }
          }
        },
        builder: (context, state) {
          final filtered = state.suppliers.where((s) {
            if (_onlyActiveFilter && !s.isActive) return false;
            if (_searchQuery.trim().isNotEmpty) {
              final q = _searchQuery.trim().toLowerCase();
              final matchName = s.name.toLowerCase().contains(q);
              final matchPhone = s.phone.toLowerCase().contains(q);
              final matchArea = s.pickupArea.toLowerCase().contains(q);
              return matchName || matchPhone || matchArea;
            }
            return true;
          }).toList();

          return Scaffold(
            backgroundColor: OnDemandUI.navyBg,
            appBar: OnDemandUI.buildAppBar(
              context,
              title: context.tr(
                'موردو التوريد عند الطلب',
                'On-Demand Suppliers',
              ),
              extraActions: [
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: InkWell(
                    onTap: () =>
                        setState(() => _onlyActiveFilter = !_onlyActiveFilter),
                    borderRadius: BorderRadius.circular(10),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      decoration: BoxDecoration(
                        color: _onlyActiveFilter
                            ? OnDemandUI.brandOrange
                            : OnDemandUI.cardPetrol,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: _onlyActiveFilter
                              ? OnDemandUI.brandOrange
                              : OnDemandUI.borderPetrol,
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.filter_alt_rounded,
                            size: 17,
                            color: _onlyActiveFilter
                                ? OnDemandUI.navyBg
                                : OnDemandUI.brandOrange,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            context.tr('النشط فقط', 'Active'),
                            style: TextStyle(
                              fontFamily: OnDemandUI.fontFamily,
                              fontSize: 11.5,
                              fontWeight: FontWeight.bold,
                              color: _onlyActiveFilter
                                  ? OnDemandUI.navyBg
                                  : Colors.white,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
            body: Column(
              children: [
                Container(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                  decoration: const BoxDecoration(
                    color: OnDemandUI.cardPetrol,
                    border: Border(
                      bottom: BorderSide(color: OnDemandUI.borderPetrol),
                    ),
                  ),
                  child: Column(
                    children: [
                      TextField(
                        controller: _searchController,
                        onChanged: (v) => setState(() => _searchQuery = v),
                        style: const TextStyle(
                          fontFamily: OnDemandUI.fontFamily,
                          color: Colors.white,
                          fontSize: 13.5,
                        ),
                        decoration: OnDemandUI.fieldDecoration(
                          context.tr(
                            'ابحث باسم المورد أو المنطقة أو الهاتف...',
                            'Search supplier, area, or phone...',
                          ),
                          prefixIcon: Icons.search_rounded,
                          suffixIcon: _searchQuery.isNotEmpty
                              ? IconButton(
                            onPressed: () {
                              _searchController.clear();
                              setState(() => _searchQuery = '');
                            },
                            icon: const Icon(
                              Icons.clear_rounded,
                              color: Colors.white60,
                              size: 18,
                            ),
                          )
                              : null,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: _balanceStatBox(
                              label: context.tr(
                                'إجمالي مستحق معلق',
                                'Total Pending',
                              ),
                              amountText: OnDemandUI.formatMoney(
                                context,
                                state.totalSuppliersPendingBalance,
                              ),
                              color: OnDemandUI.warningAmber,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: _balanceStatBox(
                              label: context.tr(
                                'إجمالي واجب السداد',
                                'Total Payable',
                              ),
                              amountText: OnDemandUI.formatMoney(
                                context,
                                state.totalSuppliersPayableBalance,
                              ),
                              color: OnDemandUI.brandOrange,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: filtered.isEmpty
                      ? Center(
                    child: Text(
                      context.tr(
                        'لا يوجد موردون مطابقون حالياً — أضف أول مورد من زر الإضافة بالأسفل',
                        'No suppliers match your filter',
                      ),
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontFamily: OnDemandUI.fontFamily,
                        color: Colors.white60,
                        fontSize: 13.5,
                      ),
                    ),
                  )
                      : ListView.builder(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 90),
                    itemCount: filtered.length,
                    itemBuilder: (context, index) {
                      final sup = filtered[index];
                      return _buildSupplierCard(
                        context,
                        sup,
                        state.isBusy,
                        state.config,
                      );
                    },
                  ),
                ),
              ],
            ),
            floatingActionButton: FloatingActionButton.extended(
              onPressed: () => _openSupplierFormModal(),
              backgroundColor: OnDemandUI.brandOrange,
              foregroundColor: OnDemandUI.navyBg,
              icon: const Icon(Icons.add_business_rounded),
              label: Text(
                context.tr('إضافة مورد', 'Add Supplier'),
                style: const TextStyle(
                  fontFamily: OnDemandUI.fontFamily,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildSupplierCard(
      BuildContext context,
      OnDemandSupplierModel sup,
      bool isBusy,
      OnDemandConfigModel config,
      ) {
    final bool isArabic = context.isArabicRead;
    final cubit = context.read<OnDemandCubit>();
    final effectiveSlots = sup.effectiveBatchSlots(config.defaultBatchSlots);
    final slotsText = effectiveSlots
        .map((s) => OnDemandConfigModel.formatSlot12Hour(s, isArabic: isArabic))
        .join(' • ');

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: OnDemandUI.cardPetrol,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: sup.isActive
              ? OnDemandUI.borderPetrol
              : OnDemandUI.dangerRed.withValues(alpha: 0.65),
          width: 1.2,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(9),
                decoration: BoxDecoration(
                  color: (sup.isActive
                      ? OnDemandUI.brandOrange
                      : OnDemandUI.dangerRed)
                      .withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(
                  Icons.storefront_rounded,
                  color: sup.isActive
                      ? OnDemandUI.brandOrange
                      : OnDemandUI.dangerRed,
                  size: 21,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      sup.name,
                      style: const TextStyle(
                        fontFamily: OnDemandUI.fontFamily,
                        color: Colors.white,
                        fontSize: 15,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      [
                        if (sup.pickupArea.isNotEmpty) sup.pickupArea,
                        if (sup.phone.isNotEmpty) sup.phone,
                        isArabic
                            ? 'التزام ${context.fmtNum(_cleanNum(sup.reliabilityScore))}%'
                            : 'Reliability ${sup.reliabilityScore}%',
                      ].join(' • '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontFamily: OnDemandUI.fontFamily,
                        color: Colors.white60,
                        fontSize: 11.5,
                      ),
                    ),
                  ],
                ),
              ),
              Transform.scale(
                scale: 0.88,
                child: Switch(
                  value: sup.isActive,
                  activeThumbColor: OnDemandUI.successGreen,
                  activeTrackColor:
                  OnDemandUI.successGreen.withValues(alpha: 0.35),
                  onChanged: isBusy
                      ? null
                      : (v) => cubit.toggleSupplierActive(
                    supplierId: sup.id,
                    isActive: v,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              _statusChip(
                text: sup.linkedPartnerId.isNotEmpty
                    ? (isArabic ? 'مخزون + توريد' : 'Stock + On-Demand')
                    : (isArabic ? 'توريد بدون مخزون' : 'On-Demand Only'),
                color: sup.linkedPartnerId.isNotEmpty
                    ? const Color(0xFFA78BFA)
                    : OnDemandUI.brandOrange,
              ),
              _statusChip(
                text: sup.isActive
                    ? (isArabic ? 'نشط' : 'Active')
                    : (isArabic ? 'موقوف مؤقتاً' : 'Paused'),
                color: sup.isActive
                    ? OnDemandUI.successGreen
                    : OnDemandUI.dangerRed,
              ),
              if (sup.useBatchInquiry && slotsText.isNotEmpty)
                _statusChip(
                  text: isArabic ? 'دفعات: $slotsText' : 'Batches: $slotsText',
                  color: OnDemandUI.brandOrange,
                )
              else
                _statusChip(
                  text: isArabic ? 'استعلام فوري' : 'Instant Inquiry',
                  color: OnDemandUI.warningAmber,
                ),
              if (sup.contactChannel == SupplierContactChannel.whatsappDirect)
                _statusChip(
                  text: isArabic ? 'واتساب مباشر' : 'Direct WhatsApp',
                  color: OnDemandUI.successGreen,
                )
              else if (sup.telegramChatId.isNotEmpty)
                _statusChip(
                  text: isArabic ? 'مربوط ببوت تيليجرام' : 'Telegram Linked',
                  color: OnDemandUI.infoCyan,
                ),
              if (sup.googleSheetUrl.isNotEmpty)
                _statusChip(
                  text: 'Google Sheet',
                  color: OnDemandUI.brandOrange,
                ),
              if (sup.assignedRunnerName.isNotEmpty)
                _statusChip(
                  text: isArabic
                      ? 'مندوب: ${sup.assignedRunnerName}'
                      : 'Runner: ${sup.assignedRunnerName}',
                  color: Colors.white70,
                ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: _balanceStatBox(
                  label: isArabic ? 'مستحق معلق' : 'Pending',
                  amountText:
                  OnDemandUI.formatMoney(context, sup.pendingBalance),
                  color: OnDemandUI.warningAmber,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _balanceStatBox(
                  label: isArabic ? 'واجب السداد' : 'Payable',
                  amountText:
                  OnDemandUI.formatMoney(context, sup.payableBalance),
                  color: OnDemandUI.brandOrange,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => _openUnifiedSupplierLedger(context, sup),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.white,
                    side: const BorderSide(color: OnDemandUI.borderPetrol),
                    padding: const EdgeInsets.symmetric(vertical: 9),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  icon: const Icon(Icons.receipt_long_rounded, size: 17),
                  label: Text(
                    isArabic ? 'كشف الحساب' : 'Ledger',
                    style: const TextStyle(
                      fontFamily: OnDemandUI.fontFamily,
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: ElevatedButton.icon(
                  onPressed: isBusy ? null : () => _openSettlementModal(sup),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: OnDemandUI.brandOrange,
                    foregroundColor: OnDemandUI.navyBg,
                    padding: const EdgeInsets.symmetric(vertical: 9),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  icon: const Icon(Icons.payments_rounded, size: 17),
                  label: Text(
                    isArabic ? 'تسوية' : 'Settle',
                    style: const TextStyle(
                      fontFamily: OnDemandUI.fontFamily,
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 4),
              IconButton(
                onPressed: () => _openSupplierLedgerModal(sup),
                tooltip: isArabic ? 'حركات التوريد' : 'OD Entries',
                icon: const Icon(
                  Icons.history_rounded,
                  color: Colors.white70,
                  size: 20,
                ),
              ),
              if (sup.googleSheetUrl.isNotEmpty)
                IconButton(
                  onPressed: isBusy
                      ? null
                      : () => cubit.syncSupplierGoogleSheet(sup.id),
                  tooltip: isArabic ? 'مزامنة الشيت' : 'Sync Sheet',
                  icon: const Icon(
                    Icons.sync_rounded,
                    color: OnDemandUI.infoCyan,
                    size: 20,
                  ),
                ),
              IconButton(
                onPressed: () => _openSupplierFormModal(existing: sup),
                icon: const Icon(
                  Icons.edit_rounded,
                  color: OnDemandUI.brandOrange,
                  size: 20,
                ),
              ),
              IconButton(
                onPressed: isBusy ? null : () => cubit.archiveSupplier(sup.id),
                icon: const Icon(
                  Icons.archive_outlined,
                  color: Colors.white54,
                  size: 20,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _statusChip({required String text, required Color color}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withValues(alpha: 0.45)),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontFamily: OnDemandUI.fontFamily,
          color: color,
          fontSize: 10.5,
          fontWeight: FontWeight.bold,
        ),
      ),
    );
  }
}