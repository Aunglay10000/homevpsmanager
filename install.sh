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
apt install -y curl wget git ufw net-tools build-essential cmake stunnel4 dropbear dante-server bc libpam-modules python3 psmisc openssl golang-go iproute2 iptables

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

# ========================================================
# 6.5. BadVPN (UDPGW 7300) Compile & Auto Systemd Service
# ========================================================
echo "[*] Compiling and setting up BadVPN UDP Gateway on Port 7300..."
if [ ! -f /usr/local/bin/badvpn-udpgw ]; then
    mkdir -p /tmp/badvpn-build
    cd /tmp/badvpn-build
    git clone --depth=1 https://github.com/ambrop72/badvpn.git . 2>/dev/null
    cmake -DBUILD_NOTHING_BY_DEFAULT=1 -DBUILD_UDPGW=1 . >/dev/null 2>&1
    make install >/dev/null 2>&1
    cd ~
    rm -rf /tmp/badvpn-build
fi

# Binary link စစ်ဆေးခြင်း
[ -f /usr/bin/badvpn-udpgw ] && [ ! -f /usr/local/bin/badvpn-udpgw ] && ln -s /usr/bin/badvpn-udpgw /usr/local/bin/badvpn-udpgw

# BadVPN Systemd Service ဖန်တီးခြင်း
cat << 'EOF' > /etc/systemd/system/badvpn.service
[Unit]
Description=BadVPN UDP Gateway 7300
After=network.target

[Service]
Type=simple
User=root
ExecStart=/usr/local/bin/badvpn-udpgw --listen-addr 127.0.0.1:7300 --max-clients 500
Restart=always
RestartSec=3

[Install]
WantedBy=multi-user.target
EOF

systemctl daemon-reload
systemctl enable --now badvpn.service

# 7. Database directories များ ဖန်တီးခြင်း
echo "[*] Setting up database directories..."
mkdir -p /etc/ssh-limit
[ ! -f /etc/ssh-limit/user_data_limits.db ] && touch /etc/ssh-limit/user_data_limits.db
[ ! -f /etc/ssh-limit/user_limits.db ] && touch /etc/ssh-limit/user_limits.db
[ ! -f /etc/ssh-limit/user_speed_limits.db ] && touch /etc/ssh-limit/user_speed_limits.db
chmod 644 /etc/ssh-limit/*.db

# 8. Data Tracking Script ဖန်တီးခြင်း
echo "[*] Setting up background Data Limit Tracker..."
cat << 'EOF' > /usr/local/bin/track_user_data.sh
#!/bin/bash
DB="/etc/ssh-limit/user_data_limits.db"

while true; do
    if [ -f "$DB" ]; then
        main_pids=($(pgrep -f "^/usr/sbin/dropbear"))
        child_pids=()
        for mp in "${main_pids[@]}"; do
            cpids=$(pgrep -P "$mp" 2>/dev/null)
            [ -n "$cpids" ] && child_pids+=($cpids)
        done

        while IFS=: read -r u limit_mb used_bytes; do
            [[ -z "$u" || "$u" =~ ^# ]] && continue
            limit_mb=${limit_mb:-5120}
            used_bytes=${used_bytes:-0}
            used_mb=$(( used_bytes / 1048576 ))

            if [ "$used_mb" -lt "$limit_mb" ]; then
                status=$(passwd -S "$u" 2>/dev/null | awk '{print $2}')
                [ "$status" == "L" ] && passwd -u "$u" >/dev/null 2>&1
            fi
        done < "$DB"

        if [ ${#child_pids[@]} -gt 0 ]; then
            while IFS=: read -r u limit_mb used_bytes; do
                [[ -z "$u" || "$u" =~ ^# ]] && continue
                [[ "$u" == "root" || "$u" == "ubuntu" ]] && continue
                limit_mb=${limit_mb:-5120}
                used_bytes=${used_bytes:-0}

                user_log_pids=($(journalctl -u dropbear -n 500 --no-pager 2>/dev/null | grep -iE "password auth succeeded for '$u'" | grep -oE "dropbear\[[0-9]+\]" | tr -d "dropbear[]" | sort -u))

                for cpid in "${child_pids[@]}"; do
                    is_user=0
                    for upid in "${user_log_pids[@]}"; do
                        if [ "$cpid" == "$upid" ]; then
                            is_user=1
                            break
                        fi
                    done

                    if [ "$is_user" -eq 1 ] && [ -f "/proc/$cpid/io" ]; then
                        r_char=$(grep "^rchar:" /proc/$cpid/io 2>/dev/null | awk '{print $2}')
                        w_char=$(grep "^wchar:" /proc/$cpid/io 2>/dev/null | awk '{print $2}')
                        curr=$(( ${r_char:-0} + ${w_char:-0} ))

                        track="/tmp/.io_${cpid}"
                        if [ "$curr" -gt 0 ]; then
                            last=0
                            [ -f "$track" ] && last=$(cat "$track" 2>/dev/null)
                            last=${last:-0}

                            if [ "$curr" -gt "$last" ]; then
                                diff=$(( curr - last ))
                                echo "$curr" > "$track"

                                used_bytes=$(( used_bytes + diff ))
                                sed -i "s/^$u:.*/$u:$limit_mb:$used_bytes/" "$DB"

                                used_mb=$(( used_bytes / 1048576 ))
                                if [ "$used_mb" -ge "$limit_mb" ]; then
                                    kill -9 "$cpid" 2>/dev/null
                                    passwd -l "$u" >/dev/null 2>&1
                                fi
                            fi
                        fi
                    fi
                done
            done < "$DB"
        fi
    fi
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

