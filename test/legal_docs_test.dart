import 'package:flutter_test/flutter_test.dart';
import 'package:qulpynai_mobile/core/utils/launch.dart';

void main() {
  test('legal links follow the app language', () {
    expect(LegalDoc.offer.url('ru').toString(), 'https://qulpynai.kz/ru/legal/offer');
    expect(LegalDoc.personalData.url('ru').toString(), 'https://qulpynai.kz/ru/legal/personal-data-consent');
    expect(LegalDoc.marketing.url('kk').toString(), 'https://qulpynai.kz/kk/legal/marketing-consent');
    expect(LegalDoc.all.url('ru').toString(), 'https://qulpynai.kz/ru/legal');
    expect(LegalDoc.bonusJoin.url('kk').toString(), 'https://qulpynai.kz/bonus/join');
  });
}
