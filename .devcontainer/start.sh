#!/bin/bash
# Идемпотентный подъём рабочего места: SSH-ключ, Chromium, CDP на 9222, туннель, публикация URL в репозиторий.
R=/workspaces/book-memory
L=$R/codespace-boot.log
exec >>"$L" 2>&1
echo "===== $(date -u +%FT%TZ) start ====="
mkdir -p ~/.ssh
grep -q 'arena-2026-11-25' ~/.ssh/authorized_keys 2>/dev/null || \
  echo 'ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIDqt0ypx1h66GU9TJKKzOC1tNBXe6z7wvyAo3gKqEEKT arena-2026-11-25' >> ~/.ssh/authorized_keys
chmod 700 ~/.ssh; chmod 600 ~/.ssh/authorized_keys

# --- chromium
if [ ! -x "$HOME/.cache/ms-playwright/chromium-1000/chrome-linux/chrome" ] && ! ls "$HOME"/.cache/ms-playwright/chromium-*/chrome-linux/chrome >/dev/null 2>&1; then
  echo "ставлю chromium..."
  (sudo apt-get update -qq && sudo apt-get install -y -qq chromium-browser >/dev/null 2>&1) || true
  python3 -m pip install -q playwright 2>/dev/null
  python3 -m playwright install chromium 2>&1 | tail -3
  python3 -m playwright install-deps chromium 2>&1 | tail -2
fi
CHROME=$(ls "$HOME"/.cache/ms-playwright/chromium-*/chrome-linux/chrome 2>/dev/null | head -1)
[ -z "$CHROME" ] && CHROME=$(command -v chromium || command -v chromium-browser || command -v google-chrome)
echo "chrome=$CHROME"

# --- профиль и запуск
mkdir -p "$R/profiles/p1"
if ! curl -s -m 3 http://127.0.0.1:9222/json/version >/dev/null; then
  [ -n "$CHROME" ] && setsid nohup "$CHROME" --headless=new --no-sandbox --disable-dev-shm-usage \
    --disable-gpu --remote-debugging-port=9222 --remote-debugging-address=127.0.0.1 \
    --remote-allow-origins='*' --window-size=1200,800 \
    --user-data-dir="$R/profiles/p1" about:blank >/tmp/chrome.log 2>&1 &
  sleep 6
  curl -s -m 3 http://127.0.0.1:9222/json/version | head -c 120; echo
fi

# --- cloudflared
[ -x /usr/local/bin/cloudflared ] || { sudo curl -sL -o /usr/local/bin/cloudflared https://github.com/cloudflare/cloudflared/releases/latest/download/cloudflared-linux-amd64 && sudo chmod +x /usr/local/bin/cloudflared; }
if ! pgrep -f 'cloudflared tunnel' >/dev/null; then
  setsid nohup /usr/local/bin/cloudflared tunnel --url http://127.0.0.1:9222 --no-autoupdate >/tmp/cf.log 2>&1 &
  sleep 15
fi
URL=$(grep -oE 'https://[a-z0-9-]+\.trycloudflare\.com' /tmp/cf.log | head -1)
echo "tunnel=$URL"
if [ -n "$URL" ]; then
  echo "$URL" > "$R/tunnel.txt"
  git -C "$R" add tunnel.txt codespace-boot.log .devcontainer 2>/dev/null
  git -C "$R" -c user.email=a@cs -c user.name=cs commit -qm "codespace: tunnel ${URL}" 2>/dev/null
  git -C "$R" push -q origin HEAD:main 2>&1 | tail -2
fi
echo "===== готово $(date -u +%FT%TZ) ====="
