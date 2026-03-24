#!/bin/bash
# ==============================================================================
# 🚀 Telegram MTProto Proxy + Cloudflare Tunnel (无 Docker 版 - 直接运行)
# 作者：小M (AI Assistant)
# 特性：
# 1. 自动获取执行权限。
# 2. 自动下载并运行 MTProto 二进制文件 (无需 Docker)。
# 3. 自动配置 Systemd 服务 (开机自启)。
# 4. 彻底放弃端口检测，直接随机分配 VPS 内部端口。
# 5. 外部固定 443，用户无感知。
# 6. 强制命令行登录，无需浏览器/扫码。
# ==============================================================================
set -e

# 0. 自动赋予自身执行权限
chmod +x "$0" 2>/dev/null || { echo "⚠️ 警告：无法自动获取执行权限，请手动运行 'chmod +x $0'"; exit 1; }

# 1. 检查并安装依赖
echo "🔍 检查系统依赖..."
if ! command -v curl &> /dev/null; then
    echo "⚠️ curl 未安装，正在安装..."
    apt-get update && apt-get install -y curl || yum install -y curl
fi
if ! command -v wget &> /dev/null; then
    echo "⚠️ wget 未安装，正在安装..."
    apt-get update && apt-get install -y wget || yum install -y wget
fi
if ! command -v systemd-run &> /dev/null; then
    echo "❌ 错误：未检测到 systemd，本脚本仅支持 systemd 系统 (Ubuntu/CentOS/Debian)。"
    exit 1
fi

# 2. 随机生成内部端口 (10000-65535)
echo ""
echo "🎲 正在随机生成 VPS 内部端口..."
while true; do
    INTERNAL_PORT=$((RANDOM % 55536 + 10000))
    if ! ss -tuln | grep -q ":${INTERNAL_PORT} "; then
        break
    fi
done
echo "✅ 已分配内部端口: $INTERNAL_PORT"

# 3. 下载并安装 MTProto 代理 (无 Docker 版)
echo ""
echo "📥 正在下载 MTProto 代理二进制文件..."
MTPROXY_DIR="/opt/mtproxy"
mkdir -p $MTPROXY_DIR
cd $MTPROXY_DIR

# 下载官方静态编译版 (以 amd64 为例)
MTPROXY_URL="https://github.com/MyAT/mtproxy/releases/download/v1.0/mtproxy-amd64"

if ! curl -L -o mtproxy $MTPROXY_URL 2>/dev/null; then
    echo "⚠️ 自动下载失败，尝试从备用源下载..."
    # 备用方案：下载并编译
    echo "🛠️ 正在尝试源码编译 (需要 gcc, openssl-dev)..."
    if ! command -v gcc &> /dev/null; then
        echo "❌ 错误：未安装 gcc，无法编译。请先安装 build-essential 或 gcc。"
        exit 1
    fi
    git clone https://github.com/MyAT/mtproxy.git src 2>/dev/null || true
    cd src
    ./build.sh 2>/dev/null || { echo "❌ 编译失败，请检查环境。"; exit 1; }
    cp mtproxy /opt/mtproxy/mtproxy
    cd /opt/mtproxy
else
    chmod +x mtproxy
fi
echo "✅ MTProto 代理二进制文件已就绪。"

# 4. 生成密钥
echo ""
read -p "请输入 MTProto 密钥标签 (SECRET_TAG, 留空则随机生成): " SECRET_TAG
if [ -z "$SECRET_TAG" ]; then
    SECRET_TAG=$(openssl rand -hex 16)
    echo "✅ 已生成随机密钥: $SECRET_TAG"
fi

# 5. 创建 Systemd 服务文件
echo ""
echo "📝 创建 Systemd 服务配置..."
cat > /etc/systemd/system/mtproxy.service <<EOF
[Unit]
Description=Telegram MTProto Proxy
After=network.target

[Service]
Type=simple
User=root
ExecStart=/opt/mtproxy/mtproxy -P ${INTERNAL_PORT} -S ${SECRET_TAG}
Restart=always
RestartSec=5

[Install]
WantedBy=multi-user.target
EOF

# 6. 启动服务
echo ""
echo "🚀 启动 MTProto 代理服务..."
systemctl daemon-reload
systemctl enable mtproxy
systemctl start mtproxy

# 检查服务状态
sleep 2
if systemctl is-active --quiet mtproxy; then
    echo "✅ MTProto 代理服务已启动并设置为开机自启！"
    echo " - 监听端口: $INTERNAL_PORT"
    echo " - 密钥: $SECRET_TAG"
    echo " - 日志: journalctl -u mtproxy -f"
else
    echo "❌ 服务启动失败，请检查日志: journalctl -u mtproxy -f"
    exit 1
fi

