#!/bin/bash

# Скрипт для подготовки mTLS
# Импортирует клиентский сертификат в truststore и конвертирует для curl

PASSWORD="password"

echo "=== Подготовка mTLS ==="

# 1. Импортируем клиентский сертификат в truststore
echo "1. Импортирую клиентский сертификат в truststore..."
keytool -import -file Client-certificate.pem \
  -keystore Server-truststore.p12 -storetype PKCS12 \
  -storepass $PASSWORD -alias client -noprompt 2>&1 | grep -v "Warning"

# 2. Конвертируем PKCS12 в PEM для curl
echo "2. Конвертирую PKCS12 в PEM для curl..."
openssl pkcs12 -in Client-keystore.p12 -passin pass:$PASSWORD -nokeys -out Client-cert-pem.pem 2>/dev/null
openssl pkcs12 -in Client-keystore.p12 -passin pass:$PASSWORD -nodes -nocerts -out Client-key-pem.pem 2>/dev/null

# 3. Объединяем в один файл
echo "3. Объединяю сертификат и ключ..."
cat Client-cert-pem.pem Client-key-pem.pem > Client-combined-pem.pem

echo ""
echo "=== Подготовка завершена! ==="
echo "✓ Server-truststore.p12 обновлён с клиентским сертификатом/ скопируйте в src/main/resources/Server-truststore.p12"
echo "✓ Client-combined-pem.pem готов для использования с curl"
echo ""
echo "Следующие шаги:"
echo "1. Перезагрузите приложение Spring Boot"
echo "2. Протестируйте mTLS:"
echo "   curl --cacert CA-self-signed-certificate.pem \\"
echo "     --cert Client-combined-pem.pem \\"
echo "     https://localhost:8443/api/tls"
