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
| `lib/budget.js` | How much each visitor may ask for |
| `lib/html.js` | Reading pages in linear time, however broken |
| `lib/article.js`, `lib/google-news.js` | Text for the reader |
| `public/js/translations.js`, `search-links.js` | Generated from the Swift sources by `npm run sync` |

Run the tests with `npm test`.

## Settings

| Variable | Meaning |
|---|---|
| `PORT` | Default 4173 |
| `HOST` | Default `127.0.0.1`, this computer only. |
| `CLIENT_IP_HEADER` | The header in which a proxy in front gives the visitor's address. Set it only behind one that overwrites it |
| `X_BEARER_TOKEN` | Optional. Searches X itself instead of its posts in Google News |

There is no login. On any other `HOST` the server limits what each visitor can ask for (`lib/budget.js`), since anyone who can reach it can have it read pages. Notifications and offline use need HTTPS anywhere but `localhost`.

## Hosting

`Dockerfile` and `fly.toml` run it on [Fly.io](https://fly.io) in Tokyo, on one small machine that sleeps when nobody uses it:

```bash
cd web
fly deploy --ha=false
```

Keep it to one machine: the limits and caches are in its memory. To search X itself, set the token with `fly secrets set X_BEARER_TOKEN=…`.

## Not in the web version

- Alerts while no tab is open
- Avatar stickers and wallpaper editing (a phone backup's are kept, and avatars shown)
- Profiles, iCloud sync, widgets, encrypted backups, on-device translation, quiet hours
- Saving images, and the original page inside the reader (sites don't allow it)
