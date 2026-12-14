import 'package:flutter/material.dart';

import '../core/theme.dart';
import 'avatar.dart';

/// Compact player row used in the match header and room lobby.
class PlayerBadge extends StatelessWidget {
  const PlayerBadge({
    super.key,
    required this.name,
    required this.seat,
    this.isAI = false,
    this.connected = true,
    this.finished = 0,
    this.active = false,
    this.isYou = false,
    this.color,
    this.compact = false,
    this.trailing,
    this.subtitle,
  });

  final String name;
  final int seat;
  final bool isAI;
  final bool connected;
  final int finished;
  final bool active;
  final bool isYou;
  final String? color;
  final bool compact;
  final Widget? trailing;
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final seatColor = color == null ? AppColors.seat(seat) : AppColors.parseHex(color!);
    return Container(
      padding: EdgeInsets.symmetric(horizontal: compact ? 8 : 10, vertical: compact ? 6 : 8),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: active ? seatColor : theme.dividerColor,
          width: active ? 1.8 : 1,
        ),
      ),
      child: Row(
        children: [
          InitialsAvatar(name: name, size: compact ? 26 : 32, seed: seat, isBot: isAI),
          const SizedBox(width: 9),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        isYou ? '$name (you)' : name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          fontWeight: active ? FontWeight.w700 : FontWeight.w600,
                        ),
                      ),
                    ),
                    if (!connected) ...[
                      const SizedBox(width: 4),
                      Icon(Icons.wifi_off_outlined, size: 13, color: theme.colorScheme.error),
                    ],
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle ??
                      (finished >= 4
                          ? (isAI ? 'AI · finished' : 'Finished')
                          : (isAI ? 'AI · $finished/4 home' : '$finished/4 home')),
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: theme.colorScheme.onSurface.withOpacity(0.55),
                  ),
                ),
              ],
            ),
          ),
          if (trailing != null) ...[
            const SizedBox(width: 8),
            trailing!,
          ] else if (active)
            Icon(Icons.play_arrow_rounded, size: 18, color: seatColor),
        ],
      ),
    );
  }
}
