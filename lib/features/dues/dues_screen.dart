import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/api_exception.dart';
import '../../core/app_theme.dart';
import '../../models/dues_summary.dart';
import 'dues_service.dart';

class DuesScreen extends ConsumerStatefulWidget {
  const DuesScreen({super.key});

  @override
  ConsumerState<DuesScreen> createState() => _DuesScreenState();
}

class _DuesScreenState extends ConsumerState<DuesScreen> with WidgetsBindingObserver {
  int _years = 1;
  String _paymentMethod = 'card';
  String _deliveryMethod = 'pickup';
  final _addressController = TextEditingController();
  bool _isPaying = false;
  int? _pendingTransactionId;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _addressController.dispose();
    super.dispose();
  }

  // When the member returns to the app after finishing (or abandoning) the checkout page in the
  // external browser, check whether the order actually went through.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _pendingTransactionId != null) {
      final id = _pendingTransactionId!;
      _pendingTransactionId = null;
      _checkStatus(id);
    }
  }

  Future<void> _checkStatus(int transactionId) async {
    try {
      final status = await ref.read(duesServiceProvider).getStatus(transactionId);
      if (!mounted) return;
      if (status.isPaid) {
        ref.invalidate(duesSummaryProvider);
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('تم الدفع بنجاح، تم تجديد اشتراكك'), backgroundColor: AppColors.green));
      } else if (status.isFailed) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('لم تكتمل عملية الدفع'), backgroundColor: Colors.red));
      }
    } catch (_) {
      // Silently ignore - the member can just check their profile / retry.
    }
  }

  Future<void> _pay(DuesSummary summary) async {
    final delivery = summary.supportsDelivery;
    if (delivery && _deliveryMethod == 'mail' && _addressController.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('العنوان مطلوب عند اختيار الإرسال بالبريد')));
      return;
    }

    setState(() => _isPaying = true);
    try {
      final checkout = await ref.read(duesServiceProvider).createCheckout(
            _years,
            _paymentMethod,
            deliveryMethod: delivery ? _deliveryMethod : null,
            deliveryAddress: delivery && _deliveryMethod == 'mail' ? _addressController.text.trim() : null,
          );
      _pendingTransactionId = checkout.transactionId;
      final uri = Uri.parse(checkout.checkoutUrl);
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } on ApiException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
      }
    } finally {
      if (mounted) setState(() => _isPaying = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final summaryAsync = ref.watch(duesSummaryProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('تجديد الاشتراك')),
      body: summaryAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, _) => Center(child: Text('$error')),
        data: (summary) {
          if (!summary.available) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(summary.blockedMessage ?? '', textAlign: TextAlign.center),
              ),
            );
          }
          // Already renewed as far as allowed (next year at most) - e.g. a member who registered in
          // December, whose first renewal year is two years out. Showing the form would only fail
          // at checkout with "invalid_years".
          if (summary.maxYearsToRenew <= 0) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  'تم تجديد اشتراكك حتى أقصى سنة متاحة، لا يمكن التجديد لسنوات إضافية الآن.',
                  textAlign: TextAlign.center,
                ),
              ),
            );
          }
          final maxYears = summary.maxYearsToRenew.clamp(1, 40);
          if (_years > maxYears) _years = maxYears;
          final delivery = summary.supportsDelivery;
          final servicesFee = delivery ? summary.serviceFee! : summary.electronicServicesFee;
          final shippingFee = delivery && _deliveryMethod == 'mail' ? summary.shippingFee! : 0.0;
          final total = (summary.perYearFee * _years) + summary.renewalCardFee + servicesFee + shippingFee;
          return ListView(
            padding: const EdgeInsets.all(20),
            children: [
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _row('آخر تجديد', summary.lastRenewedYear?.toString() ?? 'لا يوجد'),
                      _row('السنة الحالية', summary.currentYear.toString()),
                      if (summary.yearsOwed > 0) _row('عدد السنوات المستحقة', summary.yearsOwed.toString()),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 20),
              const Text('عدد سنوات التجديد', style: TextStyle(fontWeight: FontWeight.bold)),
              const SizedBox(height: 8),
              Row(
                children: [
                  IconButton(
                    onPressed: _years > 1 ? () => setState(() => _years--) : null,
                    icon: const Icon(Icons.remove_circle_outline),
                  ),
                  Text('$_years', style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
                  IconButton(
                    onPressed: _years < maxYears ? () => setState(() => _years++) : null,
                    icon: const Icon(Icons.add_circle_outline),
                  ),
                ],
              ),
              if (delivery) ...[
                const SizedBox(height: 20),
                const Text('طريقة استلام البطاقة', style: TextStyle(fontWeight: FontWeight.bold)),
                RadioListTile<String>(
                  title: const Text('استلام من المقر'),
                  value: 'pickup',
                  groupValue: _deliveryMethod,
                  onChanged: (v) => setState(() => _deliveryMethod = v!),
                ),
                RadioListTile<String>(
                  title: Text('إرسال بالبريد (+${summary.shippingFee!.toStringAsFixed(0)} جنيه)'),
                  value: 'mail',
                  groupValue: _deliveryMethod,
                  onChanged: (v) => setState(() => _deliveryMethod = v!),
                ),
                if (_deliveryMethod == 'mail') ...[
                  const SizedBox(height: 8),
                  TextField(
                    controller: _addressController,
                    decoration: const InputDecoration(labelText: 'العنوان', hintText: 'اكتب عنوان الإرسال بالتفصيل'),
                    minLines: 2,
                    maxLines: 3,
                  ),
                ],
              ],
              const SizedBox(height: 20),
              Card(
                color: AppColors.greenLight,
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _row('رسوم التجديد (${summary.perYearFee.toStringAsFixed(0)} × $_years)',
                          (summary.perYearFee * _years).toStringAsFixed(0)),
                      _row('رسوم بطاقة العضوية', summary.renewalCardFee.toStringAsFixed(0)),
                      _row('رسوم الخدمات الإلكترونية', servicesFee.toStringAsFixed(0)),
                      if (shippingFee > 0) _row('رسوم الشحن', shippingFee.toStringAsFixed(0)),
                      const Divider(),
                      _row('الإجمالي', '${total.toStringAsFixed(0)} جنيه', bold: true),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 20),
              const Text('طريقة الدفع', style: TextStyle(fontWeight: FontWeight.bold)),
              RadioListTile<String>(
                title: const Text('بطاقة ائتمان / خصم'),
                value: 'card',
                groupValue: _paymentMethod,
                onChanged: (v) => setState(() => _paymentMethod = v!),
              ),
              RadioListTile<String>(
                title: const Text('رقم مرجعي فوري (ادفع لاحقاً في أي منفذ)'),
                value: 'fawry_refno',
                groupValue: _paymentMethod,
                onChanged: (v) => setState(() => _paymentMethod = v!),
              ),
              const SizedBox(height: 8),
              ElevatedButton(
                onPressed: _isPaying ? null : () => _pay(summary),
                child: _isPaying
                    ? const SizedBox(height: 20, width: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                    : const Text('ادفع الآن'),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _row(String label, String value, {bool bold = false}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(label, style: TextStyle(color: bold ? Colors.black : Colors.grey, fontWeight: bold ? FontWeight.bold : null)),
            Text(value, style: TextStyle(fontWeight: FontWeight.bold, fontSize: bold ? 18 : 14)),
          ],
        ),
      );
}
