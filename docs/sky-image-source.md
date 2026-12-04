# Sky theme: image sources

## The four time-of-day skies (in the app since 2026-12-04)

Josh made these with Nano Banana (Google Gemini) on 2026-12-04: the same sea of clouds at dawn, day, dusk and night,
portrait. He left them in ~/Downloads; this record was written as they were taken into the app (13:54 KST), before
conversion.

| Scene | Josh's file (~/Downloads) | Saved | Size | MD5 |
|---|---|---|---|---|
| Dawn | sky-dawn.png | 2026-12-04 13:33 | 768 × 1376 PNG, 1,281,870 bytes | a2bfd60e8c9a6b9d0c811450b32dcba8 |
| Day | sky-day.png | 2026-12-04 13:32 | 768 × 1376 PNG, 1,340,747 bytes | bb41360fd6603e678fe9139d39eefc07 |
| Dusk | sky-dusk.png | 2026-12-04 13:35 | 768 × 1376 PNG, 1,276,097 bytes | 392ee091f89323c562cb03c802c23f3c |
| Night | sky-night.png | 2026-12-04 13:36 | 768 × 1376 PNG, 1,341,611 bytes | 196c3564d1898c69fecbca887f0ab802 |

(He also saved .jpg copies of each next to them; the app uses the PNGs.)

- In the app: `App/Assets.xcassets/SkyDawn`, `SkyDay`, `SkyDusk`, `SkyNight` (`.imageset`, `sky.jpg` in each): the PNG
  converted with `sips -s format jpeg -s formatOptions 92`, same 768 × 1376 pixels.
- Each image carries Gemini's small visible ✦ mark in the bottom-right corner. It was left as it is; on the iPhone it
  sits near the bottom edge (mostly behind the tab bar). An export without it would replace these files one for one.
- 768 × 1376 is about half the iPhone's pixel height, so the sky is upscaled about 1.9 times (soft, which suits sky and
  clouds). A larger export (same scene, same 9:16 framing, horizon a little below the middle) would be sharper.
- The app grades each photo once when it first shows it (App/Sky.swift, `SkyArt`): a smooth highlight roll-off fitted
  to the photo's own brightest point, a quarter more color, and a ceiling at relative luminance 0.115, so white and
  Sky's pale text colors stay at 4.5:1 or more over any part of any scene. Before the grade, the day photo reached
  0.96 and dawn 0.90.
- Which scene shows when: App/SkyTime.swift (sunrise and sunset from the time zone, NOAA's formula).

To swap one: replace the `sky.jpg` in its image set with another portrait JPEG (or PNG renamed in Contents.json) of the
same scene; keep the horizon a little below the middle and calm sky where the dial sits.

## The first photo (2026-12-04, morning; no longer in the app)

The first draft used one photo until Josh's skies arrived. It was removed from the app when the four scenes went in
(it stays in git history).

Recorded at download time, 2026-12-04 KST: the table below was written at about 03:12, just before the file was
fetched (the download landed at 03:13:01); the check and resize lines were added at about 03:54, and that edit rewrote
this file, so its own creation time on disk reads 03:54.

| Field | Value |
|---|---|
| What | "photo of white clouds": a sunset seen from an airplane above the clouds (deep blue sky, peach horizon, cloud sea with pink-lit tops) |
| Photographer | Misuni K (Unsplash: @misuniphoto) |
| Page | https://unsplash.com/photos/photo-of-white-clouds-nLo7a9VUALs |
| Download URL | https://unsplash.com/photos/nLo7a9VUALs/download?force=true (image file: https://images.unsplash.com/photo-1491226669704-7d90b66ad115) |
| Published on Unsplash | 2017-04-03 |
| Original size | 3456 × 5184 px (portrait), Canon EOS Rebel T5i |
| License | Unsplash License, https://unsplash.com/license (read 2026-12-04) |
| Downloaded | 2026-12-04, by the sky-glass session (Claude), for Josh's first "sky + liquid glass" draft |

What the license allows (read 2026-12-04): images "can be downloaded and used for free", for "commercial and
non-commercial purposes", with "no permission needed" and attribution not required ("appreciated"). Not permitted:
selling images without significant modification, and compiling Unsplash images to replicate a similar or competing
service.

Checks at download: `file` said JPEG, progressive, 3456x5184, sRGB, 1,626,175 bytes; resized with
`sips -Z 2700 -s format jpeg -s formatOptions 85` to 1800 × 2700, 754,525 bytes. It was
`App/Assets.xcassets/SkyBackground.imageset/sky.jpg` until 2026-12-04 afternoon.
