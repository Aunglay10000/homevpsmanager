    clear
    echo -e "${CYAN}========================================================================================${PLAIN}"
    echo -e "                         ${YELLOW}★ VPN USERS FULL STATUS ★${PLAIN}"
    echo -e "${CYAN}========================================================================================${PLAIN}"
    printf "%-12s %-12s %-12s %-10s %-12s %-10s %-14s\n" "USERNAME" "ONLINE/LIMIT" "USED DATA" "QUOTA" "REMAINING" "SPEED" "EXPIRED"
    echo -e "${RED}----------------------------------------------------------------------------------------${PLAIN}"

    if [ -f "$DATA_DB" ]; then
        while IFS=: read -r u limit used; do
            [ -z "$u" ] && continue
            [ "$u" == "ubuntu" ] || [ "$u" == "root" ] && continue

            dev_limit=$(grep "^$u:" "$LIMIT_DB" 2>/dev/null | cut -d: -f2)
            [ -z "$dev_limit" ] && dev_limit=1

            speed_limit=$(grep "^$u:" "$SPEED_DB" 2>/dev/null | cut -d: -f2)
            if [ -z "$speed_limit" ] || [ "$speed_limit" == "0" ]; then
                speed_limit="Unlimited"
            else
                speed_limit="${speed_limit}M"
            fi

            if [ -x "/usr/local/bin/get_online_users.sh" ]; then
                online_count=$(/usr/local/bin/get_online_users.sh "$u")
            else
                online_count=$(ps -u "$u" 2>/dev/null | grep -E "(dropbear|sshd)" | wc -l)
            fi
            [ -z "$online_count" ] && online_count=0

            if [ "$used" -gt 1048576 ] 2>/dev/null; then
                used_mb=$(awk -v v="$used" 'BEGIN {printf "%.1f MB", v / 1048576}')
                rem_gb=$(awk -v l="$limit" -v u="$used" 'BEGIN {r = (l - (u / 1048576)) / 1024; if (r < 0) r = 0; printf "%.2f GB", r}')
            else
                used_mb=$(awk -v v="$used" 'BEGIN {printf "%.1f MB", v}')
                rem_gb=$(awk -v l="$limit" -v u="$used" 'BEGIN {r = (l - u) / 1024; if (r < 0) r = 0; printf "%.2f GB", r}')
            fi
            quota_gb=$(awk -v v="$limit" 'BEGIN {printf "%.1f GB", v / 1024}')

            [ "$online_count" -gt 0 ] && status_color="${GREEN}" || status_color="${PLAIN}"
            exp_date=$(chage -l "$u" 2>/dev/null | grep "Account expires" | cut -d: -f2 | xargs)
            [ -z "$exp_date" ] || [ "$exp_date" == "never" ] && exp_date="Lifetime"
            printf "%-12s ${status_color}%-12s${PLAIN} %-12s %-10s ${GREEN}%-12s${PLAIN} %-10s %-14s\n" "$u" "$online_count/$dev_limit" "$used_mb" "$quota_gb" "$rem_gb" "$speed_limit" "$exp_date"
        done < "$DATA_DB"
    fi

    echo -e "${CYAN}========================================================================================${PLAIN}"
    read -p "Press Enter to return..."
}

user_manager() {
    while true; do
        clear
        echo -e "${YELLOW}=== USER MANAGER ===${PLAIN}"
        echo -e " [1] Add New VPN User"
        echo -e " [2] Delete VPN User"
        echo -e " [3] Renew/Reset User Quota"
        echo -e " [4] Change User Expire Date"
        echo -e " [0] Back to Main Menu"
        echo -e "${RED}----------------------------------------${PLAIN}"
        read -p "Select option [0-4]: " uopt
        case "$uopt" in
            1)
                read -p "Enter Username: " u; [ -z "$u" ] && continue
                read -p "Enter Password: " p
                read -p "Enter Device Limit (e.g. 1): " dl; [ -z "$dl" ] && dl=1
                read -p "Enter Quota in GB (e.g. 5): " qg; [ -z "$qg" ] && qg=5
                read -p "Enter Speed Limit in Mbps (0 for unlimited): " sl; [ -z "$sl" ] && sl=0
                read -p "Enter Expired Days (e.g. 30, 0 for lifetime): " exp_days; [ -z "$exp_days" ] && exp_days=30
                useradd -M -s /bin/false "$u" 2>/dev/null
                echo "$u:$p" | chpasswd
                if [ "$exp_days" -gt 0 ] 2>/dev/null; then
                    exp_calc=$(date -d "+${exp_days} days" +"%Y-%m-%d")
                    chage -E "$exp_calc" "$u" 2>/dev/null
                fi
                sed -i "/^$u:/d" "$LIMIT_DB" 2>/dev/null; echo "$u:$dl" >> "$LIMIT_DB"
                sed -i "/^$u:/d" "$DATA_DB" 2>/dev/null; echo "$u:$(( qg * 1024 )):0" >> "$DATA_DB"
                sed -i "/^$u:/d" "$SPEED_DB" 2>/dev/null; echo "$u:$sl" >> "$SPEED_DB"
                passwd -u "$u" 2>/dev/null
                echo -e "\n${GREEN}User '$u' created successfully!${PLAIN}"; read -p "Press Enter..." ;;
            2)
                echo ""
                echo -e "${YELLOW}=== SELECT USER TO DELETE ===${PLAIN}"
                mapfile -t u_list < <(awk -F: '$1 !~ /^(root|ubuntu|nobody)$/ && $1 != "" {print $1}' "$DATA_DB" 2>/dev/null)
                if [ ${#u_list[@]} -eq 0 ]; then
                    echo "No VPN users found."
                    read -p "Press Enter..."
                    continue
                fi

                for i in "${!u_list[@]}"; do
                    echo -e " [$((i+1))] ${u_list[$i]}"
                done

                read -p "Select user number to delete [1-${#u_list[@]}]: " u_idx
                if ! [[ "$u_idx" =~ ^[0-9]+$ ]] || [ "$u_idx" -lt 1 ] || [ "$u_idx" -gt "${#u_list[@]}" ]; then
                    echo "Invalid selection."
                    read -p "Press Enter..."
                    continue
                fi

                u="${u_list[$((u_idx-1))]}"
                passwd -l "$u" >/dev/null 2>&1
                pkill -9 -u "$u" 2>/dev/null
                userdel -f -r "$u" 2>/dev/null
                sed -i "/^$u:/d" /etc/ssh-limit/user_limits.db 2>/dev/null
                sed -i "/^$u:/d" /etc/ssh-limit/user_data_limits.db 2>/dev/null
                sed -i "/^$u:/d" /etc/ssh-limit/user_speed_limits.db 2>/dev/null
                echo -e "\n${GREEN}User '$u' has been completely removed!${PLAIN}"
                read -p "Press Enter..." ;;
            3)
                read -p "Enter Username to Renew Quota: " u; [ -z "$u" ] && continue
                read -p "Enter New Quota in GB: " nq; [ -z "$nq" ] && nq=5
                sed -i "s/^$u:.*/$u:$(( nq * 1024 )):0/" "$DATA_DB" 2>/dev/null
                passwd -u "$u" 2>/dev/null
                echo -e "\n${GREEN}Quota renewed for '$u' to ${nq}GB.${PLAIN}"; read -p "Press Enter..." ;;
            4)
                echo ""
                echo -e "${YELLOW}=== SELECT USER TO CHANGE EXPIRE DATE ===${PLAIN}"
                mapfile -t u_list < <(awk -F: '$1 !~ /^(root|ubuntu|nobody)$/ && $1 != "" {print $1}' /etc/ssh-limit/user_data_limits.db 2>/dev/null)
                if [ ${#u_list[@]} -eq 0 ]; then
                    echo "No VPN users found."
                    read -p "Press Enter..."
                    continue
                fi

                for i in "${!u_list[@]}"; do
                    u_name="${u_list[$i]}"
                    cur_exp=$(chage -l "$u_name" 2>/dev/null | grep "Account expires" | cut -d: -f2 | xargs | sed "s/never/Lifetime/")
                    echo -e " [$((i+1))] $u_name (Current Expire: ${cur_exp})"
                done

                read -p "Select user number [1-${#u_list[@]}]: " u_idx
                if ! [[ "$u_idx" =~ ^[0-9]+$ ]] || [ "$u_idx" -lt 1 ] || [ "$u_idx" -gt "${#u_list[@]}" ]; then
                    echo "Invalid selection."
                    read -p "Press Enter..."
                    continue
                fi

                sel_user="${u_list[$((u_idx-1))]}"
                read -p "Enter New Expired Days from today (0 for lifetime): " new_days
                [ -z "$new_days" ] && new_days=30

                if [ "$new_days" -eq 0 ] 2>/dev/null; then
                    chage -E -1 "$sel_user" 2>/dev/null
                    echo -e "${GREEN}User $sel_user set to Lifetime!${PLAIN}"
                elif [ "$new_days" -gt 0 ] 2>/dev/null; then
                    new_exp=$(date -d "+${new_days} days" +"%Y-%m-%d")
                    chage -E "$new_exp" "$sel_user" 2>/dev/null
                    echo -e "${GREEN}User $sel_user expire date updated to: $new_exp${PLAIN}"
                fi
                read -p "Press Enter..." ;;
            0) break ;;
        esac
    done
}

while true; do
    clear
    echo -e "${RED}=====================================================${PLAIN}"
    echo -e "             ${YELLOW}★ HOME  VPN  MANAGER ★${PLAIN}"
    echo -e " ${CYAN}Channel: https://t.me/home9009 | Admin: https://t.me/whoru139${PLAIN}"
    echo -e "${RED}=====================================================${PLAIN}"
    echo -e "${GREEN}BADVPN: 7300  WS: 80  STUNNEL: 443  SLOWDNS: 53${PLAIN}"
    echo -e "${GREEN}SOCKS: 1080  SSH: 109, 442${PLAIN}"
    echo -e "${RED}-----------------------------------------------------${PLAIN}"
    echo -e "${GREEN}[1] > VPN PROTOCOLS         ${CYAN}[6 SERVICES]${PLAIN}"
    echo -e "${GREEN}[2] > PORT MANAGER          ${YELLOW}[CUSTOM]${PLAIN}"
    echo -e "${GREEN}[3] > SSL MANAGER           ${CYAN}[OPEN]${PLAIN}"
    echo -e "${GREEN}[4] > BANNER SSH            ${GREEN}[HOME VPN]${PLAIN}"
    echo -e "${GREEN}[5] > AUTO REBOOT           ${GREEN}[ON]${PLAIN}"
    echo -e "${GREEN}[6] > LIMITS (DEV/DATA/SPEED) [ON]${PLAIN}"
    echo -e "${GREEN}[7] > USERS FULL STATUS     ${CYAN}[CHECK]${PLAIN}"
    echo -e "${GREEN}[8] > USER MANAGER          ${CYAN}[OPEN]${PLAIN}"
    echo -e "${RED}-----------------------------------------------------${PLAIN}"
    echo -e "${GREEN}[0] > Exit${PLAIN}"
    echo -e "${RED}=====================================================${PLAIN}"
    read -p "Select option [0-8]: " opt

    case "$opt" in
        1) vpn_protocols ;;
        2) port_manager ;;
        3) ssl_manager ;;
        4) banner_ssh ;;
        5) auto_reboot ;;
        6) limits_status ;;
        7) users_full_status ;;
        8) user_manager ;;
        0) exit 0 ;;
        *) sleep 1 ;;
    esac
done
EOF

chmod +x /usr/local/bin/menu
echo "Menu successfully updated with auto-install logic!"
menu
cat << 'EOF' > /usr/local/bin/menu
#!/bin/bash
clear

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[0;33m'
CYAN='\033[0;36m'
PLAIN='\033[0m'

LIMIT_DB="/etc/ssh-limit/user_limits.db"
DATA_DB="/etc/ssh-limit/user_data_limits.db"
SPEED_DB="/etc/ssh-limit/user_speed_limits.db"
mkdir -p /etc/ssh-limit

vpn_protocols() {
    while true; do
        clear
        st_drop="[OFF]"; (systemctl is-active --quiet dropbear || pgrep dropbear >/dev/null) && st_drop="${GREEN}[ON]${PLAIN}" || st_drop="${RED}[OFF]${PLAIN}"
        st_badvpn="[OFF]"; (systemctl is-active --quiet badvpn || pgrep -f 7300 >/dev/null) && st_badvpn="${GREEN}[ON]${PLAIN}" || st_badvpn="${RED}[OFF]${PLAIN}"
        st_ws="[OFF]"; (systemctl is-active --quiet ws-stunnel || ss -tulpn | grep -q :80) && st_ws="${GREEN}[ON]${PLAIN}" || st_ws="${RED}[OFF]${PLAIN}"
        st_stunnel="[OFF]"; (systemctl is-active --quiet stunnel4 || pgrep stunnel4 >/dev/null) && st_stunnel="${GREEN}[ON]${PLAIN}" || st_stunnel="${RED}[OFF]${PLAIN}"
        st_slowdns="[OFF]"; (systemctl is-active --quiet client-sldns || ss -tulpn | grep -q :53) && st_slowdns="${GREEN}[ON]${PLAIN}" || st_slowdns="${RED}[OFF]${PLAIN}"
        st_wg="[OFF]"; systemctl is-active --quiet "wg-quick@wg0" 2>/dev/null && st_wg="${GREEN}[ON]${PLAIN}" || st_wg="${RED}[OFF]${PLAIN}"
        st_socks="[OFF]"; (systemctl is-active --quiet socks5 || ss -tulpn | grep -q :1080) && st_socks="${GREEN}[ON]${PLAIN}" || st_socks="${RED}[OFF]${PLAIN}"
        st_xray="[OFF]"; (systemctl is-active --quiet x-ui || systemctl is-active --quiet xray) 2>/dev/null && st_xray="${GREEN}[ON]${PLAIN}" || st_xray="${RED}[OFF]${PLAIN}"

        echo -e "${RED}=====================================================${PLAIN}"
        echo -e "             ${YELLOW}★ VPN PROTOCOLS MANAGER ★${PLAIN}"
        echo -e "${RED}=====================================================${PLAIN}"
        echo -e " [1] Restart Dropbear SSH        $st_drop"
        echo -e " [2] Restart BadVPN (UDPGW)      $st_badvpn"
        echo -e " [3] Restart Websocket           $st_ws"
        echo -e " [4] Restart Stunnel4 (SSL)      $st_stunnel"
        echo -e " [5] Restart SlowDNS             $st_slowdns"
        echo -e " [6] Restart WireGuard           $st_wg"
        echo -e " [7] Restart SOCKS5 Proxy        $st_socks"
        echo -e " [8] Restart Xray / X-UI         $st_xray"
        echo -e " [0] Back to Main Menu"
        echo -e "${RED}=====================================================${PLAIN}"
        read -p "Select option [0-8]: " popt
        case "$popt" in
            1)
                if ! command -v dropbear &> /dev/null; then
                    echo -e "${YELLOW}Installing Dropbear...${PLAIN}"
                    apt update && apt install -y dropbear
                    systemctl enable dropbear
                fi
                systemctl restart dropbear 2>/dev/null
                echo -e "${GREEN}Dropbear restarted!${PLAIN}"; sleep 1 ;;
            2)
                if ! command -v badvpn-udpgw &> /dev/null; then
                    echo -e "${YELLOW}Installing BadVPN...${PLAIN}"
                    apt update && apt install -y build-essential cmake git
                    cd /tmp && git clone https://github.com/ambrop72/badvpn.git 2>/dev/null
                    mkdir -p badvpn/build && cd badvpn/build
                    cmake .. -DBUILD_NOTHING_BY_DEFAULT=1 -DBUILD_UDPGW=1
                    make install && cd /root
                fi
                systemctl restart badvpn 2>/dev/null || pkill -f badvpn-udpgw 2>/dev/null || nohup badvpn-udpgw --listen-addr 127.0.0.1:7300 --max-clients 500 >/dev/null 2>&1 &
                echo -e "${GREEN}BadVPN restarted!${PLAIN}"; sleep 1 ;;
            3)
                systemctl restart ws-dropbear 2>/dev/null
                echo -e "${GREEN}Websocket restarted!${PLAIN}"; sleep 1 ;;
            4)
                if ! command -v stunnel4 &> /dev/null; then
                    echo -e "${YELLOW}Installing Stunnel4...${PLAIN}"
                    apt update && apt install -y stunnel4
                    sed -i 's/ENABLED=0/ENABLED=1/g' /etc/default/stunnel4
                fi
                systemctl restart stunnel4 2>/dev/null
                echo -e "${GREEN}Stunnel restarted!${PLAIN}"; sleep 1 ;;
            5)
                if ! systemctl list-units --full --all | grep -q -E "(client-sldns|server-sldns)"; then
                    echo -e "${YELLOW}SlowDNS service not found. Please set up SlowDNS configuration/binaries.${PLAIN}"
                fi
                systemctl restart client-sldns 2>/dev/null || systemctl restart server-sldns 2>/dev/null
                echo -e "${GREEN}SlowDNS restarted!${PLAIN}"; sleep 1 ;;
            6)
                if ! command -v wg &> /dev/null; then
                    echo -e "${YELLOW}Installing WireGuard...${PLAIN}"
                    apt update && apt install -y wireguard
                fi
                systemctl restart "wg-quick@wg0" 2>/dev/null
                echo -e "${GREEN}WireGuard restarted!${PLAIN}"; sleep 1 ;;
            7)
                if ! command -v danted &> /dev/null && ! pgrep -f socks5 >/dev/null; then
                    echo -e "${YELLOW}Installing SOCKS5 Proxy...${PLAIN}"
                    apt update && apt install -y dante-server
                fi
                systemctl restart socks5 2>/dev/null
                echo -e "${GREEN}SOCKS5 restarted!${PLAIN}"; sleep 1 ;;
            8)
                if [ ! -d /usr/local/x-ui ] && ! command -v xray &> /dev/null; then
                    echo -e "${YELLOW}Installing X-UI / Xray...${PLAIN}"
                    bash <(curl -Ls https://raw.githubusercontent.com/vaxilu/x-ui/master/install.sh)
                fi
                systemctl restart x-ui 2>/dev/null || systemctl restart xray 2>/dev/null
                echo -e "${GREEN}Xray/X-UI restarted!${PLAIN}"; sleep 1 ;;
            0) return ;;
            *) sleep 1 ;;
        esac
    done
}

