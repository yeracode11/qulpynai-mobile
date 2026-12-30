import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:screen_brightness/screen_brightness.dart';

/// Holds the screen at full brightness while [child] is shown, so a till
/// scanner reads the code on it, then gives the customer's own brightness
/// back. The plugin also gives it back while the app is in the background.
class MaxBrightness extends StatefulWidget {
  const MaxBrightness({super.key, required this.child});

  final Widget child;

  @override
  State<MaxBrightness> createState() => _MaxBrightnessState();
}

class _MaxBrightnessState extends State<MaxBrightness> {
  @override
  void initState() {
    super.initState();
    _quietly(() => ScreenBrightness.instance.setApplicationScreenBrightness(1)).ignore();
  }

  @override
  void dispose() {
    _quietly(ScreenBrightness.instance.resetApplicationScreenBrightness).ignore();
    super.dispose();
  }

  /// The code still scans at the usual brightness, so a phone that refuses
  /// the change shows no error.
  static Future<void> _quietly(Future<void> Function() change) async {
    try {
      await change();
    } on PlatformException catch (e) {
      debugPrint('Screen brightness: $e');
    } on MissingPluginException catch (e) {
      debugPrint('Screen brightness: $e');
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
