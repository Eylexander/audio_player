import 'package:flutter/material.dart';

import '../native_bridge.dart';
import 'player_controller.dart';

/// "24 min", or "End of song". Null when the timer is off.
String? sleepTimerLabel(PlayerState s) {
  if (s.sleepAtTrackEnd) return 'End of song';
  final at = s.sleepAt;
  if (at == null) return null;
  final seconds = at.difference(DateTime.now()).inSeconds;
  return seconds < 60 ? '< 1 min' : '${(seconds / 60).ceil()} min';
}

/// Bottom sheet to stop the music later. It fades out, in the background too.
Future<void> showSleepTimerSheet(BuildContext context) => showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (sheet) {
        final theme = Theme.of(sheet);
        final colors = theme.colorScheme;
        final s = PlayerController.instance.state;
        final label = sleepTimerLabel(s);

        Widget choice(String text, {int? minutes, bool trackEnd = false}) => FilledButton.tonal(
              onPressed: () {
                NativeBridge.setSleepTimer(minutes: minutes, trackEnd: trackEnd);
                Navigator.pop(sheet);
              },
              child: Text(text),
            );

        return SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                const SizedBox(width: double.infinity), // As wide as the other sheets.
                Text('Sleep timer', style: theme.textTheme.headlineSmall),
                const SizedBox(height: 4),
                Text(
                  switch (label) {
                    null => 'Fade the music out and stop it after:',
                    _ when s.sleepAtTrackEnd => 'The music stops at the end of this song.',
                    _ => 'The music stops in $label.',
                  },
                  style: theme.textTheme.bodyMedium?.copyWith(color: colors.onSurfaceVariant),
                ),
                const SizedBox(height: 16),
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    for (final minutes in const [10, 20, 30, 45, 60, 90]) choice('$minutes min', minutes: minutes),
                    choice('End of song', trackEnd: true),
                  ],
                ),
                if (s.sleepTimerOn) ...[
                  const SizedBox(height: 12),
                  TextButton.icon(
                    onPressed: () {
                      NativeBridge.setSleepTimer();
                      Navigator.pop(sheet);
                    },
                    icon: const Icon(Icons.timer_off_outlined),
                    label: const Text('Turn off'),
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
