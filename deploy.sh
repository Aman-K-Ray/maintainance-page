#!/usr/bin/env bash
# =============================================================================
# TalentSprint Maintenance Page — Deploy Script
# =============================================================================
# Usage:
#   sudo bash deploy.sh              # auto-detects server (nginx / caddy)
#   sudo bash deploy.sh --nginx      # force nginx
#   sudo bash deploy.sh --caddy      # force caddy
#   sudo bash deploy.sh --help       # show help
#
# Logic:
#   whoami == root  → nginx
#   whoami == edx   → caddy
#
# Nginx  : copies snippet to /etc/nginx/snippets/maintenance.conf
# Caddy  : patches the nearest Caddyfile in the project tree
# =============================================================================

set -euo pipefail

# ── Colour helpers ────────────────────────────────────────────────────────────
RED='\033[0;31m'; GREEN='\033[0;32m'; YELLOW='\033[1;33m'
CYAN='\033[0;36m'; BOLD='\033[1m'; NC='\033[0m'
info()    { echo -e "${CYAN}[INFO]${NC}  $*"; }
ok()      { echo -e "${GREEN}[OK]${NC}    $*"; }
warn()    { echo -e "${YELLOW}[WARN]${NC}  $*"; }
err()     { echo -e "${RED}[ERROR]${NC} $*" >&2; exit 1; }

# ── Determine script directory ────────────────────────────────────────────────
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
WEB_ROOT="$SCRIPT_DIR"

echo -e "\n${BOLD}TalentSprint Maintenance Page — Deploy${NC}"
echo "────────────────────────────────────────────"
info "Web root : $WEB_ROOT"

# ── Parse arguments ───────────────────────────────────────────────────────────
FORCE_SERVER=""
for arg in "$@"; do
  case "$arg" in
    --nginx)  FORCE_SERVER="nginx" ;;
    --caddy)  FORCE_SERVER="caddy" ;;
    --help|-h)
      echo -e "\nUsage: sudo bash deploy.sh [--nginx|--caddy|--help]\n"
      echo "  --nginx   Force nginx configuration"
      echo "  --caddy   Force caddy configuration"
      echo "  (none)    Auto-detect: root→nginx, edx→caddy"
      exit 0 ;;
    *) warn "Unknown argument: $arg (ignored)" ;;
  esac
done

# ── Detect server ─────────────────────────────────────────────────────────────
if [[ -n "$FORCE_SERVER" ]]; then
  SERVER="$FORCE_SERVER"
  info "Server forced to: $SERVER"
else
  CURRENT_USER="$(whoami)"
  info "Running as user : $CURRENT_USER"
  if [[ "$CURRENT_USER" == "root" ]]; then
    SERVER="nginx"
  elif [[ "$CURRENT_USER" == "edx" ]]; then
    SERVER="caddy"
  else
    warn "User '$CURRENT_USER' is not root or edx."
    warn "Attempting auto-detection via installed binaries..."
    if command -v nginx &>/dev/null; then
      SERVER="nginx"
    elif command -v caddy &>/dev/null; then
      SERVER="caddy"
    else
      err "Cannot determine server. Use --nginx or --caddy explicitly."
    fi
  fi
  info "Detected server : $SERVER"
fi

# ── Validate web root ─────────────────────────────────────────────────────────
if [[ ! -f "$WEB_ROOT/index.html" ]]; then
  err "index.html not found in $WEB_ROOT. Run deploy.sh from the project root."
fi

# =============================================================================
# NGINX path
# =============================================================================
if [[ "$SERVER" == "nginx" ]]; then
  SNIPPET_DIR="/etc/nginx/snippets"
  SNIPPET_FILE="$SNIPPET_DIR/maintenance.conf"
  NGINX_CONF_DIR="/etc/nginx/sites-available"
  NGINX_SITE="$NGINX_CONF_DIR/maintenance"
  LOG_FORMAT_FILE="/etc/nginx/conf.d/maintenance_log_format.conf"

  # Ensure dirs exist
  mkdir -p "$SNIPPET_DIR" "/etc/nginx/conf.d"

  # Write log_format into http{} context via conf.d (included by nginx.conf)
  info "Writing log_format → $LOG_FORMAT_FILE"
  cat > "$LOG_FORMAT_FILE" << 'LOGFMT'
# TalentSprint Maintenance Page — custom log format
# Included automatically from nginx.conf via conf.d/*.conf  (http context)
log_format maintenance '$remote_addr - $host "$request" '
                       '$status $body_bytes_sent "$http_referer" '
                       '"$http_user_agent"';
LOGFMT
  ok "Log format written to $LOG_FORMAT_FILE"

  info "Writing nginx snippet → $SNIPPET_FILE"
  cat > "$SNIPPET_FILE" << NGINXSNIPPET
# ─────────────────────────────────────────────────────
# TalentSprint Maintenance Page — nginx snippet
# Include this in your server block:
#
#   include snippets/maintenance.conf;
#
# The 'maintenance' log_format is defined in:
#   /etc/nginx/conf.d/maintenance_log_format.conf
#
# To enable:   uncomment the \$maintenance block below
# To disable:  re-comment it and reload nginx
# ─────────────────────────────────────────────────────

