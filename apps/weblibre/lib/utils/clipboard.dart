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
import 'package:flutter/services.dart';
import 'package:weblibre/utils/uri_input_parser.dart';
import 'package:weblibre/utils/uri_policy.dart';

/// The web link on the clipboard, offered to open in a new tab.
///
/// http(s) only: a copied `content:`, `file:` or `moz-extension:` URI is not
/// a page the browser can open from a link (another app's `content:` grant
/// does not reach this process).
Future<Uri?> tryGetUriFromClipboard({bool eagerParsing = true}) async {
  final data = await Clipboard.getData('text/plain');
  return parseClipboardUrl(data?.text, eagerParsing: eagerParsing);
}

/// [tryGetUriFromClipboard]'s parsing of the clipboard [text].
Uri? parseClipboardUrl(String? text, {bool eagerParsing = true}) =>
    parseUserInputUrl(
      text,
      policy: SchemePolicy.strictHttpOnly,
      allowSchemelessHosts: eagerParsing,
    );
