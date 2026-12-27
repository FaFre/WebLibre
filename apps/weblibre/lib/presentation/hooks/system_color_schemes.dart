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

import 'package:dynamic_color/dynamic_color.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:material_color_utilities/material_color_utilities.dart';
import 'package:material_ui/material_ui.dart';
import 'package:weblibre/core/logger.dart';

/// The light and dark color scheme from the system's palette (Material You),
/// or null until it is read and where the system has none (before Android 12).
///
/// The palette is read again on every resume rather than once, as
/// `DynamicColorBuilder` does: `MainActivity` handles a change of the system's
/// colors itself, so nothing restarts the app for a new wallpaper, and that is
/// chosen outside the app. The same palette again rebuilds nothing.
({ColorScheme light, ColorScheme dark})? useSystemColorSchemes() {
  final context = useContext();
  final lastPalette = useRef<Object?>(null);
  final schemes = useState<({ColorScheme light, ColorScheme dark})?>(null);

  Future<void> read() async {
    try {
      final palette = await DynamicColorPlugin.getCorePalette();
      if (palette == null || palette == lastPalette.value || !context.mounted) {
        return;
      }
      lastPalette.value = palette;

      // Workaround for https://github.com/material-foundation/flutter-packages/issues/649
      // dynamic_color package returns broken surfaceContainer* colors.
      // Fix them using the neutral tonal palette from the system's.
      ColorScheme scheme(Brightness brightness) {
        final harmonized = palette
            .toColorScheme(brightness: brightness)
            .harmonized();
        return _hasBrokenSurfaceContainerColors(harmonized)
            ? _fixSurfaceContainerColors(
                harmonized,
                palette.neutral,
                brightness,
              )
            : harmonized;
      }

      schemes.value = (
        light: scheme(Brightness.light),
        dark: scheme(Brightness.dark),
      );
    } on PlatformException catch (e, s) {
      logger.w('Failed reading the system palette', error: e, stackTrace: s);
    }
  }

  useEffect(() {
    unawaited(read());
    return null;
  }, const []);
  useOnAppLifecycleStateChange((_, state) {
    if (state == AppLifecycleState.resumed) unawaited(read());
  });

  return schemes.value;
}

ColorScheme _fixSurfaceContainerColors(
  ColorScheme scheme,
  TonalPalette neutralPalette,
  Brightness brightness,
) {
  if (brightness == Brightness.light) {
    return scheme.copyWith(
      surfaceContainerLowest: Color(neutralPalette.get(100)),
      surfaceContainerLow: Color(neutralPalette.get(96)),
      surfaceContainer: Color(neutralPalette.get(94)),
      surfaceContainerHigh: Color(neutralPalette.get(92)),
      surfaceContainerHighest: Color(neutralPalette.get(90)),
    );
  } else {
    return scheme.copyWith(
      surfaceContainerLowest: Color(neutralPalette.get(4)),
      surfaceContainerLow: Color(neutralPalette.get(10)),
      surfaceContainer: Color(neutralPalette.get(12)),
      surfaceContainerHigh: Color(neutralPalette.get(17)),
      surfaceContainerHighest: Color(neutralPalette.get(22)),
    );
  }
}

bool _hasBrokenSurfaceContainerColors(ColorScheme scheme) {
  return scheme.surfaceContainerLowest == scheme.surface &&
      scheme.surfaceContainerLow == scheme.surface &&
      scheme.surfaceContainer == scheme.surface &&
      scheme.surfaceContainerHigh == scheme.surface &&
      scheme.surfaceContainerHighest == scheme.surface;
}
