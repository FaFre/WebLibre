/*
 * This Source Code Form is subject to the terms of the Mozilla Public
 * License, v. 2.0. If a copy of the MPL was not distributed with this
 * file, You can obtain one at https://mozilla.org/MPL/2.0/.
 */

import 'dart:typed_data';

import 'package:flutter_mozilla_components/src/pigeons/startup.g.dart';

final _apiInstance = GeckoProfileApi();

/// Dart's window onto the process-global native profile arbiter.
///
/// Every method here is a question about a decision native owns. Nothing in this
/// class caches an answer: a Flutter engine can be replaced inside a live
/// process, so a cached "which profile am I" would outlive the only component
/// entitled to know.
class GeckoProfileService {
  GeckoProfileService({GeckoProfileApi? api}) : _api = api ?? _apiInstance;

  final GeckoProfileApi _api;

  /// Asks native what this owner must do next. The answer is authoritative; a
  /// caller that cannot reach it must schedule a restart rather than resolve the
  /// profile itself.
  Future<ProfileStartupDirective> beginStartup({
    required ProfileStartupOwnerType ownerType,
    required String engineId,
    required ProfileStartupPromptMode promptMode,
  }) {
    return _api.beginStartup(ownerType, engineId, promptMode);
  }

  Future<bool> commitSelection(String leaseId, String profileId) {
    return _api.commitSelection(leaseId, profileId);
  }

  Future<bool> heartbeatSelection(String leaseId) {
    return _api.heartbeatSelection(leaseId);
  }

  Future<bool> releaseSelection(String leaseId, String reason) {
    return _api.releaseSelection(leaseId, reason);
  }

  Future<bool> heartbeatMaintenance(String leaseId) {
    return _api.heartbeatMaintenance(leaseId);
  }

  Future<bool> holdMaintenanceHeartbeat(String leaseId, bool held) {
    return _api.holdMaintenanceHeartbeat(leaseId, held);
  }

  Future<bool> assertMaintenanceLease({
    required String leaseId,
    required String boundary,
    String? taskId,
  }) {
    return _api.assertMaintenanceLease(leaseId, taskId, boundary);
  }

  Future<bool> suspendMaintenance(String leaseId, {String? taskId}) {
    return _api.suspendMaintenance(leaseId, taskId);
  }

  Future<bool> finishMaintenance(String leaseId) {
    return _api.finishMaintenance(leaseId);
  }

  /// Arms a durable restart, optionally onto another profile.
  ///
  /// False means nothing changed and the app may keep running. True means the
  /// process is terminal: finish teardown, then call [completeProfileRestart].
  ///
  /// [showPicker] asks the next launch to show the profile picker once, even
  /// when the prompt setting is off.
  Future<bool> armProfileRestart({
    String? targetProfileId,
    required String reason,
    bool showPicker = false,
  }) {
    return _api.armProfileRestart(targetProfileId, reason, showPicker);
  }

  /// Exits the process so the armed restart can relaunch it. Never returns.
  Future<void> completeProfileRestart() => _api.completeProfileRestart();

  /// Ids of the native maintenance participants this build registers.
  Future<List<String>> listMaintenanceParticipants() =>
      _api.listMaintenanceParticipants();

  Future<bool> runMaintenanceParticipantStep({
    required String participantId,
    required ParticipantStep step,
    required String taskId,
    required String profileId,
    required String journalKind,
    required String workDirPath,
  }) => _api.runMaintenanceParticipantStep(
    participantId,
    step,
    taskId,
    profileId,
    journalKind,
    workDirPath,
  );

  /// Free bytes on the filesystem holding [path], or null when unknown.
  Future<int?> getAvailableBytes(String path) => _api.getAvailableBytes(path);

  /// Flushes a directory's own metadata so a rename inside it is durable.
  ///
  /// False means it could not be done, which callers treat as "the crash window
  /// is still open" rather than as a failure — Dart cannot do this at all, so
  /// the alternative to a best-effort answer is no answer.
  Future<bool> syncDirectory(String path) => _api.syncDirectory(path);

  /// Copies the SAF document [sourceUri] into the local file at [destPath].
  ///
  /// Throws a `PlatformException` whose code is the native exception class and
  /// whose message is its text.
  Future<void> copyDocumentToFile(Uri sourceUri, String destPath) =>
      _api.copyDocumentToFile(sourceUri.toString(), destPath);

  /// Whether a persisted read/write grant covers the SAF tree [treeUri]. See
  /// [GeckoProfileApi.hasPersistedTreeGrant].
  Future<bool> hasPersistedTreeGrant(Uri treeUri) =>
      _api.hasPersistedTreeGrant(treeUri.toString());

  /// The display name of the folder the SAF tree [treeUri] names. See
  /// [GeckoProfileApi.treeFolderName].
  Future<String?> treeFolderName(Uri treeUri) =>
      _api.treeFolderName(treeUri.toString());

