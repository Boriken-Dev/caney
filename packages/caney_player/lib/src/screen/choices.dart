import 'dart:async';

import 'package:caney/appearance.dart';
import 'package:material_ui/material_ui.dart';

import '../elsewhere_state.dart';
import 'devices.dart';
import 'play_elsewhere.dart';

IconData shapeIcon(PlayDeviceShape shape) => switch (shape) {
  PlayDeviceShape.television => Icons.tv,
  PlayDeviceShape.speaker => Icons.speaker,
  PlayDeviceShape.screen => Icons.monitor,
  PlayDeviceShape.group => Icons.speaker_group_outlined,
  PlayDeviceShape.other => Icons.devices_other,
};

/// Whether there is something of ours on the device that a stop would end.
bool stoppable(PlayingOn<Object?> on) =>
    !on.inOtherHands &&
    on.player.reported.value.presence != ElsewherePresence.gone;

/// "Play here" and "Stop there" for what is on a device, or "Close" where there is nothing of ours to stop.
class HereOrThere<T extends Object> extends StatelessWidget {
  const HereOrThere({
    super.key,
    required this.elsewhere,
    this.before,
    this.more = const [],
    this.alignment = MainAxisAlignment.start,
  });

  final PlayElsewhere<T> elsewhere;

  /// Runs in the press, ahead of what the button does.
  final VoidCallback? before;
  final List<Widget> more;
  final MainAxisAlignment alignment;

  @override
  Widget build(BuildContext context) {
    final on = elsewhere.current;
    if (on == null) return const SizedBox.shrink();
    final words = AppWords.of(context);
    void press(Future<void> Function() what) {
      before?.call();
      unawaited(what());
    }

    return OverflowBar(
      alignment: alignment,
      overflowAlignment: OverflowBarAlignment.center,
      spacing: 8,
      overflowSpacing: 4,
      children: [
        ...more,
        FilledButton(
          onPressed: elsewhere.moving ? null : () => press(elsewhere.playHere),
          child: Text(words('elsewhere.playHere')),
        ),
        TextButton(
          onPressed: elsewhere.moving ? null : () => press(elsewhere.stopThere),
          child: Text(
            words(stoppable(on) ? 'elsewhere.stopThere' : 'elsewhere.close'),
          ),
        ),
      ],
    );
  }
}
