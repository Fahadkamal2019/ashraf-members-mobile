/// Shipping state of the member's newest paid renewal (its بطاقة العضوية).
class DuesShipment {
  DuesShipment({
    required this.hasPaidRenewal,
    required this.paymentId,
    required this.deliveryMethod,
    required this.status,
    required this.trackingNumber,
    required this.memberAddress,
  });

  // False when the member has no paid renewal yet - nothing to ship.
  final bool hasPaidRenewal;
  final int? paymentId;

  // What the member chose when paying: 'mail' or 'pickup' (null for older orders).
  final String? deliveryMethod;

  // Null until a shipping request exists, then 'pending' | 'sent' | 'not_sent' (staff set the last two).
  final String? status;
  final String? trackingNumber;
  final String? memberAddress;

  bool get isPending => status == 'pending';
  bool get isSent => status == 'sent';
  bool get isNotSent => status == 'not_sent';

  factory DuesShipment.fromJson(Map<String, dynamic> json) => DuesShipment(
        hasPaidRenewal: json['hasPaidRenewal'] as bool,
        paymentId: json['paymentId'] as int?,
        deliveryMethod: json['deliveryMethod'] as String?,
        status: json['status'] as String?,
        trackingNumber: json['trackingNumber'] as String?,
        memberAddress: json['memberAddress'] as String?,
      );
}
