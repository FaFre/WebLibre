# Shared routing fixtures

`routing_verdicts.json` is the one description of how a routing snapshot resolves
to an answer for a context. Three implementations read it:

- `android/src/main/kotlin/.../feature/RoutingResolution.kt`, which native uses to
  decide whether a Custom Tab / PWA launch can be served at all;
- `javascript/container_proxy/src/store/Store.ts`, which is what actually enforces
  the routing on every request;
- the app's `container_routing_snapshot.dart` (`effectiveRelationFor`,
  `effectiveDirectScopeFor`, `isContextKnown`), which routes the app's own
  traffic and decides when a pushed snapshot has caught up.

They are separate implementations because no side can ask another: native
has a persisted seed and a pushed snapshot to read before any extension exists,
the extension has no channel to ask native, and the app has to know what the
extension will do before it pushes. A launch decided by a *different* reading of
the same snapshot than the extension's is a launch that fails in a way nothing
predicted — a dead Custom Tab window — which is the bug class this fixture exists
to catch.

The test suites load this file and assert the same verdicts:

- `android/src/test/kotlin/.../startup/LaunchRoutingTest.kt` (`RoutingResolutionTest`)
- `javascript/container_proxy/test/unit/RoutingParity.test.ts`
- `apps/weblibre/test/features/proxy/domain/services/routing_parity_test.dart`

Gradle puts this directory on the unit-test classpath via `test.resources.srcDirs`;
the TypeScript and Dart suites read it by relative path. Add a case here rather
than to any suite, so a rule that changes on one side fails on the others.

Each case names the context, the snapshot and the `expected` verdict. Where the
snapshot decided the context, it also gives the effective relation
(`expectedRelation`, null for no relation anywhere) and the direct scope
(`expectedDirectScope`, null when not direct), which decide whether two contexts
count as the same one for a site assignment. The extension and the app check
those; native has no use for them. The app reads a null relation as `[]`: both
are a direct connection.

`UNKNOWN` is deliberately absent: it means "no snapshot", which the extension
expresses as an unready store rather than as a resolution, so the sides have
nothing to agree about. Each suite covers it on its own.

`UNKNOWN_ISOLATION` is a different case and is here: a snapshot is installed,
but it does not list the isolated (`iso1_`) context in `knownIsolationContexts`,
so it has not decided that context's membership, assignments or overrides. That
is neither direct nor the general route, whatever the relations say. A snapshot
that does not carry `knownIsolationContexts` at all knows no isolated context: it
is a seed filed before the field existed. Each suite covers that on its own.
