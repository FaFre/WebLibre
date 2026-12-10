import { Store } from '../store/Store'
import BackgroundMain from './BackgroundMain'
import { handleNativeMessage } from './NativeMessages'

console.log('Background script started')

const store = new Store()

const port = browser.runtime.connectNative("containerProxy");
port.onMessage.addListener((raw: unknown): void => handleNativeMessage(store, port, raw));

const backgroundListener = new BackgroundMain({ store })
backgroundListener.run(browser, port)
