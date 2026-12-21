This alpha reworks bookmarks and checks your photos for hidden location and device details before a website receives them. It also closes several ways that tabs in containers, isolated tabs and proxied tabs could still reach the network outside their proxy, and makes Tor more stable. The Gecko engine moves from version 160 to 162.

**This is an alpha release. Back up important profiles before trying it.**

## Bookmarks, reworked

The bookmarks screen, the folder picker and the bookmark button were rebuilt.

- **Save a page in one tap.** The bookmark button (in the toolbar, as a gesture or keyboard shortcut, and in the Small Web bar) saves the page in the folder you used last, or in Mobile Bookmarks, and tells you where. **Edit** in that message opens the bookmark. For a page that is already bookmarked, the browser menu and the tab menu show **Edit Bookmark**.
- **Removing can be undone.** The same button on a bookmarked page removes its bookmark, with **Undo**. If the page is saved in several folders, for example by sync, you pick which copy to remove, or remove all of them after a confirmation.
- **A folder picker you can browse.** Moving bookmarks, choosing a folder in the editors, saving all tabs of a container and choosing the folder for the home page all use the same picker. Open folders, go up a level and create a new folder on the spot. Nothing can be saved at the very top, only inside a folder.
- **Work on many bookmarks at once.** Select all, then move, delete, open in background tabs, open in private tabs or copy the links. Deleting bookmarks can be undone, and if a bookmark's folder is gone by then, it comes back in Mobile Bookmarks. Deleting a folder, or a selection that includes one, asks first, says how many bookmarks go with it and cannot be undone. When only some of a selection could be moved or deleted, you are told how many.
- **Folders.** **Open All** opens every bookmark in a folder and its subfolders in background tabs, and asks first when that would be more than 10. **Move Contents Up** (formerly Flatten) empties a folder into the one above and offers to delete the emptied folder. The add button offers **Bookmark** or **Folder**.
- **A bookmark folder on your home page.** The new **Bookmark Folder** section shows one folder of your choice, separately for the home page and the new tab page, and subfolders open in place. It is off by default: turn it on where you arrange the sections of those pages.
- **Folders you opened stay open** when you come back to the list.
- **Fixes.** An exported HTML file now has the right dates, and Mobile Bookmarks and the Bookmarks Menu go back to their place when the file is imported again. A bookmark that sync or an import brought in with an address you cannot type here, such as a bookmarklet or an about: page, can be renamed or moved.

## Check images before a website gets them

Photos can carry hidden details: where and when they were taken, which phone took them, serial numbers and thumbnails of the uncropped picture.

- **Review before uploading.** When you pick JPEG or PNG images for a website, WebLibre checks them. With **Ask**, you see the review when it finds metadata or cannot check a file, and images with nothing to remove go through without a prompt. The review shows what it found. Choose **Remove metadata and continue**, **Use originals** or cancel. If some files cannot be cleaned, **Remove metadata and continue** leaves them out, and the review lists which ones. Cleaned images are renamed to a neutral name such as image.jpg and the picture itself is not recompressed. Removing metadata also drops the extra brightness of an Ultra HDR photo and the video attached to a motion photo, and the review says so. Images in other formats, such as HEIC or WebP, cannot be checked yet, and the review says that too. Videos and other files are never changed, and pasted images, dropped files and folder uploads are not checked. Android itself already blanks the location in some pickers, and the review tells you when it did.
- **Where it works.** In regular and private tabs, Custom Tabs, web apps and add-on pages.
- **Your choice.** Under **Settings > Privacy & Security > Image Metadata on Upload**, pick **Ask** (the default), **Remove Automatically** or **Off**. With **Remove Automatically** you are only asked when an image cannot be cleaned.

## Website icons

