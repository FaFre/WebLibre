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
import 'dart:async';

import 'package:file_picker/file_picker.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:weblibre/features/geckoview/features/bookmarks/domain/entities/import_bookmark_node.dart';
import 'package:weblibre/features/geckoview/features/bookmarks/domain/repositories/bookmarks.dart';
import 'package:weblibre/features/geckoview/features/bookmarks/presentation/utils/bookmark_list_actions.dart';
import 'package:weblibre/features/geckoview/features/bookmarks/utils/bookmark_import_isolate.dart';
import 'package:weblibre/l10n/generated/app_localizations.dart';

import '../../../../../../presentation/widgets/app_messenger_builder.dart';

base class _File extends PlatformFile {
  @override
  String get name => 'bookmarks.html';

  @override
  String? get path => '/bookmarks.html';

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Picks [_File].
class _Picker extends FilePickerPlatform {
  @override
  Future<List<PlatformFile>> pickFiles({
    String? dialogTitle,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Function(FilePickerStatus)? onFileLoading,
    int compressionQuality = 0,
    AndroidOptions androidOptions = const AndroidOptions(),
    DarwinOptions darwinOptions = const DarwinOptions(),
    WindowsOptions windowsOptions = const WindowsOptions(),
    LinuxOptions linuxOptions = const LinuxOptions(),
    WebOptions webOptions = const WebOptions(),
  }) async => [_File()];
}

/// Imports when [_import] completes.
class _Bookmarks extends BookmarksRepository {
  final Completer<int> _import;

  _Bookmarks(this._import);

  @override
  int build() => 0;

  @override
  Future<int> importFromFile({
    required String path,
    required BookmarkImportFormat format,
    bool replace = false,
    void Function(BookmarkImportProgress)? onProgress,
  }) => _import.future;
}

void main() {
  late Completer<int> import;

  /// Starts an import, up to its progress dialog.
  Future<void> startImport(WidgetTester tester) async {
    final picker = FilePickerPlatform.instance;
    FilePickerPlatform.instance = _Picker();
    addTearDown(() => FilePickerPlatform.instance = picker);

    import = Completer();
    final container = ProviderContainer(
      overrides: [
        bookmarksRepositoryProvider.overrideWith(() => _Bookmarks(import)),
      ],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(
      const MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        builder: appMessengerBuilder,
        home: Scaffold(body: Text('bookmarks')),
      ),
    );
    unawaited(
      importBookmarks(
        tester.element(find.text('bookmarks')),
        container.read,
        BookmarkImportFormat.html,
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Merge'));
    // The progress bar never settles.
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Importing bookmarks'), findsOneWidget);
  }

  /// The "Open link" sheet of a link another app sent meanwhile.
  Future<void> openSheet(WidgetTester tester) async {
    showModalBottomSheet<void>(
      context: tester.element(find.text('bookmarks')),
      builder: (_) => const Text('open link'),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('open link'), findsOneWidget);
  }

  Future<void> settle(WidgetTester tester) async {
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
  }

  testWidgets('the progress dialog closes once the import is done', (
    tester,
  ) async {
    await startImport(tester);
    import.complete(3);
    await settle(tester);

    expect(find.text('Importing bookmarks'), findsNothing);
    expect(find.text('Imported 3 bookmarks successfully'), findsOneWidget);
    expect(find.text('bookmarks'), findsOneWidget);
  });

  testWidgets('a sheet opened over the progress dialog stays, and the dialog '
      'goes', (tester) async {
    await startImport(tester);
    await openSheet(tester);
    import.complete(3);
    await settle(tester);

    expect(find.text('open link'), findsOneWidget);
    expect(find.text('Importing bookmarks'), findsNothing);
  });

  testWidgets('also when the import fails', (tester) async {
    await startImport(tester);
    await openSheet(tester);
    import.completeError(const FormatException('broken'));
    await settle(tester);

    expect(find.text('open link'), findsOneWidget);
    expect(find.text('Importing bookmarks'), findsNothing);
  });
}
