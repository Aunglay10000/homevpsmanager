#!/bin/bash

# Root ဖြင့် run နေခြင်းဟုတ်မဟုတ် စစ်ဆေးခြင်း
if [ "$EUID" -ne 0 ]; then
  echo "[-] Please run as root (sudo -i)"
  exit 1
fi

echo "=========================================="
echo "   Setting up Home VPN Manager (Private)  "
echo "=========================================="

# GitHub Token နှင့် Repository အချက်အလက်များ
GITHUB_TOKEN="ghp_z6ag5DdIYxN7dnJj3et7RndhLwZ9L511d0Lp"
REPO_USER="Aunglay10000"
REPO_NAME="homevpsmanager"

# 1. System packages များ install လုပ်ခြင်း
echo "[*] Updating system and installing required packages..."
apt update && apt upgrade -y
apt install -y curl wget git ufw net-tools build-essential cmake stunnel4 dropbear dante-server

# 2. Dropbear Port နှင့် SSH Password Authentication ဖွင့်ခြင်း
echo "[*] Configuring Dropbear and SSH settings..."
sed -i 's/NO_START=1/NO_START=0/g' /etc/default/dropbear 2>/dev/null
sed -i 's/DROPBEAR_PORT=22/DROPBEAR_PORT=443/g' /etc/default/dropbear 2>/dev/null
grep -q "DROPBEAR_EXTRA_ARGS" /etc/default/dropbear || echo 'DROPBEAR_EXTRA_ARGS="-p 109 -p 143"' >> /etc/default/dropbear
systemctl enable dropbear
systemctl restart dropbear

# SSH Password Authentication ဖွင့်ခြင်း
sed -i 's/#PasswordAuthentication yes/PasswordAuthentication yes/g' /etc/ssh/sshd_config
sed -i 's/PasswordAuthentication no/PasswordAuthentication yes/g' /etc/ssh/sshd_config
systemctl restart ssh

# 3. Database directories များ ဖန်တီးခြင်း
echo "[*] Setting up database directories..."
mkdir -p /etc/ssh-limit
[ ! -f /etc/ssh-limit/user_data_limits.db ] && touch /etc/ssh-limit/user_data_limits.db
[ ! -f /etc/ssh-limit/user_limits.db ] && touch /etc/ssh-limit/user_limits.db
[ ! -f /etc/ssh-limit/user_speed_limits.db ] && touch /etc/ssh-limit/user_speed_limits.db

# 4. Token ဖြင့် Private GitHub Repository ကို Clone ပြုလုပ်၍ menu.sh ကို ထည့်သွင်းခြင်း
echo "[*] Cloning private repository using Token..."
rm -rf /tmp/vps_repo
CLONE_URL="https://${GITHUB_TOKEN}@github.com/${REPO_USER}/${REPO_NAME}.git"

if git clone "$CLONE_URL" /tmp/vps_repo; then
    if [ -f "/tmp/vps_repo/menu.sh" ]; then
        cp /tmp/vps_repo/menu.sh /usr/local/bin/menu
        chmod +x /usr/local/bin/menu
        echo "[*] Menu installed successfully to /usr/local/bin/menu"
    else
        echo "[!] Warning: menu.sh not found in the repository!"
    fi

    # 5. Banner ဖိုင်ကို သွင်းယူပြီး Dropbear တွင် ချိတ်ဆက်ခြင်း
    if [ -f "/tmp/vps_repo/banner.txt" ]; then
        cp /tmp/vps_repo/banner.txt /etc/banner.txt
        sed -i '/-b /d' /etc/default/dropbear
        sed -i 's|DROPBEAR_EXTRA_ARGS="\(.*\)"|DROPBEAR_EXTRA_ARGS="-b /etc/banner.txt \1"|' /etc/default/dropbear
        systemctl restart dropbear
        echo "[*] Custom SSH Banner configured successfully!"
    else
        echo "[!] Warning: banner.txt not found in the repository!"
    fi

    rm -rf /tmp/vps_repo
else
    echo "[!] Warning: Failed to clone repository. Please check your GitHub Token!"
fi

echo "=========================================="
echo "   Installation Completed Successfully!   "
echo "=========================================="
echo "Type 'menu' to start managing your VPN."