- **A setting for missing icons.** Bookmarks, history and search suggestions show the icon a site supplied when you visited it. For a site without a stored icon, **Settings > Privacy & Security > Website Icons** now lets you choose **Off**, **DuckDuckGo** or **From the Website**. Before, WebLibre always asked DuckDuckGo, with no way to turn it off. The new default is **Off**.
- **Fewer leaks around icons.** Icons of pages in containers, isolated tabs and private tabs are no longer requested over the connection and cookies of your regular tabs. Icons from private tabs are no longer stored. Deleting history now also deletes stored icons, and icons are no longer requested from Mozilla's server for popular sites.

## Containers, isolated tabs and proxies

Several things a container's tab did outside its proxy or its cookies now stay inside.

- **Downloads and saved images.** Save link, save image, sharing or copying an image, resumed or retried downloads and the install icon of a web app now go through the container's own proxy and cookies. Before, they connected directly and sent the cookies of your regular tabs. If the container's proxy is not running, saving and resuming fail instead of connecting directly, and a download in an isolated tab cannot be resumed once its context is no longer known.
- **Notifications and web apps.** Media notifications of container tabs show the tab's icon instead of fetching the artwork a page names, website notifications from a container have no icon, and a web app in a container no longer fetches its icon over the general connection. Its entry in the recent apps list now shows the page's icon instead of the one from its manifest. All of these used to connect directly.
- **Background workers of sites.** The service workers of a proxied container's sites, including one routed through Tor, now go through its proxy. Before, they connected directly.
- **Calls and video chats.** In a container with a proxy, WebRTC always uses the proxy, also from embedded frames and from pages shown from the cache.
- **Routing before loading.** A new isolated tab gets its route before its first request. If the connection cannot be set up within a few seconds, the tab does not open and says so, instead of loading without its proxy.
- **Permissions stay in their container.** A site's answers in one container or isolated tab are not seen by another. The site sheet shows the container's own answers, including ones given after the page loaded. An answer without **Remember** lasts only until WebLibre ends, and camera and microphone ask every time. Location answers given in containers before this update go back to **Ask** once, because earlier versions kept some of them without showing it.
- **Firefox account pages are off limits to add-ons.** Add-ons can no longer run scripts on the Firefox account and sync pages. Add-ons that Mozilla recommends are exempt, as in Firefox.
- **Clearing history clears more.** Deleting history now also clears the back and forward history of tabs that are not loaded and of tabs restored after a restart.
- **Clearing a container's data.** When tabs could not be reopened afterwards, or the engine is still deleting, you are told and can retry. Separate storage that an open web app or Custom Tab still uses is kept.

## Tor and proxies

- **Stopping Tor no longer crashes the app.** Stopping Tor could end the app, and a start after a stop could fail. WebLibre now keeps Tor loaded and only switches its network off, and a failed start leaves the Tor switch usable. A new exit country, entry country or bridge applies when you switch Tor off and on. Changing them while Tor runs still takes effect only after that.
- **No leftover notification.** Tor's notification and service no longer come back after you stopped it.
- **Pages reload by themselves.** When a page failed because Tor or its proxy was not running and you tap **Enable** in the question that appears, the page now loads as soon as the connection is up.
- **Updated parts.** Tor moves to 0.4.9.18, and the proxy engine (sing-box 1.14.8) and the transports for bridges are updated.

## Links, notifications and files from other apps

- **Tabs opened from other apps come to the front.** A link opened from another app, or a notification, used to open behind settings, history or the tab tray. Now WebLibre brings the browser forward. If a screen with unsaved work is open, it stays and a message tells you the tab opened.
- **The media notification opens its tab.** Tapping it now switches to the tab that plays the media.
- **Website notifications.** Fixed a case where the first tap on a website notification after WebLibre was closed opened the start page instead of the site. Each website notification is also posted on its own, so Android is less likely to bundle several into one. On Android 16 Android can still group them, and a tap on the group may only open WebLibre.
- **PDFs from other apps open,** including ones that arrive while WebLibre is still starting.
- **Tabs sent from your other devices open in the background.** A message says how many arrived and offers **Show**.
- **Custom Tabs.** A sign-in window opened by a page in a Custom Tab now loads once and can report back and close itself. Such windows also stay under the Custom Tab's container, with its cookies and proxy route, out of history when the container is excluded from it, and they follow the browser-wide desktop mode setting. Before, they opened outside the container and were recorded in history. A bookmark of a container that keeps pages out of history but has no cookie isolation now opens as a normal tab in that container when you choose a Custom Tab, because a Custom Tab could not keep it out of history there. A page that belongs to another container and cannot open in a Custom Tab says so and offers **Open in browser**. The launch and proxy waiting windows no longer mix German and English.
- **Passkeys and security keys.** Signing in or registering with a passkey on Android 13 and older, or with a security key on any version, could wait forever. It now completes, in tabs and in Custom Tabs.