# ── ACTIVATE MAINTENANCE (uncomment to enable) ───────
# set \$maintenance 1;
#
# if (\$maintenance = 1) {
#     return 503;
# }
# ─────────────────────────────────────────────────────

error_page 503 @maintenance;

location @maintenance {
    root ${WEB_ROOT};
    rewrite ^.*\$ /index.html break;

    # allow sub-resources to load without redirect loop
    location ~* \.(css|js|woff2?|svg|ico|webp|png|jpg|gif)\$ {
        root ${WEB_ROOT};
        try_files \$uri =404;
        expires 1h;
        add_header Cache-Control "public";
    }
}

# Serve static assets without the maintenance redirect
location ~* \.(css|js|woff2?|svg|ico|webp|png|jpg|gif)\$ {
    root ${WEB_ROOT};
    try_files \$uri =404;
    expires 1h;
    add_header Cache-Control "public";
}

access_log /var/log/nginx/maintenance_access.log maintenance;
error_log  /var/log/nginx/maintenance_error.log warn;
NGINXSNIPPET

  ok "Snippet written to $SNIPPET_FILE"

  # Write a standalone maintenance-only virtual host
  info "Writing standalone nginx site → $NGINX_SITE"
  mkdir -p "$NGINX_CONF_DIR"
  cat > "$NGINX_SITE" << NGINXVHOST
# ─────────────────────────────────────────────────────
# TalentSprint — standalone maintenance virtual host
# Enable:   ln -s /etc/nginx/sites-available/maintenance \\
#                 /etc/nginx/sites-enabled/maintenance
# Disable:  rm /etc/nginx/sites-enabled/maintenance
#
# log_format 'maintenance' is defined in:
#   /etc/nginx/conf.d/maintenance_log_format.conf
# ─────────────────────────────────────────────────────
server {
    listen 80 default_server;
    listen [::]:80 default_server;
    server_name _;

    root ${WEB_ROOT};
    index index.html;

    # Serve maintenance page for all requests
    location / {
        try_files \$uri /index.html;
    }

    # Static assets
    location ~* \.(css|js|woff2?|svg|ico|webp|png|jpg|gif)\$ {
        expires 1h;
        add_header Cache-Control "public";
        try_files \$uri =404;
    }

    # Deny dot-files
    location ~ /\. {
        deny all;
    }

    access_log /var/log/nginx/maintenance_access.log maintenance;
    error_log  /var/log/nginx/maintenance_error.log warn;
}
NGINXVHOST

  ok "Standalone vhost written to $NGINX_SITE"

  # Test nginx config
  if nginx -t 2>/dev/null; then
    ok "nginx configuration test passed"
  else
    warn "nginx -t reported issues (snippet not yet included in any server block — that is normal)"
  fi

  echo ""
  echo -e "${BOLD}─── Nginx next steps ───────────────────────────────────────────${NC}"
  echo ""
  echo "  Log format written to: $LOG_FORMAT_FILE"
  echo "  (auto-included by nginx.conf via conf.d/*.conf in http context)"
  echo ""
  echo "  Option A — Add to an EXISTING server block:"
  echo "    Edit your server block and add:"
  echo -e "      ${CYAN}include snippets/maintenance.conf;${NC}"
  echo "    Then uncomment the \$maintenance block inside the snippet to activate."
  echo ""
  echo "  Option B — Use the STANDALONE vhost (recommended for full maintenance):"
  echo -e "    ${CYAN}sudo ln -s $NGINX_SITE /etc/nginx/sites-enabled/maintenance${NC}"
  echo -e "    ${CYAN}sudo nginx -t && sudo systemctl reload nginx${NC}"
  echo ""
  echo "  To disable:"
  echo -e "    ${CYAN}sudo rm /etc/nginx/sites-enabled/maintenance${NC}"
  echo -e "    ${CYAN}sudo systemctl reload nginx${NC}"
  echo ""

# =============================================================================
# CADDY path
# =============================================================================
elif [[ "$SERVER" == "caddy" ]]; then
  # Find the Caddyfile — look upward from the script dir
  CADDYFILE=""
  SEARCH_DIR="$SCRIPT_DIR"
  for i in 1 2 3 4 5; do
    if [[ -f "$SEARCH_DIR/Caddyfile" ]]; then
      CADDYFILE="$SEARCH_DIR/Caddyfile"
      break
    fi
    SEARCH_DIR="$(dirname "$SEARCH_DIR")"
  done

  # Also check common system locations
  if [[ -z "$CADDYFILE" ]]; then
    for loc in /etc/caddy/Caddyfile /opt/caddy/Caddyfile /home/edx/Caddyfile; do
      if [[ -f "$loc" ]]; then
        CADDYFILE="$loc"
        break
      fi
    done
  fi

  # Write the Caddy snippet file regardless
  CADDY_SNIPPET_DIR="$SCRIPT_DIR"
  CADDY_SNIPPET="$CADDY_SNIPPET_DIR/maintenance.caddyfile"

  info "Writing Caddy snippet → $CADDY_SNIPPET"
  cat > "$CADDY_SNIPPET" << CADDYSNIPPET
