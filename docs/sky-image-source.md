# Sky theme: image sources

## The four time-of-day skies (in the app since 2026-12-04)

Josh made these with Nano Banana (Google Gemini) on 2026-12-04: the same sea of clouds at dawn, day, dusk and night,
portrait. His files in ~/Downloads stay as they are; the table was written when they were first taken into the app
(13:54 KST).

| Scene | Josh's file (~/Downloads) | Saved | Size | MD5 |
|---|---|---|---|---|
| Dawn | sky-dawn.png | 2026-12-04 13:33 | 768 × 1376 PNG, 1,281,870 bytes | a2bfd60e8c9a6b9d0c811450b32dcba8 |
| Day | sky-day.png | 2026-12-04 13:32 | 768 × 1376 PNG, 1,340,747 bytes | bb41360fd6603e678fe9139d39eefc07 |
| Dusk | sky-dusk.png | 2026-12-04 13:35 | 768 × 1376 PNG, 1,276,097 bytes | 392ee091f89323c562cb03c802c23f3c |
| Night | sky-night.png | 2026-12-04 13:36 | 768 × 1376 PNG, 1,341,611 bytes | 196c3564d1898c69fecbca887f0ab802 |

What the app ships, made by Claude from copies (the design thread's session made them; this session copied them in at
14:20 KST and recorded them here):

1. `art/sky/clean/sky-*.png` (768 × 1376, not in the app bundle, the source for any re-export): each PNG with the
   generator's star mark (about x 624-672, y 1232-1282) filled with nearby clouds from the same picture, feathered edge.
2. Lanczos 2x to 1536 × 2752, then a light frost: Gaussian blur radius 6, contrast 0.97, fine mono grain (sigma 2.2)
   against banding, JPEG q88. The first frost (blur 14) shipped for an hour on 2026-12-04; Josh, on his iPhone: "rn the
   background and the sky is too frosted and dark. it looks bad. it should be more transparent so you can actually see
   the sky background. maybe in detailed menus it is this frosted and darked but not home and default blocks." So the
   main screens show this light frost, graded only to a ceiling of 0.26, and every sheet blurs it 5 pt more and darkens
   it (App/Sky.swift, `SkyBackground.sheetDim` / `sheetBlur`). The design thread's session made the change (143ec7a).
3. `App/Assets.xcassets/SkyDawn|SkyDay|SkyDusk|SkyNight.dataset/sky.jpg`, data sets so the app can read them at the
   screen's size (an image set would decode all 1536 × 2752 pixels).

| Scene | Shipped (sky.jpg, light frost) | MD5 | Cleaned original (art/sky/clean) | MD5 |
|---|---|---|---|---|
| Dawn | 1536 × 2752, 463,066 bytes | 8d5530dba51a4c722709081720bf3b4f | 1,187,072 bytes | 4824d3fc7b83cc435cbf2b72c24b9529 |
| Day | 1536 × 2752, 457,340 bytes | 7611c0b6601d05b054ae447cf75fed7b | 1,300,006 bytes | c71c11b364a9d4f1492a8a4aa6d108da |
| Dusk | 1536 × 2752, 468,634 bytes | f7eb1767f64d94ebe90f265d057e21ba | 1,190,096 bytes | 21431f6426ae7ffb0252712c080eb2b1 |
| Night | 1536 × 2752, 442,666 bytes | 81f5bdf3816960cff144dedd9122e6f5 | 1,243,533 bytes | c2d8b456913597203de56872fd8a274a |

- Another frost strength: `python3 -I tools/make_sky_frost.py frosted|light|heavy|none` writes the four files straight into the
  asset catalog from `art/sky/clean` (the grain is random each run; it looks the same).
- In the app, each photo is read at the window's pixel size (ImageIO) and graded once per read, off the main thread
  (App/Sky.swift, `SkyArt`): a smooth highlight roll-off fitted to the photo's own brightest point, a quarter more
  color, and a ceiling at relative luminance 0.26 (it was 0.115 under the first frost). Text keeps 4.5:1 locally: rows
  on smoked glass, words straight on the photo with a dark halo (`onSky`), the dials' words with a stronger one, and a
  soft shade along the bottom edge under the tab bar. Only the scenes on screen are kept in memory.
- Which scene shows when: App/SunClock.swift (the phone's time zone stands for a region with one typical place; the
  season gives sunrise and sunset; never the location) and App/SkyTime.swift.
- Earlier on 2026-12-04 the app briefly had the unfrosted PNGs (768 × 1376, mark included; commit 9762cd7).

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
