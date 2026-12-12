# Deploy the support bot on Oracle Cloud (free)

This replaces the course pages **Server setup** and **Deploy with Docker**. You get the same result
(the poller runs 24/7 in Docker, only SSH is reachable, only from your IP, only with your key) on
Oracle Cloud's **Always Free** tier instead of a paid Hostinger VPS.

All laptop commands are for **PowerShell** (the terminal in Cursor is fine). Run them from inside
the project folder unless a step says otherwise:

```powershell
cd "E:\Repository\Customer support automation project\ai-customer-support"
```

Lines starting with `#` in code blocks are example output, not something to type.

> Never paste your `.env`, keys or passwords into a chat, including with an AI. Everything
> secret in this guide moves from your laptop to the server over SSH.

---

## 0. What is different from the course

| Course (Hostinger) | This guide (Oracle) |
|---|---|
| Paid VPS, renews yearly | Always Free VM, no renewal |
| hPanel firewall | Oracle "Security List" rule |
| Log in as root, then create a `deploy` user | Oracle already gives you a user called `ubuntu` that only accepts your SSH key. Root and password login are off by default, so you skip that part. |
| Code comes from GitHub with a deploy key | Code is copied straight from your laptop with `scp` (no GitHub needed) |
| x86 server | Ampere **ARM** server. The Dockerfile works on both, nothing to change. |

Two honest caveats about Always Free:

* **Out of capacity.** Free ARM machines are popular. If creation fails with "Out of host capacity",
  see step 3.
* **Idle reclaim.** Oracle says it may reclaim Always Free VMs that stay almost idle for 7 days.
  A poller that checks mail every 10 minutes is very idle. If it ever happens you lose only the
  VM: all bot state lives in Gmail labels and Supabase, so you just redo steps 3 to 9.
  (Upgrading the account to "Pay As You Go" stops reclaiming and Always Free stays free, but then
  usage above the free limits is billed, so only do that if you set a budget alert.)

---

## 1. Create an SSH key (laptop)

```powershell
ssh-keygen -t ed25519 -a 100 -f "$HOME\.ssh\oracle-support" -C "oracle-support"
```

Set a passphrase when asked (you type it when you connect). This creates two files:
`oracle-support` (private, never leaves your laptop) and `oracle-support.pub` (public).

Copy the **public** key to the clipboard:

```powershell
Get-Content "$HOME\.ssh\oracle-support.pub" | Set-Clipboard
```

Also note your public IP address for later:

```powershell
curl.exe -4 https://ifconfig.me
# 203.0.113.25
```

## 2. Sign up for Oracle Cloud

1. Go to <https://www.oracle.com/cloud/free/> and click **Start for free**.
2. Fill in the form. You need a credit or debit card **for identity verification only**. Oracle
   places a small temporary hold and does not charge you unless you later upgrade the account.
3. **Home region:** pick the one closest to you. This choice is permanent and Always Free
   resources only exist in the home region.
4. Wait for the "your account is ready" email, then sign in to the Oracle Cloud Console.

New accounts also get a 30-day trial credit. You can ignore it; everything below is marked
**Always Free-eligible**.

## 3. Create the VM

In the Console: menu (☰) → **Compute** → **Instances** → **Create instance**.

1. **Name:** `support-vps`.
2. **Placement:** leave the default availability domain for now.
3. **Image and shape** → **Edit**:
   * **Change image** → **Ubuntu** → **Canonical Ubuntu 24.04** → Select.
   * **Change shape** → **Ampere** → **VM.Standard.A1.Flex** → set **1 OCPU** and **6 GB** memory
     (plenty for this bot; the free limit is 2 OCPU / 12 GB total) → Select.
   * Check that it says **Always Free-eligible**.
4. **Networking:** keep **Create new virtual cloud network** and **Create new public subnet**.
   Make sure **Automatically assign public IPv4 address** is on.
5. **Add SSH keys:** choose **Paste public keys** and paste (Ctrl+V) the key from step 1.
6. **Boot volume:** leave the defaults.
7. Click **Create**.

After a minute or two the state turns **Running**. Copy the **Public IP address** from the
instance page. Below it is called `<VM_IP>`.

**"Out of host capacity"?** Try another availability domain in Placement (if your region has
more than one), or try again a few hours later. If ARM keeps failing, use the AMD shape
**VM.Standard.E2.1.Micro** (also free, 1 GB RAM) with the normal Ubuntu 24.04 image, and do
the optional swap step in step 6.

