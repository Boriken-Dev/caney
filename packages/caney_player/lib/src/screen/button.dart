import 'dart:async';

import 'package:caney/appearance.dart';
import 'package:caney/shell.dart';
import 'package:material_ui/material_ui.dart';

import 'device_list.dart';
import 'play_elsewhere.dart';
import 'said.dart';

/// The button among a player's others that opens the devices [item] can play on. It is marked while something
/// plays elsewhere; while a move is under way it shows that and says where to, and the list offers to cancel.
///
/// It is there unless no device can be found at all ([DeviceSearch.cannot]) and none is used: devices that come and
/// go do not move it.
class ElsewhereButton<T extends Object> extends StatelessWidget {
  const ElsewhereButton({
    super.key,
    required this.elsewhere,
    required this.item,
    this.title,
  });

  final PlayElsewhere<T> elsewhere;

  /// What the player here has: a press on a device takes it there.
  final T item;

  /// The item's name, for the bar.
  final String? title;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: elsewhere,
    builder: (context, _) {
      final words = AppWords.of(context);
      final on = elsewhere.current;
      final moving = elsewhere.moving;
      if (on == null && !moving && elsewhere.search.value.why != null) {
        return const SizedBox.shrink();
      }
      return Stack(
        children: [
          ToolButton(
            icon: on == null || elsewhere.movingTo != null
                ? Icons.connected_tv_outlined
                : Icons.connected_tv,
            tooltip: moving
                ? movingSays(words, elsewhere)
                : on == null
                ? words('elsewhere.button')
                : deviceSays(words, on),
            // Marked once it has moved, not while it is on its way.
            selected: on == null || elsewhere.movingTo != null ? null : true,
            onPressed: () => unawaited(
              showPlayDevices(context, elsewhere, item: item, title: title),
            ),
          ),
          // Over the button, which keeps its place in the tree and so its focus.
          if (moving)
            Positioned.fill(
              child: IgnorePointer(
                child: ExcludeSemantics(
                  child: Padding(
                    padding: const EdgeInsets.all(2),
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      value: MediaQuery.disableAnimationsOf(context)
                          ? .75
                          : null,
                    ),
                  ),
                ),
              ),
            ),
        ],
      );
    },
  );
}
