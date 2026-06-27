# TalentSprint — Maintenance Page

A fully self-contained static maintenance page.  
All assets (Bootstrap CSS/JS, Metropolis font) are bundled locally — **no CDN required**.

---

## Project layout

```
maintenance-page/
├── index.html                   ← The maintenance page
├── deploy.sh                    ← Auto-deploy script (nginx or caddy)
├── README.md
│
├── assets/
│   ├── css/
│   │   ├── bootstrap.min.css    ← Bootstrap 5.3.3 (local)
│   │   └── metropolis.css       ← Metropolis font face declarations (local)
│   ├── js/
│   │   ├── bootstrap.bundle.min.js  ← Bootstrap JS bundle (local)
│   │   └── config.js            ← ⭐ Edit this to change the countdown date
│   ├── fonts/
│   │   └── metropolis/          ← All Metropolis .woff / .woff2 files
│   └── images/
│       ├── favicon.svg
│       └── ts-logo.svg
│
├── nginx/
│   ├── maintenance.conf         ← Snippet for /etc/nginx/snippets/
│   └── maintenance-site.conf    ← Standalone virtual host
│
└── caddy/
    ├── maintenance.caddyfile    ← Snippet to import into an existing Caddyfile
    └── Caddyfile                ← Standalone Caddyfile
```

---

## Quick start

### 1. Copy project to server

```bash
sudo cp -r maintenance-page /var/www/maintenance-page
sudo chown -R www-data:www-data /var/www/maintenance-page   # nginx
# or
sudo chown -R caddy:caddy /var/www/maintenance-page          # caddy
```

### 2. Edit the countdown date

```bash
nano /var/www/maintenance-page/assets/js/config.js
```

Change `endDate` to your maintenance window end time (ISO 8601, server local time):

```js
var MAINTENANCE_CONFIG = {
  endDate : "2026-09-28T23:00:00",   // ← change this
  heading : "We'll Be Back Soon!",
  message : "Our website is currently undergoing scheduled maintenance...",
  title   : "TalentSprint | Scheduled Maintenance"
};
```

### 3. Deploy

Run the deploy script — it auto-detects `root` (nginx) or `edx` (caddy):

```bash
cd /var/www/maintenance-page
sudo bash deploy.sh
```

Or force a specific server:

```bash
sudo bash deploy.sh --nginx
sudo bash deploy.sh --caddy
```

---

## Nginx — detailed setup

### Option A: Snippet in an existing server block

The script writes `/etc/nginx/snippets/maintenance.conf`.  
Add it to your existing server block:

```nginx
server {
    listen 80;
    server_name yourdomain.com;

    include snippets/maintenance.conf;   # ← add this

    location / { ... }
}
```

**To activate** maintenance mode, uncomment inside the snippet:

```nginx
set $maintenance 1;

if ($maintenance = 1) {
    return 503;
}
```

```bash
sudo nginx -t && sudo systemctl reload nginx
```

**To deactivate**, re-comment those lines and reload.

---

### Option B: Standalone virtual host (full site maintenance)

```bash
# Enable
sudo ln -s /etc/nginx/sites-available/maintenance \
           /etc/nginx/sites-enabled/maintenance
sudo nginx -t && sudo systemctl reload nginx

# Disable
sudo rm /etc/nginx/sites-enabled/maintenance
sudo systemctl reload nginx
```

> If the generated path in the config doesn't match `/var/www/maintenance-page`,
> edit `nginx/maintenance.conf` and `nginx/maintenance-site.conf` and update the
> `root` directive.

---

## Caddy — detailed setup

### Option A: Import snippet into existing Caddyfile

```caddyfile
yourdomain.com {
    import /var/www/maintenance-page/caddy/maintenance.caddyfile

    # ... rest of your config
}
```

**To activate**, uncomment inside `caddy/maintenance.caddyfile`:

```caddyfile
rewrite * /index.html
```

```bash
caddy reload --config /path/to/your/Caddyfile
```

---

### Option B: Standalone Caddyfile

```bash
# Run directly
caddy run --config /var/www/maintenance-page/caddy/Caddyfile

# Or as systemd override
sudo systemctl edit caddy
# Add:
# [Service]
# ExecStart=
# ExecStart=/usr/bin/caddy run --environ \
#   --config /var/www/maintenance-page/caddy/Caddyfile

sudo systemctl daemon-reload && sudo systemctl restart caddy
```

**To disable**, restore the original caddy systemd ExecStart and restart.

---

## Customisation

| What                | Where                              |
|---------------------|------------------------------------|
| Countdown end date  | `assets/js/config.js` → `endDate`  |
| Page heading        | `assets/js/config.js` → `heading`  |
| Body message        | `assets/js/config.js` → `message`  |
| Browser tab title   | `assets/js/config.js` → `title`    |
| Logo image          | Replace `assets/images/ts-logo.svg`|
| Favicon             | Replace `assets/images/favicon.svg`|
| Brand colour (#d71920) | `index.html` `<style>` block    |

---

## Requirements

- Ubuntu 22.04 or 24.04 LTS
- nginx **or** Caddy (v2+)
- No internet access needed at runtime (fully offline)

---

## Permissions quick reference

```bash
# nginx
sudo chown -R www-data:www-data /var/www/maintenance-page
sudo find /var/www/maintenance-page -type d -exec chmod 755 {} \;
sudo find /var/www/maintenance-page -type f -exec chmod 644 {} \;

# caddy
sudo chown -R caddy:caddy /var/www/maintenance-page
```