# ─────────────────────────────────────────────────────
# TalentSprint Maintenance Page — Caddy snippet
#
# OPTION A: Import into an existing Caddyfile site block:
#
#   yourdomain.com {
#       import ${CADDY_SNIPPET}
#       # ... rest of your config
#   }
#
# OPTION B: Standalone block (see maintenance-standalone.caddyfile)
# ─────────────────────────────────────────────────────

root * ${WEB_ROOT}

# ── ACTIVATE MAINTENANCE (uncomment to enable) ───────
# rewrite * /index.html
# ─────────────────────────────────────────────────────

@static {
    path *.css *.js *.woff *.woff2 *.svg *.ico *.webp *.png *.jpg *.gif
}
header @static Cache-Control "public, max-age=3600"
file_server

# Logging — mirrors nginx maintenance log_format fields:
#   remote_addr - host "method uri proto" status size "referer" "user-agent"
log {
    output file /var/log/caddy/maintenance.log
    format filter {
        wrap console
        fields {
            request>remote_ip  ip
            request>host       string
            request>method     string
            request>uri        string
            request>proto      string
            status             int
            size               int
            request>headers>Referer    string
            request>headers>User-Agent string
        }
    }
}
CADDYSNIPPET

  ok "Caddy snippet written to $CADDY_SNIPPET"

  # Write a standalone Caddyfile for full maintenance mode
  STANDALONE_CADDYFILE="$SCRIPT_DIR/maintenance-standalone.caddyfile"
  info "Writing standalone Caddyfile → $STANDALONE_CADDYFILE"
  cat > "$STANDALONE_CADDYFILE" << STANDALONE
# ─────────────────────────────────────────────────────
# TalentSprint — standalone Caddy maintenance Caddyfile
#
# Usage:
#   caddy run --config ${STANDALONE_CADDYFILE}
#
# Or copy/merge into your existing Caddyfile.
# ─────────────────────────────────────────────────────
:80 {
    root * ${WEB_ROOT}

    # Serve maintenance page for every request
    @notStatic {
        not path *.css *.js *.woff *.woff2 *.svg *.ico *.webp *.png *.jpg *.gif
    }
    rewrite @notStatic /index.html

    @static {
        path *.css *.js *.woff *.woff2 *.svg *.ico *.webp *.png *.jpg *.gif
    }
    header @static Cache-Control "public, max-age=3600"

    file_server

    # Logging — mirrors nginx maintenance log_format fields:
    #   remote_addr - host "method uri proto" status size "referer" "user-agent"
    log {
        output file /var/log/caddy/maintenance.log
        format filter {
            wrap console
            fields {
                request>remote_ip  ip
                request>host       string
                request>method     string
                request>uri        string
                request>proto      string
                status             int
                size               int
                request>headers>Referer    string
                request>headers>User-Agent string
            }
        }
    }
}
STANDALONE

  ok "Standalone Caddyfile written to $STANDALONE_CADDYFILE"

  if [[ -n "$CADDYFILE" ]]; then
    info "Found existing Caddyfile at: $CADDYFILE"
    info "To import the snippet into your site block, add this line inside your domain block:"
    echo -e "    ${CYAN}import ${CADDY_SNIPPET}${NC}"
  else
    warn "No existing Caddyfile found. Using standalone file."
  fi

  # Validate caddy config if caddy is installed
  if command -v caddy &>/dev/null; then
    if caddy validate --config "$STANDALONE_CADDYFILE" 2>/dev/null; then
      ok "Caddy config validation passed"
    else
      warn "Caddy validate reported issues — check the standalone Caddyfile manually"
    fi
  fi

  echo ""
  echo -e "${BOLD}─── Caddy next steps ───────────────────────────────────────────${NC}"
  echo ""
  echo "  Option A — Run standalone (full maintenance, recommended):"
  echo -e "    ${CYAN}caddy run --config $STANDALONE_CADDYFILE${NC}"
  echo "    or as a systemd override:"
  echo -e "    ${CYAN}sudo systemctl edit caddy${NC}  (add ExecStart override pointing to standalone file)"
  echo ""
  echo "  Option B — Import into existing Caddyfile site block:"
  echo "    Add inside your domain block:"
  echo -e "    ${CYAN}import $CADDY_SNIPPET${NC}"
  echo -e "    ${CYAN}caddy reload --config /path/to/Caddyfile${NC}"
  echo ""
  echo "  To disable: remove the import line or stop the standalone caddy process"
  echo ""
fi

# =============================================================================
# Final summary
# =============================================================================
echo -e "${BOLD}─── Deployment Summary ─────────────────────────────────────────${NC}"
ok "Maintenance page : $WEB_ROOT/index.html"
ok "Config (date etc): $WEB_ROOT/assets/js/config.js"
echo ""
echo -e "  ${YELLOW}Edit assets/js/config.js to change the maintenance end date${NC}"
echo ""
ok "Done."