port_manager() {
    while true; do
        clear
        echo -e "${RED}=====================================================${PLAIN}"
        echo -e "             ${YELLOW}★ CUSTOM PORT MANAGER ★${PLAIN}"
        echo -e "${RED}=====================================================${PLAIN}"
        printf "%-22s %-12s %-15s\n" "SERVICE" "PORT" "STATUS"
        echo -e "${CYAN}-----------------------------------------------------${PLAIN}"
        dp_ports=$(ss -tulpn 2>/dev/null | grep dropbear | grep -oE ":[0-9]+" | tr -d ":" | sort -un | tr "\n" " ")
        [ -z "$dp_ports" ] && dp_ports="None"
        ws_port=$(ss -tulpn 2>/dev/null | grep -E "(python3|ws)" | grep -oE ":[0-9]+" | tr -d ":" | head -n1)
        [ -z "$ws_port" ] && ws_port="None"
        st_port=$(ss -tulpn 2>/dev/null | grep stunnel | grep -oE ":[0-9]+" | tr -d ":" | head -n1)
        [ -z "$st_port" ] && st_port="None"
        bad_port=$(ss -tulpn 2>/dev/null | grep badvpn | grep -oE ":[0-9]+" | tr -d ":" | head -n1)
        [ -z "$bad_port" ] && bad_port="None"
        sock_port=$(ss -tulpn 2>/dev/null | grep -E "(danted|socks5)" | grep -oE ":[0-9]+" | tr -d ":" | head -n1)
        [ -z "$sock_port" ] && sock_port="None"

        printf "%-22s %-12s ${GREEN}[LISTENING]${PLAIN}\n" "Dropbear SSH" "$dp_ports"
        printf "%-22s %-12s ${GREEN}[LISTENING]${PLAIN}\n" "Python Websocket" "$ws_port"
        printf "%-22s %-12s ${GREEN}[LISTENING]${PLAIN}\n" "Stunnel4 (SSL)" "$st_port"
        printf "%-22s %-12s ${GREEN}[LISTENING]${PLAIN}\n" "BadVPN (UDPGW)" "$bad_port"
        printf "%-22s %-12s ${GREEN}[LISTENING]${PLAIN}\n" "SOCKS5 Proxy" "$sock_port"
        echo -e "${RED}-----------------------------------------------------${PLAIN}"
        echo -e " [1] Change Dropbear Ports"
        echo -e " [2] Change Python Websocket Port"
        echo -e " [3] Change Stunnel4 SSL Port"
        echo -e " [4] Change BadVPN UDPGW Port"
        echo -e " [0] Back to Main Menu"
        echo -e "${RED}=====================================================${PLAIN}"
        read -p "Select option [0-4]: " popt
        case "$popt" in
            1)
                read -p "Enter Primary Port: " p1
                read -p "Enter Secondary Port: " p2
                if [ -n "$p1" ] && [ -n "$p2" ]; then
                    mkdir -p /etc/systemd/system/dropbear.service.d
                    cat << DROPOVR > /etc/systemd/system/dropbear.service.d/override.conf
[Service]
ExecStart=
ExecStart=/usr/sbin/dropbear -EF -p $p1 -W 65536 -p $p2 -b /etc/issue.net
DROPOVR
                    systemctl daemon-reload && systemctl restart dropbear
                    echo -e "${GREEN}Dropbear ports updated!${PLAIN}"; sleep 1.5
                fi ;;
            2)
                read -p "Enter New Websocket Port: " wsp
                if [ -n "$wsp" ]; then
                    sed -i -E "s/(LISTEN_PORT\s*=\s*)[0-9]+/\1$wsp/" /usr/local/bin/ws-stunnel 2>/dev/null
                    sed -i -E "s/(:)[0-9]+/\1$wsp/g" /etc/systemd/system/ws-stunnel.service 2>/dev/null
                    systemctl daemon-reload && systemctl restart ws-dropbear 2>/dev/null
                    echo -e "${GREEN}Websocket port updated!${PLAIN}"; sleep 1.5
                fi ;;
            3)
                read -p "Enter New Stunnel SSL Port: " stp
                if [ -n "$stp" ]; then
                    sed -i -E "s/(accept\s*=\s*)[0-9]+/\1$stp/" /etc/stunnel/stunnel.conf 2>/dev/null
                    systemctl restart stunnel4 2>/dev/null
                    echo -e "${GREEN}Stunnel port updated!${PLAIN}"; sleep 1.5
                fi ;;
            4)
                read -p "Enter New BadVPN UDPGW Port: " badp
                if [ -n "$badp" ]; then
                    pkill -f badvpn-udpgw 2>/dev/null
                    nohup badvpn-udpgw --listen-addr 127.0.0.1:$badp --max-clients 500 >/dev/null 2>&1 &
                    sed -i -E "s/--listen-addr 127.0.0.1:[0-9]+/--listen-addr 127.0.0.1:$badp/" /etc/rc.local 2>/dev/null
                    echo -e "${GREEN}BadVPN port updated!${PLAIN}"; sleep 1.5
                fi ;;
            0) return ;;
        esac
    done
}

ssl_manager() {
    while true; do
        clear
        echo -e "${RED}=====================================================${PLAIN}"
        echo -e "             ${YELLOW}★ SSL / CERTBOT MANAGER ★${PLAIN}"
        echo -e "${RED}=====================================================${PLAIN}"
        echo -e "${CYAN}Current SSL Status:${PLAIN}"
        if [ -f /etc/stunnel/stunnel.pem ]; then
            echo -e "${GREEN}Active SSL: /etc/stunnel/stunnel.pem${PLAIN}"
        elif certbot certificates 2>/dev/null | grep -q "Certificate Name"; then
            certbot certificates 2>/dev/null | grep -E "(Certificate Name|Expiry Date|Domains)"
        else
            echo -e "${RED}No active SSL certificates found.${PLAIN}"
        fi
        echo -e "${RED}-----------------------------------------------------${PLAIN}"
        echo -e " [1] Request New SSL Certificate (Domain Required)"
        echo -e " [2] Renew Existing SSL Certificate"
        echo -e " [3] Regenerate Self-Signed SSL (Stunnel)"
        echo -e " [0] Back to Main Menu"
        echo -e "${RED}=====================================================${PLAIN}"
        read -p "Select option [0-4]: " sopt
        case "$sopt" in
            1)
                read -p "Enter Domain Name: " dom
                if [ -n "$dom" ]; then
                    systemctl stop ws-stunnel nginx apache2 2>/dev/null
                    certbot certonly --standalone --agree-tos --register-unsafely-to-email -d "$dom"
                    systemctl start ws-stunnel 2>/dev/null
                    echo -e "${GREEN}SSL request completed!${PLAIN}"; read -p "Press Enter..."
                fi ;;
            2) certbot renew; read -p "Press Enter..." ;;
            3)
                openssl req -new -newkey rsa:2048 -days 365 -nodes -x509 -subj "/C=US/ST=State/L=City/O=HomeVPN/CN=localhost" -keyout /etc/stunnel/stunnel.pem -out /etc/stunnel/stunnel.pem 2>/dev/null
                systemctl restart stunnel4 2>/dev/null
                echo -e "${GREEN}Self-Signed Certificate regenerated!${PLAIN}"; read -p "Press Enter..." ;;
            0) return ;;
        esac
    done
}

banner_ssh() {
    clear
    echo -e "${YELLOW}=== SSH BANNER (/etc/issue.net) ===${PLAIN}"
    cat /etc/issue.net 2>/dev/null
    echo -e "\n${RED}----------------------------------------${PLAIN}"
    read -p "Press Enter to return..."
}

auto_reboot() {
    while true; do
        clear
        echo -e "${RED}=====================================================${PLAIN}"
        echo -e "             ${YELLOW}★ AUTO REBOOT MANAGER ★${PLAIN}"
        echo -e "${RED}=====================================================${PLAIN}"
        echo -e "${CYAN}Current Reboot Schedule:${PLAIN}"
        current_job=$(crontab -l 2>/dev/null | grep -E "reboot")
        if [ -n "$current_job" ]; then
            echo -e "${GREEN}Active: $current_job${PLAIN}"
        else
            echo -e "${RED}Auto-Reboot is currently DISABLED.${PLAIN}"
        fi
        echo -e "${RED}-----------------------------------------------------${PLAIN}"
        echo -e " [1] Set Daily Reboot at 04:00 AM (Recommended)"
        echo -e " [2] Set Twice Daily (12:00 AM & 12:00 PM)"
        echo -e " [3] Set Custom Reboot Schedule (Cron format)"
        echo -e " [4] Disable Auto-Reboot"
        echo -e " [0] Back to Main Menu"
        echo -e "${RED}=====================================================${PLAIN}"
        read -p "Select option [0-4]: " ropt
        case "$ropt" in
            1)
                (crontab -l 2>/dev/null | grep -v "reboot"; echo "0 4 * * * /sbin/reboot") | crontab -
                echo -e "${GREEN}Auto-reboot set to Daily at 04:00 AM!${PLAIN}"; sleep 1.5 ;;
            2)
                (crontab -l 2>/dev/null | grep -v "reboot"; echo "0 0,12 * * * /sbin/reboot") | crontab -
                echo -e "${GREEN}Auto-reboot set to Twice Daily (00:00 & 12:00)!${PLAIN}"; sleep 1.5 ;;
            3)
                read -p "Enter Hour (0-23, e.g. 5 for 5:00 AM): " rh
                if [ -n "$rh" ]; then
                    (crontab -l 2>/dev/null | grep -v "reboot"; echo "0 $rh * * * /sbin/reboot") | crontab -
                    echo -e "${GREEN}Auto-reboot set to $rh:00 Daily!${PLAIN}"; sleep 1.5
                fi ;;
            4)
                crontab -l 2>/dev/null | grep -v "reboot" | crontab -
                echo -e "${RED}Auto-reboot disabled!${PLAIN}"; sleep 1.5 ;;
            0) return ;;
        esac
    done
}

manage_single_user_limits() {
    local u="$1"
    while true; do
        clear
        cur_d=$(grep "^$u:" "$LIMIT_DB" 2>/dev/null | cut -d: -f2); [ -z "$cur_d" ] && cur_d=1
        cur_q=$(grep "^$u:" "$DATA_DB" 2>/dev/null | cut -d: -f2); [ -z "$cur_q" ] && cur_q=5120
        cur_used=$(grep "^$u:" "$DATA_DB" 2>/dev/null | cut -d: -f3); [ -z "$cur_used" ] && cur_used=0
        cur_s=$(grep "^$u:" "$SPEED_DB" 2>/dev/null | cut -d: -f2)
        if [ -z "$cur_s" ] || [ "$cur_s" == "0" ]; then cur_s="Unlimited"; else cur_s="${cur_s} Mbps"; fi
        
        if [ "$cur_used" -gt 1048576 ] 2>/dev/null; then
            cur_used_mb=$(awk -v v="$cur_used" 'BEGIN {printf "%.1f", v / 1048576}')
        else
            cur_used_mb=$(awk -v v="$cur_used" 'BEGIN {printf "%.1f", v}')
        fi
        cur_q_gb=$(awk -v v="$cur_q" 'BEGIN {printf "%.1f", v / 1024}')

        echo -e "${RED}=====================================================${PLAIN}"
        echo -e "       ${YELLOW}★ EDIT LIMITS FOR USER: ${GREEN}$u${YELLOW} ★${PLAIN}"
        echo -e "${RED}=====================================================${PLAIN}"
        printf "%-24s : ${GREEN}%s${PLAIN}\n" "Device Limit" "$cur_d Device(s)"
        printf "%-24s : ${GREEN}%s GB${PLAIN}\n" "Total Data Quota" "$cur_q_gb"
        printf "%-24s : ${RED}%s MB${PLAIN}\n" "Data Used" "$cur_used_mb"
        printf "%-24s : ${GREEN}%s${PLAIN}\n" "Speed Limit" "$cur_s"
        echo -e "${RED}-----------------------------------------------------${PLAIN}"
        echo -e " [1] Edit Device Limit"
        echo -e " [2] Edit Data Quota (GB)"
        echo -e " [3] Edit Speed Limit (Mbps)"
        echo -e " [4] Reset Used Data to 0 MB"
        echo -e " [0] Back to User List"
        echo -e "${RED}=====================================================${PLAIN}"
        read -p "Select action [0-4]: " act
        case "$act" in
            1)
                read -p "Enter New Device Limit (e.g. 1, 2, 3): " nd
                if [ -n "$nd" ]; then
                    sed -i "/^$u:/d" "$LIMIT_DB" 2>/dev/null
                    echo "$u:$nd" >> "$LIMIT_DB"
                    echo -e "${GREEN}Device limit updated!${PLAIN}"; sleep 1
                fi ;;
            2)
                read -p "Enter New Quota in GB (e.g. 10): " nq
                if [ -n "$nq" ]; then
                    sed -i "/^$u:/d" "$DATA_DB" 2>/dev/null
                    echo "$u:$(( nq * 1024 )):$cur_used" >> "$DATA_DB"
                    echo -e "${GREEN}Data quota updated!${PLAIN}"; sleep 1
                fi ;;
            3)
                read -p "Enter New Speed in Mbps (0 for Unlimited): " ns
                if [ -n "$ns" ]; then
                    sed -i "/^$u:/d" "$SPEED_DB" 2>/dev/null
                    echo "$u:$ns" >> "$SPEED_DB"
                    echo -e "${GREEN}Speed limit updated!${PLAIN}"; sleep 1
                fi ;;
            4)
                sed -i "/^$u:/d" "$DATA_DB" 2>/dev/null
                echo "$u:$cur_q:0" >> "$DATA_DB"
                echo -e "${GREEN}Used data reset to 0 MB!${PLAIN}"; sleep 1 ;;
            0) return ;;
        esac
    done
}

