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
import 'package:flutter_mozilla_components/flutter_mozilla_components.dart';
import 'package:material_ui/material_ui.dart';
import 'package:weblibre/features/geckoview/features/browser/domain/entities/site_permissions.dart';

/// Permission types with their display configuration
enum PermissionType {
  camera(Icons.videocam),
  microphone(Icons.mic),
  location(Icons.location_on),
  notification(Icons.notifications),
  persistentStorage(Icons.storage),
  crossOriginStorage(Icons.cookie),
  mediaKeySystem(Icons.key),
  localDevice(Icons.apps),
  localNetwork(Icons.lan);

  const PermissionType(this.icon);
  final IconData icon;
}

extension SitePermissionsGetter on SitePermissions? {
  SitePermissionStatus? getStatus(PermissionType type) => switch (type) {
    PermissionType.camera => this?.camera,
    PermissionType.microphone => this?.microphone,
    PermissionType.location => this?.location,
    PermissionType.notification => this?.notification,
    PermissionType.persistentStorage => this?.persistentStorage,
    PermissionType.crossOriginStorage => this?.crossOriginStorageAccess,
    PermissionType.mediaKeySystem => this?.mediaKeySystemAccess,
    PermissionType.localDevice => this?.localDeviceAccess,
    PermissionType.localNetwork => this?.localNetworkAccess,
  };
}

extension SitePermissionsUpdater on SitePermissionsWrapper {
  SitePermissions withStatus(
    PermissionType type,
    SitePermissionStatus status,
  ) => switch (type) {
    PermissionType.camera => copyWith.camera(status),
    PermissionType.microphone => copyWith.microphone(status),
    PermissionType.location => copyWith.location(status),
    PermissionType.notification => copyWith.notification(status),
    PermissionType.persistentStorage => copyWith.persistentStorage(status),
    PermissionType.crossOriginStorage => copyWith.crossOriginStorageAccess(
      status,
    ),
    PermissionType.mediaKeySystem => copyWith.mediaKeySystemAccess(status),
    PermissionType.localDevice => copyWith.localDeviceAccess(status),
    PermissionType.localNetwork => copyWith.localNetworkAccess(status),
  };
}
