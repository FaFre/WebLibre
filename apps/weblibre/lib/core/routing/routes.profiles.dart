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
part of 'routes.dart';

@TypedGoRoute<ProfileListRoute>(
  name: ProfileListRoute.name,
  path: '/profiles',
  routes: [
    TypedGoRoute<EditProfileRoute>(name: EditProfileRoute.name, path: 'edit'),
    TypedGoRoute<ProfileBackupListRoute>(
      name: 'ProfileBackupListRoute',
      path: 'backup_list',
    ),
    TypedGoRoute<RestoreProfileRoute>(
      name: RestoreProfileRoute.name,
      path: 'restore',
    ),
    TypedGoRoute<BackupProfileRoute>(
      name: BackupProfileRoute.name,
      path: 'backup',
    ),
    TypedGoRoute<CreateProfileRoute>(
      name: CreateProfileRoute.name,
      path: 'create',
    ),
  ],
)
class ProfileListRoute extends GoRouteData with $ProfileListRoute {
  static const name = 'ProfileListRoute';

  @override
  Widget build(BuildContext context, GoRouterState state) {
    return const ProfileListScreen();
  }
}

class CreateProfileRoute extends GoRouteData with $CreateProfileRoute {
  static const name = 'CreateProfileRoute';

  @override
  Widget build(BuildContext context, GoRouterState state) {
    return const ProfileEditScreen(profile: null);
  }
}

class EditProfileRoute extends GoRouteData with $EditProfileRoute {
  static const name = 'ProfileEditRoute';

  final String profile;

  const EditProfileRoute({required this.profile});

  @override
  Widget build(BuildContext context, GoRouterState state) {
    return ProfileEditScreen(
      profile: Profile.fromJson(jsonDecode(profile) as Map<String, dynamic>),
    );
  }
}

class BackupProfileRoute extends GoRouteData with $BackupProfileRoute {
  static const name = 'BackupProfileRoute';

  final String profile;

  const BackupProfileRoute({required this.profile});

  @override
  Widget build(BuildContext context, GoRouterState state) {
    return ProfileBackupScreen(
      profile: Profile.fromJson(jsonDecode(profile) as Map<String, dynamic>),
    );
  }
}

class RestoreProfileRoute extends GoRouteData with $RestoreProfileRoute {
  static const name = 'RestoreProfileRoute';

  final String backupFileUri;

  const RestoreProfileRoute({required this.backupFileUri});

  @override
  Widget build(BuildContext context, GoRouterState state) {
    return ProfileRestoreScreen(backupFileUri: Uri.parse(backupFileUri));
  }
}

class ProfileBackupListRoute extends GoRouteData with $ProfileBackupListRoute {
  @override
  Widget build(BuildContext context, GoRouterState state) {
    return const ProfileBackupListScreen();
  }
}
