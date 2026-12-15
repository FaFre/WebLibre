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
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// A snackbar is drawn behind a modal bottom sheet, which hides it on a
/// phone. `SheetSnackBarHost` shows it in front, for the sheets whose content
/// it wraps: those `showAppBottomSheet` shows, and the routes built by hand.
void main() {
  final files = {
    for (final file in Directory('lib').listSync(recursive: true))
      if (file is File &&
          file.path.endsWith('.dart') &&
          !file.path.endsWith('.g.dart'))
        file.path: [
          for (final line in file.readAsLinesSync())
            if (!line.trimLeft().startsWith('//')) line,
        ].join('\n'),
  };

  test('sheets are shown by showAppBottomSheet, not by Material', () {
    final call = RegExp(r'\bshowModalBottomSheet\s*[<(]');
    expect(
      [
        for (final MapEntry(:key, :value) in files.entries)
          if (call.hasMatch(value)) key,
      ],
      ['lib/presentation/widgets/sheet_snack_bar_host.dart'],
    );
  });

  test('a file that builds a sheet route wraps its content', () {
    final route = RegExp(
      r'extends ModalBottomSheetRoute\b|\bModalBottomSheetRoute(<\w+>)?\(',
    );
    final builders = [
      for (final MapEntry(:key, :value) in files.entries)
        if (route.hasMatch(value)) key,
    ];

    expect(builders, isNotEmpty);
    expect([
      for (final path in builders)
        if (!files[path]!.contains('SheetSnackBarHost(')) path,
    ], isEmpty);
  });
}
