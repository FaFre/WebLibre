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
import 'package:weblibre/core/providers/provider_read.dart';
import 'package:weblibre/features/bangs/data/models/bang_data.dart';
import 'package:weblibre/features/bangs/domain/providers/bangs.dart';
import 'package:weblibre/features/bangs/domain/providers/search.dart';
import 'package:weblibre/features/geckoview/features/browser/domain/providers.dart';

/// Where [text] is searched when it opens without the search screen, and what
/// for: with the bang written in it, for the rest of it, as the search screen
/// does; else as it is, with the picked provider or the default one.
///
/// [read] is used only before the first wait: the caller may be gone after it.
Future<({BangData? bang, String query})> resolveTextSearch(
  ProviderRead read,
  String text,
) async {
  final inlineBang = read(inlineBangProvider(text).notifier).resolve(text);
  final picked = read(selectedBangDataProvider());
  final fallback = read(defaultSearchBangProvider.future);

  final inline = await inlineBang;
  if (inline != null) return (bang: inline.bang, query: inline.query);
  return (bang: picked ?? await fallback, query: text);
}
