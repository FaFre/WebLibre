import BackgroundMain, { directConnection, emergencyBreak } from '../../src/background/BackgroundMain'
import { RoutingSnapshot, Store } from '../../src/store/Store'
import { ProxySettings } from '../../src/domain/ProxySettings'

import { expect } from 'chai'

/* eslint-disable @typescript-eslint/no-unused-expressions */

const chrome = require('sinon-chrome/extensions')

const tor = {
  id: 'tor',
  title: 'Tor',
  type: 'socks',
  host: '127.0.0.1',
  port: 9050,
  proxyDNS: true,
  doNotProxyLocal: true
}

function snapshot (overrides: Partial<RoutingSnapshot> = {}): RoutingSnapshot {
  return {
    generation: 1,
    proxies: [tor],
    relations: {},
    directScopes: {},
    siteAssignments: {},
    strictContexts: {},
    knownIsolationContexts: [],
    ...overrides
  }
}

function torProxy (): unknown {
  return ProxySettings.tryFromDao(tor)!.asProxyInfo()
}

const later = async (ms: number): Promise<void> => await new Promise(resolve => setTimeout(resolve, ms))

/**
 * An isolated context the live snapshot does not list is unknown: neither
 * direct nor the general route. Both request paths wait for a snapshot that
 * lists it, and block when none does in time (§1.2).
 */