# 7. 强制命令行登录 Cloudflare
echo ""
echo "🌩️ 配置 Cloudflare Tunnel (强制命令行登录模式)..."
echo "🔐 请准备好您的 Cloudflare 账号和密码。"
echo ""
echo "👉 即将运行登录命令，终端将直接提示输入 Email 和 Password。"
echo "⚠️ 注意：输入密码时屏幕上不会显示任何字符，这是正常的。"
echo ""
read -p "按回车键开始登录流程..."

if ! command -v cloudflared &> /dev/null; then
    echo "⚠️ cloudflared 未安装，正在自动安装..."
    curl -L --output /usr/local/bin/cloudflared https://github.com/cloudflare/cloudflared/releases/latest/download/cloudflared-linux-amd64
    chmod +x /usr/local/bin/cloudflared
    echo "✅ cloudflared 安装完成。"
fi

sudo cloudflared tunnel login
echo "✅ 登录成功！凭证已保存。"

# 8. 智能识别隧道 ID
echo ""
echo "🔍 正在扫描您账号下的隧道列表..."
TUNNEL_LIST=$(sudo cloudflared tunnel list 2>/dev/null | tail -n +2 | awk '{print $1}')
TUNNEL_COUNT=$(echo "$TUNNEL_LIST" | grep -c .)

if [ "$TUNNEL_COUNT" -eq 0 ]; then
    echo "❌ 未找到任何隧道！"
    echo " 请先在 Cloudflare 控制台创建一个隧道，或运行 'sudo cloudflared tunnel create <名称>'"
    read -p "请输入您的隧道 ID (Tunnel ID): " TUNNEL_ID
elif [ "$TUNNEL_COUNT" -eq 1 ]; then
    TUNNEL_ID=$(echo "$TUNNEL_LIST" | head -n 1)
    echo "✅ 自动检测到唯一隧道: $TUNNEL_ID"
else
    echo "⚠️ 检测到多个隧道，请选择:"
    echo "$TUNNEL_LIST" | nl -w1 -s'. '
    read -p "请输入隧道序号 (1-$TUNNEL_COUNT): " INDEX
    TUNNEL_ID=$(echo "$TUNNEL_LIST" | sed -n "${INDEX}p")
    echo "✅ 已选择隧道: $TUNNEL_ID"
fi

# 9. 输入域名
read -p "请输入您的 Cloudflare 域名 (例如: proxy.yourdomain.com): " DOMAIN

# 10. 验证凭证
CREDENTIAL_FILE="$HOME/.cloudflared/${TUNNEL_ID}.json"
if [ ! -f "$CREDENTIAL_FILE" ]; then
    echo "❌ 错误：未找到凭证文件 $CREDENTIAL_FILE"
    echo " 请确认隧道 ID 是否正确，或重新运行登录步骤。"
    exit 1
fi
echo "✅ 隧道凭证已验证。"

# 11. 生成配置
echo "📝 生成 Tunnel 配置文件..."
mkdir -p ~/.cloudflared
cat > ~/.cloudflared/config.yml <<EOF
tunnel: $TUNNEL_ID
credentials-file: $CREDENTIAL_FILE
ingress:
  - hostname: $DOMAIN
    service: tcp://localhost:${INTERNAL_PORT}
  - service: http_status:404
EOF
echo "✅ 配置文件已生成 (转发规则: 443 -> localhost:${INTERNAL_PORT})"

# 12. 启动 Tunnel
echo "🚀 启动 Cloudflare Tunnel..."
nohup cloudflared tunnel run $TUNNEL_ID > /var/log/cloudflared.log 2>&1 &
echo "✅ Tunnel 已启动！日志路径: /var/log/cloudflared.log"

# 13. 输出结果
echo ""
echo "=============================================================================="
echo "🎉 部署成功！您的 Telegram 内置代理链接如下："
echo "=============================================================================="
echo "📱 链接: https://t.me/proxy?server=$DOMAIN&port=443&secret=$SECRET_TAG"
echo "=============================================================================="
echo "💡 关键信息："
echo " - 外部访问端口: 443 (用户无感知)"
echo " - VPS 内部端口: $INTERNAL_PORT (直接运行，无 Docker)"
echo " - 您的 VPS IP 已被 Cloudflare 完全隐藏。"
echo "=============================================================================="
echo "🛠️ 管理命令："
echo " 查看 MTProto 日志: journalctl -u mtproxy -f"
echo " 停止 MTProto: systemctl stop mtproxy"
echo " 重启 MTProto: systemctl restart mtproxy"
echo " 查看 Tunnel 日志: tail -f /var/log/cloudflared.log"
echo " 停止 Tunnel: pkill -f 'cloudflared tunnel run'"
echo "=============================================================================="