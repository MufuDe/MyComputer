#!/bin/bash
# 生成一张本地自签名「代码签名」证书并导入登录钥匙串。
# 只跑一次：之后 make app 用它签名，TCC（文件与文件夹 / 完全磁盘访问）就认这张证书，
# 重编译、重装都不再需要重新授权。
#
# 为什么这样就够了：ad-hoc 签名（codesign -s -）每次编译都换一个 cdhash，
# 系统把它当成「另一个 App」，权限自然清零；换成固定证书后，
# 指定要求（designated requirement）里写的是证书指纹，重编译也不变。
set -euo pipefail
cd "$(dirname "$0")"

NAME="MyComputer Local Signing"
OPENSSL="$(command -v /opt/homebrew/bin/openssl || command -v openssl)"

if security find-certificate -c "$NAME" ~/Library/Keychains/login.keychain-db >/dev/null 2>&1; then
    echo "证书已存在：$NAME"
    exit 0
fi

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
cd "$WORK"

cat > req.cnf <<EOF
[req]
distinguished_name = dn
x509_extensions = v3
prompt = no
[dn]
CN = $NAME
O = Local
C = CN
[v3]
basicConstraints = critical,CA:false
keyUsage = critical,digitalSignature
extendedKeyUsage = critical,codeSigning
subjectKeyIdentifier = hash
EOF

"$OPENSSL" req -x509 -newkey rsa:2048 -nodes -keyout key.pem -out cert.pem \
    -days 3650 -config req.cnf -extensions v3 >/dev/null 2>&1
"$OPENSSL" pkcs12 -export -inkey key.pem -in cert.pem -out id.p12 \
    -name "$NAME" -passout pass:mycomputer -legacy >/dev/null 2>&1

security import id.p12 -k ~/Library/Keychains/login.keychain-db -P mycomputer \
    -T /usr/bin/codesign -T /usr/bin/security >/dev/null

echo "已生成并导入证书：$NAME"
security find-identity -p codesigning ~/Library/Keychains/login.keychain-db | grep "$NAME" || true
