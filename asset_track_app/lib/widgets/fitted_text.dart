import 'package:flutter/material.dart';

/// A wrapper widget around [Text] that uses [FittedBox] with [BoxFit.scaleDown]
/// to automatically decrease text size if it does not fit inside its parent widget.
class FittedText extends StatelessWidget {
  final String data;
  final TextStyle? style;
  final TextAlign? textAlign;
  final AlignmentGeometry alignment;
  final int? maxLines;
  final TextOverflow? overflow;
  final TextDirection? textDirection;
  final bool? softWrap;

  const FittedText(
    this.data, {
    super.key,
    this.style,
    this.textAlign,
    this.alignment = Alignment.centerLeft,
    this.maxLines,
    this.overflow,
    this.textDirection,
    this.softWrap,
  });

  @override
  Widget build(BuildContext context) {
    return FittedBox(
      fit: BoxFit.scaleDown,
      alignment: alignment,
      child: Text(
        data,
        style: style,
        textAlign: textAlign,
        maxLines: maxLines,
        overflow: overflow,
        textDirection: textDirection,
        softWrap: softWrap,
      ),
    );
  }
}
