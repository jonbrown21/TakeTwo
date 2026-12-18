TakeTwo 0.1.0 beta 2 adds Apple QuickTake 200 photo transfers.

- Connect a QuickTake 200 through a working macOS serial adapter and its matching camera cable.
- Load photos into the transfer tray, view them, and save selected copies to a folder or Apple Photos.
- Preserve the 200's original JPEG files and EXIF metadata without recompression.
- Use the existing QuickTake 200 artwork throughout connection and camera views.
- Verify packet checksums, lengths, and JPEG completeness before importing; restore serial speed after completed sessions.

QuickTake 100/150 transfers and controls remain available. The 200 uses a different protocol; shooting, settings, and camera deletion use its physical controls. Put the 200 in playback mode before connecting.

QuickTake 150 has been physically tested on Apple Silicon. QuickTake 100 and 200 have automated protocol coverage but have not been physically tested by this project. Intel and older macOS runtime testing remains outstanding.

Thanks to Ilya Medvedev for [QuickTake 200 protocol research](https://medvedev.im/articles/2026-06-07/quicktake-200), and the libgphoto2 contributors for additional Fuji protocol documentation.

Download the DMG and drag TakeTwo to Applications. This independent hobbyist beta is provided without warranty. Keep backups of your photos.
