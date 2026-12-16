import 'package:flutter_test/flutter_test.dart';
import 'package:qulpynai_mobile/core/utils/phone_input.dart';

String type(String text) {
  var value = TextEditingValue.empty;
  for (final ch in text.split('')) {
    value = const PhoneFormatter().formatEditUpdate(value, TextEditingValue(text: value.text + ch));
  }
  return value.text;
}

String paste(String text) => const PhoneFormatter().formatEditUpdate(TextEditingValue.empty, TextEditingValue(text: text)).text;

void main() {
  test('groups ten digits and stops there', () {
    expect(type('7771253345'), '777 125 33 45');
    expect(type('77712533459'), '777 125 33 45');
  });

  test('drops a leading 8, and the 7 of a pasted full number', () {
    expect(type('87771253345'), '777 125 33 45');
    expect(paste('+7 (777) 125-33-45'), '777 125 33 45');
    expect(paste('87771253345'), '777 125 33 45');
  });
}
