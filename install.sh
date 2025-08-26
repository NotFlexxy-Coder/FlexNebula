#!/usr/bin/env bash
set -euo pipefail

# ------------------------------------------------------------
# Pterodactyl "Nebula-like" Left Sidebar Theme — single-file installer
# File name: install.sh
# ------------------------------------------------------------
# What this does
# - Creates a simple left sidebar for server pages (Console, Files, etc.)
# - Injects one CSS and one JS file without rebuilding assets
# - Backs up your panel folder and supports easy restore
# - Works on most Pterodactyl 1.x installs (Laravel Blade layout)
#
# Default panel path: /var/www/pterodactyl (change with -p)
# Usage:
#   bash install.sh apply      # install/enable the theme
#   bash install.sh restore    # restore from latest backup made by this script
#   bash install.sh remove     # remove injected lines/files (keeps backup)
#   bash install.sh status     # show detected layout + injection status
#   bash install.sh help       # show help
# ------------------------------------------------------------

PANEL_DIR="/var/www/pterodactyl"
THEME_SLUG="nebula-lite"
ASSET_DIR="public/themes/${THEME_SLUG}"
TAG_START="<!-- ${THEME_SLUG}:start -->"
TAG_END="<!-- ${THEME_SLUG}:end -->"
INJECT_BLOCK=$(cat <<'HTML'
<!-- nebula-lite:start -->
<link rel="stylesheet" href="/themes/nebula-lite/nebula.css">
<script defer src="/themes/nebula-lite/nebula.js"></script>
<!-- nebula-lite:end -->
HTML
)

print_help(){
  cat <<EOF
Pterodactyl Nebula-like Theme (left sidebar)

Usage: $0 [apply|restore|remove|status|help] [-p PANEL_DIR]

Options:
  -p PATH   Path to your Pterodactyl panel (default: /var/www/pterodactyl)

Examples:
  sudo bash $0 apply -p /var/www/pterodactyl
  sudo bash $0 restore
EOF
}

need_root(){
  if [[ $EUID -ne 0 ]]; then
    echo "[!] Please run as root (sudo)." >&2
    exit 1
  fi
}

parse_args(){
  ACTION="help"
  while (( "$#" )); do
    case "$1" in
      apply|restore|remove|status|help) ACTION="$1"; shift ;;
      -p) PANEL_DIR="$2"; shift 2 ;;
      *) echo "[!] Unknown arg: $1"; print_help; exit 1 ;;
    esac
  done
}

# Detect a Blade layout we can safely inject into
find_layout(){
  local c1="${PANEL_DIR}/resources/views/layouts/app.blade.php"
  local c2="${PANEL_DIR}/resources/views/layouts/base.blade.php"
  local c3="${PANEL_DIR}/resources/views/layouts/admin.blade.php"
  if [[ -f "$c1" ]]; then LAYOUT_FILE="$c1"; return 0; fi
  if [[ -f "$c2" ]]; then LAYOUT_FILE="$c2"; return 0; fi
  if [[ -f "$c3" ]]; then LAYOUT_FILE="$c3"; return 0; fi
  return 1
}

backup_panel(){
  mkdir -p "${PANEL_DIR}/.backups"
  local ts
  ts=$(date +%Y%m%d-%H%M%S)
  local out="${PANEL_DIR}/.backups/${THEME_SLUG}-${ts}.tar.gz"
  echo "[*] Creating backup: $out"
  tar -czf "$out" -C "${PANEL_DIR}" .
  echo "$out"
}

latest_backup(){
  ls -1t "${PANEL_DIR}/.backups/${THEME_SLUG}-"*.tar.gz 2>/dev/null | head -n1 || true
}

install_assets(){
  echo "[*] Installing assets into ${PANEL_DIR}/${ASSET_DIR}"
  mkdir -p "${PANEL_DIR}/${ASSET_DIR}"

  # Write CSS
  cat > "${PANEL_DIR}/${ASSET_DIR}/nebula.css" <<'CSS'
/* ------------------------------------------------------------
   Nebula-lite minimal CSS
   - Adds fixed left sidebar on server pages
   - Pushes main content to the right
   - Keeps styles lightweight to avoid conflicts
-------------------------------------------------------------*/
:root { --nebula-width: 220px; }

body.nebula-has-sidebar {
  padding-left: var(--nebula-width);
}

#nebula-sidebar {
  position: fixed;
  top: 0; left: 0; bottom: 0;
  width: var(--nebula-width);
  overflow-y: auto;
  background: #0f172a; /* slate-900 */
  border-right: 1px solid rgba(255,255,255,.08);
  z-index: 9999;
}
#nebula-sidebar .nebula-brand {
  display: flex; align-items: center; gap: 10px;
  padding: 16px 14px; color: #fff; font-weight: 600; font-size: 16px;
  border-bottom: 1px solid rgba(255,255,255,.08);
}
#nebula-sidebar .nebula-brand img { height: 22px; width: 22px; }

