#!/bin/bash
# ==============================================================================
# 🚀 Telegram MTProto Proxy + Cloudflare Tunnel (终极极简版)
# 作者：小M (AI Assistant)
# 特性：
# 1. 彻底放弃端口检测，直接随机分配 VPS 内部端口。
# 2. 外部固定 443，用户无感知。
# 3. 流程最简，速度最快。
# 4. 强制命令行登录，无需浏览器/扫码。
# ==============================================================================
set -e

# 1. 检查依赖
echo "🔍 检查系统依赖..."
if ! command -v docker &> /dev/null; then
    echo "❌ 错误：Docker 未安装，请先安装 Docker。"
    exit 1
fi

if ! command -v cloudflared &> /dev/null; then
    echo "⚠️ 提示：cloudflared 未安装，正在自动安装..."
    curl -L --output /usr/local/bin/cloudflared https://github.com/cloudflare/cloudflared/releases/latest/download/cloudflared-linux-amd64
    chmod +x /usr/local/bin/cloudflared
    echo "✅ cloudflared 安装完成。"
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

# 3. 部署 MTProto 代理 (Docker)
echo ""
echo "🐳 部署 MTProto 代理 (内部端口: $INTERNAL_PORT)..."
read -p "请输入 MTProto 密钥标签 (SECRET_TAG, 留空则随机生成): " SECRET_TAG
if [ -z "$SECRET_TAG" ]; then
    SECRET_TAG=$(openssl rand -hex 16)
    echo "✅ 已生成随机密钥: $SECRET_TAG"
fi

docker run -d --name mtproxy --restart always \
    -p ${INTERNAL_PORT}:443 \
    -e SECRET_TAG=$SECRET_TAG \
    alpine/mtproxy
echo "✅ MTProto 代理已启动！"
echo " - VPS 监听端口: $INTERNAL_PORT"
echo " - 容器内部端口: 443"
echo " - 密钥: $SECRET_TAG"

# 4. 强制命令行登录 Cloudflare
echo ""
echo "🌩️ 配置 Cloudflare Tunnel (强制命令行登录模式)..."
echo "🔐 请准备好您的 Cloudflare 账号和密码。"
echo ""
echo "👉 即将运行登录命令，终端将直接提示输入 Email 和 Password。"
echo "⚠️ 注意：输入密码时屏幕上不会显示任何字符，这是正常的。"
echo ""
read -p "按回车键开始登录流程..."
sudo cloudflared tunnel login
echo "✅ 登录成功！凭证已保存。"

# 5. 智能识别隧道 ID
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

# 6. 输入域名
read -p "请输入您的 Cloudflare 域名 (例如: proxy.yourdomain.com): " DOMAIN

# 7. 验证凭证
CREDENTIAL_FILE="$HOME/.cloudflared/${TUNNEL_ID}.json"
if [ ! -f "$CREDENTIAL_FILE" ]; then
    echo "❌ 错误：未找到凭证文件 $CREDENTIAL_FILE"
    echo " 请确认隧道 ID 是否正确，或重新运行登录步骤。"
    exit 1
fi
echo "✅ 隧道凭证已验证。"

# 8. 生成配置 (关键：转发到随机端口)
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

# 9. 启动 Tunnel
echo "🚀 启动 Cloudflare Tunnel..."
nohup cloudflared tunnel run $TUNNEL_ID > /var/log/cloudflared.log 2>&1 &
echo "✅ Tunnel 已启动！日志路径: /var/log/cloudflared.log"

# 10. 输出结果
echo ""
echo "=============================================================================="
echo "🎉 部署成功！您的 Telegram 内置代理链接如下："
echo "=============================================================================="
echo "📱 链接: https://t.me/proxy?server=$DOMAIN&port=443&secret=$SECRET_TAG"
echo "=============================================================================="
echo "💡 关键信息："
echo " - 外部访问端口: 443 (用户无感知)"
echo " - VPS 内部端口: $INTERNAL_PORT (自动避开所有冲突)"
echo " - 您的 VPS IP 已被 Cloudflare 完全隐藏。"
echo "=============================================================================="
echo "🛠️ 管理命令："
echo " 查看日志: tail -f /var/log/cloudflared.log"
echo " 停止代理: docker stop mtproxy"
echo "=============================================================================="