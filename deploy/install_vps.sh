#!/usr/bin/env bash
set -euo pipefail

# ============================================================================
# Fsub v2 — Local VPS Installer & CLI Manager (`sudo fsub-v2 ...`)
# ============================================================================
INSTALL_DIR="/opt/fsub-v2"
BIN_PATH="$INSTALL_DIR/bin/fsub-server"
SERVICE_NAME="fsub-server"
SOURCE_DIR="${SOURCE_DIR:-$(pwd)}"
BIN_SRC="${BIN_SRC:-$SOURCE_DIR/target/release/fsub-server}"

if [[ $EUID -ne 0 ]]; then
  echo "Jalankan sebagai root: sudo bash install_vps.sh"
  exit 1
fi

ensure_cargo() {
  if command -v cargo >/dev/null 2>&1; then
    return 0
  fi
  if [[ -f "$HOME/.cargo/env" ]]; then
    # shellcheck disable=SC1091
    source "$HOME/.cargo/env"
  fi
  if ! command -v cargo >/dev/null 2>&1; then
    echo "==> Menginstal Rust toolchain (rustup)..."
    curl --proto '=https' --tlsv1.2 -sSf https://sh.rustup.rs | sh -s -- -y
    # shellcheck disable=SC1091
    source "$HOME/.cargo/env"
  fi
}

echo "==> Menyiapkan direktori $INSTALL_DIR ..."
mkdir -p "$INSTALL_DIR/bin"

if [[ -f "$BIN_SRC" ]]; then
  echo "==> Menyalin binary lokal dari $BIN_SRC ..."
  cp -f "$BIN_SRC" "$BIN_PATH"
elif [[ -f "$SOURCE_DIR/Cargo.toml" ]]; then
  echo "==> Mengompilasi fsub-server secara lokal di $SOURCE_DIR ..."
  ensure_cargo
  cargo build --release --manifest-path "$SOURCE_DIR/Cargo.toml" --bin fsub-server
  cp -f "$SOURCE_DIR/target/release/fsub-server" "$BIN_PATH"
else
  echo "ERROR: Binary tidak ditemukan di '$BIN_SRC' dan tidak ada Cargo.toml di '$SOURCE_DIR'."
  echo "Sediakan binary lalu jalankan: sudo BIN_SRC=/path/ke/fsub-server bash install_vps.sh"
  exit 1
fi

chmod +x "$BIN_PATH"

if [[ ! -f "$INSTALL_DIR/.env" && -f "$SOURCE_DIR/.env.example" ]]; then
  cp "$SOURCE_DIR/.env.example" "$INSTALL_DIR/.env"
  echo "==> File $INSTALL_DIR/.env dibuat dari .env.example — WAJIB diedit sebelum start!"
fi

cat >/etc/systemd/system/${SERVICE_NAME}.service <<EOF
[Unit]
Description=Fsub v2 — Pure Rust Multi-FileSharing Bot & Seller Dashboard
After=network-online.target redis-server.service
Wants=network-online.target

[Service]
Type=simple
WorkingDirectory=${INSTALL_DIR}
EnvironmentFile=${INSTALL_DIR}/.env
ExecStart=${BIN_PATH}
Restart=always
RestartSec=3
MemoryMax=512M
LimitNOFILE=65535
StandardOutput=journal
StandardError=journal

[Install]
WantedBy=multi-user.target
EOF

# Install helper CLI `fsub-v2` (tanpa GitHub)
cat >/usr/local/bin/fsub-v2 <<EOF
#!/usr/bin/env bash
set -euo pipefail

INSTALL_DIR="${INSTALL_DIR}"
BIN_PATH="${BIN_PATH}"
SERVICE_NAME="${SERVICE_NAME}"
DEFAULT_SOURCE_DIR="${SOURCE_DIR}"

CMD="\${1:-status}"
case "\$CMD" in
  start)   systemctl start "\${SERVICE_NAME}" && systemctl status --no-pager "\${SERVICE_NAME}" ;;
  stop)    systemctl stop "\${SERVICE_NAME}" ;;
  restart) systemctl restart "\${SERVICE_NAME}" && systemctl status --no-pager "\${SERVICE_NAME}" ;;
  status)  systemctl status --no-pager "\${SERVICE_NAME}" ;;
  logs)    journalctl -u "\${SERVICE_NAME}" -f -n 100 ;;
  env)     \${EDITOR:-nano} "\${INSTALL_DIR}/.env" ;;
  update)
    SRC_DIR="\${2:-\${SOURCE_DIR:-\${DEFAULT_SOURCE_DIR}}}"
    NEW_BIN="\${BIN_PATH}.new"
    if [[ -n "\${BIN_SRC:-}" && -f "\${BIN_SRC}" ]]; then
      echo "==> Menyalin binary baru dari \${BIN_SRC} ..."
      cp -f "\${BIN_SRC}" "\${NEW_BIN}"
    elif [[ -f "\${SRC_DIR}/Cargo.toml" ]]; then
      echo "==> Rebuild dari source lokal di \${SRC_DIR} ..."
      if command -v cargo >/dev/null 2>&1; then
        CARGO_BIN="cargo"
      elif [[ -x "\$HOME/.cargo/bin/cargo" ]]; then
        CARGO_BIN="\$HOME/.cargo/bin/cargo"
      else
        echo "ERROR: cargo tidak ditemukan."
        exit 1
      fi
      "\${CARGO_BIN}" build --release --manifest-path "\${SRC_DIR}/Cargo.toml" --bin fsub-server
      cp -f "\${SRC_DIR}/target/release/fsub-server" "\${NEW_BIN}"
    else
      echo "ERROR: Tidak ada source Cargo.toml di '\${SRC_DIR}' dan BIN_SRC tidak diset."
      echo "Contoh: sudo BIN_SRC=/path/fsub-server fsub-v2 update"
      exit 1
    fi

    chmod +x "\${NEW_BIN}"
    systemctl stop "\${SERVICE_NAME}" || true
    mv -f "\${NEW_BIN}" "\${BIN_PATH}"
    systemctl start "\${SERVICE_NAME}"
    systemctl status --no-pager "\${SERVICE_NAME}"
    echo "Update lokal selesai!"
    ;;
  *)
    echo "Usage: fsub-v2 {start|stop|restart|status|logs|env|update [source_dir]}"
    exit 1
    ;;
esac
EOF
chmod +x /usr/local/bin/fsub-v2

systemctl daemon-reload
systemctl enable "${SERVICE_NAME}"

echo ""
echo "✅ Instalasi Fsub v2 (lokal, tanpa GitHub) selesai!"
echo "1. Edit konfigurasi : sudo fsub-v2 env"
echo "2. Jalankan service : sudo fsub-v2 start"
echo "3. Lihat live logs  : sudo fsub-v2 logs"
echo "4. Update lokal     : sudo fsub-v2 update   (atau sudo BIN_SRC=/path/binary fsub-v2 update)"