## 4. Allow SSH from your IP only

On the instance page, click the **Subnet** link → **Security** (or **Security Lists**) →
the **Default Security List** → **Security rules** / **Ingress rules**.

There is a rule for port **22** with source `0.0.0.0/0` (the whole internet). **Edit** it:

| Field | Value |
|---|---|
| Source type | CIDR |
| Source CIDR | `<YOUR_IPV4>/32` (the IP from step 1, plus `/32`) |
| IP protocol | TCP |
| Destination port range | 22 |

Save. Leave the ICMP rules alone. Do **not** add any other ports; the bot only makes outgoing
calls and the dashboard is opened through SSH later.

If your home IP changes you will not be able to connect. Just come back here in the browser and
put in the new IP; the Oracle Console itself is not affected by this rule.

## 5. Save an SSH shortcut and connect (laptop)

Open (or create) your SSH config file:

```powershell
if (-not (Test-Path "$HOME\.ssh\config")) { New-Item -ItemType File "$HOME\.ssh\config" | Out-Null }
notepad "$HOME\.ssh\config"
```

(The first line only creates the file if it does not exist yet, so an existing config is kept.)

Add this block, replace `<VM_IP>`, save, and close Notepad:

```
Host support-vps
  HostName <VM_IP>
  User ubuntu
  IdentityFile ~/.ssh/oracle-support
  IdentitiesOnly yes
  ServerAliveInterval 30
```

Connect:

```powershell
ssh support-vps
```

The first time it asks `Are you sure you want to continue connecting?` → type `yes`. Then your
key passphrase. You should see a prompt like `ubuntu@support-vps:~$`.

Check: `whoami` prints `ubuntu`.

## 6. Install Docker (on the server)

Still in the SSH session:

```bash
sudo apt update && sudo apt upgrade -y
curl -fsSL https://get.docker.com | sudo sh
sudo usermod -aG docker ubuntu
exit
```

`usermod` lets `ubuntu` run Docker without sudo. It only applies to new logins, which is why
you `exit`. Connect again and check:

```powershell
ssh support-vps 'docker --version && docker compose version && docker ps'
# Docker version 2x.x.x ...
# Docker Compose version v2.x.x
# CONTAINER ID   IMAGE   COMMAND   CREATED   STATUS   PORTS   NAMES
```

If an `apt upgrade` screen asks about restarting services, press Enter. If it says a reboot is
needed: `ssh support-vps 'sudo reboot'`, wait a minute, carry on.

**Only if you used the 1 GB AMD Micro shape**, add 2 GB of swap so the image build does not run
out of memory:

```bash
sudo fallocate -l 2G /swapfile && sudo chmod 600 /swapfile && sudo mkswap /swapfile && sudo swapon /swapfile
echo '/swapfile none swap sw 0 0' | sudo tee -a /etc/fstab
```

## 7. Copy the code and the .env to the server (laptop)

Back in PowerShell in the project folder. First make the folder on the server:

```powershell
ssh support-vps 'mkdir -p ~/ai-customer-support'
```

Copy only what the server needs (the app code, the dependency lock and the Docker files):

```powershell
scp -r app pyproject.toml uv.lock .python-version Dockerfile .dockerignore docker-compose.yml support-vps:~/ai-customer-support/
```

Copy your real `.env` the same way. It travels encrypted over SSH and never touches GitHub or a chat:

```powershell
scp .env support-vps:~/ai-customer-support/.env
```

Now lock it down and set production values on the server:

```powershell
ssh support-vps 'cd ~/ai-customer-support && chmod 600 .env && sed -i "s/\r$//" .env && sed -i "s/^POLL_INTERVAL_SECONDS=.*/POLL_INTERVAL_SECONDS=600/" .env && grep -c "=$" .env'
# 0
```

What that did: only `ubuntu` can read `.env`; Windows line endings were removed (they can break
values inside Docker); the poll interval is 10 minutes, as the course recommends; and the last
number counts empty values. It should be `0`. If `DASHBOARD_PASSWORD` is still empty that is fine
until the dashboard page, but it makes the count 1.

**Supabase connection check.** Oracle VMs use IPv4, and Supabase's *direct* connection
(`db.<project>.supabase.co`) is IPv6-only. Print just the host part of your database URL:

