import 'package:cloud_functions/cloud_functions.dart';

/// Paystack integration service.
/// Keys below are TEST keys — replace with live keys when client provides them.
class PaystackService {
  PaystackService._();

  // ── Replace with real keys when available ─────────────
  static const publicKey = 'pk_test_918529701756ddcec41e359d46e34b69d8b39686';

  // ── Cloud Function callers ─────────────────────────────

  /// Ask the server to initialise a Paystack transaction.
  /// Returns { authorizationUrl, reference } on success.
  static Future<Map<String, dynamic>> initializeTransaction({
    required String bookingId,
    required String customerId,
    required String customerEmail,
    required int    amountKobo,
    required int    platformFeeKobo,
  }) async {
    final fn  = FirebaseFunctions.instance
        .httpsCallable('initializePaystackTransaction');
    final res = await fn.call<Map<String, dynamic>>({
      'bookingId':       bookingId,
      'customerId':      customerId,
      'customerEmail':   customerEmail,
      'amountKobo':      amountKobo,
      'platformFeeKobo': platformFeeKobo,
    });
    return Map<String, dynamic>.from(res.data as Map);
  }

  /// Register a provider's bank account with Paystack.
  /// Returns { subaccountCode, transferRecipientCode }.
  static Future<Map<String, dynamic>> createProviderSubaccount({
    required String businessName,
    required String bankCode,
    required String accountNumber,
    required String description,
  }) async {
    final fn  = FirebaseFunctions.instance
        .httpsCallable('createProviderSubaccount');
    final res = await fn.call<Map<String, dynamic>>({
      'businessName':  businessName,
      'bankCode':      bankCode,
      'accountNumber': accountNumber,
      'description':   description,
    });
    return Map<String, dynamic>.from(res.data as Map);
  }

  /// Initiate a withdrawal for the current provider.
  static Future<void> withdraw({
    required int    amountKobo,
    required String reason,
  }) async {
    final fn = FirebaseFunctions.instance
        .httpsCallable('withdrawProviderFunds');
    await fn.call<void>({'amountKobo': amountKobo, 'reason': reason});
  }

  // ── Helpers ────────────────────────────────────────────

  /// Convert Rands to kobo (Paystack uses smallest currency unit).
  static int rToKobo(double rands) => (rands * 100).round();

  /// Convert kobo back to Rands.
  static double koboToR(int kobo) => kobo / 100;

  /// South African banks — code : display name.
  static const saBanks = <String, String>{
    '632005': 'Absa Bank',
    '430000': 'African Bank',
    '800000': 'Capitec Bank',
    '250655': 'First National Bank (FNB)',
    '580105': 'Investec Bank',
    '261251': 'Mercantile Bank',
    '198765': 'Nedbank',
    '051001': 'Standard Bank',
    '678910': 'TymeBank',
    '462005': 'Bidvest Bank',
  };
}
