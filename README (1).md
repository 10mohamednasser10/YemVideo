# YemVideo

A single-page video app: a Home feed with categories and search, Cuts (short vertical videos), a camera for posting, channels, subscriptions, friends, notifications and a profile.

Everything is in `index.html`. Accounts and social features use a Supabase project (its address and public key are near the top of the file).

## What is kept online (Supabase)

- Accounts (Supabase Auth) and channels
- Videos and cuts, with their files
- Likes, comments, friend requests / friendships and notifications

Guests can browse. Liking, commenting and adding friends need a logged-in account; the database itself refuses these for anyone who is not logged in.

Still kept only in the browser: dislikes, saved videos, watch history, subscriptions, community messages and channel posts.

## Setting up the database

1. Open the Supabase dashboard and choose the project.
2. Go to **SQL Editor** → **New query**.
3. Paste the whole of `supabase.sql` and press **Run**.

The script is safe to run again; run it again whenever it changes. Afterwards, **Settings → Check online connection** in the app lists which parts are working.

The camera and microphone need the page to be served over `https`.

## Built-in sample clips

The files in `media/` are short excerpts used as placeholder footage for the built-in sample videos. Keep the `media` folder next to `index.html` when publishing.

- `v1.mp4`–`v8.mp4`: from *Sintel*, © Blender Foundation, [CC BY 3.0](https://creativecommons.org/licenses/by/3.0/) — durian.blender.org
- `v9.mp4`: from *Big Buck Bunny*, © Blender Foundation, [CC BY 3.0](https://creativecommons.org/licenses/by/3.0/) — peach.blender.org

## Live

Going live sends the camera straight from the broadcaster's browser to each viewer (WebRTC, up to 8 viewers). Supabase only lists who is live and lets the two sides find each other. A project set up before Live was added needs `supabase-live.sql` run once in the SQL editor (`supabase.sql` and `supabase-reset.sql` already include it).

## Push notifications (when the app is closed)

Likes, comments and friend requests can reach a phone even when YemVideo is closed. One-time setup in Supabase:

1. SQL Editor: run `supabase-push.sql`.
2. Edge Functions: use the function named `swift-endpoint` (the address the app and database call), paste `supabase/functions/yv-push/index.ts`, deploy, and turn **Verify JWT** off for it (it checks its own secret instead).
3. In the app: Settings > Phone notifications > On, on each device that should receive them.

No keys go in the app or this repository: the function makes its own signing keys and keeps them in a table only the server can read. On iPhone, push only works after YemVideo is added to the Home Screen.

## Subscriber and new-video notifications

Subscriptions are saved online so a channel is told about a new subscriber and subscribers are told about its new videos and cuts. Setup: redeploy the `yv-push` function with the current `supabase/functions/yv-push/index.ts`, then run `supabase-subscribers.sql` in the SQL Editor.

## Reports

"Report" in a video's long-press menu saves a row in `yv_reports`. Setup: run `supabase-reports.sql`. Read reports in Supabase > Table Editor > `yv_reports`.

## Link previews

A shared video link (`…/YemVideo/v/<name>`) shows the video's picture and title in chat apps. Each video needs a small page in `v/`, made by `tools/build-previews.mjs`. The page sends visitors to the video in the app; `404.html` does the same for a video that has no page yet.

## Video details

The "Add details" page (visibility, audience, description, location, paid promotion, comments, AI use, tags) needs `supabase-details.sql` to be run once. Private videos are hidden by the database itself; comments-off and made-for-kids are enforced there too.

## YemStudio (creator dashboard)

Profile > YemStudio (or Analytics on your own channel) shows a channel's real numbers: views, subscribers, watch time, likes and comments, three 28-day charts, the most viewed posts, and every upload with Edit and Delete. Setup: run `supabase-studio.sql` once. All numbers are counted in the database for the logged-in owner only (`yv_studio`); watch time is written only through `yv_watch_time`, which caps what one person can add and ignores a creator's own watching. Deleting a post also removes its likes, comments, views, watch time and stored files. Channels built into the app have no account behind them, so they show no subscriber number.

## Comment replies, likes, pins and mentions

Comments on videos and cuts are threads: Reply answers a comment (one level deep), the heart likes it, the owner of the post can pin one comment to the top, and `@handle` tells that person. Setup: run `supabase-comments.sql` once; for reply and mention notifications on the phone, also redeploy the push function with the current `supabase/functions/yv-push/index.ts` (until then those two only appear in the bell). Pinning goes through `yv_pin_comment`, which only the post's owner may call; nobody can insert a pinned comment, choose a comment's date or like as someone else. A handle used by more than one channel notifies nobody.

## Community posts, polls, playlists and sending to friends

Run `supabase-comments.sql` first (if you have not yet), then `supabase-community.sql`, in the Supabase SQL Editor. It adds:

- **Posts** on your channel's Posts tab: text, one picture, or a poll (2–5 choices). People vote once, can change or take back their vote, and see results after voting.
- **Community** tab messages, stored online. Only visible to others while you keep the community public; you can delete any message on your own channel.
- **Playlists**, public or private. "Save to playlist" is on the watch page and in the long-press menus; your playlists are under Profile → Playlists and on your channel's Playlists tab.
- **Send to a friend**: Share offers your accepted friends; they get a notification that opens the video or cut.

To get the phone notification wording for "sent you a video", redeploy the push function with the newest `supabase/functions/yv-push/index.ts`.

The comment sheet in Cuts now shrinks the clip to the top while comments are open, with Top/Newest sorting and an emoji row.

## Videos larger than 50 MB

The storage takes at most 50 MB per file, so a larger clip is uploaded as several 45 MB parts (`….p0`, `….p1`, …). The app's service worker (`sw.js`) joins them while the video plays, so it starts straight away and can be skipped through; a browser without a service worker downloads all parts first. Deleting the video removes every part. The total space is still whatever the Supabase plan gives (1 GB on the free plan).

## YemTrending (discovery)

The flame button at the top opens YemTrending: videos picked for you, what is trending this week, popular and rising creators, recent uploads, category chips, and a search over videos, cuts, channels and people. Setup: run `supabase-trending.sql` once. Every number is counted in the database from real views, likes, comments and subscriptions; recommendations use what you watched and liked and who you subscribe to.

## Player

- The speed button opens a menu: eight speeds, **Autoplay next video** (off until you switch it on) and **Mini-player**. Choices are remembered on the device.
- Mini-player: leave a playing video and it keeps playing in the corner; tap it to go back, ✕ to close.
- A video longer than about 20 seconds continues from where you stopped.
- Chapters: write lines such as `0:00 Intro`, `1:30 The build` in the description (first one at 0:00, at least two).
- Theater mode (wide screens) and keyboard shortcuts: Space/K play-pause, ←/→ 5 s, J/L 10 s, ↑/↓ volume, M mute, F full screen, T theater, I mini-player, < > speed, 0–9 jump.

## Achievements

Run `supabase-achievements.sql` once in the Supabase SQL editor (it is also inside `supabase.sql`). Badges are worked out by the database from real public posts and subscribers each time they are shown; nothing is stored, so nobody can award themselves one. They show under the buttons on the Profile page and on channel pages.

## Bloxd.io texture packs

Choosing the **Bloxd** category shows the official packs, read live from Bloxd.io's public collection at github.com/Bloxdy/texture-packs (nothing is copied into this repository). Tapping a pack shows its textures and builds a `.zip` on the device in the folder layout that collection describes.

## Collaboration invitations and announcements

Run `supabase-collabs.sql` once in the Supabase SQL editor (it is also inside `supabase.sql`), and deploy the newest `supabase/functions/yv-push/index.ts` so these also arrive as push notifications.

- **Collaborations:** YemStudio > an online public or unlisted video > **Collab**. The invited channel gets a notification with Accept / Decline. Accepted channels are shown on the video as "With ...". Either side can remove it again.
- **Announcements:** Supabase > Table Editor > `yv_announcements` > Insert row (`title`, optional `body`). Every existing account gets it once in the bell; deleting the row removes it everywhere. The app itself cannot add announcements.

## Light mode, loading placeholders and empty pages

- **Light mode:** Settings > **Light mode**. Remembered on the device; dark stays the default. Every grey, white and black in the stylesheet is a `--t-…` colour defined once at the top (`:root` for dark, `html.light` for light). The video player, cuts player, camera, sound picker, game screen, Edit channel screen and pop-up messages keep their dark look on purpose.
- **Loading placeholders:** grey shimmering shapes (`skeleton()` / `loadingBox()`) on Home, comments, YemTrending, playlists, notifications and the Bloxd cards while the real content is on its way.
- **Empty pages:** an icon above the words (`emptyLook()`), and a **Find channels** button on an empty Subscriptions page.

## Uploads and long lists

- **Upload progress:** a small card above the bottom bar shows the post going online with a percentage (`noteUpload()`); closing the page mid-upload asks first.
- **Recovery:** a file is tried three times; if the connection is gone the card says so and the post is sent again by itself when the device is back online (or after a growing pause). A video sent in parts remembers which parts arrived (`yemvideo-upload-parts` on the device), so only the missing parts are sent again, even after the app was closed.
- **No double sending:** the same post is never uploaded twice at once.
- **Home in pages:** the newest 60 online posts first, the next 60 when you get near the end of the page. **Comments:** 20 threads at a time with "Show more comments".

## Screen recording

- **Where**: Settings → "Record screen", the "Record" button on the Bloxd.io
  game screen, "Record this live" under a live you are watching, and a
  "Record" tool on the camera while you are live.
- **Screen and game**: uses the browser's own screen sharing
  (`getDisplayMedia`). Choosing "Entire screen" keeps recording when you leave
  YemVideo; "This tab" records only YemVideo. The microphone can be mixed in.
  Phone browsers do not offer screen sharing to websites, so there the app
  says so and points to the phone's own screen recorder; the saved video can
  then be added like any other video.
- **Lives**: recorded straight from the live's video and sound, so this also
  works on phones. The recording stops by itself when the live ends.
- **Afterwards**: preview, then "Save to device" (a normal video file) or
  "Post it" (goes through the usual Add details page). Nothing is uploaded
  unless you post it, and nothing new is needed in Supabase.

## Live streaming your screen

- **Where**: "Go live" on the Bloxd.io game screen, and "Stream my screen
  instead" on the camera's Live tab.
- **How**: the browser's screen sharing is sent to viewers through the same
  live system as a camera live. "Entire screen" keeps the live going while you
  use other apps; "This tab" shows only YemVideo. The microphone is mixed with
  the screen's own sound.
- A small LIVE bar with the viewer count and an End button stays at the top.
  The live also ends with the browser's "Stop sharing" button. YemVideo has to
  stay open while you are live.
- Phone browsers do not offer screen sharing to websites, so there the app
  says a screen live is not possible; a camera live still works.
- Nothing new is needed in Supabase.

## Microphone and camera while recording or streaming the screen

- Both start **off**. Two round buttons next to the timer (recording) or in the
  LIVE bar (screen live) switch them on and off at any time.
- The microphone joins a small sound mixer, so switching it does not interrupt
  the recording or the live.
- The camera is a round picture in the corner of the page, so it is part of
  the shared screen. When the whole screen is shared, browsers that support
  picture-in-picture float it above other apps.
- On a computer without a camera, the capture button on the camera screen now
  opens a file picker for a video instead of pointing to a phone's camera app.
