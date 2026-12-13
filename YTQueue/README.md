# YTQueue

A small video queue for the YouTube iOS app. It is its own tweak, so it works next to YouTube Plus 6.x (whose source isn't in this repo) or on its own.

## What it does
- **Add to queue:** on any video, tap ⋯ or Share, then **Copy link**. The video joins the queue and a toast shows how many are queued. The queue screen can also add the video that's playing, or a link you copied elsewhere.
- **Play next:** when a video on the watch page ends, the first queued video opens, instead of YouTube's autoplay pick. Ads, Shorts, feed previews and live streams are skipped.
- **Queue screen:** tap the list icon in the top bar (left of cast, notifications and search), or shake the phone. Tap a video to play it now, tap Edit to reorder, swipe left to remove, or clear it all.
- **Settings** (on the queue screen): play the queue when a video ends, copying a link adds it, shake to open. All are on by default.

The queue is saved, so it survives closing the app.

## Notes
- Copying the link of the video that's already playing doesn't add it, because YouTube Plus copies a timestamped link on pause. Use "Add the video that's playing" on the queue screen instead.
- If you're watching a playlist, the queue takes over when a video ends while it has videos in it.
- Titles of links added from the clipboard are looked up with YouTube's public oEmbed page.

## Build
- **GitHub Actions:** run **Build YTQueue deb** (it also runs on every push that changes `YTQueue/`). The `.deb` is in the run's artifacts.
- **With YouTube Plus in one IPA:** run **Create YouTube Plus app** with **Integrate YTQueue** ticked (on by default).
- **Locally:** with Theos installed, `cd YTQueue && make package`.

To sideload, inject the YouTube Plus `.deb` and `ytqueue.deb` into your own decrypted YouTube IPA (for example with Sideloadly).
