# OshiReader (Otterpia)

OshiReader is a native SwiftUI iOS app that tracks favorite creators, idols, and topics across supported Japanese media sources and presents matched items in a feed.

The core app is local-only: ingestion runs on-device in `ios-swift/OshiReader/IngestionService.swift`, and feed data is stored locally. Best-effort alerts and background refresh are free and run on the device; iOS controls when background work runs.

There is no paid tier or hosted backend. A paid hosted lane (StoreKit purchases, server polling, APNs push) existed in earlier commits and was removed; see the git history if it is brought back.

## Project Structure

```text
oshireader/
├── ios-swift/          # Native iOS SwiftUI application
└── web/                # Web version: a small Node server and a browser app
```

## Native iOS App

The SwiftUI app lives in `ios-swift/` and targets iOS 17+.

### Setup

```bash
cd ios-swift
xcodegen generate
open OshiReader.xcodeproj
```

Select a simulator or device in Xcode and run the `OshiReader` scheme.

The app is a universal iPhone and iPad build. The schemes select build configurations only:

| Scheme | Configuration |
|---|---|
| `OshiReader Local` | `Debug` |
| `OshiReader Staging` | `Staging` |
| `OshiReader Production` | `Release` |

## Web App

`web/` is a browser version that keeps its data in the browser and shares its backup format with the iOS app. See [web/README.md](web/README.md).

```bash
cd web
npm start
```

## Supported Sources

On-device ingestion currently reads these sources:

| Platform | Source |
|---|---|
| YouTube | Search scrape fallback |
| NicoNico | NicoNico snapshot search API |
| TVer | TVer keyword search APIs |
| Note | Public tag RSS feeds |
| Ameblo | User-configured official RSS feeds, with Google News fallback when none are configured |
| AERA dot. | Dedicated official RSS feed |
| Hochi | Dedicated official RSS feed |
| Real Sound | Dedicated official Atom feed |
| CinemaCafe | Dedicated official RSS feed |
| Billboard Japan | Dedicated official RSS feed |
| Sponichi | Google News site-filtered fallback; official RSS endpoint deferred |
| Natalie | Dedicated music and TV RSS feeds |
| BARKS | Dedicated official RSS feed |
| 5channel | Direct HTTPS 2ch.sc subject/DAT scans with a rotating local subject index; Google News is the empty-result fallback |
| Girls Channel | Google News site-filtered results |
| ModelPress | ModelPress article search |
| YahooNews | Yahoo News article search through a text mirror for EEA-safe access |
| News/RSS | Curated Japanese entertainment RSS feeds |

Watch terms support aliases. Ingestion searches the primary keyword and each alias while storing matches against the original watch term.
