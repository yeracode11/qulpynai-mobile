import 'package:flutter_svg/flutter_svg.dart';
import 'package:material_ui/material_ui.dart';

/// Glyphs drawn to match the Figma 1.0 tab bar, where the Material icons
/// differ: a rounded house with an arched door and a basket with two
/// handles and three slots.
abstract final class QIcons {
  /// Rounded house with an arched door cut out of the bottom edge.
  static const home = '''
<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 62 62">
<path fill="#000" d="M21.2 3.6A15 15 0 0 1 40.8 3.6L57 17.7Q62 22 62 27V48A14 14 0 0 1 48 62H37V45A6 6 0 0 0 25 45V62H14A14 14 0 0 1 0 48V27Q0 22 5 17.7Z"/>
</svg>''';

  /// Basket: two handles, a rounded rim and a tapered body with three slots.
  static const basket = '''
<svg xmlns="http://www.w3.org/2000/svg" viewBox="48 58 112 100">
<path d="M89 70.5L74 85.5M118 70.5L133 85.5" stroke="#000" stroke-width="8.5" stroke-linecap="round" fill="none"/>
<rect x="50" y="86" width="108" height="20" rx="10" fill="#000"/>
<path fill="#000" fill-rule="evenodd" d="M59 104H149L136.5 146Q134 154 126 154H82Q74 154 71.5 146Z
M80.5 119A3.5 3.5 0 0 1 87.5 119V133A3.5 3.5 0 0 1 80.5 133Z
M100.5 119A3.5 3.5 0 0 1 107.5 119V133A3.5 3.5 0 0 1 100.5 133Z
M120.5 119A3.5 3.5 0 0 1 127.5 119V133A3.5 3.5 0 0 1 120.5 133Z"/>
</svg>''';
}

/// One of [QIcons] tinted with [color] and laid out in a [width] x [height] box.
class QIcon extends StatelessWidget {
  const QIcon(this.svg, {super.key, required this.width, required this.height, required this.color});

  final String svg;
  final double width;
  final double height;
  final Color color;

  @override
  Widget build(BuildContext context) => SvgPicture.string(svg, width: width, height: height, colorFilter: ColorFilter.mode(color, BlendMode.srcIn));
}
