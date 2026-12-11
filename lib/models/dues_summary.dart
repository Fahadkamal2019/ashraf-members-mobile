class DuesSummary {
  DuesSummary({
    required this.available,
    required this.blockedMessage,
    required this.lastRenewedYear,
    required this.currentYear,
    required this.yearsOwed,
    required this.perYearFee,
    required this.renewalCardFee,
    required this.electronicServicesFee,
    required this.suggestedTotalDue,
    required this.maxYearsToRenew,
    this.serviceFee,
    this.shippingFee,
    this.shippingFeeOutsideCairo,
  });

  // False (with blockedMessage set) for a non-Egyptian member, who must renew in person instead.
  final bool available;
  final String? blockedMessage;
  final int? lastRenewedYear;
  final int currentYear;
  final int yearsOwed;
  final double perYearFee;
  final double renewalCardFee;
  final double electronicServicesFee;
  final double suggestedTotalDue;
  final int maxYearsToRenew;

  // Newer server: services fee (100) + shipping fee (100, only for mail delivery), the same model as
  // the web portal. Null against an older server, which only knows the flat electronicServicesFee -
  // then the screen offers no delivery choice and behaves as before.
  final double? serviceFee;
  final double? shippingFee;

  // Shipping outside Cairo (150) - shippingFee is the inside-Cairo fee (100). Null against a server that
  // doesn't price by zone yet; then there is a single shipping fee and no zone choice.
  final double? shippingFeeOutsideCairo;

  bool get supportsDelivery => serviceFee != null && shippingFee != null;
  bool get supportsShippingZones => supportsDelivery && shippingFeeOutsideCairo != null;

  // 'cairo' | 'outside'. Falls back to the single shipping fee for an older server.
  double shippingFeeForZone(String zone) =>
      (zone == 'outside' ? shippingFeeOutsideCairo : null) ?? shippingFee ?? 0.0;

  factory DuesSummary.fromJson(Map<String, dynamic> json) => DuesSummary(
        available: json['available'] as bool,
        blockedMessage: json['blockedMessage'] as String?,
        lastRenewedYear: json['lastRenewedYear'] as int?,
        currentYear: json['currentYear'] as int,
        yearsOwed: json['yearsOwed'] as int,
        perYearFee: (json['perYearFee'] as num).toDouble(),
        renewalCardFee: (json['renewalCardFee'] as num).toDouble(),
        electronicServicesFee: (json['electronicServicesFee'] as num).toDouble(),
        suggestedTotalDue: (json['suggestedTotalDue'] as num).toDouble(),
        maxYearsToRenew: json['maxYearsToRenew'] as int,
        serviceFee: _positiveOrNull(json['serviceFee']),
        shippingFee: _positiveOrNull(json['shippingFee']),
        shippingFeeOutsideCairo: _positiveOrNull(json['shippingFeeOutsideCairo']),
      );

  // The server sends 0 for fields it has no value for (e.g. the non-Egyptian "blocked" response), and an
  // older server omits them: treat both as "not provided".
  static double? _positiveOrNull(dynamic value) {
    final v = (value as num?)?.toDouble();
    return (v == null || v <= 0) ? null : v;
  }
}
