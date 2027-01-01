# OshiReader for the web

The iOS app's feed, schedule, search, saved posts and My Oshi in a browser. No dependencies and no build step; it needs Node 20 or later.

```bash
cd web
npm start
```

Then open http://localhost:4173.

## How it works

- **Your data stays in the browser** (IndexedDB): keywords, posts, schedule, spending and settings.
- **`server.js` only fetches.** Browsers may not read most of the sources themselves, so the server reads them and streams the results back. It stores nothing beyond short in-memory caches.
- **Backups work both ways** with the iPhone app: Settings → Data. Encrypted backups can't be opened here.

| Path | What it holds |
|---|---|
| `public/js/core.js` | Sources, post ids, merging and filtering (shared by browser and server) |
| `public/js/schedule.js` | Reading dates out of posts, events, reminders |
| `public/js/backup.js` | The iOS backup format |
| `public/js/store.js`, `refresh.js`, `views.js`, `app.js` | Storage, refreshing, screens, actions |
| `public/js/merge.js` | Combining changes made in two tabs |
| `lib/sources.js` | One reader per source |
| `lib/http.js` | Requests, limits, and the check that keeps user-supplied links on the public internet |
| `lib/html.js` | Reading pages in linear time, however broken |
| `lib/article.js`, `lib/google-news.js` | Text for the reader |
| `public/js/translations.js`, `search-links.js` | Generated from the Swift sources by `npm run sync` |

Run the tests with `npm test`.

## Settings

| Variable | Meaning |
|---|---|
| `PORT` | Default 4173 |
| `HOST` | Default `127.0.0.1`, this computer only. |
| `X_BEARER_TOKEN` | Optional. Searches X itself instead of its posts in Google News |

The server has no login or rate limit. Anyone who can reach it can use it to fetch pages, so put both in front of it before setting `HOST` to a public address. Notifications and offline use need HTTPS anywhere but `localhost`.

## Not in the web version

- Alerts while no tab is open
- Avatar stickers and wallpaper editing (a phone backup's are kept, and avatars shown)
- Profiles, iCloud sync, widgets, encrypted backups, on-device translation, quiet hours
- Saving images, and the original page inside the reader (sites don't allow it)
