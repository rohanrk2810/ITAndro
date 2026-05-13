import 'dart:async';

import 'package:dio/dio.dart';
import 'package:razorpay_flutter/razorpay_flutter.dart';

/// Online fee payment, as on the website: the server creates a Razorpay order for an amount of a fee plan, Razorpay's
/// own checkout takes the money, and the server checks Razorpay's signature before it records the payment and sends
/// the receipt. The app never decides an amount is paid.
class Payments {
  Payments(this._dio);

  final Dio _dio;

  /// Whether card / UPI / netbanking checkout through Razorpay is set up on the server.
  Future<bool> onlineReady() async {
    final r = await _dio.get('/api/payments/online/config');
    return (r.data as Map)['enabled'] == true;
  }

  /// The institute's UPI id for paying from any UPI app, or null when it is not set up.
  Future<UpiConfig?> upiConfig() async {
    final r = await _dio.get('/api/fees/upi/config');
    final m = r.data as Map;
    if (m['enabled'] != true || (m['upiId'] as String? ?? '').isEmpty) return null;
    return UpiConfig(upiId: m['upiId'] as String, payeeName: m['payeeName'] as String? ?? '');
  }

  /// Opens Razorpay for [amount] of a fee plan (the whole balance when null). Returns the server's message once the
  /// payment is confirmed, null when the student closes the checkout, and throws with a message when it fails.
  Future<String?> payFee({required int feePlanId, num? amount, String? name, String? email, String? contact}) async {
    final order = (await _dio.post('/api/payments/online/fee-orders', data: {
      'feePlanId': feePlanId,
      if (amount != null) 'amount': amount,
    }))
        .data as Map<String, dynamic>;

    final result = await _checkout(order, name: name, email: email, contact: contact);
    if (result == null) return null;

    final status = (await _dio.post('/api/payments/online/verify', data: {
      'orderId': result.orderId,
      'paymentId': result.paymentId,
      'signature': result.signature,
    }))
        .data as Map<String, dynamic>;
    return status['message'] as String? ?? 'Payment received.';
  }

  Future<PaymentSuccessResponse?> _checkout(Map<String, dynamic> order, {String? name, String? email, String? contact}) {
    final razorpay = Razorpay();
    final done = Completer<PaymentSuccessResponse?>();
    razorpay.on(Razorpay.EVENT_PAYMENT_SUCCESS, (PaymentSuccessResponse r) {
      if (!done.isCompleted) done.complete(r);
    });
    razorpay.on(Razorpay.EVENT_PAYMENT_ERROR, (PaymentFailureResponse r) {
      if (done.isCompleted) return;
      // Code 2 is "payment cancelled by user": not a failure, just a closed window.
      if (r.code == Razorpay.PAYMENT_CANCELLED) {
        done.complete(null);
      } else {
        done.completeError(PaymentFailed(r.message?.isNotEmpty == true ? r.message! : 'The payment failed.'));
      }
    });
    razorpay.on(Razorpay.EVENT_EXTERNAL_WALLET, (ExternalWalletResponse r) {
      // A wallet app took over; the server learns the outcome from Razorpay, so treat this window as closed.
      if (!done.isCompleted) done.complete(null);
    });
    razorpay.open({
      'key': order['keyId'],
      'order_id': order['orderId'],
      'amount': order['amountPaise'],
      'currency': order['currency'] ?? 'INR',
      'name': 'Course fee',
      'description': order['courseTitle'] ?? '',
      'prefill': {
        if (name != null) 'name': name,
        if (email != null) 'email': email,
        if (contact != null) 'contact': contact,
      },
    });
    return done.future.whenComplete(razorpay.clear);
  }

  /// Tells the finance desk about a UPI payment made from another app; they match the UTR with the bank and record it.
  Future<void> claimUpi({required int feePlanId, required num amount, required String utr}) async {
    await _dio.post('/api/fees/upi/claims', data: {'feePlanId': feePlanId, 'amount': amount, 'utr': utr});
  }
}

class UpiConfig {
  const UpiConfig({required this.upiId, required this.payeeName});

  final String upiId;
  final String payeeName;

  /// The upi:// link every UPI app understands, for [amount] with a note the finance desk can match.
  Uri link({required num amount, required String currency, String? note}) => Uri(
        scheme: 'upi',
        host: 'pay',
        queryParameters: {
          'pa': upiId,
          'pn': payeeName,
          'am': amount.toStringAsFixed(2),
          'cu': currency,
          if (note != null && note.isNotEmpty) 'tn': note,
        },
      );
}

class PaymentFailed implements Exception {
  PaymentFailed(this.message);

  final String message;

  @override
  String toString() => message;
}
