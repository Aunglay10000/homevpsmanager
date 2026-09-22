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
apt install -y curl wget git ufw net-tools build-essential cmake stunnel4 dropbear dante-server bc

# 2. Dropbear မစတင်မီ issue.net (Banner) ဖိုင် ကြိုတင်ဖန်တီးခြင်း (Error မတက်စေရန်)
echo "[*] Creating default banner file..."
printf "========================================\r\n★ PREMIUM SSH / VPN SERVER ★\r\n========================================\r\nUsername : root\r\nDevice Limit : 1 Device(s)\r\nSpeed Limit : Unlimited\r\nUsed Data : 0.0 MB\r\nTotal Quota : 10.0 GB\r\nRemaining Data : 10.0 GB\r\nExpired Date : Lifetime\r\n========================================\r\n" > /etc/issue.net
chmod 644 /etc/issue.net

# 3. Dropbear Default Config နှင့် Systemd Override ဖြင့် Port များနှင့် Banner ချိတ်ဆက်ခြင်း
echo "[*] Configuring Dropbear and SSH settings..."
sed -i 's/NO_START=1/NO_START=0/g' /etc/default/dropbear 2>/dev/null
sed -i 's/DROPBEAR_PORT=22/DROPBEAR_PORT=109/g' /etc/default/dropbear 2>/dev/null

mkdir -p /etc/systemd/system/dropbear.service.d
cat << 'DROPOVR' > /etc/systemd/system/dropbear.service.d/override.conf
[Service]
ExecStart=
ExecStart=/usr/sbin/dropbear -EF -p 109 -p 442 -b /etc/issue.net
DROPOVR

systemctl daemon-reload
systemctl enable dropbear
systemctl restart dropbear

# SSH Password Authentication ဖွင့်ခြင်း
sed -i 's/#PasswordAuthentication yes/PasswordAuthentication yes/g' /etc/ssh/sshd_config
sed -i 's/PasswordAuthentication no/PasswordAuthentication yes/g' /etc/ssh/sshd_config
systemctl restart ssh

# 4. Database directories များ ဖန်တီးခြင်း
echo "[*] Setting up database directories..."
mkdir -p /etc/ssh-limit
[ ! -f /etc/ssh-limit/user_data_limits.db ] && touch /etc/ssh-limit/user_data_limits.db
[ ! -f /etc/ssh-limit/user_limits.db ] && touch /etc/ssh-limit/user_limits.db
[ ! -f /etc/ssh-limit/user_speed_limits.db ] && touch /etc/ssh-limit/user_speed_limits.db

# 5. Live Banner Generator script ဖန်တီးခြင်း
echo "[*] Setting up live user banner generator..."
cat << 'EOF' > /usr/local/bin/live_user_banner.sh
#!/bin/bash

LIMIT_DB="/etc/ssh-limit/user_limits.db"
DATA_DB="/etc/ssh-limit/user_data_limits.db"
SPEED_DB="/etc/ssh-limit/user_speed_limits.db"