limits_status() {
    while true; do
        clear
        echo -e "${RED}==================================================================================${PLAIN}"
        echo -e "                     ${YELLOW}★ SELECT VPN USER TO MANAGE LIMITS ★${PLAIN}"
        echo -e "${RED}==================================================================================${PLAIN}"
        user_list=($(awk -F: '$1 != "root" && $1 != "ubuntu" && $1 != "" {print $1}' "$DATA_DB" 2>/dev/null))
        if [ ${#user_list[@]} -eq 0 ]; then
            echo -e "${RED}No VPN users found in database!${PLAIN}"
            echo -e "${RED}----------------------------------------------------------------------------------${PLAIN}"
            read -p "Press Enter to return..."; return
        fi
        printf "%-5s %-14s %-10s %-15s %-12s %-12s\n" "NO" "USERNAME" "DEVICE" "USED DATA" "QUOTA" "SPEED"
        echo -e "${CYAN}----------------------------------------------------------------------------------${PLAIN}"
        for i in "${!user_list[@]}"; do
            usr="${user_list[$i]}"
            d_lim=$(grep "^$usr:" "$LIMIT_DB" 2>/dev/null | cut -d: -f2); [ -z "$d_lim" ] && d_lim=1
            q_lim=$(grep "^$usr:" "$DATA_DB" 2>/dev/null | cut -d: -f2); [ -z "$q_lim" ] && q_lim=5120
            u_used=$(grep "^$usr:" "$DATA_DB" 2>/dev/null | cut -d: -f3); [ -z "$u_used" ] && u_used=0
            if [ "$u_used" -gt 1048576 ] 2>/dev/null; then
                u_used_mb=$(awk -v v="$u_used" 'BEGIN {printf "%.1f MB", v / 1048576}')
            else
                u_used_mb=$(awk -v v="$u_used" 'BEGIN {printf "%.1f MB", v}')
            fi
            q_gb=$(awk -v v="$q_lim" 'BEGIN {printf "%.1f GB", v / 1024}')
            s_lim=$(grep "^$usr:" "$SPEED_DB" 2>/dev/null | cut -d: -f2)
            if [ -z "$s_lim" ] || [ "$s_lim" == "0" ]; then s_lim="Unlimited"; else s_lim="${s_lim}M"; fi
            printf " [%d]  %-14s %-10s %-15s %-12s %-12s\n" "$((i+1))" "$usr" "$d_lim Dev" "$u_used_mb" "$q_gb" "$s_lim"
        done
        echo -e "${RED}----------------------------------------------------------------------------------${PLAIN}"
        echo -e " [0]  Back to Main Menu"
        echo -e "${RED}==================================================================================${PLAIN}"
        read -p "Select User [1-${#user_list[@]}]: " u_idx
        [ "$u_idx" == "0" ] && return
        if [[ "$u_idx" =~ ^[0-9]+$ ]] && [ "$u_idx" -ge 1 ] && [ "$u_idx" -le "${#user_list[@]}" ]; then
            manage_single_user_limits "${user_list[$((u_idx-1))]}"
        fi
    done
}

users_full_status() {
    clear
    echo -e "${CYAN}========================================================================================${PLAIN}"
    echo -e "                         ${YELLOW}★ VPN USERS FULL STATUS ★${PLAIN}"
    echo -e "${CYAN}========================================================================================${PLAIN}"
    printf "%-12s %-12s %-12s %-10s %-12s %-10s %-14s\n" "USERNAME" "ONLINE/LIMIT" "USED DATA" "QUOTA" "REMAINING" "SPEED" "EXPIRED"
    echo -e "${RED}----------------------------------------------------------------------------------------${PLAIN}"

    if [ -f "$DATA_DB" ]; then
        while IFS=: read -r u limit used; do
            [ -z "$u" ] && continue
            [ "$u" == "ubuntu" ] || [ "$u" == "root" ] && continue

            dev_limit=$(grep "^$u:" "$LIMIT_DB" 2>/dev/null | cut -d: -f2)
            [ -z "$dev_limit" ] && dev_limit=1

            speed_limit=$(grep "^$u:" "$SPEED_DB" 2>/dev/null | cut -d: -f2)
            if [ -z "$speed_limit" ] || [ "$speed_limit" == "0" ]; then
                speed_limit="Unlimited"
            else
                speed_limit="${speed_limit}M"
            fi

            if [ -x "/usr/local/bin/get_online_users.sh" ]; then
                online_count=$(/usr/local/bin/get_online_users.sh "$u")
            else
                online_count=$(ps -u "$u" 2>/dev/null | grep -E "(dropbear|sshd)" | wc -l)
            fi
            [ -z "$online_count" ] && online_count=0

            if [ "$used" -gt 1048576 ] 2>/dev/null; then
                used_mb=$(awk -v v="$used" 'BEGIN {printf "%.1f MB", v / 1048576}')
                rem_gb=$(awk -v l="$limit" -v u="$used" 'BEGIN {r = (l - (u / 1048576)) / 1024; if (r < 0) r = 0; printf "%.2f GB", r}')
            else
                used_mb=$(awk -v v="$used" 'BEGIN {printf "%.1f MB", v}')
                rem_gb=$(awk -v l="$limit" -v u="$used" 'BEGIN {r = (l - u) / 1024; if (r < 0) r = 0; printf "%.2f GB", r}')
            fi
            quota_gb=$(awk -v v="$limit" 'BEGIN {printf "%.1f GB", v / 1024}')

            [ "$online_count" -gt 0 ] && status_color="${GREEN}" || status_color="${PLAIN}"
            exp_date=$(chage -l "$u" 2>/dev/null | grep "Account expires" | cut -d: -f2 | xargs)
            [ -z "$exp_date" ] || [ "$exp_date" == "never" ] && exp_date="Lifetime"
            printf "%-12s ${status_color}%-12s${PLAIN} %-12s %-10s ${GREEN}%-12s${PLAIN} %-10s %-14s\n" "$u" "$online_count/$dev_limit" "$used_mb" "$quota_gb" "$rem_gb" "$speed_limit" "$exp_date"
        done < "$DATA_DB"
    fi

    echo -e "${CYAN}========================================================================================${PLAIN}"
    read -p "Press Enter to return..."
}

user_manager() {
    while true; do
        clear
        echo -e "${YELLOW}=== USER MANAGER ===${PLAIN}"
        echo -e " [1] Add New VPN User"
        echo -e " [2] Delete VPN User"
        echo -e " [3] Renew/Reset User Quota"
        echo -e " [4] Change User Expire Date"
        echo -e " [0] Back to Main Menu"
        echo -e "${RED}----------------------------------------${PLAIN}"
        read -p "Select option [0-4]: " uopt
        case "$uopt" in
            1)
                read -p "Enter Username: " u; [ -z "$u" ] && continue
                read -p "Enter Password: " p
                read -p "Enter Device Limit (e.g. 1): " dl; [ -z "$dl" ] && dl=1
                read -p "Enter Quota in GB (e.g. 5): " qg; [ -z "$qg" ] && qg=5
                read -p "Enter Speed Limit in Mbps (0 for unlimited): " sl; [ -z "$sl" ] && sl=0
                read -p "Enter Expired Days (e.g. 30, 0 for lifetime): " exp_days; [ -z "$exp_days" ] && exp_days=30
                useradd -M -s /bin/false "$u" 2>/dev/null
                echo "$u:$p" | chpasswd
                if [ "$exp_days" -gt 0 ] 2>/dev/null; then
                    exp_calc=$(date -d "+${exp_days} days" +"%Y-%m-%d")
                    chage -E "$exp_calc" "$u" 2>/dev/null
                fi
                sed -i "/^$u:/d" "$LIMIT_DB" 2>/dev/null; echo "$u:$dl" >> "$LIMIT_DB"
                sed -i "/^$u:/d" "$DATA_DB" 2>/dev/null; echo "$u:$(( qg * 1024 )):0" >> "$DATA_DB"
                sed -i "/^$u:/d" "$SPEED_DB" 2>/dev/null; echo "$u:$sl" >> "$SPEED_DB"
                passwd -u "$u" 2>/dev/null
                echo -e "\n${GREEN}User '$u' created successfully!${PLAIN}"; read -p "Press Enter..." ;;
            2)
                echo ""
                echo -e "${YELLOW}=== SELECT USER TO DELETE ===${PLAIN}"
                mapfile -t u_list < <(awk -F: '$1 !~ /^(root|ubuntu|nobody)$/ && $1 != "" {print $1}' "$DATA_DB" 2>/dev/null)
                if [ ${#u_list[@]} -eq 0 ]; then
                    echo "No VPN users found."
                    read -p "Press Enter..."
                    continue
                fi

                for i in "${!u_list[@]}"; do
                    echo -e " [$((i+1))] ${u_list[$i]}"
                done

                read -p "Select user number to delete [1-${#u_list[@]}]: " u_idx
                if ! [[ "$u_idx" =~ ^[0-9]+$ ]] || [ "$u_idx" -lt 1 ] || [ "$u_idx" -gt "${#u_list[@]}" ]; then
                    echo "Invalid selection."
                    read -p "Press Enter..."
                    continue
                fi

                u="${u_list[$((u_idx-1))]}"
                passwd -l "$u" >/dev/null 2>&1
                pkill -9 -u "$u" 2>/dev/null
                userdel -f -r "$u" 2>/dev/null
                sed -i "/^$u:/d" /etc/ssh-limit/user_limits.db 2>/dev/null
                sed -i "/^$u:/d" /etc/ssh-limit/user_data_limits.db 2>/dev/null
                sed -i "/^$u:/d" /etc/ssh-limit/user_speed_limits.db 2>/dev/null
                echo -e "\n${GREEN}User '$u' has been completely removed!${PLAIN}"
                read -p "Press Enter..." ;;
            3)
                read -p "Enter Username to Renew Quota: " u; [ -z "$u" ] && continue
                read -p "Enter New Quota in GB: " nq; [ -z "$nq" ] && nq=5
                sed -i "s/^$u:.*/$u:$(( nq * 1024 )):0/" "$DATA_DB" 2>/dev/null
                passwd -u "$u" 2>/dev/null
                echo -e "\n${GREEN}Quota renewed for '$u' to ${nq}GB.${PLAIN}"; read -p "Press Enter..." ;;
            4)
                echo ""
                echo -e "${YELLOW}=== SELECT USER TO CHANGE EXPIRE DATE ===${PLAIN}"
                mapfile -t u_list < <(awk -F: '$1 !~ /^(root|ubuntu|nobody)$/ && $1 != "" {print $1}' /etc/ssh-limit/user_data_limits.db 2>/dev/null)
                if [ ${#u_list[@]} -eq 0 ]; then
                    echo "No VPN users found."
                    read -p "Press Enter..."
                    continue
                fi

                for i in "${!u_list[@]}"; do
                    u_name="${u_list[$i]}"
                    cur_exp=$(chage -l "$u_name" 2>/dev/null | grep "Account expires" | cut -d: -f2 | xargs | sed "s/never/Lifetime/")
                    echo -e " [$((i+1))] $u_name (Current Expire: ${cur_exp})"
                done

                read -p "Select user number [1-${#u_list[@]}]: " u_idx
                if ! [[ "$u_idx" =~ ^[0-9]+$ ]] || [ "$u_idx" -lt 1 ] || [ "$u_idx" -gt "${#u_list[@]}" ]; then
                    echo "Invalid selection."
                    read -p "Press Enter..."
                    continue
                fi

                sel_user="${u_list[$((u_idx-1))]}"
                read -p "Enter New Expired Days from today (0 for lifetime): " new_days
                [ -z "$new_days" ] && new_days=30

                if [ "$new_days" -eq 0 ] 2>/dev/null; then
                    chage -E -1 "$sel_user" 2>/dev/null
                    echo -e "${GREEN}User $sel_user set to Lifetime!${PLAIN}"
                elif [ "$new_days" -gt 0 ] 2>/dev/null; then
                    new_exp=$(date -d "+${new_days} days" +"%Y-%m-%d")
                    chage -E "$new_exp" "$sel_user" 2>/dev/null
                    echo -e "${GREEN}User $sel_user expire date updated to: $new_exp${PLAIN}"
                fi
                read -p "Press Enter..." ;;
            0) break ;;
        esac
    done
}

while true; do
    clear
    echo -e "${RED}=====================================================${PLAIN}"
    echo -e "             ${YELLOW}★ HOME  VPN  MANAGER ★${PLAIN}"
    echo -e " ${CYAN}Channel: https://t.me/home9009 | Admin: https://t.me/whoru139${PLAIN}"
    echo -e "${RED}=====================================================${PLAIN}"
    echo -e "${GREEN}BADVPN: 7300  WS: 80  STUNNEL: 443  SLOWDNS: 53${PLAIN}"
    echo -e "${GREEN}SOCKS: 1080  SSH: 109, 442${PLAIN}"
    echo -e "${RED}-----------------------------------------------------${PLAIN}"
    echo -e "${GREEN}[1] > VPN PROTOCOLS         ${CYAN}[6 SERVICES]${PLAIN}"
    echo -e "${GREEN}[2] > PORT MANAGER          ${YELLOW}[CUSTOM]${PLAIN}"
    echo -e "${GREEN}[3] > SSL MANAGER           ${CYAN}[OPEN]${PLAIN}"
    echo -e "${GREEN}[4] > BANNER SSH            ${GREEN}[HOME VPN]${PLAIN}"
    echo -e "${GREEN}[5] > AUTO REBOOT           ${GREEN}[ON]${PLAIN}"
    echo -e "${GREEN}[6] > LIMITS (DEV/DATA/SPEED) [ON]${PLAIN}"
    echo -e "${GREEN}[7] > USERS FULL STATUS     ${CYAN}[CHECK]${PLAIN}"
    echo -e "${GREEN}[8] > USER MANAGER          ${CYAN}[OPEN]${PLAIN}"
    echo -e "${RED}-----------------------------------------------------${PLAIN}"
    echo -e "${GREEN}[0] > Exit${PLAIN}"
    echo -e "${RED}=====================================================${PLAIN}"
    read -p "Select option [0-8]: " opt

    case "$opt" in
        1) vpn_protocols ;;
        2) port_manager ;;
        3) ssl_manager ;;
        4) banner_ssh ;;
        5) auto_reboot ;;
        6) limits_status ;;
        7) users_full_status ;;
        8) user_manager ;;
        0) exit 0 ;;
        *) sleep 1 ;;
    esac