## Frozen containers

- **Resume with one tap.** When a frozen container would refuse a new tab, for example one opened from a bookmark, a search result, a gesture or a tab menu, WebLibre now asks whether to resume the container and opens the tab afterwards (**Resume and open**). Moving a tab into or out of a frozen container asks the same (**Resume and move**). Before, it only told you to resume the container first.

## Stability and startup

- **No crash with very many container or isolated tabs.** The engine allows 40 content processes, and opening more tabs in containers or isolated tabs ended the app. Processes of the tabs that were idle the longest are now ended first, and such tabs load again when you select them. Tabs opened in the background from bookmarks (**Open All**, open selected) and tabs reopened after clearing a container's data now load when you first show them instead of all at once.
- **Tabs could come back wrong.** After swiping WebLibre away from the recent apps while a Custom Tab or web app was still open, an outdated save could overwrite your tabs: closed tabs returned and new ones were lost. Fixed.
- **Clear on exit runs at startup.** Containers set to clear their data on exit are now cleared as part of the startup cleanup, before the first tab opens, also after a session that ended without Quit. A link or notification that opens into such a container right at the start no longer sees the previous session's data. Quit waits up to 5 seconds for that clearing.
- **No blank tab after a container redirect.** When a site is assigned to a container and WebLibre replaced an empty tab to open it there, the new tab could stay blank. Fixed.
- **Engine settings on every start.** Your privacy and engine settings now also apply when WebLibre starts for a web app, a Custom Tab or a push message, not only when the full app opens. Changing bounce tracking protection applies at once instead of after a restart.
- **Downloads that break off.** A download whose connection drops and continues by itself is saved as one file instead of two pieces.

## Everyday fixes and polish

- **Gecko engine 162.** WebLibre moves from Gecko 160 to Gecko 162, including their changes and security fixes. Two site permissions are new: **Apps on This Device** and **Devices on Your Network**, which decide whether a website may connect to apps on your phone or to devices such as a router or printer. Gecko's built-in pages, such as about: pages, now appear in your language where they were English only.
- **Delete Browsing Data** starts from what you ticked last time, shows how many kinds of data will be deleted, and says so when some could not be deleted.
- **Tab type filter.** The chips that filter the tab view by regular, private and isolated tabs can be hidden with **Tab Type Filter in Tab View** under **Settings > Toolbar & Layout**, or with **Show Tab Type Filter** in the tab view's filter menu.
- **Messages over sheets.** Messages such as **Undo** or an error now appear above an open bottom sheet instead of behind it.
- **Tab selection.** A tab you picked from the tab list no longer jumps back to the previous tab.
- **Split view** remembers its pair of tabs after a restart.
- **Address bar.** Its height is right at larger font sizes on Android 14 and later, and when it opens. The history search field takes focus when it opens.
- **Safe Browsing switches removed.** The two switches under Privacy & Security did nothing, because WebLibre's engine has no Safe Browsing lists to check against. They are gone.

## Upgrading from v0.50.0-alpha-7

- **Android's own backup no longer includes WebLibre.** Profiles hold cookies, history and tabs, so Google backup and phone-to-phone transfer skip them. To move or keep your data, use WebLibre's profile backup.
- **Website Icons is Off.** WebLibre empties its stored icons once, so bookmarks and history show a letter until you visit a site again. Choose **DuckDuckGo** or **From the Website** if you want missing icons looked up.
- **Location answers in containers** go back to **Ask** once.
