import 'dart:async';
import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:flutter_mozilla_components/flutter_mozilla_components.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:weblibre/data/database/functions/lexo_rank_functions.dart';
import 'package:weblibre/data/database/functions/url_functions.dart';
import 'package:weblibre/features/geckoview/domain/entities/tab_close_result.dart';
import 'package:weblibre/features/geckoview/features/browser/domain/services/browser_data.dart';
import 'package:weblibre/features/geckoview/features/tabs/data/database/database.dart';
import 'package:weblibre/features/geckoview/features/tabs/data/providers.dart';
import 'package:weblibre/features/geckoview/features/tabs/domain/entities/container_freeze.dart';
import 'package:weblibre/features/geckoview/features/tabs/domain/services/container_membership_gate.dart';
import 'package:weblibre/features/user/data/database/database.dart';
import 'package:weblibre/features/user/data/models/general_settings.dart';
import 'package:weblibre/features/user/data/providers.dart';

class _FakeGeckoDeleteBrowserDataService extends GeckoDeleteBrowserDataService {
  final clearedContexts = <String>[];

  final deleted = <String>[];

  @override
  Future<void> deleteBrowsingHistory() {
    deleted.add('history');
    return Future.error(Exception('simulated native failure for history'));
  }

  @override
  Future<void> deleteCookiesAndSiteData() async => deleted.add('cookies');

  @override
  Future<void> deleteCachedFiles() async => deleted.add('cache');

  /// Contexts for which [clearDataForContext] should throw (simulating a native
  /// failure), so we can assert one failure doesn't block the remaining ones.
  final failingContexts = <String>{};

  /// Contexts whose clear Gecko has not confirmed yet: it completes with the
  /// completer.
  final pendingContexts = <String, Completer<void>>{};

  @override
  Future<void> clearDataForContext(String contextId) async {
    clearedContexts.add(contextId);
    if (pendingContexts[contextId] case final pending?) await pending.future;
    if (failingContexts.contains(contextId)) {
      throw Exception('simulated native failure for $contextId');
    }
  }

  /// Gecko's answers to [waitUntilContextClearsSettled], one per call in
  /// turn; past the last, that every clear ended.
  final settleAnswers = <Future<void> Function()>[];
  int settleCalls = 0;

  @override
  Future<void> waitUntilContextClearsSettled(List<String> contextIds) {
    final call = settleCalls++;
    return call < settleAnswers.length ? settleAnswers[call]() : Future.value();
  }
}