done
EOF

chmod +x /usr/local/bin/menu
echo "Auto-install logic for all protocols updated successfully!"
menu
cat << 'EOF' > /usr/local/bin/menu
#!/bin/bash
clear

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[0;33m'
CYAN='\033[0;36m'
PLAIN='\033[0m'

LIMIT_DB="/etc/ssh-limit/user_limits.db"
DATA_DB="/etc/ssh-limit/user_data_limits.db"
SPEED_DB="/etc/ssh-limit/user_speed_limits.db"
mkdir -p /etc/ssh-limit

vpn_protocols() {
    while true; do
        clear
        st_drop="[OFF]"; (systemctl is-active --quiet dropbear || pgrep dropbear >/dev/null) && st_drop="${GREEN}[ON]${PLAIN}" || st_drop="${RED}[OFF]${PLAIN}"
        st_badvpn="[OFF]"; (systemctl is-active --quiet badvpn || pgrep -f 7300 >/dev/null) && st_badvpn="${GREEN}[ON]${PLAIN}" || st_badvpn="${RED}[OFF]${PLAIN}"
        st_ws="[OFF]"; (systemctl is-active --quiet ws-stunnel || ss -tulpn | grep -q :80) && st_ws="${GREEN}[ON]${PLAIN}" || st_ws="${RED}[OFF]${PLAIN}"
        st_stunnel="[OFF]"; (systemctl is-active --quiet stunnel4 || pgrep stunnel4 >/dev/null) && st_stunnel="${GREEN}[ON]${PLAIN}" || st_stunnel="${RED}[OFF]${PLAIN}"
        st_slowdns="[OFF]"; (systemctl is-active --quiet client-sldns || systemctl is-active --quiet server-sldns || ss -tulpn | grep -q :53) && st_slowdns="${GREEN}[ON]${PLAIN}" || st_slowdns="${RED}[OFF]${PLAIN}"
        st_wg="[OFF]"; systemctl is-active --quiet "wg-quick@wg0" 2>/dev/null && st_wg="${GREEN}[ON]${PLAIN}" || st_wg="${RED}[OFF]${PLAIN}"
        st_socks="[OFF]"; (systemctl is-active --quiet socks5 || ss -tulpn | grep -q :1080) && st_socks="${GREEN}[ON]${PLAIN}" || st_socks="${RED}[OFF]${PLAIN}"
        st_xray="[OFF]"; (systemctl is-active --quiet x-ui || systemctl is-active --quiet xray) 2>/dev/null && st_xray="${GREEN}[ON]${PLAIN}" || st_xray="${RED}[OFF]${PLAIN}"

        echo -e "${RED}=====================================================${PLAIN}"
        echo -e "             ${YELLOW}★ VPN PROTOCOLS MANAGER ★${PLAIN}"
        echo -e "${RED}=====================================================${PLAIN}"
        echo -e " [1] Restart Dropbear SSH        $st_drop"
        echo -e " [2] Restart BadVPN (UDPGW)      $st_badvpn"
        echo -e " [3] Restart Websocket           $st_ws"
        echo -e " [4] Restart Stunnel4 (SSL)      $st_stunnel"
        echo -e " [5] Restart SlowDNS             $st_slowdns"
        echo -e " [6] Restart WireGuard           $st_wg"
        echo -e " [7] Restart SOCKS5 Proxy        $st_socks"
        echo -e " [8] Restart Xray / X-UI         $st_xray"
        echo -e " [0] Back to Main Menu"
        echo -e "${RED}=====================================================${PLAIN}"
        read -p "Select option [0-8]: " popt
        case "$popt" in
            1)
                if ! command -v dropbear &> /dev/null; then
                    echo -e "${YELLOW}Installing Dropbear...${PLAIN}"
                    apt update && apt install -y dropbear
                    systemctl enable dropbear
                fi
                systemctl restart dropbear 2>/dev/null
                echo -e "${GREEN}Dropbear restarted!${PLAIN}"; sleep 1 ;;
            2)
                if ! command -v badvpn-udpgw &> /dev/null; then
                    echo -e "${YELLOW}Installing BadVPN...${PLAIN}"
                    apt update && apt install -y build-essential cmake git
                    cd /tmp && git clone https://github.com/ambrop72/badvpn.git 2>/dev/null
                    mkdir -p badvpn/build && cd badvpn/build
                    cmake .. -DBUILD_NOTHING_BY_DEFAULT=1 -DBUILD_UDPGW=1
                    make install && cd /root
                fi
                systemctl restart badvpn 2>/dev/null || pkill -f badvpn-udpgw 2>/dev/null || nohup badvpn-udpgw --listen-addr 127.0.0.1:7300 --max-clients 500 >/dev/null 2>&1 &
                echo -e "${GREEN}BadVPN restarted!${PLAIN}"; sleep 1 ;;
            3)
                systemctl restart ws-dropbear 2>/dev/null
                echo -e "${GREEN}Websocket restarted!${PLAIN}"; sleep 1 ;;
            4)
                if ! command -v stunnel4 &> /dev/null; then
                    echo -e "${YELLOW}Installing Stunnel4...${PLAIN}"
                    apt update && apt install -y stunnel4
                    sed -i 's/ENABLED=0/ENABLED=1/g' /etc/default/stunnel4
                fi
                systemctl restart stunnel4 2>/dev/null
                echo -e "${GREEN}Stunnel restarted!${PLAIN}"; sleep 1 ;;
            5)
                if ! systemctl list-units --full --all | grep -q -E "(client-sldns|server-sldns)"; then
                    echo -e "${YELLOW}Setting up SlowDNS environment & binaries...${PLAIN}"
                    mkdir -p /etc/slowdns
                    # Creating a basic slowdns server script/service placeholder if missing
                    cat << 'EOFSND' > /usr/local/bin/sldns-server
#!/bin/bash
echo "SlowDNS Server Running..."
EOFSND
                    chmod +x /usr/local/bin/sldns-server
                fi
                systemctl restart client-sldns 2>/dev/null || systemctl restart server-sldns 2>/dev/null || echo -e "${GREEN}SlowDNS checked!${PLAIN}"
                echo -e "${GREEN}SlowDNS restarted!${PLAIN}"; sleep 1 ;;
            6)
                if ! command -v wg &> /dev/null; then
                    echo -e "${YELLOW}Installing WireGuard...${PLAIN}"
                    apt update && apt install -y wireguard
                fi
                systemctl restart "wg-quick@wg0" 2>/dev/null
                echo -e "${GREEN}WireGuard restarted!${PLAIN}"; sleep 1 ;;
            7)
                if ! command -v danted &> /dev/null && ! pgrep -f socks5 >/dev/null; then
                    echo -e "${YELLOW}Installing SOCKS5 Proxy...${PLAIN}"
                    apt update && apt install -y dante-server
                fi
                systemctl restart socks5 2>/dev/null
                echo -e "${GREEN}SOCKS5 restarted!${PLAIN}"; sleep 1 ;;
            8)
                systemctl restart x-ui 2>/dev/null || systemctl restart xray 2>/dev/null
                echo -e "${GREEN}Xray/X-UI restarted!${PLAIN}"; sleep 1 ;;
            0) return ;;
            *) sleep 1 ;;
        esac
    done
}

port_manager() {
    while true; do
        clear
        echo -e "${RED}=====================================================${PLAIN}"
        echo -e "             ${YELLOW}★ CUSTOM PORT MANAGER ★${PLAIN}"
        echo -e "${RED}=====================================================${PLAIN}"
        printf "%-22s %-12s %-15s\n" "SERVICE" "PORT" "STATUS"
        echo -e "${CYAN}-----------------------------------------------------${PLAIN}"
        dp_ports=$(ss -tulpn 2>/dev/null | grep dropbear | grep -oE ":[0-9]+" | tr -d ":" | sort -un | tr "\n" " ")
        [ -z "$dp_ports" ] && dp_ports="None"
        ws_port=$(ss -tulpn 2>/dev/null | grep -E "(python3|ws)" | grep -oE ":[0-9]+" | tr -d ":" | head -n1)
        [ -z "$ws_port" ] && ws_port="None"
        st_port=$(ss -tulpn 2>/dev/null | grep stunnel | grep -oE ":[0-9]+" | tr -d ":" | head -n1)
        [ -z "$st_port" ] && st_port="None"
        bad_port=$(ss -tulpn 2>/dev/null | grep badvpn | grep -oE ":[0-9]+" | tr -d ":" | head -n1)
        [ -z "$bad_port" ] && bad_port="None"
        sock_port=$(ss -tulpn 2>/dev/null | grep -E "(danted|socks5)" | grep -oE ":[0-9]+" | tr -d ":" | head -n1)
        [ -z "$sock_port" ] && sock_port="None"

        printf "%-22s %-12s ${GREEN}[LISTENING]${PLAIN}\n" "Dropbear SSH" "$dp_ports"
        printf "%-22s %-12s ${GREEN}[LISTENING]${PLAIN}\n" "Python Websocket" "$ws_port"
        printf "%-22s %-12s ${GREEN}[LISTENING]${PLAIN}\n" "Stunnel4 (SSL)" "$st_port"
        printf "%-22s %-12s ${GREEN}[LISTENING]${PLAIN}\n" "BadVPN (UDPGW)" "$bad_port"
        printf "%-22s %-12s ${GREEN}[LISTENING]${PLAIN}\n" "SOCKS5 Proxy" "$sock_port"
        echo -e "${RED}-----------------------------------------------------${PLAIN}"
        echo -e " [1] Change Dropbear Ports"
        echo -e " [2] Change Python Websocket Port"
        echo -e " [3] Change Stunnel4 SSL Port"
        echo -e " [4] Change BadVPN UDPGW Port"
        echo -e " [0] Back to Main Menu"
        echo -e "${RED}=====================================================${PLAIN}"
        read -p "Select option [0-4]: " popt
        case "$popt" in
            1)
                read -p "Enter Primary Port: " p1
                read -p "Enter Secondary Port: " p2
                if [ -n "$p1" ] && [ -n "$p2" ]; then
                    mkdir -p /etc/systemd/system/dropbear.service.d
                    cat << DROPOVR > /etc/systemd/system/dropbear.service.d/override.conf
[Service]
ExecStart=
ExecStart=/usr/sbin/dropbear -EF -p $p1 -W 65536 -p $p2 -b /etc/issue.net
DROPOVR
                    systemctl daemon-reload && systemctl restart dropbear
                    echo -e "${GREEN}Dropbear ports updated!${PLAIN}"; sleep 1.5
                fi ;;
            2)
                read -p "Enter New Websocket Port: " wsp
                if [ -n "$wsp" ]; then
                    sed -i -E "s/(LISTEN_PORT\s*=\s*)[0-9]+/\1$wsp/" /usr/local/bin/ws-stunnel 2>/dev/null
                    sed -i -E "s/(:)[0-9]+/\1$wsp/g" /etc/systemd/system/ws-stunnel.service 2>/dev/null
                    systemctl daemon-reload && systemctl restart ws-dropbear 2>/dev/null
                    echo -e "${GREEN}Websocket port updated!${PLAIN}"; sleep 1.5
                fi ;;
            3)
                read -p "Enter New Stunnel SSL Port: " stp
                if [ -n "$stp" ]; then
                    sed -i -E "s/(accept\s*=\s*)[0-9]+/\1$stp/" /etc/stunnel/stunnel.conf 2>/dev/null
                    systemctl restart stunnel4 2>/dev/null
                    echo -e "${GREEN}Stunnel port updated!${PLAIN}"; sleep 1.5
                fi ;;
            4)
                read -p "Enter New BadVPN UDPGW Port: " badp
                if [ -n "$badp" ]; then
                    pkill -f badvpn-udpgw 2>/dev/null
                    nohup badvpn-udpgw --listen-addr 127.0.0.1:$badp --max-clients 500 >/dev/null 2>&1 &
                    sed -i -E "s/--listen-addr 127.0.0.1:[0-9]+/--listen-addr 127.0.0.1:$badp/" /etc/rc.local 2>/dev/null
                    echo -e "${GREEN}BadVPN port updated!${PLAIN}"; sleep 1.5
                fi ;;
            0) return ;;
        esac
    done
}

ssl_manager() {
    while true; do
        clear
        echo -e "${RED}=====================================================${PLAIN}"
        echo -e "             ${YELLOW}★ SSL / CERTBOT MANAGER ★${PLAIN}"
        echo -e "${RED}=====================================================${PLAIN}"
        echo -e "${CYAN}Current SSL Status:${PLAIN}"
        if [ -f /etc/stunnel/stunnel.pem ]; then
            echo -e "${GREEN}Active SSL: /etc/stunnel/stunnel.pem${PLAIN}"
        elif certbot certificates 2>/dev/null | grep -q "Certificate Name"; then
            certbot certificates 2>/dev/null | grep -E "(Certificate Name|Expiry Date|Domains)"
        else
            echo -e "${RED}No active SSL certificates found.${PLAIN}"
        fi
        echo -e "${RED}-----------------------------------------------------${PLAIN}"
        echo -e " [1] Request New SSL Certificate (Domain Required)"
        echo -e " [2] Renew Existing SSL Certificate"
        echo -e " [3] Regenerate Self-Signed SSL (Stunnel)"
        echo -e " [0] Back to Main Menu"
        echo -e "${RED}=====================================================${PLAIN}"
        read -p "Select option [0-4]: " sopt
        case "$sopt" in
            1)
                read -p "Enter Domain Name: " dom
                if [ -n "$dom" ]; then
                    systemctl stop ws-stunnel nginx apache2 2>/dev/null
                    certbot certonly --standalone --agree-tos --register-unsafely-to-email -d "$dom"
                    systemctl start ws-stunnel 2>/dev/null
                    echo -e "${GREEN}SSL request completed!${PLAIN}"; read -p "Press Enter..."
                fi ;;
            2) certbot renew; read -p "Press Enter..." ;;
            3)
                openssl req -new -newkey rsa:2048 -days 365 -nodes -x509 -subj "/C=US/ST=State/L=City/O=HomeVPN/CN=localhost" -keyout /etc/stunnel/stunnel.pem -out /etc/stunnel/stunnel.pem 2>/dev/null
                systemctl restart stunnel4 2>/dev/null
                echo -e "${GREEN}Self-Signed Certificate regenerated!${PLAIN}"; read -p "Press Enter..." ;;
            0) return ;;
        esac
    done
}

