import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/app_text.dart';
import '../../core/utils/l10n.dart';
import '../../core/utils/launch.dart';
import '../../core/widgets/buttons.dart';
import '../../core/widgets/visuals.dart';
import '../../data/providers.dart';

/// What the payment page wants to open next.
enum PaymentStep {
  /// Another page of the payment (bank, 3-D Secure): stays in the WebView.
  navigate,

  /// A link only another app can open (Kaspi, bank app, phone, mail).
  external,

  /// The bank sent the customer back to the shop: payment is over.
  finished,
}

/// Decides where [next] goes while paying on the page that started at [start].
///
/// After the card is charged or refused ORDR sends the customer to the
/// app link `<scheme>://order/<id>` (API 9.2), or a site may send them
/// back to qulpynai.kz; either ends the payment. The result itself comes
/// with the order (`paid`), which the orders list checks.
PaymentStep paymentStep(Uri start, Uri next) {
  if (next.host == 'order' || next.path.startsWith('order/')) {
    if (next.scheme != 'https' && next.scheme != 'http') return PaymentStep.finished;
  }
  // about:blank, data: and blob: frames are part of 3-D Secure forms.
  const inPage = {'https', 'http', 'about', 'data', 'blob', 'javascript'};
  if (!inPage.contains(next.scheme)) return PaymentStep.external;
  // The ORDR test stand sends customers back to its demo shop (demo.ordr…).
  bool isShop(Uri u) =>
      u.host == 'qulpynai.kz' || u.host.endsWith('.qulpynai.kz') || (u.host.contains('ordr') && u.host.contains('demo'));
  if (isShop(next) && next.host != start.host) return PaymentStep.finished;
  return PaymentStep.navigate;
}

/// The page an Android `intent://` link falls back to in a browser, if any.
Uri? intentFallback(Uri uri) {
  if (uri.scheme != 'intent') return null;
  final match = RegExp(r'S\.browser_fallback_url=([^;]+)').firstMatch(uri.toString());
  return match == null ? null : Uri.tryParse(Uri.decodeComponent(match.group(1)!));
}

/// Card payment of an ORDR order inside the app, instead of the browser.
///
/// Opened over the orders list, so closing it (header, back gesture, or
/// the bank's return to qulpynai.kz) lands there; the list polls the order
/// and shows "paid" once the bank answers.
class CardPaymentScreen extends ConsumerStatefulWidget {
  const CardPaymentScreen({required this.url, this.orderNumber, super.key});

  final Uri url;
  final int? orderNumber;

  @override
  ConsumerState<CardPaymentScreen> createState() => _CardPaymentScreenState();
}

class _CardPaymentScreenState extends ConsumerState<CardPaymentScreen> {
  late final WebViewController _controller;
  var _progress = 0;
  var _failed = false;
  var _closed = false;

  /// Site of the page on screen, shown under the title like a browser does.
  String? _host;

  @override
  void initState() {
    super.initState();
    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(Colors.white)
      ..setNavigationDelegate(
        NavigationDelegate(
          onProgress: (p) {
            if (mounted) setState(() => _progress = p);
          },
          onPageStarted: (url) {
            if (mounted) {
              setState(() {
                _failed = false;
                _host = Uri.tryParse(url)?.host;
              });
            }
          },
          onWebResourceError: (e) {
            if ((e.isForMainFrame ?? true) && mounted) setState(() => _failed = true);
          },
          onNavigationRequest: _onNavigation,
        ),
      );
    unawaited(_controller.loadRequest(widget.url));
  }

  NavigationDecision _onNavigation(NavigationRequest request) {
    final uri = Uri.tryParse(request.url);
    if (uri == null) return NavigationDecision.prevent;
    switch (paymentStep(widget.url, uri)) {
      case PaymentStep.navigate:
        return NavigationDecision.navigate;
      case PaymentStep.finished:
        _close();
        return NavigationDecision.prevent;
      case PaymentStep.external:
        final fallback = intentFallback(uri);
        if (fallback != null) {
          // Android: the app named by the intent may be missing; try it,
          // and keep the web fallback in the WebView.
          unawaited(_controller.loadRequest(fallback));
        } else if (request.isMainFrame) {
          unawaited(openExternal(context, uri));
        }
        return NavigationDecision.prevent;
    }
  }

  void _close() {
    if (_closed || !mounted) return;
    _closed = true;
    ref.read(ordersFastPollProvider.notifier).start();
    final router = GoRouter.of(context);
    if (router.canPop()) {
      router.pop();
    } else {
      router.go('/profile/orders');
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final lang = Localizations.localeOf(context).languageCode;
    final number = widget.orderNumber;
    return Scaffold(
      backgroundColor: Colors.white,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            ScreenHeader(
              title: l10n.payment,
              subtitle: [
                if (number != null) lang == 'kk' ? 'Тапсырыс №$number' : 'Заказ №$number',
                if (_host != null && _host!.isNotEmpty) _host!,
              ].join(' · '),
              showBack: false,
              actions: [
                Tooltip(
                  message: l10n.close,
                  child: Material(
                    color: AppColors.white,
                    shape: const CircleBorder(),
                    child: InkWell(
                      customBorder: const CircleBorder(),
                      onTap: _close,
                      child: const SizedBox.square(
                        dimension: 44,
                        child: Icon(Icons.close_rounded, size: 22, color: AppColors.ink),
                      ),
                    ),
                  ),
                ),
              ],
            ),
            if (_progress < 100 && !_failed)
              LinearProgressIndicator(
                value: _progress == 0 ? null : _progress / 100,
                minHeight: 2,
                color: AppColors.primary,
                backgroundColor: AppColors.primarySoft,
              ),
            Expanded(
              child: _failed
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          spacing: 16,
                          children: [
                            Text(l10n.loadError, style: AppText.ui(16), textAlign: TextAlign.center),
                            PillButton(label: l10n.retry, onPressed: () => _controller.reload()),
                            TextButton(onPressed: () => openExternal(context, widget.url), child: Text(l10n.openInBrowser)),
                          ],
                        ),
                      ),
                    )
                  : WebViewWidget(controller: _controller),
            ),
          ],
        ),
      ),
    );
  }
}
