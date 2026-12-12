# Run the support bot locally with Docker (Windows)

This runs the whole project on your laptop inside Docker: the **poller** (the bot that reads
Gmail and replies) and the **api** (FastAPI, which also serves the admin dashboard).
All commands are for **PowerShell** (the terminal in Cursor works) and run from the project folder:

```powershell
cd "E:\Repository\Customer support automation project\ai-customer-support"
```

Lines starting with `#` are example output, not something to type.

---

## 1. Install Docker Desktop (once)

1. Install it with winget (or download it from <https://www.docker.com/products/docker-desktop/>):

   ```powershell
   winget install -e --id Docker.DockerDesktop
   ```

2. **Restart Windows** when it asks. Docker Desktop on Windows runs on WSL 2 (a small Linux
   inside Windows). If it says WSL needs an update, run `wsl --update` and restart again.
3. Open **Docker Desktop** from the Start menu, accept the terms, and skip sign-in (not needed).
   Wait until the bottom-left says **Engine running**.
4. Check it in a **new** PowerShell window:

   ```powershell
   docker --version
   docker compose version
   docker run --rm hello-world
   # Hello from Docker! ...
   ```

Docker Desktop is free for personal use and learning projects.

## 2. Build the dashboard once (if you have not yet)

Your project still has a `dashboard-files` folder, which means the dashboard setup has not run.
It creates `dashboard\` and switches the Dockerfile to the version that also builds the
dashboard. It needs Node 22 or later (`node -v`).

```powershell
powershell -ExecutionPolicy Bypass -File .\setup-dashboard.ps1
```

It ends with `Done. The dashboard is in dashboard\ and builds cleanly.`
(Skip this if you only want the bot. Everything below still works, just without the dashboard page.)

## 3. Check your .env

Docker reads your existing `.env` file and passes the values into the containers. Nothing to
copy. Open `.env` in Cursor and check:

* Every line has a value (Google keys, `DATABASE_URL`, `ANTHROPIC_API_KEY`).
* `DASHBOARD_PASSWORD=` has a password you choose. The dashboard refuses every login while it is empty.
* `POLL_INTERVAL_SECONDS` can stay at `30` while you test.
* In Cursor's bottom-right status bar, the file shows **LF**, not **CRLF**. If it says CRLF,
  click it, pick **LF**, and save. Windows line endings can leave an invisible character at the
  end of each value, which breaks keys inside Linux containers.

`.env` stays on your laptop. It is never copied into the image (it is listed in `.dockerignore`)
and never goes to Git (it is in `.gitignore`). Do not paste it anywhere.

## 4. Stop any poller that runs outside Docker

If you still have `uv run python -m app.poller` running in a terminal, press **Ctrl+C** there.
Two pollers on one inbox both send replies.

## 5. Build and start

```powershell
docker compose build
docker compose up -d
docker compose ps
```

The first build takes a few minutes, later builds are much faster. `ps` should show two
services, `api` and `poller`, both **Up**, and only `api` with a port:
`127.0.0.1:8080->8080/tcp`.

Check it works:

* <http://localhost:8080/health> shows `{"status":"ok"}`.
* <http://localhost:8080> opens the dashboard (if you did step 2). Log in with `admin` and
  your `DASHBOARD_PASSWORD`.
* Send an email from your personal account to the demo Gmail. Within one poll interval it is
  processed and the reply lands in the same thread.

## 6. Watch the logs

```powershell
docker compose logs -f poller
# ... INFO poller Polling every 30 seconds
```

`-f` means "follow" (keep streaming). Press **Ctrl+C** to stop watching; the bot keeps running.
`docker compose logs api` shows the API's logs. Docker Desktop also shows them if you click the container.

## 7. Change code, then rebuild

The image is a snapshot of your code at build time. After you edit a file:

```powershell
docker compose up -d --build
```

This rebuilds the image and restarts only what changed.

## 8. Stop it

```powershell
docker compose down
```

**Important:** the services have `restart: unless-stopped`. If you only close the terminal, or
only stop containers in Docker Desktop, they start again the next time Docker Desktop starts, and
the bot answers real emails. `docker compose down` removes the containers, so nothing runs until
you `up` again. Gmail labels and Supabase keep all the state, so stopping loses nothing.

---

## Cheat sheet

| Command | What it does |
|---|---|
| `docker compose build` | Reads the `Dockerfile` and builds the image `ai-customer-support` |
| `docker compose up -d` | Creates and starts the containers in the background (`-d` = detached) |
| `docker compose up -d --build` | Rebuild, then restart what changed |
| `docker compose ps` | Lists the project's containers and their status and ports |
| `docker compose logs -f poller` | Streams one service's output |
| `docker compose restart poller` | Restarts one service without rebuilding |
| `docker compose down` | Stops and removes the containers (the image stays) |
| `docker compose exec api sh` | Opens a shell inside the running api container (`exit` to leave) |