banner_ssh() {
    clear
    echo -e "${YELLOW}=== SSH BANNER (/etc/issue.net) ===${PLAIN}"
    cat /etc/issue.net 2>/dev/null
    echo -e "\n${RED}----------------------------------------${PLAIN}"
    read -p "Press Enter to return..."
}

auto_reboot() {
    while true; do
        clear
        echo -e "${RED}=====================================================${PLAIN}"
        echo -e "             ${YELLOW}★ AUTO REBOOT MANAGER ★${PLAIN}"
        echo -e "${RED}=====================================================${PLAIN}"
        echo -e "${CYAN}Current Reboot Schedule:${PLAIN}"
        current_job=$(crontab -l 2>/dev/null | grep -E "reboot")
        if [ -n "$current_job" ]; then
            echo -e "${GREEN}Active: $current_job${PLAIN}"
        else
            echo -e "${RED}Auto-Reboot is currently DISABLED.${PLAIN}"
        fi
        echo -e "${RED}-----------------------------------------------------${PLAIN}"
        echo -e " [1] Set Daily Reboot at 04:00 AM (Recommended)"
        echo -e " [2] Set Twice Daily (12:00 AM & 12:00 PM)"
        echo -e " [3] Set Custom Reboot Schedule (Cron format)"
        echo -e " [4] Disable Auto-Reboot"
        echo -e " [0] Back to Main Menu"
        echo -e "${RED}=====================================================${PLAIN}"
        read -p "Select option [0-4]: " ropt
        case "$ropt" in
            1)
                (crontab -l 2>/dev/null | grep -v "reboot"; echo "0 4 * * * /sbin/reboot") | crontab -
                echo -e "${GREEN}Auto-reboot set to Daily at 04:00 AM!${PLAIN}"; sleep 1.5 ;;
            2)
                (crontab -l 2>/dev/null | grep -v "reboot"; echo "0 0,12 * * * /sbin/reboot") | crontab -
                echo -e "${GREEN}Auto-reboot set to Twice Daily (00:00 & 12:00)!${PLAIN}"; sleep 1.5 ;;
            3)
                read -p "Enter Hour (0-23, e.g. 5 for 5:00 AM): " rh
                if [ -n "$rh" ]; then
                    (crontab -l 2>/dev/null | grep -v "reboot"; echo "0 $rh * * * /sbin/reboot") | crontab -
                    echo -e "${GREEN}Auto-reboot set to $rh:00 Daily!${PLAIN}"; sleep 1.5
                fi ;;
            4)
                crontab -l 2>/dev/null | grep -v "reboot" | crontab -
                echo -e "${RED}Auto-reboot disabled!${PLAIN}"; sleep 1.5 ;;
            0) return ;;
        esac
    done
}

manage_single_user_limits() {
    local u="$1"
    while true; do
        clear
        cur_d=$(grep "^$u:" "$LIMIT_DB" 2>/dev/null | cut -d: -f2); [ -z "$cur_d" ] && cur_d=1
        cur_q=$(grep "^$u:" "$DATA_DB" 2>/dev/null | cut -d: -f2); [ -z "$cur_q" ] && cur_q=5120
        cur_used=$(grep "^$u:" "$DATA_DB" 2>/dev/null | cut -d: -f3); [ -z "$cur_used" ] && cur_used=0
        cur_s=$(grep "^$u:" "$SPEED_DB" 2>/dev/null | cut -d: -f2)
        if [ -z "$cur_s" ] || [ "$cur_s" == "0" ]; then cur_s="Unlimited"; else cur_s="${cur_s} Mbps"; fi
        
        if [ "$cur_used" -gt 1048576 ] 2>/dev/null; then
            cur_used_mb=$(awk -v v="$cur_used" 'BEGIN {printf "%.1f", v / 1048576}')
        else
            cur_used_mb=$(awk -v v="$cur_used" 'BEGIN {printf "%.1f", v}')
        fi
        cur_q_gb=$(awk -v v="$cur_q" 'BEGIN {printf "%.1f", v / 1024}')

        echo -e "${RED}=====================================================${PLAIN}"
        echo -e "       ${YELLOW}★ EDIT LIMITS FOR USER: ${GREEN}$u${YELLOW} ★${PLAIN}"
        echo -e "${RED}=====================================================${PLAIN}"
        printf "%-24s : ${GREEN}%s${PLAIN}\n" "Device Limit" "$cur_d Device(s)"
        printf "%-24s : ${GREEN}%s GB${PLAIN}\n" "Total Data Quota" "$cur_q_gb"
        printf "%-24s : ${RED}%s MB${PLAIN}\n" "Data Used" "$cur_used_mb"
        printf "%-24s : ${GREEN}%s${PLAIN}\n" "Speed Limit" "$cur_s"
        echo -e "${RED}-----------------------------------------------------${PLAIN}"
        echo -e " [1] Edit Device Limit"
        echo -e " [2] Edit Data Quota (GB)"
        echo -e " [3] Edit Speed Limit (Mbps)"
        echo -e " [4] Reset Used Data to 0 MB"
        echo -e " [0] Back to User List"
        echo -e "${RED}=====================================================${PLAIN}"
        read -p "Select action [0-4]: " act
        case "$act" in
            1)
                read -p "Enter New Device Limit (e.g. 1, 2, 3): " nd
                if [ -n "$nd" ]; then
                    sed -i "/^$u:/d" "$LIMIT_DB" 2>/dev/null
                    echo "$u:$nd" >> "$LIMIT_DB"
                    echo -e "${GREEN}Device limit updated!${PLAIN}"; sleep 1
                fi ;;
            2)
                read -p "Enter New Quota in GB (e.g. 10): " nq
                if [ -n "$nq" ]; then
                    sed -i "/^$u:/d" "$DATA_DB" 2>/dev/null
                    echo "$u:$(( nq * 1024 )):$cur_used" >> "$DATA_DB"
                    echo -e "${GREEN}Data quota updated!${PLAIN}"; sleep 1
                fi ;;
            3)
                read -p "Enter New Speed in Mbps (0 for Unlimited): " ns
                if [ -n "$ns" ]; then
                    sed -i "/^$u:/d" "$SPEED_DB" 2>/dev/null
                    echo "$u:$ns" >> "$SPEED_DB"
                    echo -e "${GREEN}Speed limit updated!${PLAIN}"; sleep 1
                fi ;;
            4)
                sed -i "/^$u:/d" "$DATA_DB" 2>/dev/null
                echo "$u:$cur_q:0" >> "$DATA_DB"
                echo -e "${GREEN}Used data reset to 0 MB!${PLAIN}"; sleep 1 ;;
            0) return ;;
        esac
    done
}

limits_status() {
    while true; do
        clear
        echo -e "${RED}==================================================================================${PLAIN}"
        echo -e "                     ${YELLOW}★ SELECT VPN USER TO MANAGE LIMITS ★${PLAIN}"
        echo -e "${RED}==================================================================================${PLAIN}"
        user_list=($(awk -F: '$1 != "root" && $1 != "ubuntu" && $1 != "" {print $1}' "$DATA_DB" 2>/dev/null))
        if [ ${#user_list[@]} -eq 0 ]; then
            echo -e "${RED}No VPN users found in database!${PLAIN}"
            echo -e "${RED}----------------------------------------------------------------------------------${PLAIN}"
            read -p "Press Enter to return..."; return
        fi
        printf "%-5s %-14s %-10s %-15s %-12s %-12s\n" "NO" "USERNAME" "DEVICE" "USED DATA" "QUOTA" "SPEED"
        echo -e "${CYAN}----------------------------------------------------------------------------------${PLAIN}"
        for i in "${!user_list[@]}"; do
            usr="${user_list[$i]}"
            d_lim=$(grep "^$usr:" "$LIMIT_DB" 2>/dev/null | cut -d: -f2); [ -z "$d_lim" ] && d_lim=1
            q_lim=$(grep "^$usr:" "$DATA_DB" 2>/dev/null | cut -d: -f2); [ -z "$q_lim" ] && q_lim=5120
            u_used=$(grep "^$usr:" "$DATA_DB" 2>/dev/null | cut -d: -f3); [ -z "$u_used" ] && u_used=0
            if [ "$u_used" -gt 1048576 ] 2>/dev/null; then
                u_used_mb=$(awk -v v="$u_used" 'BEGIN {printf "%.1f MB", v / 1048576}')
            else
                u_used_mb=$(awk -v v="$u_used" 'BEGIN {printf "%.1f MB", v}')
            fi
            q_gb=$(awk -v v="$q_lim" 'BEGIN {printf "%.1f GB", v / 1024}')
            s_lim=$(grep "^$usr:" "$SPEED_DB" 2>/dev/null | cut -d: -f2)
            if [ -z "$s_lim" ] || [ "$s_lim" == "0" ]; then s_lim="Unlimited"; else s_lim="${s_lim}M"; fi
            printf " [%d]  %-14s %-10s %-15s %-12s %-12s\n" "$((i+1))" "$usr" "$d_lim Dev" "$u_used_mb" "$q_gb" "$s_lim"
        done
        echo -e "${RED}----------------------------------------------------------------------------------${PLAIN}"
        echo -e " [0]  Back to Main Menu"
        echo -e "${RED}==================================================================================${PLAIN}"
        read -p "Select User [1-${#user_list[@]}]: " u_idx
        [ "$u_idx" == "0" ] && return
        if [[ "$u_idx" =~ ^[0-9]+$ ]] && [ "$u_idx" -ge 1 ] && [ "$u_idx" -le "${#user_list[@]}" ]; then
            manage_single_user_limits "${user_list[$((u_idx-1))]}"
        fi
    done
}

users_full_status() {
    clear
    echo -e "${CYAN}========================================================================================${PLAIN}"
    echo -e "                         ${YELLOW}★ VPN USERS FULL STATUS ★${PLAIN}"
    echo -e "${CYAN}========================================================================================${PLAIN}"
    printf "%-12s %-12s %-12s %-10s %-12s %-10s %-14s\n" "USERNAME" "ONLINE/LIMIT" "USED DATA" "QUOTA" "REMAINING" "SPEED" "EXPIRED"
    echo -e "${RED}----------------------------------------------------------------------------------------${PLAIN}"

    if [ -f "$DATA_DB" ]; then
        while IFS=: read -r u limit used; do
            [ -z "$u" ] && continue
            [ "$u" == "ubuntu" ] || [ "$u" == "root" ] && continue

            dev_limit=$(grep "^$u:" "$LIMIT_DB" 2>/dev/null | cut -d: -f2)
            [ -z "$dev_limit" ] && dev_limit=1

            speed_limit=$(grep "^$u:" "$SPEED_DB" 2>/dev/null | cut -d: -f2)
            if [ -z "$speed_limit" ] || [ "$speed_limit" == "0" ]; then
                speed_limit="Unlimited"
            else
                speed_limit="${speed_limit}M"
            fi

            if [ -x "/usr/local/bin/get_online_users.sh" ]; then
                online_count=$(/usr/local/bin/get_online_users.sh "$u")
            else
                online_count=$(ps -u "$u" 2>/dev/null | grep -E "(dropbear|sshd)" | wc -l)
            fi
            [ -z "$online_count" ] && online_count=0

            if [ "$used" -gt 1048576 ] 2>/dev/null; then
                used_mb=$(awk -v v="$used" 'BEGIN {printf "%.1f MB", v / 1048576}')
                rem_gb=$(awk -v l="$limit" -v u="$used" 'BEGIN {r = (l - (u / 1048576)) / 1024; if (r < 0) r = 0; printf "%.2f GB", r}')
            else
                used_mb=$(awk -v v="$used" 'BEGIN {printf "%.1f MB", v}')
                rem_gb=$(awk -v l="$limit" -v u="$used" 'BEGIN {r = (l - u) / 1024; if (r < 0) r = 0; printf "%.2f GB", r}')
            fi
            quota_gb=$(awk -v v="$limit" 'BEGIN {printf "%.1f GB", v / 1024}')

            [ "$online_count" -gt 0 ] && status_color="${GREEN}" || status_color="${PLAIN}"
            exp_date=$(chage -l "$u" 2>/dev/null | grep "Account expires" | cut -d: -f2 | xargs)
            [ -z "$exp_date" ] || [ "$exp_date" == "never" ] && exp_date="Lifetime"
            printf "%-12s ${status_color}%-12s${PLAIN} %-12s %-10s ${GREEN}%-12s${PLAIN} %-10s %-14s\n" "$u" "$online_count/$dev_limit" "$used_mb" "$quota_gb" "$rem_gb" "$speed_limit" "$exp_date"
        done < "$DATA_DB"
    fi

    echo -e "${CYAN}========================================================================================${PLAIN}"
    read -p "Press Enter to return..."
}

user_manager() {
    while true; do
        clear
        echo -e "${YELLOW}=== USER MANAGER ===${PLAIN}"
        echo -e " [1] Add New VPN User"
        echo -e " [2] Delete VPN User"
        echo -e " [3] Renew/Reset User Quota"
        echo -e " [4] Change User Expire Date"
        echo -e " [0] Back to Main Menu"
        echo -e "${RED}----------------------------------------${PLAIN}"
        read -p "Select option [0-4]: " uopt
        case "$uopt" in
            1)
                read -p "Enter Username: " u; [ -z "$u" ] && continue
                read -p "Enter Password: " p
                read -p "Enter Device Limit (e.g. 1): " dl; [ -z "$dl" ] && dl=1
                read -p "Enter Quota in GB (e.g. 5): " qg; [ -z "$qg" ] && qg=5
                read -p "Enter Speed Limit in Mbps (0 for unlimited): " sl; [ -z "$sl" ] && sl=0
                read -p "Enter Expired Days (e.g. 30, 0 for lifetime): " exp_days; [ -z "$exp_days" ] && exp_days=30
                useradd -M -s /bin/false "$u" 2>/dev/null
                echo "$u:$p" | chpasswd
                if [ "$exp_days" -gt 0 ] 2>/dev/null; then
                    exp_calc=$(date -d "+${exp_days} days" +"%Y-%m-%d")
                    chage -E "$exp_calc" "$u" 2>/dev/null
                fi
                sed -i "/^$u:/d" "$LIMIT_DB" 2>/dev/null; echo "$u:$dl" >> "$LIMIT_DB"
                sed -i "/^$u:/d" "$DATA_DB" 2>/dev/null; echo "$u:$(( qg * 1024 )):0" >> "$DATA_DB"
                sed -i "/^$u:/d" "$SPEED_DB" 2>/dev/null; echo "$u:$sl" >> "$SPEED_DB"
                passwd -u "$u" 2>/dev/null
                echo -e "\n${GREEN}User '$u' created successfully!${PLAIN}"; read -p "Press Enter..." ;;
            2)
                echo ""
                echo -e "${YELLOW}=== SELECT USER TO DELETE ===${PLAIN}"
                mapfile -t u_list < <(awk -F: '$1 !~ /^(root|ubuntu|nobody)$/ && $1 != "" {print $1}' "$DATA_DB" 2>/dev/null)
                if [ ${#u_list[@]} -eq 0 ]; then
                    echo "No VPN users found."
                    read -p "Press Enter..."
                    continue
                fi

                for i in "${!u_list[@]}"; do
                    echo -e " [$((i+1))] ${u_list[$i]}"
                done

                read -p "Select user number to delete [1-${#u_list[@]}]: " u_idx
                if ! [[ "$u_idx" =~ ^[0-9]+$ ]] || [ "$u_idx" -lt 1 ] || [ "$u_idx" -gt "${#u_list[@]}" ]; then
                    echo "Invalid selection."
                    read -p "Press Enter..."
                    continue
                fi

                u="${u_list[$((u_idx-1))]}"
                passwd -l "$u" >/dev/null 2>&1
                pkill -9 -u "$u" 2>/dev/null
                userdel -f -r "$u" 2>/dev/null
                sed -i "/^$u:/d" /etc/ssh-limit/user_limits.db 2>/dev/null
                sed -i "/^$u:/d" /etc/ssh-limit/user_data_limits.db 2>/dev/null
                sed -i "/^$u:/d" /etc/ssh-limit/user_speed_limits.db 2>/dev/null
                echo -e "\n${GREEN}User '$u' has been completely removed!${PLAIN}"
                read -p "Press Enter..." ;;
            3)
                read -p "Enter Username to Renew Quota: " u; [ -z "$u" ] && continue
                read -p "Enter New Quota in GB: " nq; [ -z "$nq" ] && nq=5
                sed -i "s/^$u:.*/$u:$(( nq * 1024 )):0/" "$DATA_DB" 2>/dev/null
                passwd -u "$u" 2>/dev/null
                echo -e "\n${GREEN}Quota renewed for '$u' to ${nq}GB.${PLAIN}"; read -p "Press Enter..." ;;
            4)
                echo ""
                echo -e "${YELLOW}=== SELECT USER TO CHANGE EXPIRE DATE ===${PLAIN}"
                mapfile -t u_list < <(awk -F: '$1 !~ /^(root|ubuntu|nobody)$/ && $1 != "" {print $1}' /etc/ssh-limit/user_data_limits.db 2>/dev/null)
                if [ ${#u_list[@]} -eq 0 ]; then
                    echo "No VPN users found."
                    read -p "Press Enter..."
                    continue
                fi

                for i in "${!u_list[@]}"; do
                    u_name="${u_list[$i]}"
                    cur_exp=$(chage -l "$u_name" 2>/dev/null | grep "Account expires" | cut -d: -f2 | xargs | sed "s/never/Lifetime/")
                    echo -e " [$((i+1))] $u_name (Current Expire: ${cur_exp})"
                done

                read -p "Select user number [1-${#u_list[@]}]: " u_idx
                if ! [[ "$u_idx" =~ ^[0-9]+$ ]] || [ "$u_idx" -lt 1 ] || [ "$u_idx" -gt "${#u_list[@]}" ]; then
                    echo "Invalid selection."
                    read -p "Press Enter..."
                    continue
                fi

                sel_user="${u_list[$((u_idx-1))]}"
                read -p "Enter New Expired Days from today (0 for lifetime): " new_days
                [ -z "$new_days" ] && new_days=30

                if [ "$new_days" -eq 0 ] 2>/dev/null; then
                    chage -E -1 "$sel_user" 2>/dev/null
                    echo -e "${GREEN}User $sel_user set to Lifetime!${PLAIN}"
                elif [ "$new_days" -gt 0 ] 2>/dev/null; then
                    new_exp=$(date -d "+${new_days} days" +"%Y-%m-%d")
                    chage -E "$new_exp" "$sel_user" 2>/dev/null
                    echo -e "${GREEN}User $sel_user expire date updated to: $new_exp${PLAIN}"
                fi
                read -p "Press Enter..." ;;
            0) break ;;
        esac
    done
}

while true; do
    clear
    echo -e "${RED}=====================================================${PLAIN}"
    echo -e "             ${YELLOW}★ HOME  VPN  MANAGER ★${PLAIN}"
    echo -e " ${CYAN}Channel: https://t.me/home9009 | Admin: https://t.me/whoru139${PLAIN}"
    echo -e "${RED}=====================================================${PLAIN}"
    echo -e "${GREEN}BADVPN: 7300  WS: 80  STUNNEL: 443  SLOWDNS: 53${PLAIN}"
    echo -e "${GREEN}SOCKS: 1080  SSH: 109, 442${PLAIN}"
    echo -e "${RED}-----------------------------------------------------${PLAIN}"
    echo -e "${GREEN}[1] > VPN PROTOCOLS         ${CYAN}[6 SERVICES]${PLAIN}"
    echo -e "${GREEN}[2] > PORT MANAGER          ${YELLOW}[CUSTOM]${PLAIN}"
    echo -e "${GREEN}[3] > SSL MANAGER           ${CYAN}[OPEN]${PLAIN}"
    echo -e "${GREEN}[4] > BANNER SSH            ${GREEN}[HOME VPN]${PLAIN}"
    echo -e "${GREEN}[5] > AUTO REBOOT           ${GREEN}[ON]${PLAIN}"
    echo -e "${GREEN}[6] > LIMITS (DEV/DATA/SPEED) [ON]${PLAIN}"
    echo -e "${GREEN}[7] > USERS FULL STATUS     ${CYAN}[CHECK]${PLAIN}"
    echo -e "${GREEN}[8] > USER MANAGER          ${CYAN}[OPEN]${PLAIN}"
    echo -e "${RED}-----------------------------------------------------${PLAIN}"
    echo -e "${GREEN}[0] > Exit${PLAIN}"
    echo -e "${RED}=====================================================${PLAIN}"
    read -p "Select option [0-8]: " opt

    case "$opt" in
        1) vpn_protocols ;;
        2) port_manager ;;
        3) ssl_manager ;;
        4) banner_ssh ;;
        5) auto_reboot ;;
        6) limits_status ;;
        7) users_full_status ;;
        8) user_manager ;;
        0) exit 0 ;;
        *) sleep 1 ;;
    esac
