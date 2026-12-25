import 'package:material_ui/material_ui.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/app_text.dart';
import '../../core/utils/l10n.dart';
import '../../core/utils/launch.dart';
import '../../core/widgets/buttons.dart';
import '../../core/widgets/visuals.dart';

/// Title of [doc] in the app language.
String legalTitle(BuildContext context, LegalDoc doc) {
  final l10n = context.l10n;
  return switch (doc) {
    LegalDoc.offer => l10n.legalOffer,
    LegalDoc.personalData => l10n.legalPersonalData,
    LegalDoc.marketing => l10n.legalMarketing,
    LegalDoc.all => l10n.legalAll,
    LegalDoc.loyaltyRules => l10n.legalLoyaltyRules,
  };
}

/// Shows a legal page of qulpynai.kz inside the app, under our own header.
/// Links that leave qulpynai.kz (mail, phone, other sites) open outside.
class LegalDocScreen extends StatefulWidget {
  const LegalDocScreen({required this.doc, this.page, super.key});

  final LegalDoc doc;

  /// Exact page to show instead of [doc]'s usual one, e.g. the version of
  /// the bonus rules ORDR links to; only pages of our site are opened.
  final Uri? page;

  @override
  State<LegalDocScreen> createState() => _LegalDocScreenState();
}

class _LegalDocScreenState extends State<LegalDocScreen> {
  WebViewController? _controller;
  var _progress = 0;
  var _failed = false;
  var _canGoBack = false;
  Uri? _url;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_controller != null) return;
    final page = widget.page;
    _url = page != null && isSitePage(page) ? page : widget.doc.url(Localizations.localeOf(context).languageCode);
    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(Colors.white)
      ..setNavigationDelegate(
        NavigationDelegate(
          onProgress: (p) {
            if (mounted) setState(() => _progress = p);
          },
          onPageStarted: (_) {
            if (mounted) setState(() => _failed = false);
          },
          onUrlChange: (_) => _syncHistory(),
          onPageFinished: (_) => _syncHistory(),
          onWebResourceError: (e) {
            if ((e.isForMainFrame ?? true) && mounted) setState(() => _failed = true);
          },
          onNavigationRequest: (request) {
            final uri = Uri.tryParse(request.url);
            if (uri != null && isSitePage(uri)) {
              return NavigationDecision.navigate;
            }
            if (uri != null) openExternal(context, uri);
            return NavigationDecision.prevent;
          },
        ),
      )
      ..loadRequest(_url!);
  }

  /// Keeps [PopScope] in sync with the page history: with nothing to go
  /// back to, the header button and the back gesture close the screen.
  Future<void> _syncHistory() async {
    final canGoBack = await _controller?.canGoBack() ?? false;
    if (mounted && canGoBack != _canGoBack) setState(() => _canGoBack = canGoBack);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return PopScope(
      canPop: !_canGoBack,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        await _controller?.goBack();
        await _syncHistory();
      },
      child: Scaffold(
        backgroundColor: Colors.white,
        body: SafeArea(
          bottom: false,
          child: Column(
            children: [
              ScreenHeader(title: legalTitle(context, widget.doc)),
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
                              PillButton(label: l10n.retry, onPressed: () => _controller?.reload()),
                              TextButton(onPressed: () => openExternal(context, _url!), child: Text(l10n.openInBrowser)),
                            ],
                          ),
                        ),
                      )
                    : WebViewWidget(controller: _controller!),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
