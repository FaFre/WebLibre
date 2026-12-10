import BackgroundMain from '../../src/background/BackgroundMain'
import { RoutingSnapshot, Store } from '../../src/store/Store'

import { expect } from 'chai'

/* eslint-disable @typescript-eslint/no-unused-expressions */

const chrome = require('sinon-chrome/extensions')

function snapshot (overrides: Partial<RoutingSnapshot> = {}): RoutingSnapshot {
  return {
    generation: 1,
    proxies: [],
    // Two containers that route apart, so a site assigned to one is cancelled
    // in the other and reopened there.
    relations: { work: ['proxy-a'], shop: ['proxy-b'] },
    directScopes: {},
    siteAssignments: {},
    strictContexts: {},
    knownIsolationContexts: [],
    ...overrides
  }
}

const later = async (ms: number): Promise<void> => await new Promise(resolve => setTimeout(resolve, ms))

/** Whether [promise] has settled after the turns [ms] gives it. */
async function settledWithin (promise: Promise<unknown>, ms: number): Promise<boolean> {
  let settled = false
  promise.then(() => { settled = true }, () => { settled = true })
  await later(ms)
  return settled
}

/**
 * A normal tab's navigation is judged by the site assignments and strict
 * rules of authoritative routing: the live snapshot the app pushed, or a final
 * seed no push will follow. Not by a provisional seed, last run's routing the
 * app has not confirmed, nor by an empty store. Until then it waits, as the
 * proxy request does, and is cancelled without a report if routing never
 * comes.
 */
describe('the routing a navigation is judged by', function () {
  const routingWaitMs = 150
  let store: Store
  let backgroundMain: BackgroundMain
  let messages: any[]
  let port: browser.runtime.Port

  beforeEach(() => {
    global.browser = chrome
    store = new Store()
    backgroundMain = new BackgroundMain({
      store,
      routingWaitMs,
      proxyStartWaitMs: 200,
      unknownContextWaitMs: 80
    })
    messages = []
    port = { postMessage: (message: any) => messages.push(message) } as unknown as browser.runtime.Port
  })

  afterEach(() => {
    chrome.flush()
    // @ts-expect-error
    delete global.browser
  })

  function tabIn (cookieStoreId: string, highlighted = true): void {
    chrome.tabs.get.withArgs(7).resolves({
      id: 7,
      highlighted,
      url: 'about:blank',
      cookieStoreId
    })
  }

  async function navigate (url: string): Promise<browser.webRequest.BlockingResponse> {
    return await backgroundMain.onBeforeRequest({
      tabId: 7,
      frameId: 0,
      url,
      requestId: 'r1'
    } as any, port)
  }

  it('decides nothing on a provisional seed, and lets live routing decide', async () => {
    tabIn('firefox-container-shop')
    // Last run's routing assigned the site to `work`: it would be cancelled
    // here and reopened there.
    store.applySnapshot(snapshot({
      provisional: true,
      siteAssignments: { 'https://work.example': 'work' }
    }))

    const pending = navigate('https://work.example/')
    expect(await settledWithin(pending, 20)).to.be.false
    expect(messages).to.be.empty

    // The user has since removed the assignment.
    store.applySnapshot(snapshot({ generation: 2 }))

    expect(await pending).to.deep.equal({})
    expect(messages).to.be.empty
  })

  it("does not let a provisional seed's strict rule block a site live routing allows", async () => {
    tabIn('firefox-container-work')
    store.applySnapshot(snapshot({ provisional: true, strictContexts: { work: ['work'] } }))

    const pending = navigate('https://elsewhere.example/')
    expect(await settledWithin(pending, 20)).to.be.false

    store.applySnapshot(snapshot({ generation: 2 }))

    expect(await pending).to.deep.equal({})
    expect(messages).to.be.empty
  })

  it('applies the strict rule live routing brings', async () => {
    tabIn('firefox-container-work')
    store.applySnapshot(snapshot({ provisional: true }))

    const pending = navigate('https://elsewhere.example/')
    expect(await settledWithin(pending, 20)).to.be.false

    store.applySnapshot(snapshot({ generation: 2, strictContexts: { work: ['work'] } }))

    expect(await pending).to.deep.equal({ cancel: true })
    expect(messages.map(m => m.result.strict)).to.deep.equal([true])
  })

  it('waits for routing in an empty store, the general context included', async () => {
    tabIn('firefox-default')

    const pending = navigate('https://work.example/')
    expect(await settledWithin(pending, 20)).to.be.false

    store.applySnapshot(snapshot({ siteAssignments: { 'https://work.example': 'work' } }))

    expect(await pending).to.deep.equal({ cancel: true })
    expect(messages.map(m => m.result.blocked)).to.deep.equal([true])
  })

  it('cancels without a report when live routing never comes', async () => {
    tabIn('firefox-container-shop')
    store.applySnapshot(snapshot({
      provisional: true,
      siteAssignments: { 'https://work.example': 'work' }
    }))

    const started = Date.now()
    expect(await navigate('https://work.example/')).to.deep.equal({ cancel: true })
    expect(Date.now() - started).to.be.at.least(routingWaitMs - 10)
    expect(messages).to.be.empty
  })

  it('decides at once on a final seed, which no push will follow', async () => {
    tabIn('firefox-container-shop', false)
    // A seed installed in a process with no app half: not provisional.
    store.applySnapshot(snapshot({ siteAssignments: { 'https://work.example': 'work' } }))

    const pending = navigate('https://work.example/')
    expect(await settledWithin(pending, 5)).to.be.true

    expect(await pending).to.deep.equal({ cancel: true })
    expect(messages.map(m => m.result.blocked)).to.deep.equal([true])
  })

  it('judges by the tab as it is once the wait is over', async () => {
    tabIn('firefox-container-work', false)
    store.applySnapshot(snapshot({ provisional: true }))

    const pending = navigate('https://work.example/')
    await later(10)
    // The user switched to the tab meanwhile.
    tabIn('firefox-container-work', true)
    store.applySnapshot(snapshot({ generation: 2, siteAssignments: { 'https://work.example': 'work' } }))

    expect(await pending).to.deep.equal({})
    expect(messages).to.have.length(1)
    expect(messages[0].result).to.include({ highlighted: true, blocked: false })
  })

  it('leaves a private tab to load at once, as it always did', async () => {
    tabIn('firefox-private')

    const pending = navigate('https://work.example/')
    expect(await settledWithin(pending, 5)).to.be.true
    expect(await pending).to.deep.equal({})
  })

  it('leaves subframes alone', async () => {
    tabIn('firefox-container-work')

    const response = await backgroundMain.onBeforeRequest({
      tabId: 7,
      frameId: 3,
      url: 'https://elsewhere.example/',
      requestId: 'r2'
    } as any, port)

    expect(response).to.deep.equal({})
  })
})
