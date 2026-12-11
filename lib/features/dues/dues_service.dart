import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api_exception.dart';
import '../../core/providers.dart';
import '../../models/checkout_result.dart';
import '../../models/dues_shipment.dart';
import '../../models/dues_summary.dart';

class DuesService {
  DuesService(this._dio);

  final Dio _dio;

  Future<DuesSummary> getSummary() async {
    try {
      final response = await _dio.get('/api/dues/summary');
      return DuesSummary.fromJson(response.data as Map<String, dynamic>);
    } on DioException catch (e) {
      throw ApiException.fromDioError(e);
    }
  }

  // deliveryMethod ('pickup' | 'mail') is sent only when the server supports it (see
  // DuesSummary.supportsDelivery); leaving it out keeps the legacy flat-fee behaviour.
  Future<CheckoutResult> createCheckout(
    int yearsToRenew,
    String paymentMethod, {
    String? deliveryMethod,
    String? deliveryAddress,
    String? deliveryZone,
  }) async {
    try {
      final response = await _dio.post('/api/dues/checkout', data: {
        'yearsToRenew': yearsToRenew,
        'paymentMethod': paymentMethod,
        if (deliveryMethod != null) 'deliveryMethod': deliveryMethod,
        if (deliveryMethod == 'mail' && deliveryAddress != null) 'deliveryAddress': deliveryAddress,
        // 'cairo' | 'outside' - the server prices shipping 100 / 150 by it (a missing zone counts as Cairo).
        if (deliveryMethod == 'mail' && deliveryZone != null) 'deliveryZone': deliveryZone,
      });
      return CheckoutResult.fromJson(response.data as Map<String, dynamic>);
    } on DioException catch (e) {
      throw ApiException.fromDioError(e);
    }
  }

  Future<OrderStatus> getStatus(int transactionId) async {
    try {
      final response = await _dio.get('/api/dues/status/$transactionId');
      return OrderStatus.fromJson(response.data as Map<String, dynamic>);
    } on DioException catch (e) {
      throw ApiException.fromDioError(e);
    }
  }

  Future<DuesShipment> getShipment() async {
    try {
      final response = await _dio.get('/api/dues/shipment');
      return DuesShipment.fromJson(response.data as Map<String, dynamic>);
    } on DioException catch (e) {
      throw ApiException.fromDioError(e);
    }
  }

  // Buys shipping ("طلب شحن") for a renewal that was paid without delivery. Returns a checkout to pay; the
  // shipping request is raised automatically once that payment is confirmed.
  Future<CheckoutResult> orderShipment(int paymentId, String zone, String address, String paymentMethod) async {
    try {
      final response = await _dio.post('/api/dues/shipment-order', data: {
        'paymentId': paymentId,
        'deliveryZone': zone,
        'address': address,
        'paymentMethod': paymentMethod,
      });
      return CheckoutResult.fromJson(response.data as Map<String, dynamic>);
    } on DioException catch (e) {
      throw ApiException.fromDioError(e);
    }
  }

  // Asks for the renewal's membership card to be mailed (also used to re-request after staff marked a
  // previous request "not sent"). Returns the refreshed shipment state.
  Future<DuesShipment> requestShipment(int paymentId, String address) async {
    try {
      final response = await _dio.post('/api/dues/shipment', data: {
        'paymentId': paymentId,
        'address': address,
      });
      return DuesShipment.fromJson(response.data as Map<String, dynamic>);
    } on DioException catch (e) {
      throw ApiException.fromDioError(e);
    }
  }
}

final duesServiceProvider = Provider<DuesService>((ref) => DuesService(ref.watch(dioProvider)));

// Null when the server has no shipment endpoint yet (an older server) or it can't be reached - the
// shipping panel is then simply not shown, instead of breaking the renewal screen.
final duesShipmentProvider = FutureProvider.autoDispose<DuesShipment?>((ref) async {
  try {
    return await ref.watch(duesServiceProvider).getShipment();
  } on ApiException {
    return null;
  }
});

final duesSummaryProvider = FutureProvider.autoDispose<DuesSummary>((ref) {
  return ref.watch(duesServiceProvider).getSummary();
});