update_banner() {
    local u="$1"
    [ -z "$u" ] && return
    [ "$u" == "ubuntu" ] || [ "$u" == "root" ] && return

    dev_limit=$(grep "^$u:" "$LIMIT_DB" 2>/dev/null | cut -d: -f2)
    [ -z "$dev_limit" ] && dev_limit=1

    speed_limit=$(grep "^$u:" "$SPEED_DB" 2>/dev/null | cut -d: -f2)
    if [ -z "$speed_limit" ] || [ "$speed_limit" == "0" ]; then
        speed_limit="Unlimited"
    else
        speed_limit="${speed_limit} Mbps"
    fi

    total_mb=$(grep "^$u:" "$DATA_DB" 2>/dev/null | cut -d: -f2)
    used_raw=$(grep "^$u:" "$DATA_DB" 2>/dev/null | cut -d: -f3)
    [ -z "$total_mb" ] && total_mb=5120
    [ -z "$used_raw" ] && used_raw=0

    if [ "$used_raw" -gt 1048576 ]; then
        used_mb=$(awk "BEGIN {printf \"%.1f\", $used_raw / 1048576}")
        used_gb=$(awk "BEGIN {printf \"%.2f\", $used_raw / 1073741824}")
        rem_gb=$(awk "BEGIN {printf \"%.2f\", ($total_mb - ($used_raw / 1048576)) / 1024}")
    else
        used_mb=$(awk "BEGIN {printf \"%.1f\", $used_raw}")
        used_gb=$(awk "BEGIN {printf \"%.2f\", $used_raw / 1024}")
        rem_gb=$(awk "BEGIN {printf \"%.2f\", ($total_mb - $used_raw) / 1024}")
    fi
    total_gb=$(awk "BEGIN {printf \"%.1f\", $total_mb / 1024}")

    if (( $(echo "$rem_gb < 0" | bc -l 2>/dev/null || echo 0) )); then
        rem_gb="0.00"
    fi

    exp_raw=$(chage -l "$u" 2>/dev/null | grep "Account expires" | cut -d: -f2 | xargs)
    if [ -n "$exp_raw" ] && [ "$exp_raw" != "never" ]; then
        exp_date=$(date -d "$exp_raw" "+%b %d, %Y" 2>/dev/null)
    else
        exp_date=$(date -d "+30 days" "+%b %d, %Y")
    fi

    cat << BANNER_EOF > /etc/issue.net
<font color="#00FFCC">========================================</font><br>
<font color="#FFFF00"><b>★ PREMIUM SSH / VPN SERVER ★</b></font><br>
<font color="#00FFCC">========================================</font><br>
<font color="#FFFFFF"><b>Username : </b></font><font color="#00FF00">$u</font><br>
<font color="#FFFFFF"><b>Device Limit : </b></font><font color="#00FF00">$dev_limit Device(s)</font><br>
<font color="#FFFFFF"><b>Speed Limit : </b></font><font color="#FFA500">$speed_limit</font><br>
<font color="#FFFFFF"><b>Used Data : </b></font><font color="#FF4444">$used_mb MB ($used_gb GB)</font><br>
<font color="#FFFFFF"><b>Total Quota : </b></font><font color="#3399FF">$total_gb GB</font><br>
<font color="#FFFFFF"><b>Remaining Data : </b></font><font color="#00FF00">$rem_gb GB</font><br>
<font color="#FFFFFF"><b>Expired Date : </b></font><font color="#CC6600">$exp_date</font><br>
<font color="#00FFCC">========================================</font>
BANNER_EOF
}

journalctl -u dropbear -f -n 0 2>/dev/null | while read -r line; do
    if echo "$line" | grep -qE "(login attempt|auth for|Password auth|Exit before auth)"; then
        matched_user=$(echo "$line" | grep -oE "'[a-zA-Z0-9_-]+'" | tr -d "'" | grep -v -E "^(ubuntu|root)$" | head -n1)
        [ -n "$matched_user" ] && update_banner "$matched_user"
    fi
done
EOF

chmod +x /usr/local/bin/live_user_banner.sh

# Systemd Service ဖန်တီး၍ Run ခြင်း
cat << 'BSRV' > /etc/systemd/system/live-banner.service
[Unit]
Description=Live User SSH Banner Generator
After=network.target dropbear.service

[Service]
ExecStart=/usr/local/bin/live_user_banner.sh
Restart=always

[Install]
WantedBy=multi-user.target
BSRV

systemctl daemon-reload
systemctl enable live-banner.service
systemctl start live-banner.service

# 6. Token ဖြင့် Private GitHub Repository ကို Clone ပြုလုပ်၍ menu.sh ထည့်သွင်းခြင်း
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
    rm -rf /tmp/vps_repo
else
    echo "[!] Warning: Failed to clone repository. Please check your GitHub Token!"
fi

echo "=========================================="
echo "    Installation Completed Successfully!   "
echo "=========================================="
echo "Type 'menu' to start managing your VPN."
