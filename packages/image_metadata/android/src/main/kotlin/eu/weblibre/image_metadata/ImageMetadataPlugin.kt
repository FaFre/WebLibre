/*
 * This Source Code Form is subject to the terms of the Mozilla Public
 * License, v. 2.0. If a copy of the MPL was not distributed with this
 * file, You can obtain one at https://mozilla.org/MPL/2.0/.
 */

package eu.weblibre.image_metadata

import io.flutter.embedding.engine.plugins.FlutterPlugin

/**
 * Does nothing: this package is a plugin only so that Flutter's Gradle plugin
 * adds it to `flutter_mozilla_components`, which calls [ImageMetadata] natively.
 */
class ImageMetadataPlugin : FlutterPlugin {
    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) = Unit

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) = Unit
}
