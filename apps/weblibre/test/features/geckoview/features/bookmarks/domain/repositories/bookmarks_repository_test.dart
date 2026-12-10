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
import 'dart:math';

import 'package:clock/clock.dart';
import 'package:flutter/services.dart';
import 'package:flutter_mozilla_components/flutter_mozilla_components.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:riverpod/experimental/persist.dart';
import 'package:riverpod/riverpod.dart';
import 'package:weblibre/features/geckoview/features/bookmarks/domain/entities/bookmark_item.dart';
import 'package:weblibre/features/geckoview/features/bookmarks/domain/entities/bookmark_write_result.dart';
import 'package:weblibre/features/geckoview/features/bookmarks/domain/entities/import_bookmark_node.dart';
import 'package:weblibre/features/geckoview/features/bookmarks/domain/providers/bookmark_module_folder.dart';
import 'package:weblibre/features/geckoview/features/bookmarks/domain/providers/bookmarks.dart';
import 'package:weblibre/features/geckoview/features/bookmarks/domain/providers/last_filed_folder.dart';
import 'package:weblibre/features/geckoview/features/bookmarks/domain/repositories/bookmarks.dart';
import 'package:weblibre/features/geckoview/features/bookmarks/utils/bookmark_importer.dart';
import 'package:weblibre/features/geckoview/features/search/domain/providers/search_modules_view.dart';
import 'package:weblibre/features/user/data/providers.dart';

import '../../fake_bookmarks_service.dart';

final _mobile = BookmarkRoot.mobile.id;

