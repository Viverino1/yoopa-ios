# Yoopa profile API

Run from this directory using Python 3.12 or newer and uv.

```sh
cp .env.example .env
uv run --env-file .env python -m uvicorn main:app --host 127.0.0.1 --port 8000
```

Set `CLERK_SECRET_KEY` in the local `.env` file. Any signed-in Yoopa user can
look up another profile by Clerk user ID. Clerk credentials stay on the backend.
The health endpoint works before Clerk is configured. The iOS simulator uses loopback in Debug builds unless
`YOOPA_PROFILE_SERVICE_URL` is set.

For Vercel, use `yoopa-backend` as the project root and set the same
environment variables there. Set the iOS `YOOPA_PROFILE_SERVICE_URL` build
setting to the deployed HTTPS base URL for use on the physical iPhone.


Friends, invites, and recent locations use a local SQLite database. Its default
path is `sharing.sqlite3`; override with `YOOPA_DB_PATH` for a persistent local
volume. Use a durable managed database before deploying sharing to Vercel,
where the function filesystem is ephemeral. The sharing API refuses to run on
Vercel without a database path configured.