#nebula-sidebar nav { padding: 10px; }
#nebula-sidebar a {
  display: flex; align-items: center; gap: 10px;
  padding: 10px 12px; margin: 4px 0;
  color: #cbd5e1; text-decoration: none; border-radius: 10px;
}
#nebula-sidebar a:hover { background: rgba(255,255,255,.06); color:#fff; }
#nebula-sidebar a.active { background: rgba(99,102,241,.25); color: #fff; }
#nebula-sidebar .nebula-section { margin-top: 10px; }
#nebula-sidebar .nebula-section .title {
  font-size: 11px; letter-spacing: .08em; text-transform: uppercase;
  color: #64748b; padding: 10px 12px; margin-top: 6px;
}

/* Try to hide any default tab rows to reduce duplication */
.nebula-hide-tabs [role="tablist"],
.nebula-hide-tabs .tabbar,
.nebula-hide-tabs .nav-tabs { display: none !important; }

/* Make common containers stretch after sidebar shift */
.container, .content, main, #app { max-width: 100% !important; }
CSS

  # Write JS
  cat > "${PANEL_DIR}/${ASSET_DIR}/nebula.js" <<'JS'
(function(){
  const onReady = (fn) => (document.readyState === 'loading') ? document.addEventListener('DOMContentLoaded', fn) : fn();

  function isServerPage(){
    // Pterodactyl typically: /server/<uuid>[/sub]
    const parts = window.location.pathname.split('/').filter(Boolean);
    const idx = parts.indexOf('server');
    return idx >= 0 && parts.length >= idx + 1;
  }

  function serverUUID(){
    const parts = window.location.pathname.split('/').filter(Boolean);
    const idx = parts.indexOf('server');
    return (idx >= 0 && parts[idx+1]) ? parts[idx+1] : null;
  }

  function link(href, label){
    const a = document.createElement('a');
    a.href = href; a.textContent = label; return a;
  }

  function icon(txt){
    const span = document.createElement('span');
    span.textContent = '•';
    span.style.opacity = .7; span.style.marginRight = '6px';
    return span;
  }

  function buildSidebar(){
    if(document.getElementById('nebula-sidebar')) return; // already present
    const uuid = serverUUID();
    const base = uuid ? `/server/${uuid}` : null;

    const wrap = document.createElement('aside');
    wrap.id = 'nebula-sidebar';

    const brand = document.createElement('div');
    brand.className = 'nebula-brand';
    const img = document.querySelector('link[rel="icon"], link[rel="shortcut icon"]');
    const logo = document.createElement('img');
    logo.src = img ? (img.href || img.getAttribute('href')) : 'data:image/svg+xml,<svg xmlns="http://www.w3.org/2000/svg" width="24" height="24"/>';
    const title = document.createElement('span');
    title.textContent = document.title.replace(/\s*\|.*$/, '');
    brand.appendChild(logo); brand.appendChild(title);

    const nav = document.createElement('nav');

    function addSection(titleText, links){
      const sec = document.createElement('div'); sec.className = 'nebula-section';
      if(titleText){
        const t = document.createElement('div'); t.className = 'title'; t.textContent = titleText; sec.appendChild(t);
      }
      links.forEach(([href, label]) => {
        const a = link(href, label); a.prepend(icon(''));
        if(href === window.location.pathname) a.classList.add('active');
        sec.appendChild(a);
      });
      nav.appendChild(sec);
    }

    if(base){
      addSection('Server', [
        [base, 'Console'],
        [`${base}/files`, 'Files'],
        [`${base}/databases`, 'Databases'],
        [`${base}/schedules`, 'Schedules'],
        [`${base}/users`, 'Users'],
        [`${base}/backups`, 'Backups'],
        [`${base}/network`, 'Network'],
        [`${base}/startup`, 'Startup'],
        [`${base}/settings`, 'Settings'],
      ]);
    }

    // Generic top-level areas (best-effort)
    addSection('Main', [
      ['/', 'Dashboard'],
      ['/account', 'Account'],
      ['/account/api', 'API Tokens'],
      ['/account/security', 'Security'],
      ['/auth/logout', 'Logout'],
    ]);

    wrap.appendChild(brand);
    wrap.appendChild(nav);
    document.body.appendChild(wrap);
    document.body.classList.add('nebula-has-sidebar');

    // Hide tab bars when on server pages to avoid duplication
    if(isServerPage()) document.body.classList.add('nebula-hide-tabs');

    // Keep active state updated on navigation within panel (turbolinks-like apps)
    const observe = new MutationObserver(() => {
      document.querySelectorAll('#nebula-sidebar a').forEach(a => {
        a.classList.toggle('active', a.pathname === window.location.pathname);
      });
    });
    observe.observe(document.body, {childList:true, subtree:true});
  }

  onReady(buildSidebar);
})();
JS
}