describe('unknown isolated contexts', function () {
  const unknownContextWaitMs = 80
  let store: Store
  let backgroundMain: BackgroundMain

  beforeEach(() => {
    global.browser = chrome
    store = new Store()
    backgroundMain = new BackgroundMain({
      store,
      routingWaitMs: 200,
      proxyStartWaitMs: 200,
      unknownContextWaitMs
    })
  })

  afterEach(() => {
    chrome.flush()
    // @ts-expect-error
    delete global.browser
  })

  describe('onRequest', function () {
    const isolated = { cookieStoreId: 'firefox-container-iso1_a', url: 'https://example.com', tabId: -1 }

    it('routes a context once a snapshot names it through its proxy', async () => {
      store.applySnapshot(snapshot())
      const pending = backgroundMain.onRequest(isolated)
      await later(10)
      store.applySnapshot(snapshot({
        generation: 2,
        relations: { iso1_a: ['tor'] },
        knownIsolationContexts: ['iso1_a']
      }))

      expect(await pending).to.deep.equal([torProxy()])
    })

    it('does not give an unknown context the general direct route', async () => {
      store.applySnapshot(snapshot())
      const started = Date.now()

      expect(await backgroundMain.onRequest(isolated)).to.deep.equal([emergencyBreak])
      expect(Date.now() - started).to.be.at.least(unknownContextWaitMs - 5)
    })

    it('does not take an explicit route of a context it does not know', async () => {
      store.applySnapshot(snapshot({ relations: { iso1_a: [] } }))

      expect(await backgroundMain.onRequest(isolated)).to.deep.equal([emergencyBreak])
    })

    it('gives a known context in no container the general proxy', async () => {
      store.applySnapshot(snapshot({ relations: { general: ['tor'] }, knownIsolationContexts: ['iso1_a'] }))

      expect(await backgroundMain.onRequest(isolated)).to.deep.equal([torProxy()])
    })

    it('connects a known context directly when the general route is direct', async () => {
      store.applySnapshot(snapshot({ knownIsolationContexts: ['iso1_a'] }))

      expect(await backgroundMain.onRequest(isolated)).to.equal(directConnection)
    })

    it('connects a known context directly on its explicit direct route', async () => {
      store.applySnapshot(snapshot({
        relations: { general: ['tor'], iso1_a: [] },
        directScopes: { iso1_a: 'iso1_a' },
        knownIsolationContexts: ['iso1_a']
      }))

      expect(await backgroundMain.onRequest(isolated)).to.equal(directConnection)
    })

    it('does not start the wait again when a snapshot that still does not know it replaces the last', async () => {
      store.applySnapshot(snapshot())
      const started = Date.now()
      const pending = backgroundMain.onRequest(isolated)
      await later(unknownContextWaitMs / 2)
      store.applySnapshot(snapshot({ generation: 2 }))

      expect(await pending).to.deep.equal([emergencyBreak])
      expect(Date.now() - started).to.be.below(unknownContextWaitMs * 1.5)
    })

    it('starts the wait only once routing is live', async () => {
      store.applySnapshot({ ...snapshot(), provisional: true })
      const pending = backgroundMain.onRequest(isolated)
      // Longer than the unknown-context wait, spent on the seed.
      await later(unknownContextWaitMs + 20)
      store.applySnapshot(snapshot({ generation: 2 }))
      await later(10)
      store.applySnapshot(snapshot({
        generation: 3,
        relations: { iso1_a: ['tor'] },
        knownIsolationContexts: ['iso1_a']
      }))

      expect(await pending).to.deep.equal([torProxy()])
    })

    it('decides at once on a final seed that knows the context', async () => {
      store.applySnapshot(snapshot({ proxies: [], knownIsolationContexts: ['iso1_a'] }))

      expect(await backgroundMain.onRequest(isolated)).to.equal(directConnection)
    })

    it('judges the request by its own cookie store when its tab cannot be read', async () => {
      chrome.tabs.get.withArgs(4).rejects(new Error('No tab with id: 4'))
      store.applySnapshot(snapshot({ relations: { general: [] } }))

      expect(await backgroundMain.onRequest({ ...isolated, tabId: 4 })).to.deep.equal([emergencyBreak])
    })

    it('leaves contexts that are not isolated as they were', async () => {
      store.applySnapshot(snapshot({ relations: { work: ['tor'] } }))

      expect(await backgroundMain.onRequest({ ...isolated, cookieStoreId: 'firefox-container-work' }))
        .to.deep.equal([torProxy()])
      expect(await backgroundMain.onRequest({ ...isolated, cookieStoreId: 'firefox-default' }))
        .to.equal(directConnection)
    })
  })

  describe('onBeforeRequest', function () {
    let messages: any[]
    let port: browser.runtime.Port

    beforeEach(() => {
      messages = []
      port = { postMessage: (message: any) => messages.push(message) } as unknown as browser.runtime.Port
    })

    function tabIn (context: string): void {
      chrome.tabs.get.withArgs(7).resolves({
        id: 7,
        highlighted: true,
        url: 'about:blank',
        cookieStoreId: `firefox-container-${context}`
      })
    }

    /** A navigation of tab [ofTab.tabId], by default tab 7. */
    async function navigate (url: string, cookieStoreId?: string, ofTab: { tabId?: number } = { tabId: 7 }): Promise<browser.webRequest.BlockingResponse> {
      return await backgroundMain.onBeforeRequest({
        tabId: ofTab.tabId,
        frameId: 0,
        url,
        requestId: 'r1',
        cookieStoreId
      } as any, port)
    }

    // A strict container `work` whose site is assigned to it; its isolated
    // tab's context only gets the strict rule from the snapshot naming it.
    const strictWork = snapshot({
      generation: 2,
      relations: { work: ['tor'], iso1_a: ['tor'] },
      siteAssignments: { 'https://work.example': 'work' },
      strictContexts: { work: ['work'], iso1_a: ['work'] },
      knownIsolationContexts: ['iso1_a']
    })

    it('lets a strict context load its own site once the snapshot naming it lands', async () => {
      tabIn('iso1_a')
      store.applySnapshot(snapshot({ siteAssignments: { 'https://work.example': 'work' }, relations: { work: ['tor'] } }))
      const pending = navigate('https://work.example/')
      await later(10)
      store.applySnapshot(strictWork)

      expect(await pending).to.deep.equal({})
      expect(messages.map(m => m.result.blocked)).to.deep.equal([false])
    })

    it('blocks a site the strict context does not allow once the snapshot naming it lands', async () => {
      tabIn('iso1_a')
      store.applySnapshot(snapshot())
      const pending = navigate('https://elsewhere.example/')
      await later(10)
      store.applySnapshot(strictWork)

      expect(await pending).to.deep.equal({ cancel: true })
      expect(messages.map(m => m.result.strict)).to.deep.equal([true])
    })

    it('reopens nothing for a site assigned to its own container before the snapshot naming it lands', async () => {
      tabIn('iso1_a')
      // `work` is proxied, the isolated context not yet known: by the general
      // route it would be in another context than the site's.
      store.applySnapshot(snapshot({ relations: { work: ['tor'] }, siteAssignments: { 'https://work.example': 'work' } }))
      const pending = navigate('https://work.example/')
      await later(10)
      store.applySnapshot(snapshot({
        generation: 2,
        relations: { work: ['tor'], iso1_a: ['tor'] },
        siteAssignments: { 'https://work.example': 'work' },
        knownIsolationContexts: ['iso1_a']
      }))

      expect(await pending).to.deep.equal({})
      expect(messages.map(m => m.result.blocked)).to.deep.equal([false])
    })

    it('cancels without a report when no snapshot names the context in time', async () => {
      tabIn('iso1_a')
      store.applySnapshot(snapshot({ relations: { work: ['tor'] }, siteAssignments: { 'https://work.example': 'work' } }))

      expect(await navigate('https://work.example/')).to.deep.equal({ cancel: true })
      expect(messages).to.be.empty
    })

    it('judges a navigation by its own cookie store when its tab cannot be read, and reports nothing', async () => {
      chrome.tabs.get.withArgs(7).rejects(new Error('No tab with id: 7'))
      store.applySnapshot(strictWork)

      expect(await navigate('https://elsewhere.example/', 'firefox-container-iso1_a')).to.deep.equal({ cancel: true })
      expect(messages).to.be.empty
    })

    it('leaves a navigation of no tab outside an isolated context alone', async () => {
      store.applySnapshot(strictWork)

      expect(await navigate('https://elsewhere.example/', 'firefox-container-work', { tabId: -1 })).to.deep.equal({})
      expect(await navigate('https://elsewhere.example/', 'firefox-container-work', {})).to.deep.equal({})
      expect(chrome.tabs.get.called).to.equal(false)
    })

    // A tab the lookup did not find is still a tab: let through, its
    // navigation would load a site its container's strict rule refuses.
    it('judges a navigation of a tab that cannot be read by its own cookie store outside an isolated context too, and reports nothing', async () => {
      chrome.tabs.get.withArgs(7).rejects(new Error('No tab with id: 7'))
      store.applySnapshot(strictWork)

      expect(await navigate('https://elsewhere.example/', 'firefox-container-work')).to.deep.equal({ cancel: true })
      expect(messages).to.be.empty
    })

    it('reads a tab the lookup did not find again once the wait is over, and reports on it', async () => {
      chrome.tabs.get.withArgs(7).onFirstCall().rejects(new Error('No tab with id: 7'))
      chrome.tabs.get.withArgs(7).onSecondCall().resolves({
        id: 7,
        highlighted: true,
        url: 'about:blank',
        cookieStoreId: 'firefox-container-work'
      })
      // Nothing live yet: the navigation waits.
      const pending = navigate('https://elsewhere.example/', 'firefox-container-work')
      await later(10)
      store.applySnapshot(strictWork)

      expect(await pending).to.deep.equal({ cancel: true })
      expect(messages.map(m => m.result.strict)).to.deep.equal([true])
    })

    /** Tab 7 in [context], found only by the second lookup. */
    function tabFoundLate (context: string): void {
      chrome.tabs.get.withArgs(7).onFirstCall().rejects(new Error('No tab with id: 7'))
      chrome.tabs.get.withArgs(7).onSecondCall().resolves({
        id: 7,
        highlighted: true,
        url: 'about:blank',
        cookieStoreId: `firefox-container-${context}`
      })
    }

    // A request need not name its cookie store: judged by the general
    // context, a tab found only after the wait would load a site its own
    // container's strict rule refuses.
    it('judges a tab found only after the wait by its own cookie store, not the request\'s', async () => {
      tabFoundLate('work')
      const pending = navigate('https://elsewhere.example/')
      await later(10)
      store.applySnapshot(strictWork)

      expect(await pending).to.deep.equal({ cancel: true })
      expect(messages.map(m => m.result.strict)).to.deep.equal([true])
    })

    it('waits for the snapshot naming the isolated context of a tab found only after the wait', async () => {
      tabFoundLate('iso1_a')
      store.applySnapshot(snapshot({ relations: { work: ['tor'] }, siteAssignments: { 'https://work.example': 'work' } }))
      const pending = navigate('https://elsewhere.example/')
      await later(10)
      store.applySnapshot(strictWork)

      expect(await pending).to.deep.equal({ cancel: true })
      expect(messages.map(m => m.result.strict)).to.deep.equal([true])
    })

    it('does not hold a normal tab for a snapshot naming an isolated context', async () => {
      tabIn('work')
      store.applySnapshot(snapshot({ ...strictWork, knownIsolationContexts: [] }))

      expect(await navigate('https://elsewhere.example/')).to.deep.equal({ cancel: true })
      expect(messages.map(m => m.result.strict)).to.deep.equal([true])
    })
  })
})
