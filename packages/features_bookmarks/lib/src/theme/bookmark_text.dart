import 'package:material_ui/material_ui.dart';

/// Serif family bundled by the app (Newsreader, variable).
const bookmarkSerifFamily = 'Newsreader';

/// Sans family bundled by the app (Roboto Flex, variable).
const bookmarkSansFamily = 'RobotoFlex';

/// A serif style of the design. The fonts are variable, so the weight axis
/// is set explicitly or semi-bold would render as regular.
TextStyle serifStyle(
  double size, {
  double? height,
  FontWeight weight = FontWeight.w400,
  bool italic = false,
  Color? color,
}) => TextStyle(
  fontFamily: bookmarkSerifFamily,
  fontFamilyFallback: const ['serif'],
  fontSize: size,
  height: height == null ? null : height / size,
  fontWeight: weight,
  fontStyle: italic ? FontStyle.italic : FontStyle.normal,
  fontVariations: [FontVariation.weight(weight.value.toDouble())],
  letterSpacing: 0,
  color: color,
);

/// A sans style of the design (see [serifStyle]).
TextStyle sansStyle(
  double size, {
  double? height,
  FontWeight weight = FontWeight.w400,
  Color? color,
}) => TextStyle(
  fontFamily: bookmarkSansFamily,
  fontFamilyFallback: const ['sans-serif'],
  fontSize: size,
  height: height == null ? null : height / size,
  fontWeight: weight,
  fontVariations: [FontVariation.weight(weight.value.toDouble())],
  color: color,
);
