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
apt install -y curl wget git ufw net-tools build-essential cmake stunnel4 dropbear dante-server bc libpam-modules python3 psmisc openssl

# 2. Dropbear မစတင်မီ default issue.net (Banner) ဖိုင် ကြိုတင်ဖန်တီးခြင်း
echo "[*] Creating default banner file..."
cat << 'BANNER_DEFAULT' > /etc/issue.net
<font color="#00FFCC">================================</font><br>
<font color="#FF9900"><b>★ PREMIUM SSH / VPN SERVER ★</b></font><br>
<font color="#00FFCC">================================</font><br>
<font color="#333333"><b>Username      : </b></font><font color="#009900"><b>Welcome</b></font><br>
<font color="#333333"><b>Device Limit  : </b></font><font color="#009900">1 Device(s)</font><br>
<font color="#333333"><b>Speed Limit   : </b></font><font color="#FF6600">Unlimited</font><br>
<font color="#333333"><b>Used Data     : </b></font><font color="#FF0000">0.0 MB (0.00 GB)</font><br>
<font color="#333333"><b>Total Quota   : </b></font><font color="#0066FF">10.0 GB</font><br>
<font color="#333333"><b>Remaining Data: </b></font><font color="#009900">10.00 GB</font><br>
<font color="#333333"><b>Expired Date  : </b></font><font color="#CC6600">Active</font><br>
<font color="#00FFCC">================================</font>
BANNER_DEFAULT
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

# 4. Port 80/443 ငြိနေသော Apache/Nginx များကို ပိတ်သိမ်းခြင်း
echo "[*] Clearing conflicting web servers on Port 80 and 443..."
systemctl stop apache2 2>/dev/null
systemctl disable apache2 2>/dev/null
systemctl stop nginx 2>/dev/null
systemctl disable nginx 2>/dev/null
fuser -k 80/tcp 2>/dev/null
fuser -k 443/tcp 2>/dev/null

# 5. Stunnel4 (SSL/TLS Port 443 -> Dropbear 109) တည်ဆောက်ခြင်း
echo "[*] Configuring Stunnel4 SSL/TLS on Port 443..."
mkdir -p /etc/stunnel
openssl req -new -newkey rsa:2048 -days 3650 -nodes -x509 \
  -subj "/C=US/ST=None/L=None/O=VPN/OU=SSH/CN=vpn" \
  -keyout /etc/stunnel/stunnel.key -out /etc/stunnel/stunnel.crt 2>/dev/null
cat /etc/stunnel/stunnel.key /etc/stunnel/stunnel.crt > /etc/stunnel/stunnel.pem
chmod 600 /etc/stunnel/stunnel.pem

cat << 'EOF' > /etc/stunnel/stunnel.conf
pid = /var/run/stunnel4.pid
cert = /etc/stunnel/stunnel.pem
client = no
socket = a:SO_REUSEADDR=1
socket = l:TCP_NODELAY=1
socket = r:TCP_NODELAY=1

[dropbear-ssl]
accept = 0.0.0.0:443
connect = 127.0.0.1:109
EOF

sed -i 's/ENABLED=0/ENABLED=1/g' /etc/default/stunnel4 2>/dev/null
systemctl restart stunnel4 2>/dev/null || /etc/init.d/stunnel4 restart 2>/dev/null
systemctl enable stunnel4 2>/dev/null

# 6. WebSocket Dropbear Proxy တည်ဆောက်ခြင်း (Port 80)
echo "[*] Setting up WebSocket Dropbear Proxy on Port 80..."
cat << 'EOF' > /usr/local/bin/ws-dropbear
#!/usr/bin/env python3
import socket, threading, select, sys

LISTEN_PORT = 80
TARGET_HOST = "127.0.0.1"
TARGET_PORT = 109
BUFFER_SIZE = 8192

def handle_client(client_socket):
    target_socket = None
    try:
        request = client_socket.recv(BUFFER_SIZE)
        if not request:
            client_socket.close()
            return
        
        target_socket = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
        target_socket.connect((TARGET_HOST, TARGET_PORT))
        
        client_socket.sendall(b"HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: Upgrade\r\n\r\n")
        
        sockets = [client_socket, target_socket]
        while True:
            r, _, _ = select.select(sockets, [], [], 60)
            if not r:
                break
            if client_socket in r:
                data = client_socket.recv(BUFFER_SIZE)
                if not data: break
                target_socket.sendall(data)
            if target_socket in r:
                data = target_socket.recv(BUFFER_SIZE)
                if not data: break
                client_socket.sendall(data)
    except Exception:
        pass
    finally:
        try: client_socket.close()
        except: pass
        if target_socket:
            try: target_socket.close()
            except: pass

