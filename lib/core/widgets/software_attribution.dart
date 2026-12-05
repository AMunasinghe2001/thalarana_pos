import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

const softwareProviderName = 'A Line & Logic';
const softwareProviderPhone = '0702175454';
const softwareAttributionText =
    'Software by $softwareProviderName - $softwareProviderPhone';

/// A compact, consistent software credit for workspace chrome and previews.
class SoftwareAttribution extends StatelessWidget {
  const SoftwareAttribution({
    super.key,
    this.centered = false,
    this.fontSize = 10,
    this.maxLines = 1,
  });

  final bool centered;
  final double fontSize;
  final int maxLines;

  @override
  Widget build(BuildContext context) => Text(
    softwareAttributionText,
    textAlign: centered ? TextAlign.center : TextAlign.start,
    maxLines: maxLines,
    overflow: TextOverflow.ellipsis,
    style: TextStyle(
      fontSize: fontSize,
      color: PosPalette.of(context).muted,
      fontWeight: FontWeight.w500,
      height: 1.25,
    ),
  );
}