# 9. Live Banner Daemon ဖန်တီးခြင်း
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
        main_pids=($(pgrep -f "^/usr/sbin/dropbear"))
        child_pids=()
        for mp in "${main_pids[@]}"; do
            cpids=$(pgrep -P "$mp" 2>/dev/null)
            [ -n "$cpids" ] && child_pids+=($cpids)
        done

        if [ ${#child_pids[@]} -gt 0 ]; then
            while IFS=: read -r user max_dev; do
                [[ -z "$user" || "$user" =~ ^# ]] && continue
                [[ "$user" == "root" || "$user" == "ubuntu" ]] && continue
                [ -z "$max_dev" ] && max_dev=1

                user_log_pids=($(journalctl -u dropbear -n 500 --no-pager 2>/dev/null | grep -iE "password auth succeeded for '$user'" | grep -oE "dropbear\[[0-9]+\]" | tr -d "dropbear[]" | sort -u))

                matched_pids=()
                for cpid in "${child_pids[@]}"; do
                    for upid in "${user_log_pids[@]}"; do
                        if [ "$cpid" == "$upid" ]; then
                            matched_pids+=("$cpid")
                            break
                        fi
                    done
                done

                count=${#matched_pids[@]}
                if [ "$count" -gt "$max_dev" ]; then
                    excess=$(( count - max_dev ))
                    for (( i=0; i<excess; i++ )); do
                        kill -9 "${matched_pids[$i]}" 2>/dev/null
                    done
                fi
            done < "$LIMIT_DB"
        fi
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
[[ "$u" == "root" || "$u" == "ubuntu" ]] && echo 0 && exit 0

main_pids=($(pgrep -f "^/usr/sbin/dropbear"))
child_pids=()
for mp in "${main_pids[@]}"; do
    cpids=$(pgrep -P "$mp" 2>/dev/null)
    [ -n "$cpids" ] && child_pids+=($cpids)
done
[ ${#child_pids[@]} -eq 0 ] && echo 0 && exit 0

user_pids=($(journalctl -u dropbear -n 500 --no-pager 2>/dev/null | grep -iE "password auth succeeded for '$u'" | grep -oE "dropbear\[[0-9]+\]" | tr -d "dropbear[]" | sort -u))

count=0
for cpid in "${child_pids[@]}"; do
    for upid in "${user_pids[@]}"; do
        if [ "$cpid" == "$upid" ]; then
            ((count++))
            break
        fi
    done
done
echo "$count"
EOF
chmod +x /usr/local/bin/get_online_users.sh

# 12. Speed Limiter Daemon ဖန်တီးခြင်း
echo "[*] Setting up Multi-Queue Compatible Speed Limiter Daemon..."
echo "IyEvYmluL2Jhc2gKU1BFRURfREI9Ii9ldGMvc3NoLWxpbWl0L3VzZXJfc3BlZWRfbGltaXRzLmRiIgpJRkFDRT0kKGlwIC00IHJvdXRlIGxzIHwgZ3JlcCBkZWZhdWx0IHwgZ3JlcCAtUG8gJyg/PD1kZXYgKShcUyspJyB8IGhlYWQgLW4xKQpbIC16ICIkSUZBQ0UiIF0gJiYgSUZBQ0U9ImVuczUiCgpsYXN0X2FwcGxpZWRfcmF0ZT0iIgoKd2hpbGUgdHJ1ZTsgZG8KICBpZiBbIC1mICIkU1BFRURfREIiIF07IHRoZW4KICAgIHRhcmdldF9zcGVlZD0wCiAgICB3aGlsZSBJRlM9OiByZWFkIC1yIHVzZXIgc3BlZWRfbWJwczsgZG8KICAgICAgW1sgLXogIiR1c2VyIiB8fCAiJHVzZXIiID1+IF4jIHx8ICIkdXNlciIgPX4gXihyb290fHVidW50dSkkIF1dICYmIGNvbnRpbnVlCiAgICAgIFsgLXogIiRzcGVlZF9tYnBzIiBdIHx8IFsgIiRzcGVlZF9tYnBzIiAtbGUgMCBdIDI+L2Rldi9udWxsICYmIGNvbnRpbnVlCgogICAgICBpc19vbmxpbmU9JChqb3VybmFsY3RsIC11IGRyb3BiZWFyIC1uIDEwMCAtLW5vLXBhZ2VyIDI+L2Rldi9udWxsIHwgZ3JlcCAtaUUgInBhc3N3b3JkIGF1dGggc3VjY2VlZGVkIGZvciAnJHVzZXInIiB8IHRhaWwgLW4xKQogICAgICBpZiBbIC1uICIkaXNfb25saW5lIiBdOyB0aGVuCiAgICAgICAgdGFyZ2V0X3NwZWVkPSRzcGVlZF9tYnBzCiAgICAgICAgYnJlYWsKICAgICAgZmkKICAgIGRvbmUgPCAiJFNQRUVEX0RCIgoKICAgIGlmIFsgIiR0YXJnZXRfc3BlZWQiIC1ndCAwIF07IHRoZW4KICAgICAgY2FsY19yYXRlPSQoYXdrIC12IHM9IiR0YXJnZXRfc3BlZWQiICdCRUdJTiB7cHJpbnRmICIlLjBmIiwgcyAqIDc2MH0nKQogICAgICBjYWxjX2J1cnN0PSQoYXdrIC12IHM9IiR0YXJnZXRfc3BlZWQiICdCRUdJTiB7YiA9IHMgKiAxMDsgaWYgKGIgPCAxMCkgYiA9IDEwOyBpZiAoYiA+IDY0KSBiID0gNjQ7IHByaW50ZiAiJS4wZmsiLCBifScpCgogICAgICBpZiBbICIkbGFzdF9hcHBsaWVkX3JhdGUiICE9ICIkY2FsY19yYXRlIiBdOyB0aGVuCiAgICAgICAgdGMgcWRpc2MgZGVsIGRldiAiJElGQUNFIiByb290IDI+L2Rldi9udWxsCiAgICAgICAgdGMgcWRpc2MgYWRkIGRldiAiJElGQUNFIiByb290IGhhbmRsZSAxOiB0YmYgcmF0ZSAiJHtjYWxjX3JhdGV9a2JpdCIgYnVyc3QgIiRjYWxjX2J1cnN0IiBsYXRlbmN5IDUwbXMgMj4vZGV2L251bGwKICAgICAgICBsYXN0X2FwcGxpZWRfcmF0ZT0iJGNhbGNfcmF0ZSIKICAgICAgZmkKICAgIGVsc2UKICAgICAgaWYgWyAtbiAiJGxhc3RfYXBwbGllZF9yYXRlIiBdOyB0aGVuCiAgICAgICAgdGMgcWRpc2MgZGVsIGRldiAiJElGQUNFIiByb290IDI+L2Rldi9udWxsCiAgICAgICAgbGFzdF9hcHBsaWVkX3JhdGU9IiIKICAgICAgZmkKICAgIGZpCiAgZmkKICBzbGVlcCAzCmRvbmUK" | base64 -d > /usr/local/bin/speed_limiter.sh
chmod +x /usr/local/bin/speed_limiter.sh

cat << 'EOF' > /etc/systemd/system/speed-limiter.service
[Unit]
Description=SSH User Speed Limiter Daemon
After=network.target dropbear.service

[Service]
Type=simple
ExecStart=/bin/bash /usr/local/bin/speed_limiter.sh
Restart=always
RestartSec=3

[Install]
WantedBy=multi-user.target
EOF

systemctl daemon-reload
systemctl enable --now speed-limiter.service

# 13. SlowDNS (DNSTT) ကြိုတင် Compile လုပ်ထားခြင်း
echo "[*] Compiling dnstt-server binary for SlowDNS..."
mkdir -p /etc/slowdns /tmp/dnstt
rm -rf /tmp/dnstt
git clone --depth=1 https://github.com/Mygod/dnstt.git /tmp/dnstt 2>/dev/null
if [ -d "/tmp/dnstt/dnstt-server" ]; then
    cd /tmp/dnstt/dnstt-server
    go build -ldflags="-s -w" -o /usr/local/bin/dnstt-server
    chmod +x /usr/local/bin/dnstt-server
    cd ~
    rm -rf /tmp/dnstt
fi

# 14. Token ဖြင့် Private GitHub Repository ကို Clone ပြုလုပ်၍ menu.sh ထည့်သွင်းခြင်း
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
echo "    Installation Completed Successfully!    "
echo "=========================================="
echo "Type 'menu' to start managing your VPN."
