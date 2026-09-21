#!/bin/bash

# Root ဖြင့် run နေခြင်းဟုတ်မဟုတ် စစ်ဆေးခြင်း
if [ "$EUID" -ne 0 ]; then
  echo "Please run as root (sudo -i)"
  exit 1
fi

echo "=========================================="
echo "   Setting up VPN Management Environment  "
echo "=========================================="

# ၁။ လိုအပ်သော packages များ (git, dropbear စသည်) ရှိမရှိ စစ်ဆေးပြီး install လုပ်ခြင်း
if ! command -v dropbear &> /dev/null; then
    echo "[*] Installing Dropbear and Git..."
    apt update && apt install -y dropbear git
else
    echo "[*] Dropbear is already installed."
fi

# ၂။ Dropbear Port နှင့် Configuration အမှားမတက်အောင် ကြိုတင်ပြင်ဆင်ခြင်း (Error Fix)
echo "[*] Configuring Dropbear settings and ports..."
sed -i 's/NO_START=1/NO_START=0/g' /etc/default/dropbear 2>/dev/null
sed -i 's/DROPBEAR_PORT=22/DROPBEAR_PORT=443/g' /etc/default/dropbear 2>/dev/null
grep -q "DROPBEAR_EXTRA_ARGS" /etc/default/dropbear || echo 'DROPBEAR_EXTRA_ARGS="-p 109 -p 143"' >> /etc/default/dropbear

systemctl enable dropbear
systemctl restart dropbear

# ၃။ လိုအပ်သော database နှင့် directory များကို ဖန်တီးခြင်း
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

# ၄။ Menu ကို system command အဖြစ် ထည့်သွင်းခြင်း (menu.sh ရှိလျှင်)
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