void main() {
  group("BrowserDataService.clearContainerStorage holds the container's "
      'storage', () {
    late _FakeGeckoDeleteBrowserDataService gecko;
    late ProviderContainer container;

    setUp(() {
      gecko = _FakeGeckoDeleteBrowserDataService();
      container = ProviderContainer.test(
        overrides: [
          browserDataServiceProvider.overrideWith(
            () => BrowserDataService(service: gecko),
          ),
          containerClearTimeoutsProvider.overrideWithValue((
            settleWait: const Duration(milliseconds: 50),
            settleRetry: const Duration(milliseconds: 10),
          )),
        ],
      );
    });

    BrowserDataService service() =>
        container.read(browserDataServiceProvider.notifier);
    ContainerMembershipGate gate() =>
        container.read(containerMembershipGateProvider.notifier);

    /// What an open into [containerId] asked for meets.
    Future<Object?> openInto(String containerId) => gate()
        .whileChanging(
          [containerId],
          () async => null,
          refusedWhileClearing: true,
        )
        .then<Object?>((_) => 'opened', onError: (Object error) => error);

    test('from before its clears start until Gecko confirms them: an open '
        'meanwhile is refused', () async {
      final confirming = Completer<void>();
      gecko.pendingContexts['ctx-work'] = confirming;

      final clearing = service().clearContainerStorage('work', [
        'ctx-work',
        'iso1_g',
      ]);
      await pumpEventQueue();

      expect(gate().isClearing('work'), isTrue);
      expect(gate().clearOf('iso1_g'), (containerId: 'work'));
      expect(await openInto('work'), isA<ContainerStorageClearingException>());
      expect(await openInto('home'), 'opened');

      confirming.complete();
      await clearing;

      expect(gate().isClearing('work'), isFalse);
      expect(gate().clearOf('iso1_g'), isNull);
      expect(await openInto('work'), 'opened');
    });

    test(
      'starting only once the opens let in before it are done: none runs '
      'alongside, a new one is refused meanwhile, and one elsewhere goes on',
      () async {
        final opening = Completer<void>();
        final open = gate().whileChanging(
          ['work'],
          () => opening.future,
          refusedWhileClearing: true,
        );
        // Let in.
        await pumpEventQueue();

        final clearing = service().clearContainerStorage('work', ['ctx-work']);
        await pumpEventQueue();
        expect(gecko.clearedContexts, isEmpty);
        expect(
          await openInto('work'),
          isA<ContainerStorageClearingException>(),
        );
        expect(await openInto('home'), 'opened');

        opening.complete();
        await open;
        await clearing;
        expect(gecko.clearedContexts, ['ctx-work']);
        expect(gate().isClearing('work'), isFalse);
      },
    );

    test('starting only once an undo under way is done, whose containers are '
        'known only after it', () async {
      final undoing = Completer<void>();
      final undo = gate().whileChangingAnywhere(() => undoing.future);

      final clearing = service().clearContainerStorage('work', ['ctx-work']);
      await pumpEventQueue();
      expect(gecko.clearedContexts, isEmpty);

      undoing.complete();
      await undo;
      await clearing;
      expect(gecko.clearedContexts, ['ctx-work']);
    });

    test(
      'a change waiting for the recovery is refused by a deletion that '
      'started meanwhile: it checks and reserves only after every wait',
      () async {
        final running =
            Completer<List<({String contextId, String? containerId})>>();
        gate().recoverClears(() => running.future, settled: (_) async {});
        var changed = false;
        final change = gate()
            .whileChanging(
              ['work'],
              () async => changed = true,
              refusedWhileClearing: true,
            )
            .then<Object?>((_) => 'changed', onError: (Object error) => error);
        await pumpEventQueue();

        final deleting = Completer<void>();
        final deletion = gate().whileDeleting('work', () => deleting.future);
        await pumpEventQueue();
        running.complete(const []);

        expect(await change, isA<ContainerBeingDeletedException>());
        expect(changed, isFalse);
        deleting.complete();
        await deletion;
      },
    );

    test('by storage: a tab carrying a context a clear deletes into another '
        'container, or into none, is refused, and so is one into storage a '
        'recovered clear knows no container of', () async {
      final release = await gate().holdClearing('work', ['ctx-work', 'iso1_g']);
      addTearDown(release);
      gate().recoverClears(
        () async => [(contextId: 'iso1_orphan', containerId: null)],
        settled: (_) => Completer<void>().future,
      );

      Future<Object?> openRunningIn(String? containerId, String contextId) =>
          gate()
              .whileChanging(
                [containerId],
                () async => null,
                refusedWhileClearing: true,
                contextIds: [contextId],
              )
              .then<Object?>((_) => 'opened', onError: (Object error) => error);

      expect(
        await openRunningIn('home', 'iso1_g'),
        isA<ContainerStorageClearingException>().having(
          (refusal) => refusal.containerId,
          'containerId',
          'work',
        ),
      );
      expect(
        await openRunningIn(null, 'iso1_g'),
        isA<ContainerStorageClearingException>(),
      );
      expect(
        await openRunningIn(null, 'iso1_orphan'),
        isA<ContainerStorageClearingException>().having(
          (refusal) => refusal.containerId,
          'containerId',
          isNull,
        ),
      );
      expect(await openRunningIn('home', 'iso1_other'), 'opened');
    });

    test('starting only once a change that brings a tab into one of its '
        'contexts from elsewhere is done', () async {
      final opening = Completer<void>();
      final open = gate().whileChanging(
        ['home'],
        () => opening.future,
        refusedWhileClearing: true,
        contextIds: ['iso1_g'],
      );
      await pumpEventQueue();

      var held = false;
      final holding = gate().holdClearing('work', ['ctx-work', 'iso1_g']).then((
        release,
      ) {
        held = true;
        return release;
      });
      await pumpEventQueue();
      expect(held, isFalse);

      opening.complete();
      await open;
      (await holding)();
      expect(held, isTrue);
    });

    test('letting a change made inside one it waits for go on under that '
        "one's reservation: a move's reopen of the tab it closed is not "
        'refused, and the clear starts after the move, while an open from '
        'outside is refused', () async {
      final closed = Completer<void>();
      final steps = <String>[];
      // A move from home into work, which closes the tab and opens its
      // replacement in work.
      final move = gate().whileChanging(['home', 'work'], () async {
        await closed.future;
        await gate().whileChanging(
          ['work'],
          () async => steps.add('reopened'),
          refusedWhileClearing: true,
          contextIds: ['ctx-work'],
        );
        steps.add('moved');
      }, refusedWhileClearing: true);
      await pumpEventQueue();

      final clear = gate().holdClearing('work', ['ctx-work']).then((release) {
        steps.add('clear started');
        release();
      });
      await pumpEventQueue();
      expect(await openInto('work'), isA<ContainerStorageClearingException>());

      closed.complete();
      await move;
      await clear;
      expect(steps, ['reopened', 'moved', 'clear started']);
    });

    test('refusing a change made inside another one that the clear does not '
        'wait for', () async {
      final release = await gate().holdClearing('work', ['ctx-work']);
      addTearDown(release);

      // A change of home only: the clear of work does not wait for it.
      final inside = await gate().whileChanging(
        ['home'],
        () => openInto('work'),
        refusedWhileClearing: true,
      );

      expect(inside, isA<ContainerStorageClearingException>());
    });

    test('refusing what a change it waited for started once that change '
        'ended: the clear runs by then', () async {
      final closed = Completer<void>();
      Future<Object?>? later;
      final move = gate().whileChanging(['work'], () async {
        await closed.future;
        // Started inside, run after the move ended.
        later = Future<void>.delayed(
          const Duration(milliseconds: 5),
        ).then((_) => openInto('work'));
      }, refusedWhileClearing: true);
      await pumpEventQueue();
      final holding = gate().holdClearing('work', ['ctx-work']);
      await pumpEventQueue();

      closed.complete();
      await move;
      final release = await holding;
      addTearDown(release);

      expect(await later, isA<ContainerStorageClearingException>());
    });

    test('asking again for the clears a replaced Dart run left running when '
        'the read fails, changes waiting all the while', () async {
      var reads = 0;
      gate().recoverClears(
        () async {
          if (++reads == 1) throw StateError('channel not up');
          return [(contextId: 'ctx-work', containerId: 'work')];
        },
        settled: (_) => Completer<void>().future,
        retryDelay: const Duration(milliseconds: 10),
      );

      expect(await openInto('work'), isA<ContainerStorageClearingException>());
      expect(reads, 2);
    });

    // S4 (pre-ship run 2026-12-10): read before native's API was up, the
    // first read failed at every start, and the waits sat out the retry.
    test('asking for the clears a replaced Dart run left running only once '
        'native can answer, changes waiting until then', () async {
      final readable = Completer<void>();
      var reads = 0;
      gate().recoverClears(
        () async {
          reads++;
          return [(contextId: 'ctx-work', containerId: 'work')];
        },
        settled: (_) => Completer<void>().future,
        readable: readable.future,
      );

      Object? first;
      final waiting = openInto('work').then((result) => first = result);
      await pumpEventQueue();
      expect(reads, 0);
      expect(first, isNull);

      readable.complete();
      await waiting;
      expect(reads, 1);
      expect(first, isA<ContainerStorageClearingException>());
    });

    test(
      'one "Clear data" of a container at a time, from close to reopen',
      () async {
        final first = Completer<void>();
        final running = gate().whileClearingContainer(
          'work',
          () => first.future,
        );
        await pumpEventQueue();

        await expectLater(
          gate().whileClearingContainer('work', () async {}),
          throwsA(isA<ContainerStorageClearingException>()),
        );
        await gate().whileClearingContainer('home', () async {});

        first.complete();
        await running;
        await gate().whileClearingContainer('work', () async {});
      },
    );

    test('taking over the clears a Dart run this one replaced left running: '
        'changes into their storage wait until they are known, and are '
        'refused until Gecko confirms them', () async {
      final running =
          Completer<List<({String contextId, String? containerId})>>();
      final ended = Completer<void>();
      gate().recoverClears(() => running.future, settled: (_) => ended.future);

      Object? first;
      final waiting = openInto('work').then((result) => first = result);
      await pumpEventQueue();
      expect(first, isNull);

      running.complete([
        (contextId: 'ctx-work', containerId: 'work'),
        (contextId: 'iso1_orphan', containerId: null),
      ]);
      await waiting;
      expect(first, isA<ContainerStorageClearingException>());
      expect(gate().clearOf('iso1_orphan'), (containerId: null));
      expect(await openInto('home'), 'opened');

      ended.complete();
      await pumpEventQueue();
      expect(await openInto('work'), 'opened');
      expect(gate().clearOf('iso1_orphan'), isNull);
    });

    test('while Gecko cannot say whether a clear that failed ended: pending, '
        'and held until it says so', () async {
      gecko.failingContexts.add('ctx-work');
      final ended = Completer<void>();
      gecko.settleAnswers.addAll([
        () => Future.error(Exception('lost')),
        () => ended.future,
      ]);

      await expectLater(
        service().clearContainerStorage('work', ['ctx-work']),
        throwsA(isA<ContainerDataClearPendingException>()),
      );
      // Asked again after the failed answer, which may come after the bound
      // when the machine is busy: held all the while.
      while (gecko.settleCalls < 2) {
        expect(gate().isClearing('work'), isTrue);
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
      expect(gate().isClearing('work'), isTrue);
      expect(await openInto('work'), isA<ContainerStorageClearingException>());

      ended.complete();
      await pumpEventQueue();

      expect(gate().isClearing('work'), isFalse);
    });

    test('past its bound: pending, and held until Gecko confirms', () async {
      gecko.failingContexts.add('ctx-work');
      final ended = Completer<void>();
      gecko.settleAnswers.add(() => ended.future);

      await expectLater(
        service().clearContainerStorage('work', ['ctx-work']),
        throwsA(isA<ContainerDataClearPendingException>()),
      );
      expect(gate().isClearing('work'), isTrue);

      ended.complete();
      await pumpEventQueue();

      expect(gate().isClearing('work'), isFalse);
    });

    test('a clear that failed and that Gecko confirms ended in time is '
        'reported, and lets the storage go', () async {
      gecko.failingContexts.add('ctx-work');

      await expectLater(
        service().clearContainerStorage('work', ['ctx-work']),
        throwsA(
          isA<Exception>().having(
            (error) => error,
            'error',
            isNot(isA<ContainerDataClearPendingException>()),
          ),
        ),
      );
      expect(gate().isClearing('work'), isFalse);
    });
  });

  group('BrowserDataService.clearContainerDataOnEngineStart', () {
    test('clears only once per app start', () async {
      final gecko = _FakeGeckoDeleteBrowserDataService();
      final service = BrowserDataService(service: gecko);

      await service.clearContainerDataOnEngineStart(['ctx-1']);
      await service.clearContainerDataOnEngineStart(['ctx-2']);

      expect(gecko.clearedContexts, ['ctx-1']);
    });

    test(
      'empty context list neither clears nor consumes the one-shot run',
      () async {
        final gecko = _FakeGeckoDeleteBrowserDataService();
        final service = BrowserDataService(service: gecko);

        await service.clearContainerDataOnEngineStart(const []);
        expect(gecko.clearedContexts, isEmpty);

        await service.clearContainerDataOnEngineStart(['ctx-1']);
        expect(gecko.clearedContexts, ['ctx-1']);
      },
    );

    test(
      'a single failing context does not block the remaining ones',
      () async {
        final gecko = _FakeGeckoDeleteBrowserDataService()
          ..failingContexts.add('ctx-2');
        final service = BrowserDataService(service: gecko);

        await service.clearContainerDataOnEngineStart([
          'ctx-1',
          'ctx-2',
          'ctx-3',
        ]);

        // ctx-2 threw, but ctx-1 and ctx-3 were still attempted.
        expect(gecko.clearedContexts, ['ctx-1', 'ctx-2', 'ctx-3']);
      },
    );
  });

  group('BrowserDataService.clearContainerData (explicit Quit)', () {
    test('is not gated by the one-shot startup guard', () async {
      final gecko = _FakeGeckoDeleteBrowserDataService();
      final service = BrowserDataService(service: gecko);

      // Consume the startup one-shot guard first.
      await service.clearContainerDataOnEngineStart(['startup']);
      // Explicit Quit cleanup must still run afterwards.
      await service.clearContainerData(['ctx-1', 'ctx-2']);

      expect(gecko.clearedContexts, ['startup', 'ctx-1', 'ctx-2']);
    });

    test('clears the contexts at the same time, so one Gecko has not '
        'confirmed holds up no other', () async {
      final pending = Completer<void>();
      final gecko = _FakeGeckoDeleteBrowserDataService()
        ..pendingContexts['ctx-1'] = pending;
      final service = BrowserDataService(service: gecko);

      var done = false;
      final clearing = service
          .clearContainerData(['ctx-1', 'ctx-2'])
          .then((_) => done = true);
      await pumpEventQueue();

      expect(gecko.clearedContexts, ['ctx-1', 'ctx-2']);
      expect(done, isFalse);

      pending.complete();
      await clearing;
      expect(done, isTrue);
    });

    test('logs and skips a failing context, clearing the rest', () async {
      final gecko = _FakeGeckoDeleteBrowserDataService()
        ..failingContexts.add('ctx-1');
      final service = BrowserDataService(service: gecko);

      await service.clearContainerData(['ctx-1', 'ctx-2']);

      expect(gecko.clearedContexts, ['ctx-1', 'ctx-2']);
    });
  });

  group('BrowserDataService.deleteData', () {
    late TabDatabase db;
    late UserDatabase userDb;
    late ProviderContainer container;
    late _FakeGeckoDeleteBrowserDataService gecko;

    setUp(() {
      db = TabDatabase(
        NativeDatabase.memory(
          setup: (database) {
            registerLexorankFunctions(database);
            registerUrlFunctions(database);
          },
        ),
      );
      userDb = UserDatabase(
        NativeDatabase.memory(setup: registerLexorankFunctions),
      );
      gecko = _FakeGeckoDeleteBrowserDataService();
      container = ProviderContainer(
        overrides: [
          tabDatabaseProvider.overrideWith((ref) => db),
          userDatabaseProvider.overrideWith((ref) => userDb),
          browserDataServiceProvider.overrideWith(
            () => BrowserDataService(service: gecko),
          ),
        ],
      );
    });

    tearDown(() async {
      container.dispose();
      await db.close();
      await userDb.close();
    });

    BrowserDataService service() =>
        container.read(browserDataServiceProvider.notifier);

    test('a failing type does not skip the ones after it', () async {
      // On Quit, history failing used to keep the cookies and the cache.
      await expectLater(
        service().deleteData({
          DeleteBrowsingDataType.history,
          DeleteBrowsingDataType.cookies,
          DeleteBrowsingDataType.cache,
        }),
        throwsException,
      );

      expect(gecko.deleted, ['history', 'cookies', 'cache']);
    });

    test('the local history records go even when the engine fails', () async {
      await db.customStatement(
        'INSERT INTO container (id, color, order_key, is_pinned, metadata) '
        "VALUES ('work', 0, 'work', 0, '{}')",
      );
      await db.visitContainerDao.insertRelation(
        rawUrl: 'https://a.example/',
        urlCanonical: 'https://a.example/',
        visitTime: 1,
        containerId: 'work',
      );
      await db.customStatement(
        'INSERT INTO history (url_canonical, url_host, observed_at) '
        "VALUES ('https://a.example/', 'a.example', 0)",
      );
      await db.customStatement(
        'INSERT INTO closed_tab_container (tab_id, container_id, closed_at) '
        "VALUES ('closed', 'work', 0)",
      );
      await userDb.cacheDao.cacheIcon(
        'https://a.example',
        Uint8List.fromList([1, 2, 3]),
      );

      await expectLater(
        service().deleteDataType(DeleteBrowsingDataType.history),
        throwsException,
      );

      // The indexed page contents are history too.
      expect(await db.historyDao.countRows(), 0);
      expect(await db.visitContainerDao.relationsForContainer('work'), isEmpty);
      expect(await db.tabDao.closedTabContainers(['closed']), isEmpty);
      // Each stored icon names a visited site (#739).
      expect(await userDb.select(userDb.iconCache).get(), isEmpty);
    });
  });
}
