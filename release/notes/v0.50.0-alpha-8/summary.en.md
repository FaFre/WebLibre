This alpha reworks bookmarks, checks photos for hidden location and device details before a website receives them, and closes several ways that containers, isolated tabs and proxied tabs could bypass their proxy. The Gecko engine moves from 160 to 162.

- Bookmarks: one-tap saving that says where, Undo when removing a page or deleting bookmarks (not folders), a folder picker you can browse, selecting many at once, Open All, and a Bookmark Folder section for the home and new tab pages.
- Image Metadata on Upload: JPEG and PNG images are checked before a site gets them, and you can remove location, time and device details. On by default (Ask).
- Website Icons: a new setting for where missing list icons come from. Off by default, so sites you have not visited show a letter until you do.
- Containers: downloads, saved images, background site activity and calls now respect the container's proxy, and downloads and saved images use its cookies. Permission answers stay inside their container.
- Fixes: Tor no longer crashes when stopped, links from other apps and media notifications come to the front, PDFs from other apps open, and passkey and security key requests complete.
- Android's own backup no longer copies WebLibre's data. Use WebLibre's profile backup instead.

This is an alpha release. Back up important profiles before trying it.
