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

/// Profiles hold cookies, history and tabs, so Android may neither back them up
/// nor transfer them to another device. Leaving any of this out allows both,
/// and nothing in the app would look different.
void main() {
  String xml(String path) => File(
    path,
  ).readAsStringSync().replaceAll(RegExp('<!--.*?-->', dotAll: true), '');

  test('the manifest opts out of Android backup', () {
    final application = RegExp(
      r'<application\b[^>]*>',
    ).firstMatch(xml('android/app/src/main/AndroidManifest.xml'))![0]!;

    expect(application, contains('android:allowBackup="false"'));
    expect(application, contains('android:fullBackupContent="false"'));
    expect(
      application,
      contains('android:dataExtractionRules="@xml/data_extraction_rules"'),
    );
  });

  test('cloud backup and device transfer exclude every domain', () {
    final rules = xml(
      'android/app/src/main/res/xml/data_extraction_rules.xml',
    );

    // An include would take back what the excludes leave out.
    expect(rules, isNot(contains('<include')));

    for (final section in ['cloud-backup', 'device-transfer']) {
      final body = RegExp(
        '<$section>(.*?)</$section>',
        dotAll: true,
      ).firstMatch(rules)?[1];

      expect(
        RegExp(
          r'<exclude\s+domain="(\w+)"\s+path="\."\s*/>',
        ).allMatches(body ?? '').map((match) => match[1]),
        unorderedEquals([
          'root',
          'file',
          'database',
          'sharedpref',
          'external',
        ]),
        reason: section,
      );
    }
  });
}
