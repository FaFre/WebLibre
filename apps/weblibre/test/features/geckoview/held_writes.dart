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

import 'package:drift/drift.dart';

/// Holds back, while [held] is set, each write that [matches], until [held]
/// completes: it runs then, and reads the rows it checks then. Only writes
/// made outside a transaction unless [inTransactions]: holding one back in a
/// transaction holds back every other statement with it. Also each read,
/// by its statement and arguments, that [reads] matches: a reader paused
/// between its reads.
class HeldWrites extends QueryInterceptor {
  final bool Function(String statement) matches;
  final bool inTransactions;
  final bool Function(String statement, List<Object?> args)? reads;

  HeldWrites(this.matches, {this.inTransactions = false, this.reads});

  /// The record that an open decided its tab's container, as
  /// `TabDao.recordOpensDecided` writes it once the tab's row carries its
  /// context.
  HeldWrites.decisions()
    : this(
        (sql) =>
            sql.contains('INSERT') && sql.contains('open_container_choice'),
      );

  /// The hand-over of a closed tab's hold (`TabDao.handOverClosedDecision`),
  /// which it makes in a transaction, holding the database meanwhile.
  HeldWrites.handOvers()
    : this(
        (sql) => sql.contains('SET container_id = NULL'),
        inTransactions: true,
      );

  Completer<void>? held;

  /// How many writes were held back so far.
  int heldBack = 0;

  Future<void> _wait(QueryExecutor executor, Iterable<String> statements) {
    final gate = held;
    if (gate == null ||
        (executor is TransactionExecutor && !inTransactions) ||
        !statements.any(matches)) {
      return Future.value();
    }
    heldBack++;
    return gate.future;
  }

  @override
  Future<int> runInsert(
    QueryExecutor executor,
    String statement,
    List<Object?> args,
  ) async {
    await _wait(executor, [statement]);
    return await super.runInsert(executor, statement, args);
  }

  @override
  Future<int> runUpdate(
    QueryExecutor executor,
    String statement,
    List<Object?> args,
  ) async {
    await _wait(executor, [statement]);
    return await super.runUpdate(executor, statement, args);
  }

  @override
  Future<List<Map<String, Object?>>> runSelect(
    QueryExecutor executor,
    String statement,
    List<Object?> args,
  ) async {
    final gate = held;
    if (gate != null &&
        (executor is! TransactionExecutor || inTransactions) &&
        (reads?.call(statement, args) ?? false)) {
      heldBack++;
      await gate.future;
    }
    return await super.runSelect(executor, statement, args);
  }

  @override
  Future<void> runBatched(
    QueryExecutor executor,
    BatchedStatements statements,
  ) async {
    await _wait(executor, statements.statements);
    return await super.runBatched(executor, statements);
  }
}
