This alpha lets you put bookmarks in your own order, choose the buttons in the search bar, and set language, theme and more privacy options when you set up WebLibre. The Back button now closes what is open on a screen before it leaves the screen, and bookmarks opened from an isolated tab stay on that tab's proxy.

**This is an alpha release. Back up important profiles before trying it.**

## Bookmarks

- **Your own order.** Long-press bookmarks or folders to select them, then drag them by the handle that appears on the row. Everything you selected moves together. This works within one folder, while the list is sorted by **Default** and neither the search nor **Folders Only** is on.
- **Bookmark Folder section.** The section on the home and new tab pages now shows its folder in the same order as the bookmarks screen. If it is the first section of the new tab page, the page opens at the top of the folder, also with the search field at the bottom.
- **Selecting on small screens.** The number of selected bookmarks is always visible now. **Select All** and **Open in Background** moved into the menu to make room.
- **The proxy of an isolated tab is kept.** If an isolated tab has its own proxy, a bookmark opened from it on the bookmarks screen in another isolated tab now uses that proxy too. Before, it could connect through its container's connection, or directly. If you open it into a different container, that container's connection applies.

## Search

- **Choose the search bar buttons.** Hide or reorder the QR code and voice search buttons under **Settings > Toolbar & Layout > Search Bar**. Your choice applies to every search bar: on the home page, new tabs, the tab view and feeds.
- **Bangs in shared text.** Text you share to WebLibre, such as "!g weather", is now searched with the search engine the bang stands for. A bang you type no longer appears in the search suggestions.
- **Search engine chips.** An engine you pick through the chip of your default search engine is now used; before, the choice was ignored. Holding a chip opens its menu, for example to pin the engine.
- **Web search results in WebLibre.** Results no longer stay on screen when you type or share something else. They come back when you return to the search, whichever search engine is your default, and a new search replaces one that is still starting. Results of a private search no longer show up on a new tab page for regular tabs.

## Setting up WebLibre

- **Language and theme first.** The first page of the setup now offers the app language, the theme and **Pure Black (OLED)**, and shows your choice right away. New profiles follow the light or dark mode of your device.
- **More privacy choices.** With **Tinkerer** or **Expert**, the **Privacy & security** page now also covers website icons, deleting browsing data automatically and how long history is kept.

## Back closes what is open first

- **Menus.** With a menu open, Back closes the menu. Before, it often left the screen, or the app.
- **Find in page, searches and selections.** Back now closes find in page, the search in the tab view, History and Bookmarks, a selection in History, and the mode for arranging shortcuts, one at a time, before it leaves the page or the screen.

## Everyday fixes and polish

- **Light and dark mode.** On Android 12 and later, WebLibre no longer restarts when your device switches between light and dark mode. Websites notice a switch that happens while no page is open, Custom Tabs and web apps follow your theme instead of always being dark, and the status bar icons stay readable.
- **Split view.** When a split shows only one of its pages, the tab menu offers **Show both**. The small mark on a tab in a split now shows which half it is in.
- **Frozen containers.** If a container cannot be resumed because its proxy or Tor is not running, WebLibre now asks to start it and then resumes the container.
- **Drawn gestures** no longer run while you move the cursor in a text field.
- **Tab view.** Tabs in a group you had collapsed stayed hidden after you turned **Hierarchical View** off. They are shown now.
- **Long page titles.** With the tab bar style **With Title**, you can drag a title that does not fit once it has stopped scrolling.
- **Look.** Text fields have an outline, and menus stand out better in the dark theme.
- **Screen readers** announce which option of a menu is selected, the colors for a container, and which half of a split a tab is in.

## Upgrading from v0.50.0-alpha-8

- **Two settings moved** to **Settings > Toolbar & Layout > Search Bar**: **Search bar position** was under Home & New Tab, and **Show Close Button** was under General. Your choices are kept.
- **Your theme stays as it is.** Only new profiles start with the light or dark mode of your device.