void main() {
  late FakeBookmarksService places;
  late FakeSyncStateService sync;
  late ProviderContainer container;
  late BookmarksRepository repository;

  setUp(() {
    places = FakeBookmarksService();
    sync = FakeSyncStateService();
    container = ProviderContainer.test(
      overrides: fakeBookmarkOverrides(places, sync: sync),
    );
    repository = container.read(bookmarksRepositoryProvider.notifier);
  });

  int revision() => container.read(bookmarksRepositoryProvider);

  group('getFolderPath', () {
    test(
      'lists the folders from the top level down, the folder included',
      () async {
        final work = places.seedFolder(_mobile, 'Work');
        final projects = places.seedFolder(work, 'Projects');

        final path = await repository.getFolderPath(projects);

        expect(path!.map((folder) => folder.guid), [
          BookmarkRoot.root.id,
          _mobile,
          work,
          projects,
        ]);
        expect(path.last.title, 'Projects');
        // Loaded without children: a path never pays for the folders on it.
        expect(path.every((folder) => folder.children == null), isTrue);
      },
    );

    test('is null for a folder that is gone, and for an entry', () async {
      final entry = places.seedItem(_mobile, 'page');
      final gone = places.seedFolder(_mobile, 'Gone');
      places.seedDelete(gone);

      expect(await repository.getFolderPath(gone), isNull);
      expect(await repository.getFolderPath(entry), isNull);
    });

    test('is null once an ancestor is gone', () async {
      final work = places.seedFolder(_mobile, 'Work');
      final projects = places.seedFolder(work, 'Projects');
      places.seedDelete(work);

      expect(await repository.getFolderPath(projects), isNull);
    });

    test('follows folders nested however deep, and they take items', () async {
      var deepest = _mobile;
      for (var level = 0; level < 80; level++) {
        deepest = places.seedFolder(deepest, 'Level $level');
      }

      final path = await repository.getFolderPath(deepest);

      // The invisible root, Mobile and the 80 below it.
      expect(path, hasLength(82));
      expect(path!.last.guid, deepest);
      expect(
        await repository.checkDestination(deepest),
        BookmarkDestinationCheck.ok,
      );
    });

    test('is null when the parents lead round in a cycle', () async {
      final outer = places.seedFolder(_mobile, 'Outer');
      final inner = places.seedFolder(outer, 'Inner');
      // As damaged storage could hold it.
      places.seedMove(outer, inner);

      expect(await repository.getFolderPath(inner), isNull);
    });
  });

  group('checkDestination', () {
    test('accepts an existing folder', () async {
      final work = places.seedFolder(_mobile, 'Work');
      expect(
        await repository.checkDestination(work),
        BookmarkDestinationCheck.ok,
      );
      expect(
        await repository.checkDestination(_mobile),
        BookmarkDestinationCheck.ok,
      );
    });

    test(
      'refuses a missing folder, the top level, and a moving folder',
      () async {
        final work = places.seedFolder(_mobile, 'Work');
        final inside = places.seedFolder(work, 'Inside');
        final gone = places.seedFolder(_mobile, 'Gone');
        places.seedDelete(gone);

        expect(
          await repository.checkDestination(gone),
          BookmarkDestinationCheck.missing,
        );
        expect(
          await repository.checkDestination(BookmarkRoot.root.id),
          BookmarkDestinationCheck.structuralRoot,
        );
        expect(
          await repository.checkDestination(work, movingFolderGuids: {work}),
          BookmarkDestinationCheck.insideMovedFolder,
        );
        expect(
          await repository.checkDestination(inside, movingFolderGuids: {work}),
          BookmarkDestinationCheck.insideMovedFolder,
        );
      },
    );
  });

  group('every write with a destination checks it', () {
    late String work;
    late String inside;
    late String gone;
    late String entry;

    setUp(() {
      work = places.seedFolder(_mobile, 'Work');
      inside = places.seedFolder(work, 'Inside');
      gone = places.seedFolder(_mobile, 'Gone');
      places.seedDelete(gone);
      entry = places.seedItem(_mobile, 'page');
    });

    Matcher refusedWith(BookmarkDestinationCheck check) => throwsA(
      isA<BookmarkDestinationException>().having(
        (e) => e.check,
        'check',
        check,
      ),
    );

    test('addBookmark, addBookmarks and addFolder', () async {
      final before = places.childGuids(_mobile);

      await expectLater(
        repository.addBookmark(
          parentGuid: gone,
          url: Uri.parse('https://a.test/'),
          title: 'a',
        ),
        refusedWith(BookmarkDestinationCheck.missing),
      );
      await expectLater(
        repository.addBookmarks(
          parentGuid: BookmarkRoot.root.id,
          entries: [(url: Uri.parse('https://a.test/'), title: 'a')],
        ),
        refusedWith(BookmarkDestinationCheck.structuralRoot),
      );
      await expectLater(
        repository.addFolder(parentGuid: gone, title: 'New'),
        refusedWith(BookmarkDestinationCheck.missing),
      );

      expect(places.childGuids(_mobile), before);
    });

    test('editBookmark and editFolder', () async {
      await expectLater(
        repository.editBookmark(guid: entry, parentGuid: gone),
        refusedWith(BookmarkDestinationCheck.missing),
      );
      await expectLater(
        repository.editFolder(guid: work, parentGuid: inside),
        refusedWith(BookmarkDestinationCheck.insideMovedFolder),
      );

      expect(places.childGuids(_mobile), contains(entry));
      expect(places.childGuids(_mobile), contains(work));
    });

    test('moveMany refuses before moving anything', () async {
      final items = <BookmarkItem>[
        (await repository.getEntries([entry])).single,
        (await repository.getFolder(work))!,
      ];

      await expectLater(
        repository.moveMany(items: items, targetParentGuid: inside),
        refusedWith(BookmarkDestinationCheck.insideMovedFolder),
      );
      expect(places.childGuids(_mobile), containsAll([entry, work]));
    });
  });

  group('batches report partial success and refresh anyway', () {
    test('moveMany', () async {
      final target = places.seedFolder(_mobile, 'Target');
      final a = places.seedItem(_mobile, 'a');
      final b = places.seedItem(_mobile, 'b');
      places.failUpdateOf.add(b);
      final items = await repository.getEntries([a, b]);
      final before = revision();

      final result = await repository.moveMany(
        items: items,
        targetParentGuid: target,
      );

      expect(result, BookmarkBatchResult(done: 1, skipped: 0, failed: 1));
      expect(result.isComplete, isFalse);
      expect(places.childGuids(target), [a]);
      expect(revision(), greaterThan(before));
    });

    test('deleteMany', () async {
      final a = places.seedItem(_mobile, 'a');
      final b = places.seedItem(_mobile, 'b');
      final gone = places.seedItem(_mobile, 'gone');
      places
        ..seedDelete(gone)
        ..failDeleteOf.add(b);
      final before = revision();

      final result = await repository.deleteMany([a, b, gone, _mobile]);

      expect(result, BookmarkBatchResult(done: 1, skipped: 2, failed: 1));
      expect(places.exists(a), isFalse);
      expect(places.exists(b), isTrue);
      expect(revision(), greaterThan(before));
    });
  });

  group('live refresh', () {
    test(
      'an extension write reloads what is watched, search included',
      () async {
        final folder = container.listen(
          bookmarkFolderProvider(_mobile),
          (_, _) {},
        );
        final search = container.listen(
          bookmarkSearchProvider('floccus'),
          (_, _) {},
        );
        await container.read(bookmarkFolderProvider(_mobile).future);
        expect(
          await container.read(bookmarkSearchProvider('floccus').future),
          isEmpty,
        );

        places.seedItem(_mobile, 'floccus page');
        places.emitExternalChange();
        await pumpEventQueue();

        expect(
          (await container.read(
            bookmarkSearchProvider('floccus').future,
          )).map((entry) => entry.title),
          ['floccus page'],
        );
        expect(
          (await container.read(
            bookmarkFolderProvider(_mobile).future,
          ))!.children!.map((item) => item.title),
          ['floccus page'],
        );
        folder.close();
        search.close();
      },
    );

    test('a completed sync reloads too', () async {
      final before = revision();
      sync.completed.add(null);
      await pumpEventQueue();
      expect(revision(), greaterThan(before));
    });

    test('a running import does not silence change events', () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      const codec = StandardMessageCodec();

      Future<void> send(String api, String method, Object? argument) =>
          messenger.handlePlatformMessage(
            'dev.flutter.pigeon.flutter_mozilla_components.$api.$method',
            codec.encodeMessage(<Object?>[argument]),
            (_) {},
          );

      var sequence = 0;
      Future<void> sendChange() => send(
        'GeckoBookmarksChangeEvents',
        'onExternalBookmarksChanged',
        ++sequence,
      );

      final service = GeckoBookmarksService();
      var changes = 0;
      final subscription = service.externalChanges.listen((_) => changes++);
      await sendChange();
      expect(changes, 1);

      final progress = <int?>[];
      places.onInsertTree = (parent, children) async {
        await send('GeckoBookmarksEvents', 'onImportProgress', 1);
        await sendChange();
        return BookmarkInsertTreeResult(
          insertedItemCount: 1,
          failedNodeCount: 0,
        );
      };

      await BookmarkTreeImporter(places).import(
        ImportBookmarkTree(
          sections: {
            _mobile: [
              ImportBookmarkItem(url: Uri.parse('https://a.test/'), title: 'a'),
            ],
          },
          stats: const ImportBookmarkStats(bookmarkCount: 1),
        ),
        replace: false,
        onProgress: (value) => progress.add(value.inserted),
      );

      // Progress arrived while the import ran, and so did the change.
      expect(progress, contains(1));
      expect(changes, 2);

      // The import cleared its own receiver, not this one.
      await sendChange();
      expect(changes, 3);

      await subscription.cancel();
    });
  });

  group('deleteEntriesRestorable and restore', () {
    late List<String> abcd;

    setUp(() {
      abcd = [
        for (final title in ['A', 'B', 'C', 'D'])
          places.seedItem(_mobile, title),
      ];
    });

    test('restores the original order', () async {
      final point = await repository.deleteEntriesRestorable([
        abcd[1],
        abcd[3],
      ]);
      expect(places.childTitles(_mobile), ['A', 'C']);
      // Each read right before its own delete: D was at 2 once B was gone.
      expect(point.entries.map((e) => e.position), [1, 2]);

      await repository.restore(point);

      expect(places.childTitles(_mobile), ['A', 'B', 'C', 'D']);
      expect(point.isFullyRestored, isTrue);
      // New guids: storage never reuses one.
      expect(
        point.entries.map((e) => e.restoredGuid),
        isNot(contains(abcd[1])),
      );
    });

    test('goes back behind the sibling it was deleted behind, after sync '
        'added one in front', () async {
      final point = await repository.deleteEntriesRestorable([abcd[1]]);
      await places.addItemWithUrlString(_mobile, 'https://x.test/', 'X', 0);

      await repository.restore(point);

      expect(places.childTitles(_mobile), ['X', 'A', 'B', 'C', 'D']);
    });

    test('neighbours deleted apart come back in order, undone in either '
        'order, around a sibling sync added', () async {
      final b = await repository.deleteEntriesRestorable([abcd[1]]);
      final c = await repository.deleteEntriesRestorable([abcd[2]]);
      await places.addItemWithUrlString(_mobile, 'https://x.test/', 'X', 0);

      await repository.restore(c);
      expect(places.childTitles(_mobile), ['X', 'A', 'C', 'D']);
      await repository.restore(b);

      expect(places.childTitles(_mobile), ['X', 'A', 'B', 'C', 'D']);
    });

    test(
      'goes back behind the sibling right before it when sync reordered '
      'the ones before it during the batch, its position unchanged',
      () async {
        places.beforeDelete = (guid) {
          if (guid != abcd[2]) return;
          // While C is being deleted, sync puts B in front of A: D stays at
          // the position the folder read for C says.
          places.beforeDelete = null;
          places.updateNode(abcd[1], BookmarkInfo(position: 0)).ignore();
        };

        final point = await repository.deleteEntriesRestorable([
          abcd[2],
          abcd[3],
        ]);
        expect(places.childTitles(_mobile), ['B', 'A']);

        await repository.restore(point);

        expect(places.childTitles(_mobile), ['B', 'C', 'A', 'D']);
      },
    );

    test('falls back to the slot when its sibling went outside Undo', () async {
      final point = await repository.deleteEntriesRestorable([abcd[1]]);
      await places.deleteNode(abcd[0]);

      await repository.restore(point);

      expect(places.childTitles(_mobile), ['C', 'B', 'D']);
    });

    test(
      'brings back a later entry as sync left it during the batch',
      () async {
        final other = places.seedFolder(_mobile, 'Other');
        places.beforeDelete = (guid) {
          if (guid != abcd[1]) return;
          // While B is being deleted, sync renames D and moves it.
          places.beforeDelete = null;
          places
              .updateNode(abcd[3], BookmarkInfo(title: 'D2', parentGuid: other))
              .ignore();
        };

        final point = await repository.deleteEntriesRestorable([
          abcd[1],
          abcd[3],
        ]);
        expect(point.entries.map((e) => (e.parentGuid, e.title)), [
          (_mobile, 'B'),
          (other, 'D2'),
        ]);

        await repository.restore(point);

        expect(places.childTitles(_mobile), ['A', 'B', 'C', 'Other']);
        expect(places.childTitles(other), ['D2']);
      },
    );

    test(
      'a failed restore stops its folder, and Retry resumes in order',
      () async {
        final point = await repository.deleteEntriesRestorable([
          abcd[1],
          abcd[3],
        ]);

        places.failAddItem = (parent, url) => url.host == 'b.test';
        await repository.restore(point);

        // B failed, so D waited rather than land at a shifted index.
        expect(places.childTitles(_mobile), ['A', 'C']);
        expect(point.restoredCount, 0);

        places.failAddItem = null;
        await repository.restore(point);

        expect(places.childTitles(_mobile), ['A', 'B', 'C', 'D']);

        // Nothing more to do: a further retry adds nothing twice.
        await repository.restore(point);
        expect(places.childTitles(_mobile), ['A', 'B', 'C', 'D']);
      },
    );

    test('other folders carry on past a failed one', () async {
      final other = places.seedFolder(_mobile, 'Other');
      final x = places.seedItem(other, 'X');
      final point = await repository.deleteEntriesRestorable([abcd[0], x]);

      places.failAddItem = (parent, url) => parent == _mobile;
      await repository.restore(point);

      expect(places.childTitles(other), ['X']);
      expect(point.restoredCount, 1);
    });

    test('an entry whose delete failed is not in the restore point', () async {
      places.failDeleteOf.add(abcd[2]);

      final point = await repository.deleteEntriesRestorable([
        abcd[1],
        abcd[2],
      ]);

      expect(point.entries.map((e) => e.originalGuid), [abcd[1]]);
      expect(point.failed, 1);
      expect(places.childTitles(_mobile), ['A', 'C', 'D']);
    });

    test('an entry already gone is skipped, and a folder refused', () async {
      places.seedDelete(abcd[0]);
      final folder = places.seedFolder(_mobile, 'Folder');

      final point = await repository.deleteEntriesRestorable([abcd[0]]);
      expect(point.count, 0);
      expect(point.failed, 0);

      await expectLater(
        repository.deleteEntriesRestorable([abcd[1], folder]),
        throwsArgumentError,
      );
      // Refused before deleting anything.
      expect(places.exists(abcd[1]), isTrue);
    });

    group('separate deletes undone in either order', () {
      Future<List<String>> undo(List<BookmarkEntryRestorePoint> points) async {
        for (final point in points) {
          await repository.restore(point);
        }
        return places.childTitles(_mobile);
      }

      test('B, then D: undone in snackbar order (the review case)', () async {
        final b = await repository.deleteEntriesRestorable([abcd[1]]);
        final d = await repository.deleteEntriesRestorable([abcd[3]]);
        expect(places.childTitles(_mobile), ['A', 'C']);

        expect(await undo([b, d]), ['A', 'B', 'C', 'D']);
      });

      test('B, then D: undone last first', () async {
        final b = await repository.deleteEntriesRestorable([abcd[1]]);
        final d = await repository.deleteEntriesRestorable([abcd[3]]);

        expect(await undo([d, b]), ['A', 'B', 'C', 'D']);
      });

      test('neighbours: B, then C, in both orders', () async {
        final b = await repository.deleteEntriesRestorable([abcd[1]]);
        final c = await repository.deleteEntriesRestorable([abcd[2]]);
        expect(await undo([b, c]), ['A', 'B', 'C', 'D']);
      });

      test('neighbours: C, then B, undone last first', () async {
        final c = await repository.deleteEntriesRestorable([abcd[2]]);
        final b = await repository.deleteEntriesRestorable([abcd[1]]);
        expect(await undo([b, c]), ['A', 'B', 'C', 'D']);
      });

      test('a batch, then a single delete, then only the batch', () async {
        final ac = await repository.deleteEntriesRestorable([abcd[0], abcd[2]]);
        final d = await repository.deleteEntriesRestorable([abcd[3]]);
        expect(places.childTitles(_mobile), ['B']);

        expect(await undo([ac]), ['A', 'B', 'C']);
        expect(await undo([d]), ['A', 'B', 'C', 'D']);
      });

      test('random deletes, undos and expiries keep the order', () async {
        const titles = ['A', 'B', 'C', 'D', 'E', 'F', 'G', 'H', 'I', 'J'];
        for (var seed = 0; seed < 150; seed++) {
          final random = Random(seed);
          final folder = places.seedFolder(_mobile, 'run $seed');
          for (final title in titles) {
            places.seedItem(folder, title);
          }

          final pending = <BookmarkEntryRestorePoint>[];
          final forgotten = <String>{};
          for (var step = 0; step < 12; step++) {
            final live = places.childGuids(folder);
            // All deleted and forgotten: nothing left to do.
            if (live.isEmpty && pending.isEmpty) break;
            if (pending.isNotEmpty && (live.isEmpty || random.nextBool())) {
              final point = pending.removeAt(random.nextInt(pending.length));
              if (random.nextInt(5) == 0) {
                repository.forget(point);
                forgotten.addAll(point.entries.map((e) => e.title));
              } else {
                await repository.restore(point);
              }
            } else {
              live.shuffle(random);
              final take = 1 + random.nextInt(min(3, live.length));
              pending.add(
                await repository.deleteEntriesRestorable(live.take(take)),
              );
            }
          }
          for (final point in pending) {
            await repository.restore(point);
          }

          expect(places.childTitles(folder), [
            for (final title in titles)
              if (!forgotten.contains(title)) title,
          ], reason: 'seed $seed');
        }
      });

      test(
        'one that can no longer be undone leaves the others in place',
        () async {
          final b = await repository.deleteEntriesRestorable([abcd[1]]);
          final d = await repository.deleteEntriesRestorable([abcd[3]]);

          repository.forget(b);

          expect(await undo([d]), ['A', 'C', 'D']);
        },
      );
    });

    test('entries whose folder is gone go to Mobile, in order', () async {
      final other = places.seedFolder(_mobile, 'Other');
      final x = places.seedItem(other, 'X');
      final y = places.seedItem(other, 'Y');
      final point = await repository.deleteEntriesRestorable([y, x]);
      places.seedDelete(other);

      await repository.restore(point);

      expect(places.childTitles(_mobile), ['A', 'B', 'C', 'D', 'X', 'Y']);
      expect(point.relocatedCount, 2);
    });
  });

  group('moveContentsUp', () {
    test('moves the children it read and leaves the folder', () async {
      final folder = places.seedFolder(_mobile, 'Folder');
      final a = places.seedItem(folder, 'a');
      final b = places.seedItem(folder, 'b');

      // Sync adds a child while the moves run.
      String? late;
      places.beforeUpdate = (guid) {
        if (guid == b) late ??= places.seedItem(folder, 'late');
      };

      final result = await repository.moveContentsUp(
        folder: (await repository.getFolder(folder))!,
      );

      expect(result, BookmarkBatchResult(done: 2, skipped: 0, failed: 0));
      expect(places.childGuids(_mobile), containsAll([a, b, folder]));
      // The late child stayed, in the folder that stayed.
      expect(places.childGuids(folder), [late]);
    });

    test('a folder that is gone reports null, not an empty folder', () async {
      final gone = places.seedFolder(_mobile, 'Gone');
      final folder = (await repository.getFolder(gone))!;
      places.seedDelete(gone);

      expect(await repository.moveContentsUp(folder: folder), isNull);
    });
  });

  group('review fixes', () {
    test('Undo puts back the address exactly as it was stored', () async {
      const raw = 'https://a.test/list?filter[name]=a|b';
      final entry = places.seedItem(_mobile, 'a', url: raw);

      final point = await repository.deleteEntriesRestorable([entry]);
      await repository.restore(point);

      expect(places.urlOf(places.childGuids(_mobile).single), raw);
    });

    test(
      'a removal skips an entry whose address changed after it was chosen',
      () async {
        final url = Uri.parse('https://page.test/');
        final kept = places.seedItem(_mobile, 'kept', url: url.toString());
        final removed = places.seedItem(
          _mobile,
          'removed',
          url: url.toString(),
        );

        // Sync changes one address between the lookup and the delete.
        places.seedUrl(kept, 'https://elsewhere.test/');

        final point = await repository.deleteEntriesRestorable([
          kept,
          removed,
        ], onlyWithUrl: url);

        expect(point.entries.map((e) => e.originalGuid), [removed]);
        expect(places.exists(kept), isTrue);
        expect(places.exists(removed), isFalse);
      },
    );

    test(
      'a move into the folder the items are in writes and claims nothing',
      () async {
        final a = places.seedItem(_mobile, 'a');
        final items = await repository.getEntries([a]);

        final result = await repository.moveMany(
          items: items,
          targetParentGuid: _mobile,
        );

        expect(result.isComplete, isTrue);
        expect(result.changed, 0);
      },
    );

    test('a removal checks the address again after reading the folder for '
        'Undo', () async {
      final url = Uri.parse('https://page.test/');
      final copy = places.seedItem(_mobile, 'copy', url: url.toString());

      // Sync changes the address while the folder is read.
      places.beforeGetTree = (_) {
        places.beforeGetTree = null;
        places.seedUrl(copy, 'https://elsewhere.test/');
      };

      final point = await repository.deleteEntriesRestorable([
        copy,
      ], onlyWithUrl: url);

      expect(point.entries, isEmpty);
      expect(places.exists(copy), isTrue);
    });

    test('a removal checks the address again after a folder read that '
        'failed', () async {
      final url = Uri.parse('https://page.test/');
      final copy = places.seedItem(_mobile, 'copy', url: url.toString());
      places.failGetTreeOf.add(_mobile);
      places.beforeGetTree = (_) {
        places.beforeGetTree = null;
        places.seedUrl(copy, 'https://elsewhere.test/');
      };

      final point = await repository.deleteEntriesRestorable([
        copy,
      ], onlyWithUrl: url);

      expect(point.entries, isEmpty);
      expect(places.exists(copy), isTrue);
    });

    test('a removal checks each copy right before deleting it', () async {
      final url = Uri.parse('https://page.test/');
      final first = places.seedItem(_mobile, 'first', url: url.toString());
      final second = places.seedItem(_mobile, 'second', url: url.toString());

      // Sync changes the second copy while the first is being deleted.
      places.beforeDelete = (guid) {
        if (guid == first) places.seedUrl(second, 'https://elsewhere.test/');
      };

      final point = await repository.deleteEntriesRestorable([
        first,
        second,
      ], onlyWithUrl: url);

      expect(point.entries.map((e) => e.originalGuid), [first]);
      expect(places.exists(second), isTrue);
    });

    test(
      'a move goes by where each item is now, not where it was shown',
      () async {
        final target = places.seedFolder(_mobile, 'Target');
        final other = places.seedFolder(_mobile, 'Other');
        final a = places.seedItem(target, 'a');
        final b = places.seedItem(_mobile, 'b');
        final c = places.seedItem(_mobile, 'c');
        final items = await repository.getEntries([a, b, c]);

        // While the picker is open, sync moves a out of the target and b into
        // it, and deletes c.
        places
          ..seedMove(a, other)
          ..seedMove(b, target)
          ..seedDelete(c);
        final y = places.seedItem(target, 'y');

        final result = await repository.moveMany(
          items: items,
          targetParentGuid: target,
        );

        expect(
          result,
          BookmarkBatchResult(done: 2, skipped: 1, failed: 0, unchanged: 1),
        );
        // a came back; b was left where it was rather than moved to the end.
        expect(places.childGuids(target), [b, y, a]);
      },
    );

    test('Move Contents Up moves into the parent the folder has now', () async {
      final first = places.seedFolder(_mobile, 'First');
      final second = places.seedFolder(_mobile, 'Second');
      final folder = places.seedFolder(first, 'Folder');
      final a = places.seedItem(folder, 'a');
      final shown = (await repository.getFolder(folder))!;

      // Sync moves the folder after the list loaded it.
      places.seedMove(folder, second);

      await repository.moveContentsUp(folder: shown);

      expect(places.childGuids(second), [folder, a]);
      expect(places.childGuids(first), isEmpty);
    });

    test('an interrupted search runs again', () async {
      places
        ..seedItem(_mobile, 'floccus page')
        ..interruptSearches = 2;
      final subscription = container.listen(
        bookmarkSearchProvider('floccus'),
        (_, _) {},
      );

      expect(
        (await container.read(
          bookmarkSearchProvider('floccus').future,
        )).map((entry) => entry.title),
        ['floccus page'],
      );
      subscription.close();
    });
  });

  group('kept forever', () {
    Future<void> withStorage(
      Storage<String, String> storage,
      DateTime at,
      Future<void> Function(ProviderContainer container) body,
    ) => withClock(Clock.fixed(at), () async {
      final container = ProviderContainer.test(
        overrides: [riverpodDatabaseStorageProvider.overrideWithValue(storage)],
      );
      await body(container);
      // Let persist() write before the container goes.
      await pumpEventQueue();
      container.dispose();
    });

    test('the module folder and the last-filed folder survive a cold start '
        'more than two days later', () async {
      final storage = Storage<String, String>.inMemory();
      final start = DateTime.utc(2026, 11, 1);

      await withStorage(storage, start, (container) async {
        container
            .read(bookmarkModuleFolderProvider(ModuleSurface.newTab).notifier)
            .pin('floccus_____');
        container
            .read(lastFiledBookmarkFolderProvider.notifier)
            .remember('work________');
      });

      await withStorage(storage, start.add(const Duration(days: 3)), (
        container,
      ) async {
        expect(
          container.read(bookmarkModuleFolderProvider(ModuleSurface.newTab)),
          'floccus_____',
        );
        expect(container.read(lastFiledBookmarkFolderProvider), 'work________');
        // Per surface: home kept its own default.
        expect(
          container.read(bookmarkModuleFolderProvider(ModuleSurface.home)),
          _mobile,
        );
      });

      final stored = await storage.read(
        bookmarkModuleFolderKey(ModuleSurface.newTab),
      );
      expect(stored?.expireAt, isNull);
    });
  });

  test('a folder loaded for the list carries its stored title, not a name '
      'made up for a root', () async {
    final folder = await repository.getFolder(_mobile);
    expect(folder, isA<BookmarkFolder>());
    expect(folder!.title, 'mobile');
  });
}
