#!/bin/bash

# Переменные
PASSWORD="password"
DAYS=365

echo "=== Генерация сертификатов и ключей ==="

# 1. Генерация приватного ключа CA
echo "1. Генерирую приватный ключ CA..."
openssl genrsa -aes256 -passout pass:$PASSWORD -out CA-private-key.key 4096

# 2. Создание запроса подписи сертификата CA
echo "2. Создаю запрос подписи CA..."
openssl req -new -key CA-private-key.key -passin pass:$PASSWORD \
  -subj "/CN=Certificate authority/" \
  -out CA-certificate-signing-request.csr

# 3. Самоподписание сертификата CA
echo "3. Подписываю сертификат CA..."
openssl x509 -req -in CA-certificate-signing-request.csr \
  -signkey CA-private-key.key -passin pass:$PASSWORD \
  -days $DAYS -out CA-self-signed-certificate.pem

# 4. Генерация ключа сервера
echo "4. Генерирую приватный ключ сервера..."
openssl genrsa -aes256 -passout pass:$PASSWORD -out Server-private-key.key 4096

# 5. Запрос подписи сертификата сервера
echo "5. Создаю запрос подписи сервера..."
openssl req -new -key Server-private-key.key -passin pass:$PASSWORD \
  -subj "/CN=localhost/" \
  -out Server-certificate-signing-request.csr

# 6. Подписание сертификата сервера CA
echo "6. Подписываю сертификат сервера..."
openssl x509 -req -in Server-certificate-signing-request.csr \
  -CA CA-self-signed-certificate.pem -CAkey CA-private-key.key \
  -passin pass:$PASSWORD -CAcreateserial -days $DAYS \
  -out Server-certificate.pem

# 7. Генерация ключа клиента
echo "7. Генерирую приватный ключ клиента..."
openssl genrsa -aes256 -passout pass:$PASSWORD -out Client-private-key.key 4096

# 8. Запрос подписи сертификата клиента
echo "8. Создаю запрос подписи клиента..."
openssl req -new -key Client-private-key.key -passin pass:$PASSWORD \
  -subj "/CN=Client/" \
  -out Client-certificate-signing-request.csr

# 9. Подписание сертификата клиента CA
echo "9. Подписываю сертификат клиента..."
openssl x509 -req -in Client-certificate-signing-request.csr \
  -CA CA-self-signed-certificate.pem -CAkey CA-private-key.key \
  -passin pass:$PASSWORD -days $DAYS -out Client-certificate.pem

# 10. Создание keystore сервера
echo "10. Создаю Server keystore..."
openssl pkcs12 -export -in Server-certificate.pem \
  -inkey Server-private-key.key -passin pass:$PASSWORD \
  -passout pass:$PASSWORD -out Server-keystore.p12

# 11. Создание truststore
echo "11. Создаю Server truststore..."
keytool -import -file CA-self-signed-certificate.pem \
  -keystore Server-truststore.p12 -storetype PKCS12 \
  -storepass $PASSWORD -noprompt

# 12. Создание клиентского keystore для curl (PKCS12)
echo "12. Создаю Client keystore для curl..."
echo $PASSWORD | openssl rsa -in Client-private-key.key -passin stdin -out Client-private-key-decrypted.key
openssl pkcs12 -export -in Client-certificate.pem -inkey Client-private-key-decrypted.key \
  -passout pass:$PASSWORD -out Client-keystore.p12
rm -f Client-private-key-decrypted.key

echo "=== Генерация завершена! ==="
echo "Файлы готовы в текущей директории:"
ls -lh *.p12 *.pem | grep -E "(keystore|certificate|key)"