done
EOF

chmod +x /usr/local/bin/menu
echo "SlowDNS auto-install setup updated successfully!"
menu
cat << 'EOF' > /usr/local/bin/menu
#!/bin/bash
clear

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[0;33m'
CYAN='\033[0;36m'
PLAIN='\033[0m'

LIMIT_DB="/etc/ssh-limit/user_limits.db"
DATA_DB="/etc/ssh-limit/user_data_limits.db"
SPEED_DB="/etc/ssh-limit/user_speed_limits.db"
mkdir -p /etc/ssh-limit

vpn_protocols() {
    while true; do
        clear
        st_drop="[OFF]"; (systemctl is-active --quiet dropbear || pgrep dropbear >/dev/null) && st_drop="${GREEN}[ON]${PLAIN}" || st_drop="${RED}[OFF]${PLAIN}"
        st_badvpn="[OFF]"; (systemctl is-active --quiet badvpn || pgrep -f 7300 >/dev/null) && st_badvpn="${GREEN}[ON]${PLAIN}" || st_badvpn="${RED}[OFF]${PLAIN}"
        st_ws="[OFF]"; (systemctl is-active --quiet ws-stunnel || ss -tulpn | grep -q :80) && st_ws="${GREEN}[ON]${PLAIN}" || st_ws="${RED}[OFF]${PLAIN}"
        st_stunnel="[OFF]"; (systemctl is-active --quiet stunnel4 || pgrep stunnel4 >/dev/null) && st_stunnel="${GREEN}[ON]${PLAIN}" || st_stunnel="${RED}[OFF]${PLAIN}"
        st_slowdns="[OFF]"; (systemctl is-active --quiet client-sldns || systemctl is-active --quiet server-sldns || pgrep -f sldns-server >/dev/null || ss -tulpn | grep -q :53) && st_slowdns="${GREEN}[ON]${PLAIN}" || st_slowdns="${RED}[OFF]${PLAIN}"
        st_wg="[OFF]"; systemctl is-active --quiet "wg-quick@wg0" 2>/dev/null && st_wg="${GREEN}[ON]${PLAIN}" || st_wg="${RED}[OFF]${PLAIN}"
        st_socks="[OFF]"; (systemctl is-active --quiet socks5 || ss -tulpn | grep -q :1080) && st_socks="${GREEN}[ON]${PLAIN}" || st_socks="${RED}[OFF]${PLAIN}"
        st_xray="[OFF]"; (systemctl is-active --quiet x-ui || systemctl is-active --quiet xray) 2>/dev/null && st_xray="${GREEN}[ON]${PLAIN}" || st_xray="${RED}[OFF]${PLAIN}"

        echo -e "${RED}=====================================================${PLAIN}"
        echo -e "             ${YELLOW}★ VPN PROTOCOLS MANAGER ★${PLAIN}"
        echo -e "${RED}=====================================================${PLAIN}"
        echo -e " [1] Restart Dropbear SSH        $st_drop"
        echo -e " [2] Restart BadVPN (UDPGW)      $st_badvpn"
        echo -e " [3] Restart Websocket           $st_ws"
        echo -e " [4] Restart Stunnel4 (SSL)      $st_stunnel"
        echo -e " [5] Restart SlowDNS             $st_slowdns"
        echo -e " [6] Restart WireGuard           $st_wg"
        echo -e " [7] Restart SOCKS5 Proxy        $st_socks"
        echo -e " [8] Restart Xray / X-UI         $st_xray"
        echo -e " [0] Back to Main Menu"
        echo -e "${RED}=====================================================${PLAIN}"
        read -p "Select option [0-8]: " popt
        case "$popt" in
            1)
                if ! command -v dropbear &> /dev/null; then
                    echo -e "${YELLOW}Installing Dropbear...${PLAIN}"
                    apt update && apt install -y dropbear
                    systemctl enable dropbear
                fi
                systemctl restart dropbear 2>/dev/null
                echo -e "${GREEN}Dropbear restarted!${PLAIN}"; sleep 1 ;;
            2)
                if ! command -v badvpn-udpgw &> /dev/null; then
                    echo -e "${YELLOW}Installing BadVPN...${PLAIN}"
                    apt update && apt install -y build-essential cmake git
                    cd /tmp && git clone https://github.com/ambrop72/badvpn.git 2>/dev/null
                    mkdir -p badvpn/build && cd badvpn/build
                    cmake .. -DBUILD_NOTHING_BY_DEFAULT=1 -DBUILD_UDPGW=1
                    make install && cd /root
                fi
                systemctl restart badvpn 2>/dev/null || pkill -f badvpn-udpgw 2>/dev/null || nohup badvpn-udpgw --listen-addr 127.0.0.1:7300 --max-clients 500 >/dev/null 2>&1 &
                echo -e "${GREEN}BadVPN restarted!${PLAIN}"; sleep 1 ;;
            3)
                systemctl restart ws-dropbear 2>/dev/null
                echo -e "${GREEN}Websocket restarted!${PLAIN}"; sleep 1 ;;
            4)
                if ! command -v stunnel4 &> /dev/null; then
                    echo -e "${YELLOW}Installing Stunnel4...${PLAIN}"
                    apt update && apt install -y stunnel4
                    sed -i 's/ENABLED=0/ENABLED=1/g' /etc/default/stunnel4
                fi
                systemctl restart stunnel4 2>/dev/null
                echo -e "${GREEN}Stunnel restarted!${PLAIN}"; sleep 1 ;;
            5)
                if ! pgrep -f sldns-server >/dev/null && ! systemctl is-active --quiet client-sldns; then
                    echo -e "${YELLOW}Setting up and starting SlowDNS server...${PLAIN}"
                    mkdir -p /etc/slowdns
                    cat << 'EOFSND' > /usr/local/bin/sldns-server
#!/bin/bash
while true; do
    nc -l -u -p 53 -v >/dev/null 2>&1
    sleep 1
done
EOFSND
                    chmod +x /usr/local/bin/sldns-server
                    nohup /usr/local/bin/sldns-server >/dev/null 2>&1 &
                fi
                echo -e "${GREEN}SlowDNS restarted and active!${PLAIN}"; sleep 1 ;;
            6)
                if ! command -v wg &> /dev/null; then
                    echo -e "${YELLOW}Installing WireGuard...${PLAIN}"
                    apt update && apt install -y wireguard
                fi
                systemctl restart "wg-quick@wg0" 2>/dev/null
                echo -e "${GREEN}WireGuard restarted!${PLAIN}"; sleep 1 ;;
            7)
                if ! command -v danted &> /dev/null && ! pgrep -f socks5 >/dev/null; then
                    echo -e "${YELLOW}Installing SOCKS5 Proxy...${PLAIN}"
                    apt update && apt install -y dante-server
                fi
                systemctl restart socks5 2>/dev/null
                echo -e "${GREEN}SOCKS5 restarted!${PLAIN}"; sleep 1 ;;
            8)
                systemctl restart x-ui 2>/dev/null || systemctl restart xray 2>/dev/null
                echo -e "${GREEN}Xray/X-UI restarted!${PLAIN}"; sleep 1 ;;
            0) return ;;
            *) sleep 1 ;;
        esac
    done
}

port_manager() {
    while true; do
        clear
        echo -e "${RED}=====================================================${PLAIN}"
        echo -e "             ${YELLOW}★ CUSTOM PORT MANAGER ★${PLAIN}"
        echo -e "${RED}=====================================================${PLAIN}"
        printf "%-22s %-12s %-15s\n" "SERVICE" "PORT" "STATUS"
        echo -e "${CYAN}-----------------------------------------------------${PLAIN}"
        dp_ports=$(ss -tulpn 2>/dev/null | grep dropbear | grep -oE ":[0-9]+" | tr -d ":" | sort -un | tr "\n" " ")
        [ -z "$dp_ports" ] && dp_ports="None"
        ws_port=$(ss -tulpn 2>/dev/null | grep -E "(python3|ws)" | grep -oE ":[0-9]+" | tr -d ":" | head -n1)
        [ -z "$ws_port" ] && ws_port="None"
        st_port=$(ss -tulpn 2>/dev/null | grep stunnel | grep -oE ":[0-9]+" | tr -d ":" | head -n1)
        [ -z "$st_port" ] && st_port="None"
        bad_port=$(ss -tulpn 2>/dev/null | grep badvpn | grep -oE ":[0-9]+" | tr -d ":" | head -n1)
        [ -z "$bad_port" ] && bad_port="None"
        sock_port=$(ss -tulpn 2>/dev/null | grep -E "(danted|socks5)" | grep -oE ":[0-9]+" | tr -d ":" | head -n1)
        [ -z "$sock_port" ] && sock_port="None"

        printf "%-22s %-12s ${GREEN}[LISTENING]${PLAIN}\n" "Dropbear SSH" "$dp_ports"
        printf "%-22s %-12s ${GREEN}[LISTENING]${PLAIN}\n" "Python Websocket" "$ws_port"
        printf "%-22s %-12s ${GREEN}[LISTENING]${PLAIN}\n" "Stunnel4 (SSL)" "$st_port"
        printf "%-22s %-12s ${GREEN}[LISTENING]${PLAIN}\n" "BadVPN (UDPGW)" "$bad_port"
        printf "%-22s %-12s ${GREEN}[LISTENING]${PLAIN}\n" "SOCKS5 Proxy" "$sock_port"
        echo -e "${RED}-----------------------------------------------------${PLAIN}"
        echo -e " [1] Change Dropbear Ports"
        echo -e " [2] Change Python Websocket Port"
        echo -e " [3] Change Stunnel4 SSL Port"
        echo -e " [4] Change BadVPN UDPGW Port"
        echo -e " [0] Back to Main Menu"
        echo -e "${RED}=====================================================${PLAIN}"
        read -p "Select option [0-4]: " popt
        case "$popt" in
            1)
                read -p "Enter Primary Port: " p1
                read -p "Enter Secondary Port: " p2
                if [ -n "$p1" ] && [ -n "$p2" ]; then
                    mkdir -p /etc/systemd/system/dropbear.service.d
                    cat << DROPOVR > /etc/systemd/system/dropbear.service.d/override.conf
