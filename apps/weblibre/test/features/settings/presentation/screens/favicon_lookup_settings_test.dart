/*
 * Copyright (c) 2024-2026 Fabian Freund.
 *
 * This file is part of WebLibre
 * (see https://weblibre.eu).
 *
 * This program is free software: you can redistribute it and/or modify
 * it under the terms of the GNU Affero General Public License as
 * published by the Free Software Foundation, either version 3 of the
 * License, or (at your option) any later version.
 *
 * This program is distributed in the hope that it will be useful,
 * but WITHOUT ANY WARRANTY; without even the implied warranty of
 * MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 * GNU Affero General Public License for more details.
 *
 * You should have received a copy of the GNU Affero General Public License
 * along with this program. If not, see <http://www.gnu.org/licenses/>.
 */
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:weblibre/domain/services/generic_website.dart';
import 'package:weblibre/features/settings/presentation/controllers/save_settings.dart';
import 'package:weblibre/features/settings/presentation/screens/favicon_lookup_settings.dart';
import 'package:weblibre/features/user/data/models/general_settings.dart';
import 'package:weblibre/features/user/domain/repositories/general_settings.dart';
import 'package:weblibre/l10n/generated/app_localizations.dart';

/// #739: choosing another source saves it and forgets the old source's "no
/// icon" answers; choosing the same one again does neither.
void main() {
  late List<FaviconLookup> saved;
  late int forgotten;

  Future<void> pump(WidgetTester tester) async {
    saved = [];
    forgotten = 0;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          _settings.overrideWith(_Settings.new),
          storedGeneralSettingsProvider.overrideWith(
            (ref) => ref.watch(_settings),
          ),
          saveGeneralSettingsControllerProvider.overrideWith(
            () => _Save((value) => saved.add(value)),
          ),
          genericWebsiteServiceProvider.overrideWith(
            () => _Service(() => forgotten++),
          ),
        ],
        child: const MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Material(child: FaviconLookupSettingsContent()),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('another source is saved and the old answers forgotten', (
    tester,
  ) async {
    await pump(tester);

    await tester.tap(find.text('DuckDuckGo'));
    await tester.pumpAndSettle();

    expect(saved, [FaviconLookup.duckDuckGo]);
    expect(forgotten, 1);
  });

  testWidgets('the same source again changes nothing', (tester) async {
    await pump(tester);

    await tester.tap(find.text('Off'));
    await tester.pumpAndSettle();

    expect(saved, isEmpty);
    expect(forgotten, 0);
  });

  testWidgets('every source is offered, Off first', (tester) async {
    await pump(tester);

    final titles = tester
        .widgetList<RadioListTile<FaviconLookup>>(
          find.byType(RadioListTile<FaviconLookup>),
        )
        .map((tile) => tile.value)
        .toList();
    expect(titles, FaviconLookup.values);
    expect(titles.first, FaviconLookup.off);
  });
}

final _settings = NotifierProvider<_Settings, GeneralSettings>(_Settings.new);

class _Settings extends Notifier<GeneralSettings> {
  @override
  GeneralSettings build() => GeneralSettings.withDefaults();

  void apply(UpdateGeneralSettingsFunc update) => state = update(state);
}

class _Save extends SaveGeneralSettingsController {
  _Save(this._onSaved);

  final void Function(FaviconLookup) _onSaved;

  @override
  Future<bool> save(UpdateGeneralSettingsFunc updateSettings) async {
    ref.read(_settings.notifier).apply(updateSettings);
    _onSaved(ref.read(_settings).faviconLookup);
    return true;
  }
}

class _Service extends GenericWebsiteService {
  _Service(this._onForget);

  final void Function() _onForget;

  @override
  void build() {}

  @override
  Future<void> forgetLookupAnswers() async => _onForget();
}