def main():
    server = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
    server.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    try:
        server.bind(("0.0.0.0", LISTEN_PORT))
    except Exception:
        sys.exit(1)
    server.listen(100)
    while True:
        try:
            client, _ = server.accept()
            t = threading.Thread(target=handle_client, args=(client,))
            t.daemon = True
            t.start()
        except Exception:
            pass

if __name__ == "__main__":
    main()
EOF
chmod +x /usr/local/bin/ws-dropbear

cat << 'EOF' > /etc/systemd/system/ws-dropbear.service
[Unit]
Description=Python WebSocket Dropbear Proxy
After=network.target dropbear.service

[Service]
Type=simple
User=root
ExecStart=/usr/bin/python3 /usr/local/bin/ws-dropbear
Restart=always
RestartSec=3

[Install]
WantedBy=multi-user.target
EOF

systemctl daemon-reload
systemctl enable --now ws-dropbear.service

# 7. Database directories များ ဖန်တီးခြင်း
echo "[*] Setting up database directories..."
mkdir -p /etc/ssh-limit
[ ! -f /etc/ssh-limit/user_data_limits.db ] && touch /etc/ssh-limit/user_data_limits.db
[ ! -f /etc/ssh-limit/user_limits.db ] && touch /etc/ssh-limit/user_limits.db
[ ! -f /etc/ssh-limit/user_speed_limits.db ] && touch /etc/ssh-limit/user_speed_limits.db
chmod 644 /etc/ssh-limit/*.db

# 8. Data Tracking Script ဖန်တီးခြင်း (Auto-Kill, Lock & Auto-Unlock ပါဝင်)
echo "[*] Setting up background Data Limit Tracker..."
cat << 'EOF' > /usr/local/bin/track_user_data.sh
#!/bin/bash
DB="/etc/ssh-limit/user_data_limits.db"

while true; do
    # Quota ပြန်တိုးထားပါက Lock ကျနေသော user များကို Auto-Unlock ပြုလုပ်ပေးခြင်း
    if [ -f "$DB" ]; then
        while IFS=: read -r u limit_mb used_bytes; do
            [[ -z "$u" || "$u" =~ ^# ]] && continue
            limit_mb=${limit_mb:-10240}
            used_bytes=${used_bytes:-0}
            used_mb=$(( used_bytes / 1048576 ))

            if [ "$used_mb" -lt "$limit_mb" ]; then
                status=$(passwd -S "$u" 2>/dev/null | awk '{print $2}')
                [ "$status" == "L" ] && passwd -u "$u" >/dev/null 2>&1
            fi
        done < "$DB"
    fi

    # Active dropbear connection များမှ bytes သုံးစွဲမှု ဖတ်ယူခြင်း
    ss -tnp 2>/dev/null | grep dropbear | while read -r line; do
        PID=$(echo "$line" | grep -o 'pid=[0-9]*' | cut -d= -f2)
        CLI_IP=$(echo "$line" | awk '{print $5}' | sed 's/:[0-9]*$//')
        [ -z "$PID" ] && continue

        U=$(journalctl -u dropbear -n 30 --no-pager 2>/dev/null | grep "Password auth succeeded" | grep "$CLI_IP" | tail -n1 | awk -F"'" '{print $2}')
        [[ -z "$U" || "$U" == "root" || "$U" == "ubuntu" ]] && continue

        if [ -f "/proc/$PID/io" ]; then
            r_char=$(grep "^rchar:" /proc/$PID/io 2>/dev/null | awk '{print $2}')
            w_char=$(grep "^wchar:" /proc/$PID/io 2>/dev/null | awk '{print $2}')
            curr=$(( ${r_char:-0} + ${w_char:-0} ))

            track="/tmp/.io_${PID}"
            if [ "$curr" -gt 0 ]; then
                last=0
                [ -f "$track" ] && last=$(cat "$track" 2>/dev/null)
                last=${last:-0}

                if [ "$curr" -gt "$last" ]; then
                    diff=$(( curr - last ))
                    echo "$curr" > "$track"

                    old_bytes=$(grep "^$U:" "$DB" 2>/dev/null | cut -d: -f3)
                    limit_mb=$(grep "^$U:" "$DB" 2>/dev/null | cut -d: -f2)
                    old_bytes=${old_bytes:-0}
                    limit_mb=${limit_mb:-10240}
                    new_bytes=$(( old_bytes + diff ))

                    sed -i "s/^$U:.*/$U:$limit_mb:$new_bytes/" "$DB"

                    # Data Quota ပြည့်ပါက Kill ပြီး Lock ချခြင်း
                    used_mb=$(( new_bytes / 1048576 ))
                    if [ "$used_mb" -ge "$limit_mb" ]; then
                        user_pids=$(ss -tnp 2>/dev/null | grep dropbear | grep "$CLI_IP" | grep -o 'pid=[0-9]*' | cut -d= -f2)
                        for p in $user_pids; do
                            kill -9 "$p" 2>/dev/null
                        done
                        passwd -l "$U" >/dev/null 2>&1
                    fi
                fi
            fi
        fi
    done
    sleep 2
