#!/bin/bash

# Root ဖြင့် run နေခြင်းဟုတ်မဟုတ် စစ်ဆေးခြင်း
if [ "$EUID" -ne 0 ]; then
  echo "[-] Please run as root (sudo -i)"
  exit 1
fi

echo "=========================================="
echo "    Setting up Home VPN Manager (Private)  "
echo "=========================================="

# GitHub Token နှင့် Repository အချက်အလက်များ
GITHUB_TOKEN="ghp_z6ag5DdIYxN7dnJj3et7RndhLwZ9L511d0Lp"
REPO_USER="Aunglay10000"
REPO_NAME="homevpsmanager"

# 1. System packages များ install လုပ်ခြင်း
echo "[*] Updating system and installing required packages..."
apt update && apt upgrade -y
apt install -y curl wget git ufw net-tools build-essential cmake stunnel4 dropbear dante-server

# 2. Dropbear Port နှင့် Systemd Override ဖြင့် Banner မှန်ကန်စွာ ချိတ်ဆက်ခြင်း
echo "[*] Configuring Dropbear and SSH settings..."
mkdir -p /etc/systemd/system/dropbear.service.d
cat << 'DROPOVR' > /etc/systemd/system/dropbear.service.d/override.conf
[Service]
ExecStart=
ExecStart=/usr/sbin/dropbear -EF -p 109 -W 65536 -p 442 -b /etc/issue.net
DROPOVR

systemctl daemon-reload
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

# 4. Token ဖြင့် Private GitHub Repository ကို Clone ပြုလုပ်၍ menu.sh နှင့် issue.net (banner) ထည့်သွင်းခြင်း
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

    # banner.txt အစား /etc/issue.net ကို သုံးပြီး carriage return တွေနဲ့ မှန်ကန်စွာ ကူးယူခြင်း
    if [ -f "/tmp/vps_repo/banner.txt" ]; then
        cp /tmp/vps_repo/banner.txt /etc/issue.net
        systemctl restart dropbear
        echo "[*] Custom SSH Banner configured successfully!"
    else
        # အကယ်၍ repository ထဲမှာ banner.txt မရှိခဲ့ရင် default သပ်ရပ်တဲ့ banner ကို အလိုအလျောက် ဖန်တီးပေးမည်
        printf "========================================\r\n★ PREMIUM SSH / VPN SERVER ★\r\n========================================\r\nUsername : \$USER\r\nDevice Limit : 1 Device(s)\r\nSpeed Limit : Unlimited\r\nUsed Data : 0.0 MB\r\nTotal Quota : 10.0 GB\r\nRemaining Data : 10.0 GB\r\nExpired Date : Lifetime\r\n========================================\r\nChannel: https://t.me/home9009\r\nAdmin: @whoru139\r\n========================================\r\n" > /etc/issue.net
        echo "[*] Default Banner configured successfully!"
    fi

    rm -rf /tmp/vps_repo
else
    echo "[!] Warning: Failed to clone repository. Please check your GitHub Token!"
fi

echo "=========================================="
echo "   Installation Completed Successfully!   "
echo "=========================================="
echo "Type 'menu' to start managing your VPN."
