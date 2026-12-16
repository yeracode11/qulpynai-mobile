import 'package:flutter/services.dart';

/// Formats a Kazakhstan number after +7 as `707 123 45 67`: digits only,
/// at most 10. A leading 8 (the old trunk prefix) is dropped, and so is the
/// country 7 of a full number that is pasted or autofilled at once.
class PhoneFormatter extends TextInputFormatter {
  const PhoneFormatter();

  /// The digits of [text] as they would be kept (at most 10).
  static String digits(String text, {bool pasted = true}) {
    var d = text.replaceAll(RegExp(r'\D'), '');
    if (d.startsWith('8')) d = d.substring(1);
    if (pasted && d.length == 11 && d.startsWith('7')) d = d.substring(1);
    return d.length > 10 ? d.substring(0, 10) : d;
  }

  /// `7071234567` → `707 123 45 67`.
  static String format(String digits) {
    final buf = StringBuffer();
    for (var i = 0; i < digits.length; i++) {
      if (i == 3 || i == 6 || i == 8) buf.write(' ');
      buf.write(digits[i]);
    }
    return buf.toString();
  }

  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) {
    final before = oldValue.text.replaceAll(RegExp(r'\D'), '').length;
    final now = newValue.text.replaceAll(RegExp(r'\D'), '').length;
    final text = format(digits(newValue.text, pasted: now - before > 1));
    return TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }
}
