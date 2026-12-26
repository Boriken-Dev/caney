// The shell's tests in a browser: `flutter test --platform chrome test/shell_web_test.dart`. They are gathered here because on Windows
// `flutter test --platform chrome` never starts a test file in a folder under `test/`: its page asks for the file by a path with
// a backslash that the compiled tests do not have. The golden scenes are left out: their pictures are `flutter test`'s.
@TestOn('browser')
library;

import 'package:flutter_test/flutter_test.dart';

import 'shell/app_edges_test.dart' as app_edges;
import 'shell/app_panels_test.dart' as app_panels;
import 'shell/app_wishes_test.dart' as app_wishes;
import 'shell/breakpoints_test.dart' as breakpoints;
import 'shell/carried_test.dart' as carried;
import 'shell/command_palette_test.dart' as command_palette;
import 'shell/dialog_test.dart' as dialog;
import 'shell/edge_bar_test.dart' as edge_bar;
import 'shell/fields_by_arrows_test.dart' as fields_by_arrows;
import 'shell/focus_semantics_test.dart' as focus_semantics;
import 'shell/frame_builds_test.dart' as frame_builds;
import 'shell/frame_leaves_test.dart' as frame_leaves;
import 'shell/frame_test.dart' as frame;
import 'shell/frame_turned_test.dart' as frame_turned;
import 'shell/item_table_far_test.dart' as item_table_far;
import 'shell/item_table_test.dart' as item_table;
import 'shell/item_tree_test.dart' as item_tree;
import 'shell/kept_alive_test.dart' as kept_alive;
import 'shell/layout_test.dart' as layout;
import 'shell/line_end_test.dart' as line_end;
import 'shell/list_detail_test.dart' as list_detail;
import 'shell/menu_area_test.dart' as menu_area;
import 'shell/menu_away_test.dart' as menu_away;
import 'shell/narrow_rail_test.dart' as narrow_rail;
import 'shell/notices_test.dart' as notices;
import 'shell/panel_held_test.dart' as panel_held;
import 'shell/panels_test.dart' as panels;
import 'shell/pointer_density_test.dart' as pointer_density;
import 'shell/reach_test.dart' as reach;
import 'shell/reserved_shortcuts_test.dart' as reserved_shortcuts;
import 'shell/routes_test.dart' as routes;
import 'shell/rows_by_arrows_test.dart' as rows_by_arrows;
import 'shell/secret_text_test.dart' as secret_text;
import 'shell/section_rail_test.dart' as section_rail;
import 'shell/segmented_choice_test.dart' as segmented_choice;
import 'shell/semantics_test.dart' as semantics;
import 'shell/settings_rows_test.dart' as settings_rows;
import 'shell/shell_look_test.dart' as shell_look;
import 'shell/shortcut_settings_test.dart' as shortcut_settings;
import 'shell/shortcuts_test.dart' as shortcuts;
import 'shell/split_test.dart' as split;
import 'shell/tab_strip_test.dart' as tab_strip;
import 'shell/tool_menu_test.dart' as tool_menu;
import 'shell/two_views_test.dart' as two_views;

void main() {
  group('app_edges', app_edges.main);
  group('app_panels', app_panels.main);
  group('app_wishes', app_wishes.main);
  group('breakpoints', breakpoints.main);
  group('carried', carried.main);
  group('command_palette', command_palette.main);
  group('dialog', dialog.main);
  group('edge_bar', edge_bar.main);
  group('fields_by_arrows', fields_by_arrows.main);
  group('focus_semantics', focus_semantics.main);
  group('frame_leaves', frame_leaves.main);
  group('frame', frame.main);
  group('frame_builds', frame_builds.main);
  group('frame_turned', frame_turned.main);
  group('item_table', item_table.main);
  group('item_table_far', item_table_far.main);
  group('item_tree', item_tree.main);
  group('kept_alive', kept_alive.main);
  group('layout', layout.main);
  group('line_end', line_end.main);
  group('list_detail', list_detail.main);
  group('menu_area', menu_area.main);
  group('menu_away', menu_away.main);
  group('narrow_rail', narrow_rail.main);
  group('notices', notices.main);
  group('panel_held', panel_held.main);
  group('panels', panels.main);
  group('pointer_density', pointer_density.main);
  group('reach', reach.main);
  group('reserved_shortcuts', reserved_shortcuts.main);
  group('routes', routes.main);
  group('rows_by_arrows', rows_by_arrows.main);
  group('secret_text', secret_text.main);
  group('section_rail', section_rail.main);
  group('segmented_choice', segmented_choice.main);
  group('semantics', semantics.main);
  group('settings_rows', settings_rows.main);
  group('shell_look', shell_look.main);
  group('shortcut_settings', shortcut_settings.main);
  group('shortcuts', shortcuts.main);
  group('split', split.main);
  group('tab_strip', tab_strip.main);
  group('tool_menu', tool_menu.main);
  group('two_views', two_views.main);
}
