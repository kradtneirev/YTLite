# YTQueue

A small video queue for the YouTube iOS app. It is its own tweak, so it works next to YouTube Plus 6.x (whose source isn't in this repo) or on its own.

## What it does
- **Add to queue:** on any video in a feed, search or the list under the player, tap ⋯ or press and hold it, then tap **Add to YTQueue**. Copying a video's link also adds it. The queue screen can also add the video that's playing.
- **Play next:** when a video on the watch page ends, the first queued video opens, instead of YouTube's autoplay pick. Ads, Shorts, feed previews and live streams are skipped.
- **Queue bar:** while the queue has videos, a bar above the tab bar (and above the mini player) shows how many are queued and what's next. Tap it to open the queue, or tap ⏭ to play the next video now.
- **Under the video:** on the watch page, a Queue panel sits right under the player. Tap it to see the queued videos, tap one to play it, tap × to remove it, or tap ⏭ to play the next one.
- **Player button:** a list button on the player opens the queue. In full screen it sits right after the like, comment and share bar; otherwise it sits left of the top-right controls.
- **Queue screen:** tap the queue bar, the panel under the video or the button on the player, or shake the phone. Tap a video to play it now, tap Edit to reorder, swipe left to remove, or clear it all.
- **Settings** (on the queue screen): play the queue when a video ends, copying a link adds it, shake to open, show the queue bar, show the queue under the video. All are on by default.
- YouTube's own "Play next in queue" is a YouTube Premium feature and is left as it is; YTQueue is a separate queue.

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
