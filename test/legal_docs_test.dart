import 'package:flutter_test/flutter_test.dart';
import 'package:qulpynai_mobile/core/utils/launch.dart';

void main() {
  test('legal links follow the app language', () {
    expect(LegalDoc.offer.url('ru').toString(), 'https://qulpynai.kz/ru/legal/offer');
    expect(LegalDoc.personalData.url('ru').toString(), 'https://qulpynai.kz/ru/legal/personal-data-consent');
    // Kazakh pages have no prefix on the site: /kk/legal/… answers 404.
    expect(LegalDoc.marketing.url('kk').toString(), 'https://qulpynai.kz/legal/marketing-consent');
    expect(LegalDoc.all.url('ru').toString(), 'https://qulpynai.kz/ru/legal');
  });

  test('only pages of our site open inside the app', () {
    expect(isSitePage(Uri.parse('https://qulpynai.kz/legal/offer')), isTrue);
    expect(isSitePage(Uri.parse('https://www.qulpynai.kz/')), isTrue);
    expect(isSitePage(Uri.parse('https://notqulpynai.kz/')), isFalse);
    expect(isSitePage(Uri.parse('http://qulpynai.kz/')), isFalse);
  });
}
