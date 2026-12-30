import 'package:caney/shell.dart';
import 'package:material_ui/material_ui.dart';

Future<T?> formDialog<T>(
  BuildContext context, {
  required WidgetBuilder builder,
  bool Function(ShellDismissal)? dismissible,
}) async {
  final reach = ShellReach.of(context);
  final turns = steeringTurns(context);
  Future<Object?>? removed;
  final answer = await showShellDialog<T>(
    context,
    selectableText: false,
    dismissible: dismissible,
    builder: (context) {
      removed ??= ModalRoute.of(context)?.completed;
      final body = Builder(builder: builder);
      if (ShellReach.of(context) == reach && steeringTurns(context) == turns) {
        return body;
      }
      return ShellReachScope(
        reach: reach.copyWith(
          steering: turns ? Steering.automatic : reach.steering,
        ),
        child: body,
      );
    },
  );
  // A caller may dispose its form as soon as the dialog returns.
  await removed;
  return answer;
}
