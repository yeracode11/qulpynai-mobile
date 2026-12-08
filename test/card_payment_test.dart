import 'package:flutter_test/flutter_test.dart';
import 'package:qulpynai_mobile/features/checkout/card_payment_screen.dart';

void main() {
  final start = Uri.parse('https://epay.homebank.kz/pay/123');

  test('bank and 3-D Secure pages stay in the app', () {
    expect(paymentStep(start, Uri.parse('https://acs.bank.kz/3ds?x=1')), PaymentStep.navigate);
    expect(paymentStep(start, start), PaymentStep.navigate);
    expect(paymentStep(start, Uri.parse('about:blank')), PaymentStep.navigate);
  });

  test('return to qulpynai.kz ends the payment', () {
    expect(paymentStep(start, Uri.parse('https://qulpynai.kz/ru/order/success')), PaymentStep.finished);
    expect(paymentStep(start, Uri.parse('https://api-v2.qulpynai.kz/return')), PaymentStep.finished);
    // A payment page hosted on the shop's own domain isn't "returned" yet.
    final own = Uri.parse('https://pay.qulpynai.kz/1');
    expect(paymentStep(own, Uri.parse('https://pay.qulpynai.kz/2')), PaymentStep.navigate);
    expect(paymentStep(own, Uri.parse('https://qulpynai.kz/ru')), PaymentStep.finished);
  });

  test('return to the app link ends the payment', () {
    expect(paymentStep(start, Uri.parse('qulpynai://order/01JD8Z')), PaymentStep.finished);
    expect(paymentStep(start, Uri.parse('https://demo.ordr.kz/orders/1')), PaymentStep.finished);
    expect(paymentStep(start, Uri.parse('https://demo-shop.ordr.app/thanks')), PaymentStep.finished);
  });

  test('app links go outside', () {
    expect(paymentStep(start, Uri.parse('kaspi://pay?x=1')), PaymentStep.external);
    expect(paymentStep(start, Uri.parse('tel:+77001112233')), PaymentStep.external);
  });

  test('Android intent falls back to its web page', () {
    final uri = Uri.parse(
      'intent://pay#Intent;scheme=kaspi;package=kz.kaspi.mobile;S.browser_fallback_url=https%3A%2F%2Fkaspi.kz%2Fpay;end',
    );
    expect(intentFallback(uri), Uri.parse('https://kaspi.kz/pay'));
    expect(intentFallback(Uri.parse('https://kaspi.kz')), isNull);
  });
}
