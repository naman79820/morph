# Deploying to Render

The app deploys from the repository's `Dockerfile` using the Blueprint in
`render.yaml`: one Docker web service and one PostgreSQL database, both on
Render's free tier.

## What the Blueprint sets up

- **One database for everything.** The app's tables and the Solid Cache table
  (`solid_cache_entries`, which backs the model-answer cache and the rate
  limits) live in the same database, because the free tier allows one.
  Action Cable and background jobs are not used, so they need no database.
- **Start-up does the database work.** The free tier has no pre-deploy
  command, so `bin/docker-entrypoint` runs `db:prepare` (create tables,
  migrate) and then `demo:ensure_seeded` each time the container starts. The
  second step loads the synthetic demo data for `DEMO_DAY` only if it is
  missing or is for another day, so a restart does not reseed. Reseeding never
  touches visitors or their feedback.
- **`DEMO_DAY=2026-12-05`** pins the demo day.
- **Port.** Thruster (the proxy in front of Puma) listens on `HTTP_PORT=10000`,
  the port Render routes to.

## Secrets

Never committed. Both are marked `sync: false` in `render.yaml`, so Render
asks for them in its dashboard.

| Variable | Value | Needed |
|---|---|---|
| `RAILS_MASTER_KEY` | the contents of `config/master.key` (git-ignored) | yes |
| `GROQ_API_KEY` | your Groq API key | no; without it the intent engine runs on rules alone |

## Steps

1. Push `main` to GitHub.
2. In the Render dashboard: **New > Blueprint**, connect the repository, and
   Render reads `render.yaml`.
3. Enter the two secrets when prompted, then apply.
4. To change a secret later: open the **morph** service, **Environment**,
   edit the value and save (this redeploys).

The live service is at `https://morph-gj06.onrender.com`. Render gives each
new service an address made of its name and a random ending, even when the
plain name is free, and offers no way to change it later: a different name
makes a new service at a new random address. A clean address needs a custom
domain (the service's **Settings → Custom Domains**).

## Free-tier limits to know

- The web service sleeps after 15 minutes without traffic and takes about a
  minute to wake, so the first load can be slow.
- The free database is deleted 30 days after it is created, and only one free
  database is allowed per workspace.
- 512 MB of memory: the service runs one Puma process with three threads.

## Checking it locally without Docker

```sh
createdb morph_prod_smoke
RAILS_ENV=production DATABASE_URL=postgres:///morph_prod_smoke DEMO_DAY=2026-12-05 bin/rails db:prepare demo:ensure_seeded
```
