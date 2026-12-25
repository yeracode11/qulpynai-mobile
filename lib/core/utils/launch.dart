import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import 'l10n.dart';

/// Contacts from qulpynai.kz (site footer / orders page).
abstract final class Contacts {
  static const phone = '+77471111818';
  static const whatsapp = '77087085599';
  static const email = 'feedback@qulpynai.kz';
}

/// Opens [uri] in another app (dialer, WhatsApp, maps, mail), or with
/// [LaunchMode.inAppBrowserView] in a browser sheet inside the app
/// (SFSafariViewController / Chrome Custom Tabs). Shows a snackbar when
/// nothing on the phone can handle it.
Future<void> openExternal(BuildContext context, Uri uri, {LaunchMode mode = LaunchMode.externalApplication}) async {
  final messenger = ScaffoldMessenger.of(context);
  final message = context.l10n.couldNotOpen;
  var opened = false;
  try {
    opened = await launchUrl(uri, mode: mode);
  } on Exception {
    opened = false;
  }
  if (!opened) {
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }
}

Future<void> callPhone(BuildContext context, String phone) => openExternal(context, Uri(scheme: 'tel', path: phone));

/// WhatsApp chat with [number] (digits, as in [Contacts.whatsapp]); care
/// department by default.
Future<void> openWhatsApp(BuildContext context, {String? text, String number = Contacts.whatsapp}) =>
    openExternal(context, Uri.https('wa.me', '/$number', {'text': ?text}));

/// A Kazakh number as ORDR sends it ("87471111818", "+7 747 …") in
/// international digits ("77471111818"); null when it isn't one.
String? kzPhoneDigits(String? raw) {
  final d = (raw ?? '').replaceAll(RegExp(r'\D'), '');
  if (d.length == 11 && (d.startsWith('8') || d.startsWith('7'))) return '7${d.substring(1)}';
  if (d.length == 10) return '7$d';
  return null;
}

/// 2GIS route to an address in Almaty; falls back to the browser if 2GIS isn't installed.
Future<void> openRoute(BuildContext context, String address) =>
    openExternal(context, Uri.https('2gis.kz', '/almaty/search/${Uri.encodeComponent(address)}'));

/// Whether [uri] is a page of our site (or its subdomain) over https.
bool isSitePage(Uri uri) => uri.scheme == 'https' && (uri.host == 'qulpynai.kz' || uri.host.endsWith('.qulpynai.kz'));

/// Legal documents published on qulpynai.kz, in the app language.
enum LegalDoc {
  offer('offer'),
  personalData('personal-data-consent'),
  marketing('marketing-consent'),
  loyaltyRules('loyalty-rules'),
  all('');

  const LegalDoc(this.slug);

  final String slug;

  /// Kazakh is the site's main language and has no prefix (/kk/… is a 404).
  Uri url(String languageCode) =>
      Uri.https('qulpynai.kz', '${languageCode == 'kk' ? '' : '/ru'}/legal${slug.isEmpty ? '' : '/$slug'}');
}