```powershell
ssh support-vps "grep -o '@[^:/]*' ~/ai-customer-support/.env"
```

* Host ends in `pooler.supabase.com` → good.
* Host is `db.<something>.supabase.co` → in Supabase click **Connect**, copy the
  **Session pooler** connection string, put your database password in it, update `DATABASE_URL` in
  your laptop `.env`, and rerun the `scp .env` and `ssh ... chmod` commands above.

## 8. Stop the local poller

If the poller is running on your laptop, press **Ctrl+C** in that terminal. Two pollers on one
inbox both send replies.

## 9. Start it (on the server)

```powershell
ssh support-vps
```

```bash
cd ~/ai-customer-support
docker compose up -d --build
docker compose ps
```

The first build takes a few minutes. Both `api` and `poller` should show **Up**, and only `api`
lists a port: `127.0.0.1:8080->8080/tcp`.

Watch the poller:

```bash
docker compose logs -f poller
# ... INFO poller Polling every 600 seconds
```

Press Ctrl+C to stop *watching* (the bot keeps running).

`permission denied while trying to connect to the docker API` → you are still in an old SSH
session. `exit`, then `ssh support-vps` again.

## 10. Restrict database access (optional, recommended)

In Supabase: **Database settings** → **Network restrictions** → add `<YOUR_IPV4>/32` and
`<VM_IP>/32` → Save. If your plan does not show this, skip it.

## 11. Check

1. From your personal email, send a message to the demo Gmail address.
2. Within 10 minutes the poller log shows it processed (`docker compose logs poller`).
3. The reply arrives in your personal inbox, in the same thread.
4. The `events` table in Supabase has a new row.
5. On the server: `curl http://127.0.0.1:8080/health` prints `{"status":"ok"}`.
6. On your laptop, `http://<VM_IP>:8080` does **not** load. That is correct.

## Shipping an update later

After you change code on your laptop, copy the app again and rebuild:

```powershell
scp -r app pyproject.toml uv.lock support-vps:~/ai-customer-support/
ssh support-vps 'cd ~/ai-customer-support && docker compose up -d --build'
```

If you later push the project to GitHub, you can switch to the course's `git clone` + deploy key
method instead. Before pushing, make sure `.env.example` has no real values in it (the Google
client ID, secret and refresh token were blanked on 2026-12-09) and that an older commit does not
still contain them.

## 12. Ship the admin dashboard (after it works locally)

Do this only after `setup-dashboard.ps1` has run and the dashboard works on your laptop. From then
on the `Dockerfile` builds the dashboard too, so the server needs the `dashboard` folder, or
`docker compose up --build` fails with `"/dashboard/package.json": not found`.

1. Put `DASHBOARD_PASSWORD` (a long random password) in your laptop `.env`, then send `.env`
   again and rerun the lock-down line from step 7:

   ```powershell
   scp .env support-vps:~/ai-customer-support/.env
   ssh support-vps 'cd ~/ai-customer-support && chmod 600 .env && sed -i "s/\r$//" .env && sed -i "s/^POLL_INTERVAL_SECONDS=.*/POLL_INTERVAL_SECONDS=600/" .env && grep -c "=$" .env'
   # 0
   ```

2. Copy the code and the dashboard source. `node_modules` is left out: it is huge and the Docker
   build installs its own (Windows `tar` is built in):

   ```powershell
   tar -czf dashboard.tgz --exclude=node_modules --exclude=dist dashboard
   scp -r app Dockerfile .dockerignore dashboard.tgz support-vps:~/ai-customer-support/
   Remove-Item dashboard.tgz
   ssh support-vps 'cd ~/ai-customer-support && rm -rf dashboard && tar -xzf dashboard.tgz && rm dashboard.tgz && docker compose up -d --build'
   ```

3. Open it through an SSH tunnel. Keep this terminal open while you use the dashboard:

   ```powershell
   ssh -L 8080:localhost:8080 support-vps
   ```

   Go to http://localhost:8080 and log in with `DASHBOARD_USERNAME` (default `admin`) and
   `DASHBOARD_PASSWORD`. Close the tunnel and the page stops loading. That is correct. No new
   Oracle Security List rule is needed; port 8080 stays closed to the internet.

**Shipping an update later** now means repeating step 2 above (it copies `app` too).