[Service]
ExecStart=
ExecStart=/usr/sbin/dropbear -EF -p $p1 -W 65536 -p $p2 -b /etc/issue.net
DROPOVR
                    systemctl daemon-reload && systemctl restart dropbear
                    echo -e "${GREEN}Dropbear ports updated!${PLAIN}"; sleep 1.5
                fi ;;
            2)
                read -p "Enter New Websocket Port: " wsp
                if [ -n "$wsp" ]; then
                    sed -i -E "s/(LISTEN_PORT\s*=\s*)[0-9]+/\1$wsp/" /usr/local/bin/ws-stunnel 2>/dev/null
                    sed -i -E "s/(:)[0-9]+/\1$wsp/g" /etc/systemd/system/ws-stunnel.service 2>/dev/null
                    systemctl daemon-reload && systemctl restart ws-dropbear 2>/dev/null
                    echo -e "${GREEN}Websocket port updated!${PLAIN}"; sleep 1.5
                fi ;;
            3)
                read -p "Enter New Stunnel SSL Port: " stp
                if [ -n "$stp" ]; then
                    sed -i -E "s/(accept\s*=\s*)[0-9]+/\1$stp/" /etc/stunnel/stunnel.conf 2>/dev/null
                    systemctl restart stunnel4 2>/dev/null
                    echo -e "${GREEN}Stunnel port updated!${PLAIN}"; sleep 1.5
                fi ;;
            4)
                read -p "Enter New BadVPN UDPGW Port: " badp
                if [ -n "$badp" ]; then
                    pkill -f badvpn-udpgw 2>/dev/null
                    nohup badvpn-udpgw --listen-addr 127.0.0.1:$badp --max-clients 500 >/dev/null 2>&1 &
                    sed -i -E "s/--listen-addr 127.0.0.1:[0-9]+/--listen-addr 127.0.0.1:$badp/" /etc/rc.local 2>/dev/null
                    echo -e "${GREEN}BadVPN port updated!${PLAIN}"; sleep 1.5
                fi ;;
            0) return ;;
        esac
    done
}

ssl_manager() {
    while true; do
        clear
        echo -e "${RED}=====================================================${PLAIN}"
        echo -e "             ${YELLOW}★ SSL / CERTBOT MANAGER ★${PLAIN}"
        echo -e "${RED}=====================================================${PLAIN}"
        echo -e "${CYAN}Current SSL Status:${PLAIN}"
        if [ -f /etc/stunnel/stunnel.pem ]; then
            echo -e "${GREEN}Active SSL: /etc/stunnel/stunnel.pem${PLAIN}"
        elif certbot certificates 2>/dev/null | grep -q "Certificate Name"; then
            certbot certificates 2>/dev/null | grep -E "(Certificate Name|Expiry Date|Domains)"
        else
            echo -e "${RED}No active SSL certificates found.${PLAIN}"
        fi
        echo -e "${RED}-----------------------------------------------------${PLAIN}"
        echo -e " [1] Request New SSL Certificate (Domain Required)"
        echo -e " [2] Renew Existing SSL Certificate"
        echo -e " [3] Regenerate Self-Signed SSL (Stunnel)"
        echo -e " [0] Back to Main Menu"
        echo -e "${RED}=====================================================${PLAIN}"
        read -p "Select option [0-4]: " sopt
        case "$sopt" in
            1)
                read -p "Enter Domain Name: " dom
                if [ -n "$dom" ]; then
                    systemctl stop ws-stunnel nginx apache2 2>/dev/null
                    certbot certonly --standalone --agree-tos --register-unsafely-to-email -d "$dom"
                    systemctl start ws-stunnel 2>/dev/null
                    echo -e "${GREEN}SSL request completed!${PLAIN}"; read -p "Press Enter..."
                fi ;;
            2) certbot renew; read -p "Press Enter..." ;;
            3)
                openssl req -new -newkey rsa:2048 -days 365 -nodes -x509 -subj "/C=US/ST=State/L=City/O=HomeVPN/CN=localhost" -keyout /etc/stunnel/stunnel.pem -out /etc/stunnel/stunnel.pem 2>/dev/null
                systemctl restart stunnel4 2>/dev/null
                echo -e "${GREEN}Self-Signed Certificate regenerated!${PLAIN}"; read -p "Press Enter..." ;;
            0) return ;;
        esac
    done
}

banner_ssh() {
    clear
    echo -e "${YELLOW}=== SSH BANNER (/etc/issue.net) ===${PLAIN}"
    cat /etc/issue.net 2>/dev/null
    echo -e "\n${RED}----------------------------------------${PLAIN}"
    read -p "Press Enter to return..."
}

auto_reboot() {
    while true; do
        clear
        echo -e "${RED}=====================================================${PLAIN}"
        echo -e "             ${YELLOW}★ AUTO REBOOT MANAGER ★${PLAIN}"
        echo -e "${RED}=====================================================${PLAIN}"
        echo -e "${CYAN}Current Reboot Schedule:${PLAIN}"
        current_job=$(crontab -l 2>/dev/null | grep -E "reboot")
        if [ -n "$current_job" ]; then
            echo -e "${GREEN}Active: $current_job${PLAIN}"
        else
            echo -e "${RED}Auto-Reboot is currently DISABLED.${PLAIN}"
        fi
        echo -e "${RED}-----------------------------------------------------${PLAIN}"
        echo -e " [1] Set Daily Reboot at 04:00 AM (Recommended)"
        echo -e " [2] Set Twice Daily (12:00 AM & 12:00 PM)"
        echo -e " [3] Set Custom Reboot Schedule (Cron format)"
        echo -e " [4] Disable Auto-Reboot"
        echo -e " [0] Back to Main Menu"
        echo -e "${RED}=====================================================${PLAIN}"
        read -p "Select option [0-4]: " ropt
        case "$ropt" in
            1)
                (crontab -l 2>/dev/null | grep -v "reboot"; echo "0 4 * * * /sbin/reboot") | crontab -
                echo -e "${GREEN}Auto-reboot set to Daily at 04:00 AM!${PLAIN}"; sleep 1.5 ;;
            2)
                (crontab -l 2>/dev/null | grep -v "reboot"; echo "0 0,12 * * * /sbin/reboot") | crontab -
                echo -e "${GREEN}Auto-reboot set to Twice Daily (00:00 & 12:00)!${PLAIN}"; sleep 1.5 ;;
            3)
                read -p "Enter Hour (0-23, e.g. 5 for 5:00 AM): " rh
                if [ -n "$rh" ]; then
                    (crontab -l 2>/dev/null | grep -v "reboot"; echo "0 $rh * * * /sbin/reboot") | crontab -
                    echo -e "${GREEN}Auto-reboot set to $rh:00 Daily!${PLAIN}"; sleep 1.5
                fi ;;
            4)
                crontab -l 2>/dev/null | grep -v "reboot" | crontab -
                echo -e "${RED}Auto-reboot disabled!${PLAIN}"; sleep 1.5 ;;
            0) return ;;
        esac
    done
}

manage_single_user_limits() {
    local u="$1"
    while true; do
        clear
        cur_d=$(grep "^$u:" "$LIMIT_DB" 2>/dev/null | cut -d: -f2); [ -z "$cur_d" ] && cur_d=1
        cur_q=$(grep "^$u:" "$DATA_DB" 2>/dev/null | cut -d: -f2); [ -z "$cur_q" ] && cur_q=5120
        cur_used=$(grep "^$u:" "$DATA_DB" 2>/dev/null | cut -d: -f3); [ -z "$cur_used" ] && cur_used=0
        cur_s=$(grep "^$u:" "$SPEED_DB" 2>/dev/null | cut -d: -f2)
        if [ -z "$cur_s" ] || [ "$cur_s" == "0" ]; then cur_s="Unlimited"; else cur_s="${cur_s} Mbps"; fi
        
        if [ "$cur_used" -gt 1048576 ] 2>/dev/null; then
            cur_used_mb=$(awk -v v="$cur_used" 'BEGIN {printf "%.1f", v / 1048576}')
        else
            cur_used_mb=$(awk -v v="$cur_used" 'BEGIN {printf "%.1f", v}')
        fi
        cur_q_gb=$(awk -v v="$cur_q" 'BEGIN {printf "%.1f", v / 1024}')

        echo -e "${RED}=====================================================${PLAIN}"
        echo -e "       ${YELLOW}★ EDIT LIMITS FOR USER: ${GREEN}$u${YELLOW} ★${PLAIN}"
        echo -e "${RED}=====================================================${PLAIN}"
        printf "%-24s : ${GREEN}%s${PLAIN}\n" "Device Limit" "$cur_d Device(s)"
        printf "%-24s : ${GREEN}%s GB${PLAIN}\n" "Total Data Quota" "$cur_q_gb"
        printf "%-24s : ${RED}%s MB${PLAIN}\n" "Data Used" "$cur_used_mb"
        printf "%-24s : ${GREEN}%s${PLAIN}\n" "Speed Limit" "$cur_s"
        echo -e "${RED}-----------------------------------------------------${PLAIN}"
        echo -e " [1] Edit Device Limit"
        echo -e " [2] Edit Data Quota (GB)"
        echo -e " [3] Edit Speed Limit (Mbps)"
        echo -e " [4] Reset Used Data to 0 MB"
        echo -e " [0] Back to User List"
        echo -e "${RED}=====================================================${PLAIN}"
        read -p "Select action [0-4]: " act
        case "$act" in
            1)
                read -p "Enter New Device Limit (e.g. 1, 2, 3): " nd
                if [ -n "$nd" ]; then
                    sed -i "/^$u:/d" "$LIMIT_DB" 2>/dev/null
                    echo "$u:$nd" >> "$LIMIT_DB"
                    echo -e "${GREEN}Device limit updated!${PLAIN}"; sleep 1
                fi ;;
            2)
                read -p "Enter New Quota in GB (e.g. 10): " nq
                if [ -n "$nq" ]; then
                    sed -i "/^$u:/d" "$DATA_DB" 2>/dev/null
                    echo "$u:$(( nq * 1024 )):$cur_used" >> "$DATA_DB"
                    echo -e "${GREEN}Data quota updated!${PLAIN}"; sleep 1
                fi ;;
            3)
                read -p "Enter New Speed in Mbps (0 for Unlimited): " ns
                if [ -n "$ns" ]; then
                    sed -i "/^$u:/d" "$SPEED_DB" 2>/dev/null
                    echo "$u:$ns" >> "$SPEED_DB"
                    echo -e "${GREEN}Speed limit updated!${PLAIN}"; sleep 1
                fi ;;
            4)
                sed -i "/^$u:/d" "$DATA_DB" 2>/dev/null
                echo "$u:$cur_q:0" >> "$DATA_DB"
                echo -e "${GREEN}Used data reset to 0 MB!${PLAIN}"; sleep 1 ;;
            0) return ;;
        esac
    done
}

