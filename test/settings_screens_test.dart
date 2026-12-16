import 'package:flutter/material.dart';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:ccxgui/bloc/settings_bloc/settings_bloc.dart';
import 'package:ccxgui/models/settings_model.dart';
import 'package:ccxgui/repositories/settings_repository.dart';
import 'package:ccxgui/screens/settings/input_settings.dart';

/// Keeps settings in memory: widget tests have no path_provider plugin.
class _MemoryRepository extends SettingsRepository {
  SettingsModel saved = SettingsModel();

  @override
  Future<bool> checkValidJSON() async => true;

  @override
  Future saveSettings(SettingsModel settingsModel) async =>
      saved = settingsModel;

  @override
  Future<SettingsModel> getSettings() async => saved;
}

Future<SettingsBloc> pumpScreen(WidgetTester tester, Widget screen) async {
  tester.view
    ..physicalSize = const Size(1600, 1200)
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  // The test font draws every glyph as a full square, so the command header
  // overflows its fixed-height app bar; only that layout warning is ignored.
  final onError = FlutterError.onError;
  FlutterError.onError = (details) {
    if (!details.toString().contains('A RenderFlex overflowed')) {
      onError?.call(details);
    }
  };
  addTearDown(() => FlutterError.onError = onError);
  final bloc = SettingsBloc(_MemoryRepository())
    ..add(SettingsUpdatedEvent(SettingsModel()));
  await tester.pumpWidget(
    MaterialApp(home: BlocProvider.value(value: bloc, child: screen)),
  );
  await tester.pumpAndSettle();
  return bloc;
}

/// Scrolls the settings list to the tile titled [title].
Future<Finder> showTile(WidgetTester tester, String title) async {
  final tile = find.widgetWithText(ListTile, title);
  await tester.scrollUntilVisible(
    tile,
    200,
    scrollable: find
        .descendant(
            of: find.byType(ListView), matching: find.byType(Scrollable))
        .first,
  );
  return tile;
}

Future<void> toggle(WidgetTester tester, String title) async {
  final tile = await showTile(tester, title);
  await tester.tap(find.descendant(of: tile, matching: find.byType(Switch)));
  await tester.pumpAndSettle();
}

List<String> params(SettingsBloc bloc) => SettingsRepository()
    .getParamsList((bloc.state as CurrentSettingsState).settingsModel);

void main() {
  testWidgets('analyze video and WebVTT timestamp map switches emit flags',
      (tester) async {
    final bloc = await pumpScreen(tester, InputSettingsScreen());
    expect(params(bloc), isNot(contains('--analyzevideo')));
    expect(params(bloc), isNot(contains('--timestamp-map')));

    await toggle(tester, 'Analyze video');
    await toggle(tester, 'WebVTT timestamp map');

    expect(params(bloc), containsAll(['--analyzevideo', '--timestamp-map']));
  });
}
