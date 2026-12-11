import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/api_exception.dart';
import '../../core/app_theme.dart';
import '../../models/dues_shipment.dart';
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
  String _deliveryZone = 'cairo'; // 'cairo' | 'outside' - only matters for mail delivery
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
        ref.invalidate(duesShipmentProvider);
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
            deliveryZone: delivery && _deliveryMethod == 'mail' && summary.supportsShippingZones ? _deliveryZone : null,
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
            // The shipping panel still shows here: this is exactly where a member lands right after
            // paying, and it is where they ask for / track the card.
            return ListView(
              padding: const EdgeInsets.all(20),
              children: [
                const _ShipmentCard(),
                const Padding(
                  padding: EdgeInsets.all(24),
                  child: Text(
                    'تم تجديد اشتراكك حتى أقصى سنة متاحة، لا يمكن التجديد لسنوات إضافية الآن.',
                    textAlign: TextAlign.center,
                  ),
                ),
              ],
            );
          }
          final maxYears = summary.maxYearsToRenew.clamp(1, 40);
          if (_years > maxYears) _years = maxYears;
          final delivery = summary.supportsDelivery;
          final servicesFee = delivery ? summary.serviceFee! : summary.electronicServicesFee;
          final shippingFee = delivery && _deliveryMethod == 'mail' ? summary.shippingFeeForZone(_deliveryZone) : 0.0;
          final total = (summary.perYearFee * _years) + summary.renewalCardFee + servicesFee + shippingFee;
          return ListView(
            padding: const EdgeInsets.all(20),
            children: [
              const _ShipmentCard(),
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
                  title: Text(summary.supportsShippingZones
                      ? 'إرسال بالبريد (رسوم الشحن بحسب المنطقة)'
                      : 'إرسال بالبريد (+${summary.shippingFee!.toStringAsFixed(0)} جنيه)'),
                  value: 'mail',
                  groupValue: _deliveryMethod,
                  onChanged: (v) => setState(() => _deliveryMethod = v!),
                ),
                if (_deliveryMethod == 'mail' && summary.supportsShippingZones) ...[
                  const SizedBox(height: 4),
                  const Text('منطقة الشحن', style: TextStyle(fontWeight: FontWeight.bold)),
                  RadioListTile<String>(
                    title: Text('داخل القاهرة (${summary.shippingFee!.toStringAsFixed(0)} جنيه)'),
                    value: 'cairo',
                    groupValue: _deliveryZone,
                    onChanged: (v) => setState(() => _deliveryZone = v!),
                  ),
                  RadioListTile<String>(
                    title: Text('خارج القاهرة (${summary.shippingFeeOutsideCairo!.toStringAsFixed(0)} جنيه)'),
                    value: 'outside',
                    groupValue: _deliveryZone,
                    onChanged: (v) => setState(() => _deliveryZone = v!),
                  ),
                ],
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

/// Shipping of the newest paid renewal's membership card: request it, follow its status, see the
/// tracking number, or ask again when staff marked it "not sent" - the same panel the web portal's
/// renewal page has. Hidden when there is no paid renewal yet or the server has no shipment endpoint.
class _ShipmentCard extends ConsumerStatefulWidget {
  const _ShipmentCard();

  @override
  ConsumerState<_ShipmentCard> createState() => _ShipmentCardState();
}

class _ShipmentCardState extends ConsumerState<_ShipmentCard> with WidgetsBindingObserver {
  final _addressController = TextEditingController();
  bool _addressPrefilled = false;
  bool _isSending = false;
  String _zone = 'cairo';
  String _payMethod = 'card';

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

  // Back from the payment page (shipping is paid in the external browser): refresh, so the request shows
  // up as soon as the payment has been confirmed.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      ref.invalidate(duesShipmentProvider);
    }
  }

  // A renewal paid without delivery: shipping is bought separately ("طلب شحن"), paid like any order, and the
  // shipping request is created automatically once that payment is confirmed.
  Future<void> _orderAndPay(DuesShipment shipment) async {
    final address = _addressController.text.trim();
    if (address.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('العنوان مطلوب لإرسال البطاقة')));
      return;
    }
    setState(() => _isSending = true);
    try {
      final checkout = await ref.read(duesServiceProvider).orderShipment(shipment.paymentId!, _zone, address, _payMethod);
      await launchUrl(Uri.parse(checkout.checkoutUrl), mode: LaunchMode.externalApplication);
    } on ApiException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
      }
    } finally {
      if (mounted) setState(() => _isSending = false);
    }
  }

  Widget _payForShippingForm(DuesShipment shipment, DuesSummary summary) {
    if (!_addressPrefilled) {
      _addressController.text = shipment.memberAddress ?? '';
      _addressPrefilled = true;
    }
    final fee = summary.shippingFeeForZone(_zone);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text('اخترت الاستلام من المقر. يمكنك طلب شحن البطاقة بالبريد مقابل رسوم الشحن، وتظهر لك فاتورة بخدمة "طلب شحن" بعد الدفع.'),
        const SizedBox(height: 8),
        RadioListTile<String>(
          dense: true,
          title: Text('داخل القاهرة (${summary.shippingFee!.toStringAsFixed(0)} جنيه)'),
          value: 'cairo',
          groupValue: _zone,
          onChanged: (v) => setState(() => _zone = v!),
        ),
        RadioListTile<String>(
          dense: true,
          title: Text('خارج القاهرة (${summary.shippingFeeOutsideCairo!.toStringAsFixed(0)} جنيه)'),
          value: 'outside',
          groupValue: _zone,
          onChanged: (v) => setState(() => _zone = v!),
        ),
        TextField(
          controller: _addressController,
          decoration: const InputDecoration(labelText: 'عنوان الشحن', hintText: 'اكتب عنوان الاستلام بالتفصيل'),
          minLines: 2,
          maxLines: 3,
        ),
        const SizedBox(height: 8),
        RadioListTile<String>(
          dense: true,
          title: const Text('بطاقة ائتمان / خصم'),
          value: 'card',
          groupValue: _payMethod,
          onChanged: (v) => setState(() => _payMethod = v!),
        ),
        RadioListTile<String>(
          dense: true,
          title: const Text('رقم مرجعي فوري (ادفع لاحقاً في أي منفذ)'),
          value: 'fawry_refno',
          groupValue: _payMethod,
          onChanged: (v) => setState(() => _payMethod = v!),
        ),
        const SizedBox(height: 8),
        OutlinedButton(
          onPressed: _isSending ? null : () => _orderAndPay(shipment),
          child: _isSending
              ? const SizedBox(height: 20, width: 20, child: CircularProgressIndicator(strokeWidth: 2))
              : Text('اطلب الشحن وادفع (${fee.toStringAsFixed(0)} جنيه)'),
        ),
      ],
    );
  }

  Future<void> _request(DuesShipment shipment) async {
    final address = _addressController.text.trim();
    if (address.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('العنوان مطلوب لإرسال البطاقة')));
      return;
    }
    setState(() => _isSending = true);
    try {
      await ref.read(duesServiceProvider).requestShipment(shipment.paymentId!, address);
      ref.invalidate(duesShipmentProvider);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('تم استلام طلب الشحن، وستظهر حالته هنا بمجرد تحديثها من النقابة'),
          backgroundColor: AppColors.green,
        ));
      }
    } on ApiException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
      }
    } finally {
      if (mounted) setState(() => _isSending = false);
    }
  }

  Widget _requestForm(DuesShipment shipment, String buttonLabel) {
    // Pre-fill once with the address on file, so the member only types if it needs changing.
    if (!_addressPrefilled) {
      _addressController.text = shipment.memberAddress ?? '';
      _addressPrefilled = true;
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          controller: _addressController,
          decoration: const InputDecoration(labelText: 'عنوان الشحن', hintText: 'اكتب عنوان الاستلام بالتفصيل'),
          minLines: 2,
          maxLines: 3,
        ),
        const SizedBox(height: 8),
        OutlinedButton(
          onPressed: _isSending ? null : () => _request(shipment),
          child: _isSending
              ? const SizedBox(height: 20, width: 20, child: CircularProgressIndicator(strokeWidth: 2))
              : Text(buttonLabel),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final shipment = ref.watch(duesShipmentProvider).valueOrNull;
    if (shipment == null || !shipment.hasPaidRenewal || shipment.paymentId == null) {
      return const SizedBox.shrink();
    }

    final Widget body;
    if (shipment.isSent) {
      body = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('تم الإرسال', style: TextStyle(color: AppColors.green, fontWeight: FontWeight.bold)),
          const SizedBox(height: 6),
          Text('رقم الشحنة: ${shipment.trackingNumber ?? '-'}', style: const TextStyle(fontWeight: FontWeight.bold)),
        ],
      );
    } else if (shipment.isPending) {
      body = const Text('تم استلام طلب الشحن، وستظهر حالته هنا بمجرد تحديثها من النقابة');
    } else if (shipment.isNotSent) {
      body = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text('لم يتم الإرسال', style: TextStyle(color: Colors.red, fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          _requestForm(shipment, 'إعادة طلب الشحن'),
        ],
      );
    } else if (shipment.deliveryMethod == 'mail') {
      // Chose mail delivery when paying: the request is raised automatically once the payment is
      // confirmed, which can take a moment - no form, just a way to refresh.
      body = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text('سيتم تسجيل طلب الشحن تلقائياً بعد تأكيد الدفع'),
          const SizedBox(height: 8),
          OutlinedButton(
            onPressed: () => ref.invalidate(duesShipmentProvider),
            child: const Text('تحديث'),
          ),
        ],
      );
    } else {
      // Paid without delivery (or an older renewal): on a server that prices shipping by zone the
      // member buys the shipping; against an older server the free request form is kept as before.
      final summary = ref.watch(duesSummaryProvider).valueOrNull;
      body = (summary != null && summary.supportsShippingZones)
          ? _payForShippingForm(shipment, summary)
          : _requestForm(shipment, 'اطلب شحن البطاقة');
    }

    return Card(
      margin: const EdgeInsets.only(bottom: 16),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('شحن بطاقة العضوية', style: TextStyle(fontWeight: FontWeight.bold)),
            const SizedBox(height: 10),
            body,
          ],
        ),
      ),
    );
  }
}