inject_layout(){
  find_layout || { echo "[!] Could not find a Blade layout to inject."; exit 1; }
  echo "[*] Found layout: ${LAYOUT_FILE}"
  if grep -q "${THEME_SLUG}:start" "$LAYOUT_FILE"; then
    echo "[i] Injection already present in layout. Skipping."; return 0
  fi

  # Insert before </head> if possible, else append to end
  if grep -q "</head>" "$LAYOUT_FILE"; then
    sed -i "/<\\/head>/i ${TAG_START}\n<link rel=\"stylesheet\" href=\"/themes/${THEME_SLUG}/nebula.css\">\n<script defer src=\"/themes/${THEME_SLUG}/nebula.js\"></script>\n${TAG_END}" "$LAYOUT_FILE"
  else
    echo -e "\n${INJECT_BLOCK}\n" >> "$LAYOUT_FILE"
  fi
  echo "[*] Injected asset includes into layout."
}

remove_injection(){
  find_layout || { echo "[!] Could not find a Blade layout to modify."; exit 1; }
  if grep -q "${THEME_SLUG}:start" "$LAYOUT_FILE"; then
    # delete between tags
    sed -i "/${THEME_SLUG}:start/,/${THEME_SLUG}:end/d" "$LAYOUT_FILE"
    echo "[*] Removed injected block from layout."
  else
    echo "[i] No injected block found in layout."
  fi
  # Optionally remove assets
  if [[ -d "${PANEL_DIR}/${ASSET_DIR}" ]]; then
    rm -rf "${PANEL_DIR}/${ASSET_DIR}"
    echo "[*] Removed ${ASSET_DIR} assets."
  fi
}

show_status(){
  echo "Panel dir: ${PANEL_DIR}"
  if find_layout; then
    echo "Layout: ${LAYOUT_FILE}"
    if grep -q "${THEME_SLUG}:start" "$LAYOUT_FILE"; then
      echo "Injection: PRESENT"
    else
      echo "Injection: not present"
    fi
  else
    echo "Layout: not found"
  fi
  if [[ -d "${PANEL_DIR}/${ASSET_DIR}" ]]; then
    echo "Assets dir: present (${ASSET_DIR})"
  else
    echo "Assets dir: not present"
  fi
  local b
  b=$(latest_backup)
  if [[ -n "$b" ]]; then
    echo "Latest backup: $b"
  else
    echo "Latest backup: (none yet)"
  fi
}

apply_theme(){
  need_root
  [[ -d "$PANEL_DIR" ]] || { echo "[!] PANEL_DIR not found: $PANEL_DIR"; exit 1; }
  local bkp
  bkp=$(backup_panel)
  install_assets
  inject_layout
  echo "\n[✓] Nebula-like theme applied."
  echo "    Backup created at: $bkp"
  echo "    If something looks off, run:  sudo bash $0 remove  OR  sudo bash $0 restore"
}

restore_backup(){
  need_root
  local b
  b=$(latest_backup)
  if [[ -z "$b" ]]; then
    echo "[!] No backup found in ${PANEL_DIR}/.backups/"; exit 1
  fi
  echo "[*] Restoring from $b"
  tmpdir=$(mktemp -d)
  tar -xzf "$b" -C "$tmpdir"
  rsync -a --delete "$tmpdir"/ "$PANEL_DIR"/
  rm -rf "$tmpdir"
  echo "[✓] Restore complete."
}

main(){
  parse_args "$@"
  case "$ACTION" in
    help) print_help ;;
    status) show_status ;;
    apply) apply_theme ;;
    remove) need_root; remove_injection; echo "[✓] Removed theme injection." ;;
    restore) restore_backup ;;
  esac
}

main "$@"
