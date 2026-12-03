# Sky theme background: image source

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

## What the license allows

Read on https://unsplash.com/license on 2026-12-04: images "can be downloaded and used for free", for "commercial and
non-commercial purposes", with "no permission needed" and attribution not required ("appreciated"). Not permitted:
selling images without significant modification, and compiling Unsplash images to replicate a similar or competing
service. A background in a free app is allowed; no credit line is required, but About could credit the photographer.

## Checks at download (2026-12-04)

- Downloaded into a new empty folder; `file` said: JPEG image data, progressive, 3456x5184, sRGB, 1,626,175 bytes
  (Unsplash served it at quality 85 from images.unsplash.com).
- Resized: `sips -Z 2700 -s format jpeg -s formatOptions 85` → 1800 × 2700 px, 754,525 bytes; `file` again: JPEG.

## In the app

- Asset: `App/Assets.xcassets/SkyBackground.imageset/sky.jpg` (the resized file above). One image, no time-of-day
  switching yet.
- The app grades it once at launch (App/Sky.swift, `SkyArt`): highlights are compressed so the brightest part of the
  photo stays at relative luminance 0.115 or less, which keeps white and Sky's pale text colors at 4.5:1 or more on it.
  Any image put in its place gets the same grade, so a brighter daytime photo turns into a deeper sky rather than
  unreadable text.
- To swap it (for example Josh's Nano Banana time-of-day images): replace `sky.jpg` in that image set with another
  portrait JPEG of about 2000 × 3000 px, keeping the bright horizon in the middle third so the Home dial sits over sky.