done
EOF
chmod +x /usr/local/bin/track_user_data.sh

cat << 'EOF' > /etc/systemd/system/data-tracker.service
[Unit]
Description=SSH Data Limit Tracker
After=network.target dropbear.service

[Service]
Type=simple
ExecStart=/bin/bash /usr/local/bin/track_user_data.sh
Restart=always

[Install]
WantedBy=multi-user.target
EOF

systemctl daemon-reload
systemctl enable --now data-tracker.service

# 9. Live Banner Daemon ဖန်တီးခြင်း (Pre-Auth / Auth Log အခြေပြု Dynamic Banner Updater)
echo "[*] Setting up Live Banner Daemon..."
cat << 'EOF' > /usr/local/bin/live_banner_daemon.sh
#!/bin/bash
LIMIT_DB="/etc/ssh-limit/user_limits.db"
DATA_DB="/etc/ssh-limit/user_data_limits.db"
SPEED_DB="/etc/ssh-limit/user_speed_limits.db"

update_banner() {
    local u="$1"
    [ -z "$u" ] && return
    [[ "$u" == "ubuntu" || "$u" == "root" ]] && return

    dev_limit=$(grep "^$u:" "$LIMIT_DB" 2>/dev/null | cut -d: -f2)
    [ -z "$dev_limit" ] && dev_limit=1

    speed_limit=$(grep "^$u:" "$SPEED_DB" 2>/dev/null | cut -d: -f2)
    if [ -z "$speed_limit" ] || [ "$speed_limit" == "0" ]; then
        speed_text="Unlimited"
    else
        speed_text="${speed_limit}M"
    fi

    user_data=$(grep "^$u:" "$DATA_DB" 2>/dev/null | tail -n1)
    total_mb=$(echo "$user_data" | cut -d: -f2)
    used_bytes=$(echo "$user_data" | cut -d: -f3)
    [ -z "$total_mb" ] && total_mb=1024
    [ -z "$used_bytes" ] && used_bytes=0

    calc_out=$(python3 -c "
b = int('$used_bytes') if '$used_bytes'.isdigit() else 0
mb_lim = int('$total_mb') if '$total_mb'.isdigit() else 1024
u_mb = b / 1048576.0
u_gb = b / 1073741824.0
t_gb = mb_lim / 1024.0
r_mb = mb_lim - u_mb
if r_mb < 0: r_mb = 0.0
r_gb = r_mb / 1024.0
print(f'{u_mb:.1f}|{u_gb:.2f}|{t_gb:.1f}|{r_gb:.2f}')
" 2>/dev/null)

    if [ -n "$calc_out" ]; then
        IFS='|' read -r used_mb used_gb total_gb rem_gb <<< "$calc_out"
    else
        used_mb="0.0"; used_gb="0.00"; total_gb="1.0"; rem_gb="1.00"
    fi

    exp_raw=$(chage -l "$u" 2>/dev/null | grep "Account expires" | cut -d: -f2 | xargs)
    if [ -n "$exp_raw" ] && [ "$exp_raw" != "never" ]; then
        exp_date=$(date -d "$exp_raw" "+%b %d, %Y" 2>/dev/null || echo "$exp_raw")
    else
        exp_date=$(date -d "+30 days" "+%b %d, %Y")
    fi

    cat << BANNER > /etc/issue.net
<font color="#00FFCC">================================</font><br>
<font color="#FF9900"><b>★ PREMIUM SSH / VPN SERVER ★</b></font><br>
<font color="#00FFCC">================================</font><br>
<font color="#333333"><b>Username      : </b></font><font color="#009900"><b>$u</b></font><br>
<font color="#333333"><b>Device Limit  : </b></font><font color="#009900">$dev_limit Device(s)</font><br>
<font color="#333333"><b>Speed Limit   : </b></font><font color="#FF6600">$speed_text</font><br>
<font color="#333333"><b>Used Data     : </b></font><font color="#FF0000">$used_mb MB ($used_gb GB)</font><br>
<font color="#333333"><b>Total Quota   : </b></font><font color="#0066FF">$total_gb GB</font><br>
<font color="#333333"><b>Remaining Data: </b></font><font color="#009900">$rem_gb GB</font><br>
<font color="#333333"><b>Expired Date  : </b></font><font color="#CC6600">$exp_date</font><br>
<font color="#00FFCC">================================</font>
BANNER
}

last_user=$(journalctl -u dropbear -n 30 --no-pager 2>/dev/null | grep -oE "'[a-zA-Z0-9_-]+'" | tr -d "'" | grep -v -E "^(ubuntu|root)$" | tail -n1)
[ -n "$last_user" ] && update_banner "$last_user"

stdbuf -oL journalctl -u dropbear -f -n 0 2>/dev/null | while IFS= read -r line; do
    if echo "$line" | grep -qE "(auth for|Password auth succeeded)"; then
        user_name=$(echo "$line" | grep -oE "'[a-zA-Z0-9_-]+'" | tr -d "'" | grep -v -E "^(ubuntu|root)$" | head -n1)
        [ -n "$user_name" ] && update_banner "$user_name"
    fi
done
EOF
chmod +x /usr/local/bin/live_banner_daemon.sh

cat << 'EOF' > /etc/systemd/system/live-banner.service
[Unit]
Description=Dropbear Live Dynamic Banner Updater
After=network.target dropbear.service

[Service]
Type=simple
ExecStart=/bin/bash /usr/local/bin/live_banner_daemon.sh
Restart=always

[Install]
WantedBy=multi-user.target
EOF

systemctl daemon-reload
systemctl enable --now live-banner.service

# 10. Device Limit Auto-Kill Daemon ဖန်တီးခြင်း
echo "[*] Setting up Device Limit Auto-Kill Daemon..."
cat << 'EOF' > /usr/local/bin/device_limiter.sh
#!/bin/bash
LIMIT_DB="/etc/ssh-limit/user_limits.db"

while true; do
    if [ -f "$LIMIT_DB" ]; then
        while IFS=: read -r user max_dev; do
            [[ -z "$user" || "$user" =~ ^# ]] && continue
            [ -z "$max_dev" ] && max_dev=1

            user_ips=$(journalctl -u dropbear -n 50 --no-pager 2>/dev/null | grep "Password auth succeeded for '$user'" | awk '{for(i=1;i<=NF;i++) if($i ~ /^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]+$/) print $i}' | sed 's/:[0-9]*$//' | tail -n 10 | sort -u)

            pids=()
            for ip in $user_ips; do
                found_pids=$(ss -tnp 2>/dev/null | grep dropbear | grep "$ip" | grep -o 'pid=[0-9]*' | cut -d= -f2)
                for p in $found_pids; do
                    pids+=("$p")
                done
            done

            unique_pids=($(printf "%s\n" "${pids[@]}" 2>/dev/null | sort -u))
            count=${#unique_pids[@]}

            if [ "$count" -gt "$max_dev" ]; then
                excess=$(( count - max_dev ))
                for (( i=0; i<excess; i++ )); do
                    kill -9 "${unique_pids[$i]}" 2>/dev/null
                done
            fi
        done < "$LIMIT_DB"
    fi
    sleep 2
done
EOF
chmod +x /usr/local/bin/device_limiter.sh

cat << 'EOF' > /etc/systemd/system/device-limiter.service
[Unit]
Description=SSH User Device Limiter
After=network.target dropbear.service

[Service]
Type=simple
ExecStart=/bin/bash /usr/local/bin/device_limiter.sh
Restart=always

[Install]
WantedBy=multi-user.target
EOF

systemctl daemon-reload
systemctl enable --now device-limiter.service

# 11. Menu Online Count အတွက် get_online_users.sh ထည့်သွင်းခြင်း
echo "[*] Setting up online users count helper..."
cat << 'EOF' > /usr/local/bin/get_online_users.sh
#!/bin/bash
u="$1"
[ -z "$u" ] && echo 0 && exit 0

user_ips=$(journalctl -u dropbear -n 50 --no-pager 2>/dev/null | grep "Password auth succeeded for '$u'" | awk '{for(i=1;i<=NF;i++) if($i ~ /^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]+$/) print $i}' | sed 's/:[0-9]*$//' | tail -n 10 | sort -u)

pids=()
for ip in $user_ips; do
    found_pids=$(ss -tnp 2>/dev/null | grep dropbear | grep "$ip" | grep -o 'pid=[0-9]*' | cut -d= -f2)
    for p in $found_pids; do
        pids+=("$p")
    done
done

unique_pids=($(printf "%s\n" "${pids[@]}" 2>/dev/null | sort -u))
echo "${#unique_pids[@]}"
EOF
chmod +x /usr/local/bin/get_online_users.sh

# 12. Token ဖြင့် Private GitHub Repository ကို Clone ပြုလုပ်၍ menu.sh ထည့်သွင်းခြင်း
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
