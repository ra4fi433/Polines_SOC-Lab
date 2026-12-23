#!/usr/bin/env bash
set -euo pipefail

echo "=========================================="
echo "  Tailscale Installer for SOC Lab Node"
echo "=========================================="

if command -v tailscale >/dev/null 2>&1; then
    echo "[*] Tailscale is already installed."
else
    echo "[*] Installing Tailscale..."
    curl -fsSL https://tailscale.com/install.sh | sh
fi

echo "[*] Enabling and starting tailscaled service..."
sudo systemctl enable --now tailscaled

echo "[*] Connecting node to Tailscale network..."
echo "    (Follow the authentication URL displayed below if prompted)"
sudo tailscale up

echo ""
echo "[+] Tailscale setup complete!"
echo -n "[+] Your Tailscale IPv4 address is: "
tailscale ip -4