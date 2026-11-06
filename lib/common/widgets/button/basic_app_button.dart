import 'package:babli_fashion/core/configs/theme/theme_extensions.dart';
import 'package:flutter/material.dart';

class BasicAppButton extends StatelessWidget {
  final VoidCallback onPressed;
  final String title;
  final Widget ? content;
  final double ? height;
  final double ? width;
  const BasicAppButton({
    required this.onPressed,
    this.title = '',
    this.height,
    this.width,
    this.content,
    super.key
  });

  @override
  Widget build(BuildContext context) {
    return ElevatedButton(
      onPressed: onPressed,
      style: ElevatedButton.styleFrom(
        minimumSize: Size(
          width ?? MediaQuery.of(context).size.width,
          height ?? 52
        ),
        padding: const EdgeInsets.symmetric(horizontal: 20),
      ),
      child: content ?? Text(
        title,
        style: TextStyle(
          color: context.palette.onPrimary,
          fontWeight: FontWeight.w500,
          fontSize: 16
        ),
      )
    );
  }
}
