import { RoutingSnapshot, Store } from '../store/Store'

/** A message native sends over the `containerProxy` port. */
export interface NativeMessage {
  id: String | undefined
  action: 'applySnapshot' | 'healthcheck'
  args: any
}

/** Where the answers go: the native port. */
export interface NativeReplies {
  postMessage: (message: any) => void
}

/** The ids in [value], a list as it arrives; anything else names none. */
function idsFrom (value: unknown): string[] {
  return Array.isArray(value)
    ? (value as unknown[]).filter((id): id is string => typeof id === 'string')
    : []
}

/**
 * Coerces the snapshot as it arrives over the native port. Everything is
 * validated before it is applied: a malformed snapshot must leave the store in
 * its previous state (unready on a cold start) rather than half-applied.
 *
 * Every field the store reads is carried over here: one left out is a
 * snapshot that says less than native sent.
 */
export function parseSnapshot (args: any): RoutingSnapshot | undefined {
  if (args === null || typeof args !== 'object') return undefined
  if (typeof args.generation !== 'number') return undefined
  if (!Array.isArray(args.proxies)) return undefined

  const relations: { [key: string]: string[] } = {}
  for (const [contextId, proxyIds] of Object.entries(args.relations ?? {})) {
    if (!Array.isArray(proxyIds)) return undefined
    relations[contextId] = proxyIds as string[]
  }

  const strictContexts: { [key: string]: string[] } = {}
  for (const [contextId, baseContexts] of Object.entries(args.strictContexts ?? {})) {
    if (!Array.isArray(baseContexts)) return undefined
    strictContexts[contextId] = baseContexts as string[]
  }

  return {
    generation: args.generation,
    proxies: args.proxies,
    relations,
    directScopes: args.directScopes ?? {},
    siteAssignments: args.siteAssignments ?? {},
    strictContexts,
    // Only ever true when the sender says so, so a snapshot that predates
    // the flag — or one from an app push, which is never provisional — is
    // treated as the final word on routing.
    provisional: args.provisional === true,
    // Anything that is not a list of ids is no list of ids: an unparseable
    // value must leave every relation deciding for itself, not hold
    // requests for backends nobody named.
    awaitingProxies: idsFrom(args.awaitingProxies),
    // Likewise, a snapshot whose list is missing or unparseable knows no
    // isolated context: their requests wait for one that names them, and are
    // blocked if none does in time, rather than take a route decided without
    // them.
    knownIsolationContexts: idsFrom(args.knownIsolationContexts)
  }
}

/**
 * Handles one message from native: applies a routing snapshot to [store], or
 * answers a health check, replying on [port] either way.
 */
export function handleNativeMessage (store: Store, port: NativeReplies, raw: unknown): void {
  const message = raw as NativeMessage
  switch (message.action) {
    case 'applySnapshot': {
      const snapshot = parseSnapshot(message.args)
      if (snapshot === undefined) {
        console.error('invalid routing snapshot ' + JSON.stringify(message.args))
        port.postMessage({
          type: 'snapshotApplied',
          id: message.id,
          status: 'error',
          error: 'invalid routing snapshot'
        })
        break
      }

      store.applySnapshot(snapshot)
      console.log('applied routing snapshot generation ' + String(snapshot.generation))
      port.postMessage({
        type: 'snapshotApplied',
        id: message.id,
        status: 'success',
        result: snapshot.generation
      })
      break
    }
    case 'healthcheck':
      port.postMessage({
        type: 'healthcheck',
        id: message.id,
        status: 'success',
        result: true
      })
      break
  }
}
