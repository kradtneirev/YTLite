# YTQueue

A small video queue for the YouTube iOS app. It is its own tweak, so it works next to YouTube Plus 6.x (whose source isn't in this repo) or on its own.

## What it does
- **Add to queue:** on any video in a feed, search, the list under the player or "More videos" in fullscreen, tap ⋯ or press and hold it, then tap **Add to YTQueue**. Copying a video's link also adds it. The queue's Settings can also add the video that's playing.
- **Play next:** when a video on the watch page ends, the first queued video opens, instead of YouTube's autoplay pick. While the queue has videos, YouTube's "Play next" end screen and its countdown don't start: the queued video opens right away, also when you drag the timeline to the end or have scrolled down to the videos below. Ads, Shorts, feed previews and live streams are skipped.
- **Queue bar:** while the queue has videos, a bar above the tab bar (and above the mini player) shows how many are queued and what's next. Tap it to open the queue, or tap ⏭ to play the next video now.
- **Under the video:** on the watch page, a Queue row sits right under the player with the next video. Tap it to open the queue panel, or tap ⏭ to play the next one.
- **Player button:** a list button on the player opens the queue. In full screen it sits right after the like, comment and share bar; otherwise it sits left of the top-right controls.
- **Queue panel:** opens like YouTube's own queue: it slides up from the bottom to just under the playing video, which keeps playing above it (in landscape and full screen it opens on the right). Drag the top of the panel down or tap ✕ to close it. It looks like YouTube's queue, with each video's thumbnail on the left and its title and channel on the right. Open it from the queue bar, the panel under the video or the button on the player, or shake the phone. Tap a video to play it now, press and hold one to drag it to a new place, swipe left to remove it, or tap ⋮ for Play now, Move to top, Move to bottom and Remove. Play, Shuffle and Clear sit at the top; Settings sits at the bottom.
- **Settings** (the last row of the queue screen) also has **Copy playback log** under Help: it copies what happened around the last video ends, to paste in a message if the queue didn't play.
- **Settings** (the last row of the queue screen): play the queue when a video ends, add the playing video or a copied link, copying a link adds it, the queue under the video, the button on the player, the queue bar, and shake to open. All switches are on by default.
- YouTube's own "Play next in queue" is a YouTube Premium feature and is left as it is; YTQueue is a separate queue.

The queue is saved, so it survives closing the app.

## Notes
- Copying the link of the video that's already playing doesn't add it, because YouTube Plus copies a timestamped link on pause. Use "Add the video that's playing" in the queue's Settings instead.
- If you're watching a playlist, the queue takes over when a video ends while it has videos in it.
- Titles of links added from the clipboard are looked up with YouTube's public oEmbed page.

## Build
- **GitHub Actions:** run **Build YTQueue deb** (it also runs on every push that changes `YTQueue/`). The `.deb` is in the run's artifacts.
- **With YouTube Plus in one IPA:** run **Create YouTube Plus app** with **Integrate YTQueue** ticked (on by default).
- **Locally:** with Theos installed, `cd YTQueue && make package`.

To sideload, inject the YouTube Plus `.deb` and `ytqueue.deb` into your own decrypted YouTube IPA (for example with Sideloadly).
