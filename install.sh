#!/bin/bash

# Root ဖြင့် run နေခြင်းဟုတ်မဟုတ် စစ်ဆေးခြင်း
if [ "$EUID" -ne 0 ]; then
  echo "[-] Please run as root (sudo -i)"
  exit 1
fi

echo "=========================================="
echo "   Setting up Home VPN Manager (New VPS)  "
echo "=========================================="

# ၁။ လိုအပ်သော packages များကို install လုပ်ခြင်း
echo "[*] Updating system and installing required packages..."
apt update && apt upgrade -y
apt install -y curl wget git ufw net-tools build-essential cmake stunnel4 dropbear dante-server

# ၂။ Dropbear Port နှင့် Configuration အမှားမတက်အောင် ချိန်ညှိခြင်း
echo "[*] Configuring Dropbear settings and ports..."
sed -i 's/NO_START=1/NO_START=0/g' /etc/default/dropbear 2>/dev/null
sed -i 's/DROPBEAR_PORT=22/DROPBEAR_PORT=443/g' /etc/default/dropbear 2>/dev/null
grep -q "DROPBEAR_EXTRA_ARGS" /etc/default/dropbear || echo 'DROPBEAR_EXTRA_ARGS="-p 109 -p 143"' >> /etc/default/dropbear

systemctl enable dropbear
systemctl restart dropbear

# ၃။ Database directories များ ဖန်တီးခြင်း
echo "[*] Setting up database directories..."
mkdir -p /etc/ssh-limit
[ ! -f /etc/ssh-limit/user_data_limits.db ] && touch /etc/ssh-limit/user_data_limits.db
[ ! -f /etc/ssh-limit/user_limits.db ] && touch /etc/ssh-limit/user_limits.db
[ ! -f /etc/ssh-limit/user_speed_limits.db ] && touch /etc/ssh-limit/user_speed_limits.db

# ၄။ GitHub မှ menu.sh ကို Download ပြုလုပ်၍ /usr/local/bin/menu သို့ ထည့်သွင်းခြင်း
echo "[*] Downloading menu script from GitHub..."
REPO_URL="https://raw.githubusercontent.com/Aunglay10000/homevpsmanager/main/menu.sh"

if wget -q -O /usr/local/bin/menu "$REPO_URL"; then
    chmod +x /usr/local/bin/menu
    echo "[*] Menu installed successfully to /usr/local/bin/menu"
else
    echo "[!] Warning: Failed to download menu.sh from GitHub! Please check repository visibility (must be Public)."
fi

echo "=========================================="
echo "   Installation Completed Successfully!   "
echo "=========================================="
echo "Type 'menu' to start managing your VPN."
