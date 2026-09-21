#!/bin/bash

echo "=========================================="
echo "   Setting up VPN Management Environment  "
echo "=========================================="

# ၁။ လိုအပ်သော packages များ (git, dropbear စသည်) ရှိမရှိ စစ်ဆေးပြီး install လုပ်ခြင်း
if ! command -v dropbear &> /dev/null; then
    echo "[*] Installing Dropbear and Git..."
    apt update && apt install -y dropbear git
    systemctl enable dropbear
    systemctl start dropbear
else
    echo "[*] Dropbear is already installed."
fi

# ၂။ လိုအပ်သော database နှင့် directory များကို ဖန်တီးခြင်း
echo "[*] Setting up database directories..."
mkdir -p /etc/ssh-limit

if [ ! -f /etc/ssh-limit/user_data_limits.db ]; then
    touch /etc/ssh-limit/user_data_limits.db
fi
if [ ! -f /etc/ssh-limit/user_limits.db ]; then
    touch /etc/ssh-limit/user_limits.db
fi
if [ ! -f /etc/ssh-limit/user_speed_limits.db ]; then
    touch /etc/ssh-limit/user_speed_limits.db
fi

# ၃။ Menu ကို system command အဖြစ် ထည့်သွင်းခြင်း (menu.sh ရှိလျှင်)
if [ -f "menu.sh" ]; then
    cp menu.sh /usr/local/bin/menu
    chmod +x /usr/local/bin/menu
    echo "[*] Menu script installed successfully to /usr/local/bin/menu"
else
    echo "[!] Warning: menu.sh not found in current directory!"
fi

echo "=========================================="
echo "   Installation Completed Successfully!   "
echo "=========================================="
