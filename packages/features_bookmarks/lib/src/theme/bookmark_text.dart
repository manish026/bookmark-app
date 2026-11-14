import 'package:material_ui/material_ui.dart';

/// UI family bundled by the app (Inter, variable).
const bookmarkSansFamily = 'Inter';

/// Brand and headline family bundled by the app (Roboto Flex, variable).
const bookmarkHeadlineFamily = 'RobotoFlex';

TextStyle _style(
  String family,
  double size, {
  required FontWeight weight,
  double? height,
  Color? color,
}) => TextStyle(
  fontFamily: family,
  fontFamilyFallback: const ['sans-serif'],
  fontSize: size,
  height: height == null ? null : height / size,
  fontWeight: weight,
  fontStyle: FontStyle.normal,
  fontVariations: [FontVariation.weight(weight.value.toDouble())],
  color: color,
);

/// A headline style of the design (brand, section titles, card titles,
/// sheet and empty-state headings). The fonts are variable, so the weight
/// axis is set explicitly or semi-bold would render as regular.
TextStyle headlineStyle(
  double size, {
  double? height,
  FontWeight weight = FontWeight.w600,
  Color? color,
}) => _style(
  bookmarkHeadlineFamily,
  size,
  height: height,
  weight: weight,
  color: color,
);

/// A UI text style of the design (see [headlineStyle]).
TextStyle sansStyle(
  double size, {
  double? height,
  FontWeight weight = FontWeight.w400,
  Color? color,
}) => _style(
  bookmarkSansFamily,
  size,
  height: height,
  weight: weight,
  color: color,
);
