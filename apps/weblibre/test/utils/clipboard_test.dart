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
import 'package:weblibre/utils/clipboard.dart';

void main() {
  group('parseClipboardUrl', () {
    test('offers http(s) links', () {
      expect(
        parseClipboardUrl('https://weblibre.eu/path'),
        Uri.parse('https://weblibre.eu/path'),
      );
      expect(
        parseClipboardUrl('http://example.com'),
        Uri.parse('http://example.com'),
      );
    });

    test('offers a schemeless host only when parsing eagerly', () {
      expect(parseClipboardUrl('weblibre.eu')?.host, 'weblibre.eu');
      expect(parseClipboardUrl('weblibre.eu', eagerParsing: false), isNull);
    });

    test('never offers a non-web uri', () {
      for (final text in [
        'content://com.android.providers.downloads.documents/document/1',
        'file:///sdcard/Download/a.pdf',
        'moz-extension://abc/index.html',
        'about:config',
        'ftp://example.com/file',
      ]) {
        expect(parseClipboardUrl(text), isNull, reason: text);
      }
    });

    test('ignores plain text and empty clipboards', () {
      expect(parseClipboardUrl(null), isNull);
      expect(parseClipboardUrl(''), isNull);
      expect(parseClipboardUrl('some copied sentence'), isNull);
    });
  });
}
