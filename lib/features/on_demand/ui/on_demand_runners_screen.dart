import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_contacts/flutter_contacts.dart';
import 'package:ecommerce_core_app/core/localization/locale_cubit.dart';
import 'package:ecommerce_core_app/features/on_demand/core/on_demand_ui.dart';
import 'package:ecommerce_core_app/features/on_demand/data/models/on_demand_ledger_model.dart';
import 'package:ecommerce_core_app/features/on_demand/data/models/on_demand_runner_model.dart';
import 'package:ecommerce_core_app/features/on_demand/logic/on_demand_cubit.dart';
import 'package:ecommerce_core_app/features/on_demand/logic/on_demand_state.dart';

class OnDemandRunnersScreen extends StatefulWidget {
  const OnDemandRunnersScreen({super.key});

  @override
  State<OnDemandRunnersScreen> createState() => _OnDemandRunnersScreenState();
}

class _OnDemandRunnersScreenState extends State<OnDemandRunnersScreen> {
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

  /// فتح جهات اتصال الهاتف لاختيار رقم المندوب
  Future<void> _pickPhoneFromContacts({
    required BuildContext sheetCtx,
    required FocusNode unfocusNode,
    required TextEditingController phoneCtrl,
    required TextEditingController nameCtrl,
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
        phoneCtrl.text = chosenPhone;
        if (nameCtrl.text.trim().isEmpty &&
            contact.displayName.trim().isNotEmpty) {
          nameCtrl.text = contact.displayName.trim();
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

  /// نافذة إضافة أو تعديل مندوب تجميع وتغليف
  Future<void> _openRunnerFormModal({OnDemandRunnerModel? existing}) async {
    FocusManager.instance.primaryFocus?.unfocus();
    final bool isArabic = context.isArabicRead;
    final cubit = context.read<OnDemandCubit>();

    final unfocusNode = FocusNode();
    final nameCtrl = TextEditingController(text: existing?.name ?? '');
    final phoneCtrl = TextEditingController(text: existing?.phone ?? '');
    final tgChatCtrl =
    TextEditingController(text: existing?.telegramChatId ?? '');
    final areasCtrl = TextEditingController(
      text: existing?.assignedAreas.join('، ') ?? '',
    );
    final feeCtrl = TextEditingController(
      text: existing != null
          ? _cleanNum(existing.defaultTaskFeeEgp)
          : _cleanNum(cubit.state.config.defaultRunnerFeeEgp),
    );
    final notesCtrl = TextEditingController(text: existing?.notes ?? '');
    bool isActive = existing?.isActive ?? true;

    _suppressListenerFeedback = true;

    final savedMessage = await OnDemandUI.showDarkModal<String>(
      context: context,
      title: existing == null
          ? (isArabic ? 'إضافة مندوب تجميع جديد' : 'Add Pickup Runner')
          : (isArabic ? 'تعديل بيانات المندوب' : 'Edit Runner'),
      maxHeightFactor: 0.88,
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
                    TextField(
                      controller: nameCtrl,
                      style: const TextStyle(
                        fontFamily: OnDemandUI.fontFamily,
                        color: Colors.white,
                      ),
                      decoration: OnDemandUI.fieldDecoration(
                        isArabic ? 'اسم المندوب *' : 'Runner Name *',
                        prefixIcon: Icons.person_rounded,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          flex: 3,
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
                                  phoneCtrl: phoneCtrl,
                                  nameCtrl: nameCtrl,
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
                          flex: 2,
                          child: TextField(
                            controller: feeCtrl,
                            keyboardType: const TextInputType.numberWithOptions(
                              decimal: true,
                            ),
                            inputFormatters: [_decimalFormatter],
                            style: const TextStyle(
                              fontFamily: OnDemandUI.fontFamily,
                              color: OnDemandUI.brandOrange,
                              fontWeight: FontWeight.bold,
                            ),
                            decoration: OnDemandUI.fieldDecoration(
                              isArabic ? 'أجر المشوار (ج)' : 'Task Fee (EGP)',
                              prefixIcon: Icons.payments_outlined,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: tgChatCtrl,
                      textDirection: TextDirection.ltr,
                      style: const TextStyle(
                        fontFamily: OnDemandUI.fontFamily,
                        color: OnDemandUI.infoCyan,
                        fontSize: 13,
                      ),
                      decoration: OnDemandUI.fieldDecoration(
                        isArabic
                            ? 'Telegram Chat ID (لاستلام المهام ورفع صورة التغليف)'
                            : 'Telegram Chat ID (For Tasks & QC Photo)',
                        prefixIcon: Icons.telegram,
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: areasCtrl,
                      style: const TextStyle(
                        fontFamily: OnDemandUI.fontFamily,
                        color: Colors.white,
                      ),
                      decoration: OnDemandUI.fieldDecoration(
                        isArabic
                            ? 'المناطق المغطاة (افصل بفاصلة ،)'
                            : 'Covered Areas (comma separated)',
                        prefixIcon: Icons.map_outlined,
                      ),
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
                        isArabic ? 'ملاحظات إضافية' : 'Notes',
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
                      child: SwitchListTile(
                        dense: true,
                        title: Text(
                          isArabic
                              ? 'المندوب نشط وجاهز لاستلام مهام التجميع'
                              : 'Runner Active & Available',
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
                                  ? 'برجاء إدخال اسم المندوب أولاً'
                                  : 'Please enter runner name',
                              isError: true,
                            );
                            return;
                          }

                          final areas = areasCtrl.text
                              .split(RegExp(r'[,،]'))
                              .map((e) => e.trim())
                              .where((e) => e.isNotEmpty)
                              .toList();

                          final now = DateTime.now();
                          final model = OnDemandRunnerModel(
                            id: existing?.id ?? '',
                            name: nameCtrl.text.trim(),
                            phone: phoneCtrl.text.trim(),
                            telegramChatId: tgChatCtrl.text.trim(),
                            assignedAreas: areas,
                            defaultTaskFeeEgp: odParseDouble(
                              feeCtrl.text,
                              defaultValue:
                              cubit.state.config.defaultRunnerFeeEgp,
                            ),
                            custodyBalance: existing?.custodyBalance ?? 0.0,
                            totalFeesEarned: existing?.totalFeesEarned ?? 0.0,
                            totalFeesPaid: existing?.totalFeesPaid ?? 0.0,
                            completedTasksCount:
                            existing?.completedTasksCount ?? 0,
                            qcPhotosVerifiedCount:
                            existing?.qcPhotosVerifiedCount ?? 0,
                            isActive: isActive,
                            isArchived: existing?.isArchived ?? false,
                            notes: notesCtrl.text.trim(),
                            createdAt: existing?.createdAt ?? now,
                            updatedAt: now,
                          );

                          final ok = await cubit.saveRunner(model);
                          final errMsg = cubit.state.errorMessage;
                          final okMsg = cubit.state.successMessage;
                          _lastHandledNonce = cubit.state.feedbackNonce;
                          cubit.clearFeedback();

                          if (ok) {
                            if (sheetCtx.mounted) {
                              Navigator.of(sheetCtx).pop(
                                okMsg ??
                                    (isArabic
                                        ? 'تم حفظ بيانات المندوب'
                                        : 'Runner saved'),
                              );
                            }
                          } else if (sheetCtx.mounted) {
                            await OnDemandUI.showStatusDialog(
                              context: sheetCtx,
                              title: isArabic ? 'تنبيه' : 'Notice',
                              message: errMsg ??
                                  (isArabic
                                      ? 'تعذر حفظ بيانات المندوب'
                                      : 'Failed to save runner'),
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
                          isArabic ? 'حفظ بيانات المندوب' : 'Save Runner',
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
        tgChatCtrl,
        areasCtrl,
        feeCtrl,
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

  /// نافذة تسليم أو استرداد عهدة نقدية للمندوب
  Future<void> _openCustodyModal(OnDemandRunnerModel runner) async {
    FocusManager.instance.primaryFocus?.unfocus();
    final bool isArabic = context.isArabicRead;
    final cubit = context.read<OnDemandCubit>();
    final unfocusNode = FocusNode();
    final amountCtrl = TextEditingController();
    final notesCtrl = TextEditingController();
    bool isAdvanceToRunner = true;
    String paymentMethod = isArabic ? 'نقدي / كاش' : 'Cash';

    _suppressListenerFeedback = true;

    final savedMessage = await OnDemandUI.showDarkModal<String>(
      context: context,
      title: isArabic
          ? 'عهدة نقدية — ${runner.name}'
          : 'Cash Custody — ${runner.name}',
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
                    _statBox(
                      label: isArabic
                          ? 'رصيد العهدة الحالي مع المندوب'
                          : 'Current Custody Balance',
                      value:
                      OnDemandUI.formatMoney(context, runner.custodyBalance),
                      color: runner.custodyBalance >= 0
                          ? OnDemandUI.infoCyan
                          : OnDemandUI.dangerRed,
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: _choicePill(
                            label: isArabic
                                ? 'تسليم عهدة للمندوب'
                                : 'Advance to Runner',
                            selected: isAdvanceToRunner,
                            activeColor: OnDemandUI.successGreen,
                            onTap: () {
                              _hideKeyboardWithNode(sheetCtx, unfocusNode);
                              setModalState(() => isAdvanceToRunner = true);
                            },
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: _choicePill(
                            label: isArabic
                                ? 'استرداد عهدة من المندوب'
                                : 'Return Custody',
                            selected: !isAdvanceToRunner,
                            activeColor: OnDemandUI.brandOrange,
                            onTap: () {
                              _hideKeyboardWithNode(sheetCtx, unfocusNode);
                              setModalState(() => isAdvanceToRunner = false);
                            },
                          ),
                        ),
                      ],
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
                        isArabic ? 'المبلغ (ج.م)' : 'Amount (EGP)',
                        prefixIcon: Icons.account_balance_wallet_rounded,
                      ),
                    ),
                    const SizedBox(height: 10),
                    OnDemandUI.buildModalSelectorField(
                      label: isArabic ? 'طريقة الحركة' : 'Payment Method',
                      valueText: paymentMethod,
                      icon: Icons.payments_rounded,
                      onTap: () async {
                        _hideKeyboardWithNode(sheetCtx, unfocusNode);
                        final methods = isArabic
                            ? ['نقدي / كاش', 'إنستا باي', 'تحويل بنكي']
                            : ['Cash', 'InstaPay', 'Bank Transfer'];
                        final picked =
                        await OnDemandUI.showOptionPickerModal<String>(
                          context: sheetCtx,
                          title: isArabic ? 'طريقة الحركة' : 'Payment Method',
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
                    TextField(
                      controller: notesCtrl,
                      style: const TextStyle(
                        fontFamily: OnDemandUI.fontFamily,
                        color: Colors.white,
                      ),
                      decoration: OnDemandUI.fieldDecoration(
                        isArabic ? 'ملاحظات العهدة (اختياري)' : 'Notes',
                        prefixIcon: Icons.notes_rounded,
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

                          final ok = await cubit.recordRunnerCustody(
                            runnerId: runner.id,
                            amount: amt,
                            isAdvanceToRunner: isAdvanceToRunner,
                            paymentMethod: paymentMethod,
                            notes: notesCtrl.text,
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
                                        ? 'تم تحديث العهدة بنجاح'
                                        : 'Custody updated'),
                              );
                            }
                          } else if (sheetCtx.mounted) {
                            await OnDemandUI.showStatusDialog(
                              context: sheetCtx,
                              title: isArabic ? 'تنبيه' : 'Notice',
                              message: errMsg ??
                                  (isArabic
                                      ? 'تعذر تحديث العهدة'
                                      : 'Failed to update custody'),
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
                        icon: const Icon(Icons.check_rounded),
                        label: Text(
                          isArabic ? 'تأكيد حركة العهدة' : 'Confirm Custody',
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

  /// نافذة صرف أتعاب المشاوير والتغليف للمندوب (منفصلة عن العهدة)
  Future<void> _openFeesPayoutModal(OnDemandRunnerModel runner) async {
    FocusManager.instance.primaryFocus?.unfocus();
    final bool isArabic = context.isArabicRead;
    final cubit = context.read<OnDemandCubit>();
    final unfocusNode = FocusNode();
    final amountCtrl = TextEditingController(
      text: runner.unpaidFeesBalance > 0
          ? _cleanNum(runner.unpaidFeesBalance)
          : '',
    );
    final notesCtrl = TextEditingController();
    String paymentMethod = isArabic ? 'نقدي / كاش' : 'Cash';

    _suppressListenerFeedback = true;

    final savedMessage = await OnDemandUI.showDarkModal<String>(
      context: context,
      title: isArabic
          ? 'صرف أتعاب — ${runner.name}'
          : 'Payout Fees — ${runner.name}',
      maxHeightFactor: 0.72,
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
                    _statBox(
                      label: isArabic
                          ? 'أتعاب مستحقة غير مصروفة'
                          : 'Unpaid Task Fees',
                      value: OnDemandUI.formatMoney(
                        context,
                        runner.unpaidFeesBalance,
                      ),
                      color: OnDemandUI.successGreen,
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
                        color: OnDemandUI.successGreen,
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                      ),
                      decoration: OnDemandUI.fieldDecoration(
                        isArabic ? 'مبلغ الصرف (ج.م)' : 'Payout Amount (EGP)',
                        prefixIcon: Icons.paid_rounded,
                      ),
                    ),
                    const SizedBox(height: 10),
                    OnDemandUI.buildModalSelectorField(
                      label: isArabic ? 'طريقة الصرف' : 'Payment Method',
                      valueText: paymentMethod,
                      icon: Icons.account_balance_wallet_rounded,
                      onTap: () async {
                        _hideKeyboardWithNode(sheetCtx, unfocusNode);
                        final methods = isArabic
                            ? ['نقدي / كاش', 'إنستا باي', 'محفظة إلكترونية']
                            : ['Cash', 'InstaPay', 'E-Wallet'];
                        final picked =
                        await OnDemandUI.showOptionPickerModal<String>(
                          context: sheetCtx,
                          title: isArabic ? 'طريقة الصرف' : 'Payment Method',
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
                    TextField(
                      controller: notesCtrl,
                      style: const TextStyle(
                        fontFamily: OnDemandUI.fontFamily,
                        color: Colors.white,
                      ),
                      decoration: OnDemandUI.fieldDecoration(
                        isArabic ? 'بيان الصرف (اختياري)' : 'Notes',
                        prefixIcon: Icons.notes_rounded,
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
                          final ok = await cubit.payoutRunnerFees(
                            runnerId: runner.id,
                            amount: amt,
                            paymentMethod: paymentMethod,
                            notes: notesCtrl.text,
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
                                        ? 'تم صرف الأتعاب'
                                        : 'Fees paid out'),
                              );
                            }
                          } else if (sheetCtx.mounted) {
                            await OnDemandUI.showStatusDialog(
                              context: sheetCtx,
                              title: isArabic ? 'تنبيه' : 'Notice',
                              message: errMsg ??
                                  (isArabic
                                      ? 'تعذر صرف الأتعاب'
                                      : 'Failed to payout fees'),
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
                          isArabic ? 'تأكيد صرف الأتعاب' : 'Confirm Payout',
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

  /// نافذة كشف حركة العهدة والأتعاب للمندوب مع فلتر التاريخ
  Future<void> _openRunnerLedgerModal(OnDemandRunnerModel runner) async {
    FocusManager.instance.primaryFocus?.unfocus();
    final bool isArabic = context.isArabicRead;
    DateTime? filterStart;
    DateTime? filterEnd;

    await OnDemandUI.showDarkModal<void>(
      context: context,
      title: isArabic
          ? 'سجل حركة — ${runner.name}'
          : 'Runner Ledger — ${runner.name}',
      maxHeightFactor: 0.88,
      builder: (sheetCtx) {
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            final rangeLabel = (filterStart != null && filterEnd != null)
                ? '${OnDemandUI.formatDate(context, filterStart!)} - ${OnDemandUI.formatDate(context, filterEnd!)}'
                : (isArabic ? 'كل الفترات' : 'All Dates');

            return BlocBuilder<OnDemandCubit, OnDemandState>(
              builder: (context, state) {
                final liveRunner = state.runners.firstWhere(
                      (r) => r.id == runner.id,
                  orElse: () => runner,
                );

                final entries = state.ledgerEntries.where((e) {
                  if (e.entityType != OnDemandLedgerEntityType.runner) {
                    return false;
                  }
                  if (e.entityId != runner.id) return false;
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
                          child: _statBox(
                            label: isArabic ? 'العهدة' : 'Custody',
                            value: OnDemandUI.formatMoney(
                              context,
                              liveRunner.custodyBalance,
                            ),
                            color: OnDemandUI.infoCyan,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: _statBox(
                            label: isArabic ? 'أتعاب مستحقة' : 'Unpaid Fees',
                            value: OnDemandUI.formatMoney(
                              context,
                              liveRunner.unpaidFeesBalance,
                            ),
                            color: OnDemandUI.successGreen,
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
                    const SizedBox(height: 12),
                    if (entries.isEmpty)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 28),
                        child: Text(
                          isArabic
                              ? 'لا توجد حركات مسجلة لهذا المندوب في الفترة المحددة'
                              : 'No ledger entries for this runner in selected dates',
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
                        return Container(
                          margin: const EdgeInsets.only(bottom: 10),
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: OnDemandUI.cardPetrol,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: OnDemandUI.borderPetrol),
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
                                      style: const TextStyle(
                                        fontFamily: OnDemandUI.fontFamily,
                                        color: OnDemandUI.brandOrange,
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
                                    style: const TextStyle(
                                      fontFamily: OnDemandUI.fontFamily,
                                      color: Colors.white,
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

  Widget _choicePill({
    required String label,
    required bool selected,
    required Color activeColor,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 11, horizontal: 10),
        decoration: BoxDecoration(
          color: selected
              ? activeColor.withValues(alpha: 0.16)
              : OnDemandUI.cardPetrol,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: selected ? activeColor : OnDemandUI.borderPetrol,
            width: selected ? 1.5 : 1,
          ),
        ),
        child: Text(
          label,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontFamily: OnDemandUI.fontFamily,
            color: selected ? activeColor : Colors.white70,
            fontSize: 12.5,
            fontWeight: FontWeight.bold,
          ),
        ),
      ),
    );
  }

  Widget _statBox({
    required String label,
    required String value,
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
            value,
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
          final filtered = state.runners.where((r) {
            if (_onlyActiveFilter && !r.isActive) return false;
            if (_searchQuery.trim().isNotEmpty) {
              final q = _searchQuery.trim().toLowerCase();
              final matchName = r.name.toLowerCase().contains(q);
              final matchPhone = r.phone.toLowerCase().contains(q);
              final matchArea =
              r.assignedAreas.any((a) => a.toLowerCase().contains(q));
              return matchName || matchPhone || matchArea;
            }
            return true;
          }).toList();

          return Scaffold(
            backgroundColor: OnDemandUI.navyBg,
            appBar: OnDemandUI.buildAppBar(
              context,
              title: context.tr(
                'مناديب التجميع والتغليف',
                'Pickup & QC Runners',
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
                            'ابحث باسم المندوب أو المنطقة أو الهاتف...',
                            'Search runner, area, or phone...',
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
                            child: _statBox(
                              label: context.tr(
                                'إجمالي عهد المناديب',
                                'Total Custody',
                              ),
                              value: OnDemandUI.formatMoney(
                                context,
                                state.totalRunnersCustodyBalance,
                              ),
                              color: OnDemandUI.infoCyan,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: _statBox(
                              label: context.tr(
                                'إجمالي أتعاب مستحقة',
                                'Total Unpaid Fees',
                              ),
                              value: OnDemandUI.formatMoney(
                                context,
                                state.totalRunnersUnpaidFees,
                              ),
                              color: OnDemandUI.successGreen,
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
                        'لا يوجد مناديب مطابقون حالياً — أضف أول مندوب من الزر بالأسفل',
                        'No runners match your filter',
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
                      return _buildRunnerCard(
                        context,
                        filtered[index],
                        state.isBusy,
                      );
                    },
                  ),
                ),
              ],
            ),
            floatingActionButton: FloatingActionButton.extended(
              onPressed: () => _openRunnerFormModal(),
              backgroundColor: OnDemandUI.brandOrange,
              foregroundColor: OnDemandUI.navyBg,
              icon: const Icon(Icons.person_add_alt_1_rounded),
              label: Text(
                context.tr('إضافة مندوب', 'Add Runner'),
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

  Widget _buildRunnerCard(
      BuildContext context,
      OnDemandRunnerModel runner,
      bool isBusy,
      ) {
    final bool isArabic = context.isArabicRead;
    final cubit = context.read<OnDemandCubit>();

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: OnDemandUI.cardPetrol,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: runner.isActive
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
                  color: OnDemandUI.brandOrange.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Icon(
                  Icons.delivery_dining_rounded,
                  color: OnDemandUI.brandOrange,
                  size: 22,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      runner.name,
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
                        if (runner.phone.isNotEmpty) runner.phone,
                        isArabic
                            ? 'مهام منفذة: ${context.fmtNum(runner.completedTasksCount)}'
                            : 'Tasks: ${runner.completedTasksCount}',
                        isArabic
                            ? 'أجر المشوار: ${OnDemandUI.formatMoney(context, runner.defaultTaskFeeEgp)}'
                            : 'Fee: ${runner.defaultTaskFeeEgp} EGP',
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
                  value: runner.isActive,
                  activeThumbColor: OnDemandUI.successGreen,
                  activeTrackColor:
                  OnDemandUI.successGreen.withValues(alpha: 0.35),
                  onChanged: isBusy
                      ? null
                      : (v) => cubit.toggleRunnerActive(
                    runnerId: runner.id,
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
              _chip(
                text: runner.isTelegramLinked
                    ? (isArabic ? 'بوت تيليجرام مربوط' : 'Telegram Linked')
                    : (isArabic ? 'بدون بوت تيليجرام' : 'No Telegram Bot'),
                color: runner.isTelegramLinked
                    ? OnDemandUI.infoCyan
                    : Colors.white54,
              ),
              for (final area in runner.assignedAreas)
                _chip(
                  text: area,
                  color: OnDemandUI.brandOrange,
                ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: _statBox(
                  label: isArabic ? 'رصيد العهدة' : 'Custody',
                  value: OnDemandUI.formatMoney(context, runner.custodyBalance),
                  color: runner.custodyBalance >= 0
                      ? OnDemandUI.infoCyan
                      : OnDemandUI.dangerRed,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _statBox(
                  label: isArabic ? 'أتعاب مستحقة' : 'Unpaid Fees',
                  value: OnDemandUI.formatMoney(
                    context,
                    runner.unpaidFeesBalance,
                  ),
                  color: OnDemandUI.successGreen,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => _openRunnerLedgerModal(runner),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.white,
                    side: const BorderSide(color: OnDemandUI.borderPetrol),
                    padding: const EdgeInsets.symmetric(vertical: 9),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  icon: const Icon(Icons.history_rounded, size: 17),
                  label: Text(
                    isArabic ? 'السجل' : 'History',
                    style: const TextStyle(
                      fontFamily: OnDemandUI.fontFamily,
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: ElevatedButton.icon(
                  onPressed: isBusy ? null : () => _openCustodyModal(runner),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: OnDemandUI.brandOrange,
                    foregroundColor: OnDemandUI.navyBg,
                    padding: const EdgeInsets.symmetric(vertical: 9),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  icon: const Icon(
                    Icons.account_balance_wallet_rounded,
                    size: 17,
                  ),
                  label: Text(
                    isArabic ? 'العهدة' : 'Custody',
                    style: const TextStyle(
                      fontFamily: OnDemandUI.fontFamily,
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: ElevatedButton.icon(
                  onPressed: isBusy ? null : () => _openFeesPayoutModal(runner),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: OnDemandUI.successGreen,
                    foregroundColor: OnDemandUI.navyBg,
                    padding: const EdgeInsets.symmetric(vertical: 9),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  icon: const Icon(Icons.paid_rounded, size: 17),
                  label: Text(
                    isArabic ? 'الأتعاب' : 'Fees',
                    style: const TextStyle(
                      fontFamily: OnDemandUI.fontFamily,
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ),
              IconButton(
                onPressed: () => _openRunnerFormModal(existing: runner),
                icon: const Icon(
                  Icons.edit_rounded,
                  color: OnDemandUI.brandOrange,
                  size: 20,
                ),
              ),
              IconButton(
                onPressed: isBusy ? null : () => cubit.archiveRunner(runner.id),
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

  Widget _chip({required String text, required Color color}) {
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