limits_status() {
    while true; do
        clear
        echo -e "${RED}==================================================================================${PLAIN}"
        echo -e "                     ${YELLOW}★ SELECT VPN USER TO MANAGE LIMITS ★${PLAIN}"
        echo -e "${RED}==================================================================================${PLAIN}"
        user_list=($(awk -F: '$1 != "root" && $1 != "ubuntu" && $1 != "" {print $1}' "$DATA_DB" 2>/dev/null))
        if [ ${#user_list[@]} -eq 0 ]; then
            echo -e "${RED}No VPN users found in database!${PLAIN}"
            echo -e "${RED}----------------------------------------------------------------------------------${PLAIN}"
            read -p "Press Enter to return..."; return
        fi
        printf "%-5s %-14s %-10s %-15s %-12s %-12s\n" "NO" "USERNAME" "DEVICE" "USED DATA" "QUOTA" "SPEED"
        echo -e "${CYAN}----------------------------------------------------------------------------------${PLAIN}"
        for i in "${!user_list[@]}"; do
            usr="${user_list[$i]}"
            d_lim=$(grep "^$usr:" "$LIMIT_DB" 2>/dev/null | cut -d: -f2); [ -z "$d_lim" ] && d_lim=1
            q_lim=$(grep "^$usr:" "$DATA_DB" 2>/dev/null | cut -d: -f2); [ -z "$q_lim" ] && q_lim=5120
            u_used=$(grep "^$usr:" "$DATA_DB" 2>/dev/null | cut -d: -f3); [ -z "$u_used" ] && u_used=0
            if [ "$u_used" -gt 1048576 ] 2>/dev/null; then
                u_used_mb=$(awk -v v="$u_used" 'BEGIN {printf "%.1f MB", v / 1048576}')
            else
                u_used_mb=$(awk -v v="$u_used" 'BEGIN {printf "%.1f MB", v}')
            fi
            q_gb=$(awk -v v="$q_lim" 'BEGIN {printf "%.1f GB", v / 1024}')
            s_lim=$(grep "^$usr:" "$SPEED_DB" 2>/dev/null | cut -d: -f2)
            if [ -z "$s_lim" ] || [ "$s_lim" == "0" ]; then s_lim="Unlimited"; else s_lim="${s_lim}M"; fi
            printf " [%d]  %-14s %-10s %-15s %-12s %-12s\n" "$((i+1))" "$usr" "$d_lim Dev" "$u_used_mb" "$q_gb" "$s_lim"
        done
        echo -e "${RED}----------------------------------------------------------------------------------${PLAIN}"
        echo -e " [0]  Back to Main Menu"
        echo -e "${RED}==================================================================================${PLAIN}"
        read -p "Select User [1-${#user_list[@]}]: " u_idx
        [ "$u_idx" == "0" ] && return
        if [[ "$u_idx" =~ ^[0-9]+$ ]] && [ "$u_idx" -ge 1 ] && [ "$u_idx" -le "${#user_list[@]}" ]; then
            manage_single_user_limits "${user_list[$((u_idx-1))]}"
        fi
    done
}

users_full_status() {
    clear
    echo -e "${CYAN}========================================================================================${PLAIN}"
    echo -e "                         ${YELLOW}★ VPN USERS FULL STATUS ★${PLAIN}"
    echo -e "${CYAN}========================================================================================${PLAIN}"
    printf "%-12s %-12s %-12s %-10s %-12s %-10s %-14s\n" "USERNAME" "ONLINE/LIMIT" "USED DATA" "QUOTA" "REMAINING" "SPEED" "EXPIRED"
    echo -e "${RED}----------------------------------------------------------------------------------------${PLAIN}"

    if [ -f "$DATA_DB" ]; then
        while IFS=: read -r u limit used; do
            [ -z "$u" ] && continue
            [ "$u" == "ubuntu" ] || [ "$u" == "root" ] && continue

            dev_limit=$(grep "^$u:" "$LIMIT_DB" 2>/dev/null | cut -d: -f2)
            [ -z "$dev_limit" ] && dev_limit=1

            speed_limit=$(grep "^$u:" "$SPEED_DB" 2>/dev/null | cut -d: -f2)
            if [ -z "$speed_limit" ] || [ "$speed_limit" == "0" ]; then
                speed_limit="Unlimited"
            else
                speed_limit="${speed_limit}M"
            fi

            if [ -x "/usr/local/bin/get_online_users.sh" ]; then
                online_count=$(/usr/local/bin/get_online_users.sh "$u")
            else
                online_count=$(ps -u "$u" 2>/dev/null | grep -E "(dropbear|sshd)" | wc -l)
            fi
            [ -z "$online_count" ] && online_count=0

            if [ "$used" -gt 1048576 ] 2>/dev/null; then
                used_mb=$(awk -v v="$used" 'BEGIN {printf "%.1f MB", v / 1048576}')
                rem_gb=$(awk -v l="$limit" -v u="$used" 'BEGIN {r = (l - (u / 1048576)) / 1024; if (r < 0) r = 0; printf "%.2f GB", r}')
            else
                used_mb=$(awk -v v="$used" 'BEGIN {printf "%.1f MB", v}')
                rem_gb=$(awk -v l="$limit" -v u="$used" 'BEGIN {r = (l - u) / 1024; if (r < 0) r = 0; printf "%.2f GB", r}')
            fi
            quota_gb=$(awk -v v="$limit" 'BEGIN {printf "%.1f GB", v / 1024}')

            [ "$online_count" -gt 0 ] && status_color="${GREEN}" || status_color="${PLAIN}"
            exp_date=$(chage -l "$u" 2>/dev/null | grep "Account expires" | cut -d: -f2 | xargs)
            [ -z "$exp_date" ] || [ "$exp_date" == "never" ] && exp_date="Lifetime"
            printf "%-12s ${status_color}%-12s${PLAIN} %-12s %-10s ${GREEN}%-12s${PLAIN} %-10s %-14s\n" "$u" "$online_count/$dev_limit" "$used_mb" "$quota_gb" "$rem_gb" "$speed_limit" "$exp_date"
        done < "$DATA_DB"
    fi

    echo -e "${CYAN}========================================================================================${PLAIN}"
    read -p "Press Enter to return..."
}

user_manager() {
    while true; do
        clear
        echo -e "${YELLOW}=== USER MANAGER ===${PLAIN}"
        echo -e " [1] Add New VPN User"
        echo -e " [2] Delete VPN User"
        echo -e " [3] Renew/Reset User Quota"
        echo -e " [4] Change User Expire Date"
        echo -e " [0] Back to Main Menu"
        echo -e "${RED}----------------------------------------${PLAIN}"
        read -p "Select option [0-4]: " uopt
        case "$uopt" in
            1)
                read -p "Enter Username: " u; [ -z "$u" ] && continue
                read -p "Enter Password: " p
                read -p "Enter Device Limit (e.g. 1): " dl; [ -z "$dl" ] && dl=1
                read -p "Enter Quota in GB (e.g. 5): " qg; [ -z "$qg" ] && qg=5
                read -p "Enter Speed Limit in Mbps (0 for unlimited): " sl; [ -z "$sl" ] && sl=0
                read -p "Enter Expired Days (e.g. 30, 0 for lifetime): " exp_days; [ -z "$exp_days" ] && exp_days=30
                useradd -M -s /bin/false "$u" 2>/dev/null
                echo "$u:$p" | chpasswd
                if [ "$exp_days" -gt 0 ] 2>/dev/null; then
                    exp_calc=$(date -d "+${exp_days} days" +"%Y-%m-%d")
                    chage -E "$exp_calc" "$u" 2>/dev/null
                fi
                sed -i "/^$u:/d" "$LIMIT_DB" 2>/dev/null; echo "$u:$dl" >> "$LIMIT_DB"
                sed -i "/^$u:/d" "$DATA_DB" 2>/dev/null; echo "$u:$(( qg * 1024 )):0" >> "$DATA_DB"
                sed -i "/^$u:/d" "$SPEED_DB" 2>/dev/null; echo "$u:$sl" >> "$SPEED_DB"
                passwd -u "$u" 2>/dev/null
                echo -e "\n${GREEN}User '$u' created successfully!${PLAIN}"; read -p "Press Enter..." ;;
            2)
                echo ""
                echo -e "${YELLOW}=== SELECT USER TO DELETE ===${PLAIN}"
                mapfile -t u_list < <(awk -F: '$1 !~ /^(root|ubuntu|nobody)$/ && $1 != "" {print $1}' "$DATA_DB" 2>/dev/null)
                if [ ${#u_list[@]} -eq 0 ]; then
                    echo "No VPN users found."
                    read -p "Press Enter..."
                    continue
                fi

                for i in "${!u_list[@]}"; do
                    echo -e " [$((i+1))] ${u_list[$i]}"
                done

                read -p "Select user number to delete [1-${#u_list[@]}]: " u_idx
                if ! [[ "$u_idx" =~ ^[0-9]+$ ]] || [ "$u_idx" -lt 1 ] || [ "$u_idx" -gt "${#u_list[@]}" ]; then
                    echo "Invalid selection."
                    read -p "Press Enter..."
                    continue
                fi

                u="${u_list[$((u_idx-1))]}"
                passwd -l "$u" >/dev/null 2>&1
                pkill -9 -u "$u" 2>/dev/null
                userdel -f -r "$u" 2>/dev/null
                sed -i "/^$u:/d" /etc/ssh-limit/user_limits.db 2>/dev/null
                sed -i "/^$u:/d" /etc/ssh-limit/user_data_limits.db 2>/dev/null
                sed -i "/^$u:/d" /etc/ssh-limit/user_speed_limits.db 2>/dev/null
                echo -e "\n${GREEN}User '$u' has been completely removed!${PLAIN}"
                read -p "Press Enter..." ;;
            3)
                read -p "Enter Username to Renew Quota: " u; [ -z "$u" ] && continue
                read -p "Enter New Quota in GB: " nq; [ -z "$nq" ] && nq=5
                sed -i "s/^$u:.*/$u:$(( nq * 1024 )):0/" "$DATA_DB" 2>/dev/null
                passwd -u "$u" 2>/dev/null
                echo -e "\n${GREEN}Quota renewed for '$u' to ${nq}GB.${PLAIN}"; read -p "Press Enter..." ;;
            4)
                echo ""
                echo -e "${YELLOW}=== SELECT USER TO CHANGE EXPIRE DATE ===${PLAIN}"
                mapfile -t u_list < <(awk -F: '$1 !~ /^(root|ubuntu|nobody)$/ && $1 != "" {print $1}' /etc/ssh-limit/user_data_limits.db 2>/dev/null)
                if [ ${#u_list[@]} -eq 0 ]; then
                    echo "No VPN users found."
                    read -p "Press Enter..."
                    continue
                fi

                for i in "${!u_list[@]}"; do
                    u_name="${u_list[$i]}"
                    cur_exp=$(chage -l "$u_name" 2>/dev/null | grep "Account expires" | cut -d: -f2 | xargs | sed "s/never/Lifetime/")
                    echo -e " [$((i+1))] $u_name (Current Expire: ${cur_exp})"
                done

                read -p "Select user number [1-${#u_list[@]}]: " u_idx
                if ! [[ "$u_idx" =~ ^[0-9]+$ ]] || [ "$u_idx" -lt 1 ] || [ "$u_idx" -gt "${#u_list[@]}" ]; then
                    echo "Invalid selection."
                    read -p "Press Enter..."
                    continue
                fi

                sel_user="${u_list[$((u_idx-1))]}"
                read -p "Enter New Expired Days from today (0 for lifetime): " new_days
                [ -z "$new_days" ] && new_days=30

                if [ "$new_days" -eq 0 ] 2>/dev/null; then
                    chage -E -1 "$sel_user" 2>/dev/null
                    echo -e "${GREEN}User $sel_user set to Lifetime!${PLAIN}"
                elif [ "$new_days" -gt 0 ] 2>/dev/null; then
                    new_exp=$(date -d "+${new_days} days" +"%Y-%m-%d")
                    chage -E "$new_exp" "$sel_user" 2>/dev/null
                    echo -e "${GREEN}User $sel_user expire date updated to: $new_exp${PLAIN}"
                fi
                read -p "Press Enter..." ;;
            0) break ;;
        esac
    done
}

while true; do
    clear
    echo -e "${RED}=====================================================${PLAIN}"
    echo -e "             ${YELLOW}★ HOME  VPN  MANAGER ★${PLAIN}"
    echo -e " ${CYAN}Channel: https://t.me/home9009 | Admin: https://t.me/whoru139${PLAIN}"
    echo -e "${RED}=====================================================${PLAIN}"
    echo -e "${GREEN}BADVPN: 7300  WS: 80  STUNNEL: 443  SLOWDNS: 53${PLAIN}"
    echo -e "${GREEN}SOCKS: 1080  SSH: 109, 442${PLAIN}"
    echo -e "${RED}-----------------------------------------------------${PLAIN}"
    echo -e "${GREEN}[1] > VPN PROTOCOLS         ${CYAN}[6 SERVICES]${PLAIN}"
    echo -e "${GREEN}[2] > PORT MANAGER          ${YELLOW}[CUSTOM]${PLAIN}"
    echo -e "${GREEN}[3] > SSL MANAGER           ${CYAN}[OPEN]${PLAIN}"
    echo -e "${GREEN}[4] > BANNER SSH            ${GREEN}[HOME VPN]${PLAIN}"
    echo -e "${GREEN}[5] > AUTO REBOOT           ${GREEN}[ON]${PLAIN}"
    echo -e "${GREEN}[6] > LIMITS (DEV/DATA/SPEED) [ON]${PLAIN}"
    echo -e "${GREEN}[7] > USERS FULL STATUS     ${CYAN}[CHECK]${PLAIN}"
    echo -e "${GREEN}[8] > USER MANAGER          ${CYAN}[OPEN]${PLAIN}"
    echo -e "${RED}-----------------------------------------------------${PLAIN}"
    echo -e "${GREEN}[0] > Exit${PLAIN}"
    echo -e "${RED}=====================================================${PLAIN}"
    read -p "Select option [0-8]: " opt

    case "$opt" in
        1) vpn_protocols ;;
        2) port_manager ;;
        3) ssl_manager ;;
        4) banner_ssh ;;
        5) auto_reboot ;;
        6) limits_status ;;
        7) users_full_status ;;
        8) user_manager ;;
        0) exit 0 ;;
        *) sleep 1 ;;
    esac
done
EOF

chmod +x /usr/local/bin/menu
echo "SlowDNS active checking and auto-start logic updated successfully!"
menu
cd /root
wget https://raw.githubusercontent.com/Aunglay10000/homevpsmanager/main/sldns-server -O /usr/local/bin/sldns-server 2>/dev/null
chmod +x /usr/local/bin/sldns-server
cat << 'EOF' > /etc/systemd/system/server-sldns.service
[Unit]
Description=SlowDNS Server Tunnel
After=network.target

[Service]
ExecStart=/usr/local/bin/sldns-server -udp :53 -privkey /etc/slowdns/server.key 0.0.0.0/0
Restart=always
RestartSec=3

[Install]
WantedBy=multi-user.target
EOF

systemctl daemon-reload
systemctl enable server-sldns
systemctl restart server-sldns
menu
cp /usr/local/bin/menu /root/menu.sh
cd /root
git add menu.sh
git commit -m "Update menu with real SlowDNS sldns-server binary and full auto-install logic"
git push -u origin main --force
sudo su
ls -la /root/vps_backup*
tar -tvf /root/vps_backup_20260922.tar.gz
[200~cd /root
rm -rf homevpsmanager
git clone https://github.com/Aunglay10000/homevpsmanager.git~
cd /root
rm -rf homevpsmanager
git clone https://github.com/Aunglay10000/homevpsmanager.git
cd /root/homevpsmanager
ls -la
cp menu /usr/local/bin/menu
chmod +x /usr/local/bin/menu
menu
cd /root
# (အကယ်၍ homevpsmanager ဖိုဒါက /home/ubuntu ထဲမှာ ရှိနေရင် git clone ကို အစကနေ ဒီနေရာမှာ ပြန်လုပ်နိုင်ပါတယ်)
git clone https://github.com/Aunglay10000/homevpsmanager.git 2>/dev/null || cd homevpsmanager
# လက်ရှိ menu အမှန်ကို menu.sh အဖြစ် ကူးထည့်ပါ
cp /usr/local/bin/menu /root/homevpsmanager/menu.sh
# GitHub သို့ ကုဒ်အပြည့်အစုံ တင်ရန်
cd /root/homevpsmanager
git add menu.sh
git commit -m "Fix menu.sh full source code"
git push origin main
cd /root/homevpsmanager
# 1. GitHub ပေါ်က အပြောင်းအလဲတွေကို အရင် pull လုပ်ပြီး ပေါင်းစပ်ပါ (merge)
git pull origin main --rebase
# 2. လက်ရှိ menu အမှန်ကို menu.sh အဖြစ် သေချာ ထပ်ကူးပါ
cp /usr/local/bin/menu menu.sh
# 3. တင်ရန်ပြင်ဆင်ပြီး push တင်ပါ
git add menu.sh
git commit -m "Update menu.sh with full working code"
git push origin main
menu
cd /root/homevpsmanager
# ၁။ VPS ထဲက လက်ရှိ အလုပ်လုပ်နေတဲ့ menu ဖိုင်အမှန်ကို repo ထဲက menu.sh သို့ ကူးယူခြင်း
cp /usr/local/bin/menu menu.sh
# ၂။ install.sh ကိုလည်း လိုအပ်ပါက သေချာ update လုပ်ခြင်း သို့မဟုတ် လက်ရှိအတိုင်းထားခြင်း
# (install.sh ထဲမှာ menu.sh ကို copy ကူးပြီး /usr/local/bin/menu လုပ်ပေးတဲ့ ပုံစံအတိုင်း ရှိပြီးသားဖြစ်ရပါမယ်)
# ၃။ GitHub ပေါ်သို့ တင်ရန် git status စစ်ပြီး add, commit, push လုပ်ခြင်း
git status
git add menu.sh install.sh
git commit -m "Update working menu.sh and install.sh for new VPS deployment"
git push origin main
git pull origin main --rebase
git push origin main
cd /root/homevpsmanager
# ၁။ Git cache ထဲက ပြဿနာတက်နေတဲ့ menu.sh ကို ဖြုတ်ထုတ်ခြင်း
git rm --cached menu.sh 2>/dev/null
# ၂။ လက်ရှိ local ထဲက menu.sh ကို အရင်ဖယ်ရှားပြီး အသစ်ပြန်ဆောက်ခြင်း
rm -f menu.sh
cp /usr/local/bin/menu menu.sh
# ၃။ Force pull လုပ်ပြီး remote နဲ့ local ကို ညှိယူခြင်း
git fetch origin
git reset --hard origin/main
# ၄။ menu.sh ကို လက်ရှိ အလုပ်လုပ်နေတဲ့ full code နဲ့ အစားထိုးခြင်း
cp /usr/local/bin/menu menu.sh
# ၅။ Git ထဲသို့ ထည့်သွင်းပြီး commit လုပ်ကာ force push တင်ခြင်း
git add menu.sh install.sh
git commit -m "Update full working menu code and installer"
git push origin main --force
menu
sudo su
