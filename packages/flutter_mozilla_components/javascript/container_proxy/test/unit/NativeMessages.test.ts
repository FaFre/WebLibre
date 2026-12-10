import BackgroundMain, { directConnection } from '../../src/background/BackgroundMain'
import { handleNativeMessage } from '../../src/background/NativeMessages'
import { Store } from '../../src/store/Store'

import { expect } from 'chai'

/* eslint-disable @typescript-eslint/no-unused-expressions */

const chrome = require('sinon-chrome/extensions')

/**
 * Snapshots as native sends them over the port: what the store holds is what
 * the handler carried over from the message.
 */
describe('native messages', function () {
  let store: Store
  let replies: any[]

  beforeEach(() => {
    global.browser = chrome
    store = new Store()
    replies = []
  })

  afterEach(() => {
    chrome.flush()
    // @ts-expect-error
    delete global.browser
  })

  function applySnapshot (args: any): void {
    handleNativeMessage(store, { postMessage: (message: any) => replies.push(message) }, {
      id: 'm1',
      action: 'applySnapshot',
      args
    })
  }

  function snapshot (overrides: any = {}): any {
    return {
      generation: 3,
      proxies: [],
      relations: {},
      directScopes: {},
      siteAssignments: {},
      strictContexts: {},
      ...overrides
    }
  }

  it('carries the isolated contexts a snapshot knows into the store', async () => {
    const backgroundMain = new BackgroundMain({ store, unknownContextWaitMs: 100 })

    applySnapshot(snapshot({ knownIsolationContexts: ['iso1_a'] }))

    expect(replies).to.deep.equal([{ type: 'snapshotApplied', id: 'm1', status: 'success', result: 3 }])
    expect(store.isContextKnown('iso1_a')).to.be.true
    expect(store.isContextKnown('iso1_b')).to.be.false
    // Routed at once, by the general route it takes in no container.
    expect(await backgroundMain.onRequest({
      cookieStoreId: 'firefox-container-iso1_a',
      url: 'https://example.com',
      tabId: -1
    })).to.equal(directConnection)
  })

  it('knows no isolated context from a list that is missing or not of ids', () => {
    applySnapshot(snapshot())
    expect(store.isContextKnown('iso1_a')).to.be.false

    applySnapshot(snapshot({ generation: 4, knownIsolationContexts: 'iso1_a' }))
    expect(store.isContextKnown('iso1_a')).to.be.false

    applySnapshot(snapshot({ generation: 5, knownIsolationContexts: [7, 'iso1_b'] }))
    expect(store.isContextKnown('iso1_b')).to.be.true
    expect(replies.map(reply => reply.status)).to.deep.equal(['success', 'success', 'success'])
  })
})
