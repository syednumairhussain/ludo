import 'package:flutter/material.dart';

import '../core/theme.dart';

/// Deterministic initials avatar. No image uploads are required to play.
class InitialsAvatar extends StatelessWidget {
  const InitialsAvatar({
    super.key,
    required this.name,
    this.size = 40,
    this.seed = 0,
    this.isBot = false,
  });

  final String name;
  final double size;
  final int seed;
  final bool isBot;

  String get _initials {
    final parts = name.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
    if (parts.isEmpty) return '?';
    if (parts.length == 1) return parts.first.substring(0, 1).toUpperCase();
    return (parts.first.substring(0, 1) + parts.last.substring(0, 1)).toUpperCase();
  }

  @override
  Widget build(BuildContext context) {
    final color = isBot ? AppColors.slate : AppColors.seat(seed);
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(size * 0.24),
      ),
      child: isBot
          ? Icon(Icons.smart_toy_outlined, size: size * 0.55, color: Colors.white)
          : Text(
              _initials,
              style: TextStyle(
                color: Colors.white,
                fontSize: size * 0.38,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.4,
              ),
            ),
    );
  }
}