  /// Creates, writes, syncs and deletes a hidden file in the SAF tree
  /// [treeUri], and says how far that got.
  Future<BackupTreeProbe> probeBackupTree(Uri treeUri) =>
      _api.probeBackupTree(treeUri.toString());

  /// Copies the local file [sourcePath] into the SAF tree [treeUri] as
  /// [fileName], by way of [stagingName]. See
  /// [GeckoProfileApi.publishFileToTree].
  Future<TreePublication> publishFileToTree({
    required String sourcePath,
    required Uri treeUri,
    required String fileName,
    required String stagingName,
    required String mimeType,
  }) => _api.publishFileToTree(
    sourcePath,
    treeUri.toString(),
    fileName,
    stagingName,
    mimeType,
  );

  /// [publishFileToTree] for bytes already in memory.
  Future<TreePublication> publishBytesToTree({
    required Uint8List bytes,
    required Uri treeUri,
    required String fileName,
    required String stagingName,
    required String mimeType,
  }) => _api.publishBytesToTree(
    bytes,
    treeUri.toString(),
    fileName,
    stagingName,
    mimeType,
  );

  /// Claims every queued launch this engine may deliver, oldest first.
  ///
  /// Claiming and reading are one call because they have to be: looking first
  /// and claiming afterwards would let a second engine read the same entry in
  /// between.
  Future<List<StartupIntentRecord>> claimStartupIntents(String engineId) =>
      _api.claimStartupIntents(engineId);

  /// Marks a queued launch delivered, so it is never replayed.
  Future<bool> acknowledgeStartupIntent(String entryId, String engineId) =>
      _api.acknowledgeStartupIntent(entryId, engineId);

  /// Hands a claimed launch back undelivered.
  Future<bool> releaseStartupIntent(String entryId, String engineId) =>
      _api.releaseStartupIntent(entryId, engineId);

  /// The `content:` URI the engine opens the copy at [path] by, a file taken
  /// over for a queued launch; null when [path] is not one of those copies.
  Future<String?> queuedLaunchContentUri(String path) =>
      _api.queuedLaunchContentUri(path);

  /// Claims the right for this isolate to hold profile state open.
  Future<bool> claimProfileAccess({
    required ProfileStartupOwnerType ownerType,
    required String engineId,
    String? taskId,
  }) {
    return _api.claimProfileAccess(ownerType, engineId, taskId);
  }

  Future<bool> releaseProfileAccess({
    required ProfileStartupOwnerType ownerType,
    required String engineId,
    String? taskId,
  }) {
    return _api.releaseProfileAccess(ownerType, engineId, taskId);
  }

  Future<String?> getCommittedProfileId() => _api.getCommittedProfileId();

  Future<String?> getBoundProfileFolder() => _api.getBoundProfileFolder();

  /// Shares the browser's unlock of [profileId], made [age] ago, with Custom
  /// Tab and PWA windows for as long as [mode] lets it hold.
  Future<void> recordSharedProfileUnlock(
    String profileId, {
    required SharedUnlockMode mode,
    required Duration timeout,
    required Duration age,
  }) => _api.recordSharedProfileUnlock(
    profileId,
    mode,
    timeout.inMilliseconds,
    age.inMilliseconds,
  );

  Future<void> clearSharedProfileUnlock(String profileId) =>
      _api.clearSharedProfileUnlock(profileId);

  /// An unlock of [profileId] a Custom Tab or PWA window made that still
  /// holds, or null.
  Future<SharedProfileUnlock?> getSharedProfileUnlock(String profileId) =>
      _api.getSharedProfileUnlock(profileId);

  /// Whether the browser window is covered when it goes out of sight, and
  /// kept out of the system's screenshots of it.
  Future<void> setBrowserLockCover({required bool armed}) =>
      _api.setBrowserLockCover(armed);

  /// The departure the browser window is back from, or null while it is out
  /// of sight. Asked before deciding, and passed to [releaseBrowserLockCover].
  Future<int?> currentBrowserLockCoverDeparture() =>
      _api.currentBrowserLockCoverDeparture();

  /// Lifts the cover put up when the window went out of sight for
  /// [departure].
  ///
  /// [afterFreshFrame] when the decision changed what the window shows: the
  /// cover then also waits until Flutter shows nothing from before.
  Future<void> releaseBrowserLockCover(
    int departure, {
    required bool afterFreshFrame,
  }) => _api.releaseBrowserLockCover(departure, afterFreshFrame);

  /// A new Flutter engine is starting: disarms the cover until it arms it.
  Future<void> disarmBrowserLockCoverForNewEngine() =>
      _api.disarmBrowserLockCoverForNewEngine();

  /// Lifts a cover an earlier engine left, unless this engine armed it since.
  Future<void> liftLeftoverBrowserLockCover() =>
      _api.liftLeftoverBrowserLockCover();

  /// Paints the cover, and what the system shows instead of a screenshot of
  /// the window, in the app's background colour ([argb]).
  Future<void> setBrowserLockCoverColor(int argb) =>
      _api.setBrowserLockCoverColor(argb);
}
