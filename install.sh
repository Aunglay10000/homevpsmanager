#!/bin/bash

# Root ဖြင့် run နေခြင်းဟုတ်မဟုတ် စစ်ဆေးခြင်း
if [ "$EUID" -ne 0 ]; then
  echo "[-] Please run as root (sudo -i)"
  exit 1
fi

echo "=========================================="
echo "   Setting up Home VPN Manager (Private)  "
echo "=========================================="

# ရှင်းလင်းချက် - သင်၏ GitHub Personal Access Token (PAT) ကို အောက်ပါနေရာတွင် ထည့်သွင်းပါ
GITHUB_TOKEN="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"
REPO_USER="Aunglay10000"
REPO_NAME="homevpsmanager"

# 1. System packages များ install လုပ်ခြင်း
apt update && apt upgrade -y
apt install -y curl wget git ufw net-tools build-essential cmake stunnel4 dropbear dante-server

# 2. Dropbear Port နှင့် Configuration ချိန်ညှိခြင်း
sed -i 's/NO_START=1/NO_START=0/g' /etc/default/dropbear 2>/dev/null
sed -i 's/DROPBEAR_PORT=22/DROPBEAR_PORT=443/g' /etc/default/dropbear 2>/dev/null
grep -q "DROPBEAR_EXTRA_ARGS" /etc/default/dropbear || echo 'DROPBEAR_EXTRA_ARGS="-p 109 -p 143"' >> /etc/default/dropbear
systemctl enable dropbear
systemctl restart dropbear

# 3. Database directories များ ဖန်တီးခြင်း
mkdir -p /etc/ssh-limit
[ ! -f /etc/ssh-limit/user_data_limits.db ] && touch /etc/ssh-limit/user_data_limits.db
[ ! -f /etc/ssh-limit/user_limits.db ] && touch /etc/ssh-limit/user_limits.db
[ ! -f /etc/ssh-limit/user_speed_limits.db ] && touch /etc/ssh-limit/user_speed_limits.db

# 4. Token ဖြင့် Private GitHub မှ menu.sh ကို Download ပြုလုပ်ခြင်း
echo "[*] Downloading menu script using Token..."
MENU_URL="https://${GITHUB_TOKEN}@raw.githubusercontent.com/${REPO_USER}/${REPO_NAME}/main/menu.sh"

if wget -q -O /usr/local/bin/menu "$MENU_URL"; then
    chmod +x /usr/local/bin/menu
    echo "[*] Menu installed successfully to /usr/local/bin/menu"
else
    echo "[!] Warning: Failed to download menu.sh. Please check your GitHub Token or repository path!"
fi

echo "=========================================="
echo "   Installation Completed Successfully!   "
echo "=========================================="
echo "Type 'menu' to start managing your VPN."
