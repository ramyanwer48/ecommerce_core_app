import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../../../core/localization/locale_cubit.dart';
import '../logic/admin_returns_cubit.dart';
import '../logic/admin_returns_state.dart';
import '../data/repos/admin_returns_repo.dart';
import 'returns_log_screen.dart';

class ManageReturnsScreen extends StatelessWidget {
  const ManageReturnsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return BlocProvider(
      create: (context) {
        AdminReturnsCubit cubit = AdminReturnsCubit(AdminReturnsRepo());
        cubit.fetchPendingReturns();
        return cubit;
      },
      child: const ManageReturnsView(),
    );
  }
}

class ManageReturnsView extends StatefulWidget {
  const ManageReturnsView({super.key});

  @override
  State<ManageReturnsView> createState() => _ManageReturnsViewState();
}

class _ManageReturnsViewState extends State<ManageReturnsView> {
  final Color primaryNavy = const Color(0xFF0D1B2A);
  final Color brandOrange = const Color(0xFFFF9F0A);
  bool _isLoadingDialogOpen = false;

  void _dismissLoadingIfOpen(BuildContext context) {
    if (_isLoadingDialogOpen) {
      _isLoadingDialogOpen = false;
      final nav = Navigator.of(context, rootNavigator: true);
      if (nav.canPop()) {
        nav.pop();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final bool isArabic = context.isArabic;

    return Directionality(
      textDirection: context.appDirection,
      child: Scaffold(
        backgroundColor: const Color(0xFFF5F7FA),
        appBar: AppBar(
          title: Text(
            context.tr('إدارة المرتجعات', 'Returns Management'),
            style: const TextStyle(
              fontWeight: FontWeight.bold,
              color: Colors.white,
              fontFamily: 'Cairo',
              fontSize: 18,
            ),
          ),
          centerTitle: true,
          backgroundColor: primaryNavy,
          elevation: 0,
          automaticallyImplyLeading: false,
          leading: !isArabic
              ? IconButton(
            icon: const Icon(
              Icons.arrow_back_ios_new,
              color: Colors.white,
              size: 22,
            ),
            onPressed: () => Navigator.pop(context),
          )
              : null,
          actions: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
              child: TextButton.icon(
                onPressed: () {
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (context) => const ReturnsLogScreen(),
                    ),
                  );
                },
                style: TextButton.styleFrom(
                  backgroundColor: Colors.orange.withValues(alpha: 0.15),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 0,
                  ),
                ),
                icon: const Icon(
                  Icons.archive_rounded,
                  color: Colors.orangeAccent,
                  size: 20,
                ),
                label: Text(
                  context.tr('الأرشيف', 'Archive'),
                  style: const TextStyle(
                    color: Colors.orangeAccent,
                    fontWeight: FontWeight.bold,
                    fontFamily: 'Cairo',
                    fontSize: 13,
                  ),
                ),
              ),
            ),
            if (isArabic) ...[
              const SizedBox(width: 4),
              Directionality(
                textDirection: TextDirection.ltr,
                child: IconButton(
                  icon: const Icon(
                    Icons.arrow_back_ios_new,
                    color: Colors.white,
                    size: 22,
                  ),
                  onPressed: () => Navigator.pop(context),
                ),
              ),
            ],
            const SizedBox(width: 8),
          ],
        ),
        body: BlocConsumer<AdminReturnsCubit, AdminReturnsState>(
          listener: (context, state) {
            if (state is AdminReturnsActionLoading) {
              if (!_isLoadingDialogOpen && mounted) {
                _isLoadingDialogOpen = true;
                showDialog(
                  context: context,
                  barrierDismissible: false,
                  builder: (ctx) => Center(
                    child: CircularProgressIndicator(color: brandOrange),
                  ),
                );
              }
            } else if (state is AdminReturnsActionSuccess) {
              _dismissLoadingIfOpen(context);
              if (mounted) {
                _showSuccessModal(context, state.message);
              }
            } else if (state is AdminReturnsError) {
              _dismissLoadingIfOpen(context);
              if (mounted) {
                _showErrorModal(context, state.error);
              }
            }
          },
          buildWhen: (previous, current) =>
          current is AdminReturnsLoading || current is AdminReturnsLoaded,
          builder: (context, state) {
            if (state is AdminReturnsLoading) {
              return Center(
                child: CircularProgressIndicator(color: brandOrange),
              );
            }

            if (state is AdminReturnsLoaded) {
              final returns = state.pendingReturns;

              if (returns.isEmpty) {
                return Center(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        Icons.assignment_turned_in_rounded,
                        size: 80,
                        color: Colors.grey.shade300,
                      ),
                      const SizedBox(height: 16),
                      Text(
                        context.tr(
                          'لا توجد طلبات مرتجعات معلقة',
                          'No pending return requests',
                        ),
                        style: TextStyle(
                          fontSize: 18,
                          color: Colors.grey.shade600,
                          fontFamily: 'Cairo',
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                );
              }

              return ListView.builder(
                physics: const BouncingScrollPhysics(),
                padding: const EdgeInsets.all(16),
                itemCount: returns.length,
                itemBuilder: (context, index) {
                  Map returnData = returns[index] as Map;
                  return _buildReturnCard(context, returnData);
                },
              );
            }

            return const SizedBox.shrink();
          },
        ),
      ),
    );
  }

  Widget _buildReturnCard(BuildContext context, Map returnData) {
    final bool isArabic = context.isArabic;
    final String returnId = returnData['id']?.toString() ?? '';
    final String orderId = returnData['orderId']?.toString() ?? '';
    final String orderNumber = returnData['orderNumber']?.toString() ??
        context.tr('غير متوفر', 'N/A');
    final double totalRefund = (returnData['totalRefund'] ?? 0.0).toDouble();
    final String reason = returnData['reason']?.toString() ??
        context.tr('لم يتم تحديد سبب', 'No reason specified');

    String formattedDate = '';
    if (returnData['requestDate'] != null) {
      DateTime date = (returnData['requestDate'] as Timestamp).toDate();
      final String rawDate =
          '\u200E${date.day.toString().padLeft(2, '0')}/${date.month.toString().padLeft(2, '0')}/${date.year}';
      formattedDate = context.fmtNum(rawDate);
    }

    final List items = (returnData['items'] ?? []) as List;

    String productsSummary = items.isNotEmpty
        ? '${(items.first as Map)['name'] ?? context.tr('صنف', 'Item')}${items.length > 1 ? (isArabic ? ' + ${context.fmtNum(items.length - 1)} منتج آخر' : ' + ${items.length - 1} more') : ''}'
        : context.tr('منتجات غير محددة', 'Unspecified items');

    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: brandOrange, width: 1.2),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.04),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.orange.shade50,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    context.tr('طلب مرتجع', 'Return Request'),
                    style: TextStyle(
                      color: Colors.orange.shade800,
                      fontWeight: FontWeight.bold,
                      fontSize: 12,
                      fontFamily: 'Cairo',
                    ),
                  ),
                ),
                Text(
                  formattedDate,
                  style: const TextStyle(
                    color: Colors.black54,
                    fontSize: 13,
                    fontFamily: 'Cairo',
                    fontWeight: FontWeight.bold,
                  ),
                  textDirection: TextDirection.ltr,
                ),
              ],
            ),
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 12),
              child: Divider(
                height: 1,
                thickness: 1,
                color: Color(0xFFEEEEEE),
              ),
            ),
            _buildInfoRow(
              context.tr('رقم الطلب الأصلي:', 'Original Order #:'),
              orderNumber,
              Icons.receipt_long_rounded,
            ),
            const SizedBox(height: 12),
            _buildInfoRow(
              context.tr('المنتجات المرتجعة:', 'Returned Items:'),
              productsSummary,
              Icons.shopping_bag_outlined,
            ),
            const SizedBox(height: 12),
            _buildInfoRow(
              context.tr('سبب الإرجاع:', 'Return Reason:'),
              reason,
              Icons.help_outline_rounded,
              isMultiLine: true,
            ),
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 12),
              child: Divider(
                height: 1,
                thickness: 1,
                color: Color(0xFFEEEEEE),
              ),
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  context.tr('المبلغ المسترد:', 'Refund Amount:'),
                  style: const TextStyle(
                    fontFamily: 'Cairo',
                    fontWeight: FontWeight.bold,
                    fontSize: 14,
                    color: Colors.black87,
                  ),
                ),
                Text(
                  '${context.fmtNum(totalRefund.toStringAsFixed(2))} ${isArabic ? 'ج.م' : 'EGP'}',
                  style: TextStyle(
                    fontFamily: 'Cairo',
                    fontWeight: FontWeight.bold,
                    fontSize: 18,
                    color: Colors.red.shade700,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 20),
            Row(
              children: [
                Expanded(
                  child: ElevatedButton.icon(
                    onPressed: () {
                      HapticFeedback.lightImpact();
                      _showActionConfirmation(
                        context: context,
                        title: context.trRead('اعتماد المرتجع', 'Approve Return'),
                        message: context.trRead(
                          'هل أنت متأكد من الموافقة؟ سيتم خصم المبلغ من الخزينة وإرجاع المنتجات للمخزن.',
                          'Are you sure you want to approve? The amount will be deducted from the treasury and items returned to stock.',
                        ),
                        isApprove: true,
                        onConfirm: () => context
                            .read<AdminReturnsCubit>()
                            .approveRequest(returnId, returnData),
                      );
                    },
                    icon: const Icon(
                      Icons.check_circle_outline,
                      color: Colors.white,
                      size: 20,
                    ),
                    label: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        context.tr('اعتماد وخصم', 'Approve & Refund'),
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.bold,
                          fontFamily: 'Cairo',
                        ),
                      ),
                    ),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.green.shade600,
                      padding: const EdgeInsets.symmetric(
                        vertical: 12,
                        horizontal: 8,
                      ),
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: ElevatedButton.icon(
                    onPressed: () {
                      HapticFeedback.lightImpact();
                      _showActionConfirmation(
                        context: context,
                        title: context.trRead('رفض المرتجع', 'Reject Return'),
                        message: context.trRead(
                          'هل أنت متأكد من رفض هذا الطلب؟ لن يتم استرداد أي مبالغ.',
                          'Are you sure you want to reject this request? No amount will be refunded.',
                        ),
                        isApprove: false,
                        onConfirm: () => context
                            .read<AdminReturnsCubit>()
                            .rejectRequest(returnId, orderId),
                      );
                    },
                    icon: const Icon(
                      Icons.cancel_outlined,
                      color: Colors.redAccent,
                      size: 20,
                    ),
                    label: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        context.tr('رفض الطلب', 'Reject Request'),
                        style: const TextStyle(
                          color: Colors.redAccent,
                          fontWeight: FontWeight.bold,
                          fontFamily: 'Cairo',
                        ),
                      ),
                    ),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.red.shade50,
                      padding: const EdgeInsets.symmetric(
                        vertical: 12,
                        horizontal: 8,
                      ),
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                        side: BorderSide(color: Colors.red.shade200),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildInfoRow(
      String title,
      String value,
      IconData icon, {
        bool isMultiLine = false,
      }) {
    return Row(
      crossAxisAlignment:
      isMultiLine ? CrossAxisAlignment.start : CrossAxisAlignment.center,
      children: [
        Icon(icon, size: 18, color: primaryNavy),
        const SizedBox(width: 8),
        Text(
          title,
          style: const TextStyle(
            fontSize: 13,
            color: Colors.black54,
            fontWeight: FontWeight.bold,
            fontFamily: 'Cairo',
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            value,
            style: const TextStyle(
              fontSize: 14,
              color: Colors.black87,
              fontFamily: 'Cairo',
              fontWeight: FontWeight.bold,
            ),
            maxLines: isMultiLine ? 3 : 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    );
  }

  void _showActionConfirmation({
    required BuildContext context,
    required String title,
    required String message,
    required bool isApprove,
    required VoidCallback onConfirm,
  }) {
    final bool isArabic = context.isArabicRead;
    showDialog(
      context: context,
      builder: (dialogContext) => Directionality(
        textDirection: isArabic ? TextDirection.rtl : TextDirection.ltr,
        child: AlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
          title: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: (isApprove ? Colors.green : Colors.red)
                      .withValues(alpha: 0.1),
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  isApprove
                      ? Icons.check_circle
                      : Icons.warning_amber_rounded,
                  color: isApprove ? Colors.green : Colors.red,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    fontFamily: 'Cairo',
                    fontSize: 18,
                  ),
                ),
              ),
            ],
          ),
          content: Text(
            message,
            style: const TextStyle(
              fontFamily: 'Cairo',
              fontSize: 14,
              height: 1.5,
            ),
          ),
          actionsPadding: const EdgeInsets.only(
            bottom: 16,
            left: 16,
            right: 16,
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: Text(
                isArabic ? 'تراجع' : 'Cancel',
                style: const TextStyle(
                  color: Colors.grey,
                  fontFamily: 'Cairo',
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
            ElevatedButton(
              onPressed: () {
                HapticFeedback.heavyImpact();
                Navigator.pop(dialogContext);
                onConfirm();
              },
              style: ElevatedButton.styleFrom(
                backgroundColor:
                isApprove ? Colors.green.shade600 : Colors.redAccent,
                elevation: 0,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                padding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 10,
                ),
              ),
              child: Text(
                isApprove
                    ? (isArabic ? 'تأكيد الاعتماد' : 'Confirm Approval')
                    : (isArabic ? 'تأكيد الرفض' : 'Confirm Rejection'),
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.bold,
                  fontFamily: 'Cairo',
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _showSuccessModal(BuildContext context, String message) {
    final bool isArabic = context.isArabicRead;
    showDialog(
      context: context,
      builder: (successContext) => Directionality(
        textDirection: isArabic ? TextDirection.rtl : TextDirection.ltr,
        child: Dialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
          child: Padding(
            padding: const EdgeInsets.all(24.0),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: Colors.green.withValues(alpha: 0.1),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    Icons.check_circle_rounded,
                    color: Colors.green,
                    size: 48,
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  isArabic ? 'تمت العملية بنجاح' : 'Operation Successful',
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    fontFamily: 'Cairo',
                    fontSize: 20,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  message,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontFamily: 'Cairo',
                    fontSize: 14,
                    color: Colors.black87,
                    height: 1.5,
                  ),
                ),
                const SizedBox(height: 24),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton(
                    onPressed: () => Navigator.pop(successContext),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: primaryNavy,
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                      padding: const EdgeInsets.symmetric(vertical: 12),
                    ),
                    child: Text(
                      isArabic ? 'حسناً' : 'OK',
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.bold,
                        fontFamily: 'Cairo',
                        fontSize: 16,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _showErrorModal(BuildContext context, String error) {
    final bool isArabic = context.isArabicRead;
    showDialog(
      context: context,
      builder: (errorContext) => Directionality(
        textDirection: isArabic ? TextDirection.rtl : TextDirection.ltr,
        child: AlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          title: Row(
            children: [
              const Icon(Icons.error_outline, color: Colors.redAccent),
              const SizedBox(width: 8),
              Text(
                isArabic ? 'تنبيه' : 'Notice',
                style: const TextStyle(
                  fontFamily: 'Cairo',
                  fontWeight: FontWeight.bold,
                  fontSize: 18,
                ),
              ),
            ],
          ),
          content: Text(
            error,
            style: const TextStyle(fontFamily: 'Cairo', height: 1.5),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(errorContext),
              child: Text(
                isArabic ? 'حسناً' : 'OK',
                style: TextStyle(
                  color: primaryNavy,
                  fontWeight: FontWeight.bold,
                  fontFamily: 'Cairo',
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}