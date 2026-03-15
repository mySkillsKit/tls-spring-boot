# TLS/SSL в Spring Boot приложениях

## Обзор

Этот проект посвящён изучению и практическому применению криптографических протоколов безопасного интернет-соединения (HTTPS, TLS, SSL) 
при разработке Java-приложений на базе Spring Boot.

## Проблема безопасности HTTP

Протокол HTTP передаёт данные по сети в открытом, **незашифрованном виде**. Это создаёт серьёзные уязвимости:
- Перехват конфиденциальной информации (пароли, личные данные)
- Man-in-the-Middle атаки (MITM)
- Подмена сервера
- Несанкционированное изменение данных

## Эволюция протоколов

```
SSL (устаревший с 2015)
  ↓
TLS 1.0 / TLS 1.2
  ↓
TLS 1.3 (текущий стандарт)
```

**TLS 1.3** — современный и рекомендуемый протокол с улучшенной безопасностью и производительностью.

## Ключевые концепции

### 1. Гибридное шифрование

TLS использует комбинацию двух подходов шифрования:

- **Асимметричное шифрование** (RSA, ECDHE)
  - Используется для безопасного обмена ключами
  - Имеет открытый и закрытый ключ
  - Медленнее симметричного

- **Симметричное шифрование** (AES, ChaCha20)
  - Используется для шифрования передаваемых данных
  - Один общий ключ
  - Быстрое и эффективное

### 2. TLS Handshake

Процесс установления защищённого соединения между клиентом и сервером:

```
Клиент                          Сервер
  |                               |
  |-------- Client Hello -------->|
  |  (поддерживаемые версии TLS, шифры)
  |                               |
  |<------ Server Hello ---------|
  |  (выбранная версия, шифр)
  |                               |
  |<--- Server Certificate ------|
  |  (X.509 сертификат сервера)
  |                               |
  |<-- Server Key Exchange ------|
  |  (параметры для обмена ключами)
  |                               |
  |<-- Server Hello Done --------|
  |                               |
  |---- Client Key Exchange --->|
  |---- Change Cipher Spec --->|
  |---- Finished ------>|
  |                               |
  |<--- Change Cipher Spec ------|
  |<--- Finished ---------|
  |                               |
  |===== Защищённое соединение =====|
```

### 3. X.509 Сертификаты

Электронные документы, которые:
- Содержат открытый ключ сервера
- Подписаны сертификатом центра сертификации (CA)
- Подтверждают подлинность сервера
- Содержат информацию о владельце (CN, O, L и т.д.)
- Имеют период действия (срок истечения)

Структура сертификата:
```
Subject: CN=example.com, O=Company, C=RU
Issuer: CN=Let's Encrypt, O=Internet Security Research Group
Public Key: RSA 2048
Valid From: 2024-01-01
Valid Until: 2025-01-01
Signature: SHA256withRSA
```

### 4. Mutual TLS (mTLS)

Двусторонняя аутентификация, при которой проверяются **оба** участника соединения:

```
     Клиент                    Сервер
       |                         |
       | ---- Server Cert -----> |
       | (проверка сертификата)  |
       |                         |
       | <---- Client Cert ----- |
       |   (запрос клиентского   |
       |    сертификата)         |
       |                         |
  (подтверждение)           (проверка)
```

Используется для:
- Service-to-service аутентификации в микросервисах
- API с высокими требованиями к безопасности
- Enterprise интеграций

## Практическое применение в Spring Boot

### Структура проекта

```
src/main/resources/
├── Server-keystore.p12           # Хранилище сертификата сервера (закрытый ключ)
├── Server-truststore.p12         # Хранилище доверенных сертификатов (открытые ключи)
└── application.yml               # Конфигурация Spring Boot

certificates/
├── CA-private-key.key
├── CA-self-signed-certificate.pem
├── Server-private-key.key
├── Server-certificate.pem
├── Client-private-key.key
└── Client-certificate.pem
```

### Конфигурация SSL/TLS

**application.yml** — для TLS с сертификатом сервера:
```yaml
server:
  ssl:
    key-store: classpath:Server-keystore.p12
    key-store-password: password
    key-store-type: PKCS12
    enabled-protocols: TLSv1.2,TLSv1.3
```

**application.yml** — для mTLS с аутентификацией клиента:
```yaml
server:
  ssl:
    key-store: classpath:Server-keystore.p12
    key-store-password: password
    key-store-type: PKCS12
    trust-store: classpath:Server-truststore.p12
    trust-store-password: password
    trust-store-type: PKCS12
    client-auth: need
    enabled-protocols: TLSv1.2,TLSv1.3
```

### Значения параметров `client-auth`

- **`none`** — клиентский сертификат не требуется (по умолчанию)
- **`want`** — клиентский сертификат желателен, но не обязателен
- **`need`** — клиентский сертификат обязателен

### Создание сертификатов и ключей с OpenSSL

#### Шаг 1: Генерация приватного ключа CA (центра сертификации)

```bash
openssl genrsa -aes256 -passout pass:password -out CA-private-key.key 4096
```

Создаёт 4096-битный RSA ключ, зашифрованный AES-256 с паролем "password" для корневого центра сертификации.

#### Шаг 2: Создание запроса подписи сертификата CA

```bash
openssl req -new -key CA-private-key.key -passin pass:password -subj "/CN=Certificate authority/" -out CA-certificate-signing-request.csr
```

Генерирует запрос на подпись с указанием Common Name (CN). Параметр `-passin` передаёт пароль от приватного ключа.

#### Шаг 3: Самоподписание сертификата CA

```bash
openssl x509 -req -in CA-certificate-signing-request.csr -signkey CA-private-key.key -passin pass:password -days 365 -out CA-self-signed-certificate.pem
```

Подписывает запрос собственным ключом CA, создавая самоподписанный корневой сертификат со сроком действия 365 дней.

#### Шаг 4: Генерация ключа сервера

```bash
openssl genrsa -aes256 -passout pass:password -out Server-private-key.key 4096
```

Создаёт защищённый приватный ключ для сервера.

#### Шаг 5: Запрос подписи сертификата сервера

```bash
openssl req -new -key Server-private-key.key -passin pass:password -subj "/CN=localhost/" -out Server-certificate-signing-request.csr
```

Создаёт CSR для сервера с CN=localhost для локального тестирования.

#### Шаг 6: Подписание сертификата сервера CA

```bash
openssl x509 -req -in Server-certificate-signing-request.csr -CA CA-self-signed-certificate.pem -CAkey CA-private-key.key -passin pass:password -CAcreateserial -days 365 -out Server-certificate.pem
```

CA подписывает сертификат сервера. Параметр `-CAcreateserial` создаёт файл для отслеживания серийных номеров.

#### Шаг 7: Генерация ключа клиента (для mTLS)

```bash
openssl genrsa -aes256 -passout pass:password -out Client-private-key.key 4096
```

Создаёт защищённый приватный ключ для клиента.

#### Шаг 8: Запрос подписи сертификата клиента

```bash
openssl req -new -key Client-private-key.key -passin pass:password -subj "/CN=Client/" -out Client-certificate-signing-request.csr
```

Генерирует CSR для клиента с CN=Client.

#### Шаг 9: Подписание сертификата клиента CA

```bash
openssl x509 -req -in Client-certificate-signing-request.csr -CA CA-self-signed-certificate.pem -CAkey CA-private-key.key -passin pass:password -days 365 -out Client-certificate.pem
```

CA подписывает сертификат клиента.

#### Шаг 10: Создание хранилища ключей сервера (Keystore)

```bash
openssl pkcs12 -export -in Server-certificate.pem -inkey Server-private-key.key -passin pass:password -passout pass:password -out Server-keystore.p12
```

#### Шаг 11: Расшифровать и создать клиентский keystore
```bash
echo "password" | openssl rsa -in Client-private-key.key -passin stdin -out Client-private-key-decrypted.key
openssl pkcs12 -export -in Client-certificate.pem -inkey Client-private-key-decrypted.key \
-passout pass:password -out Client-keystore.p12
rm Client-private-key-decrypted.key

# Объединяет сертификат и приватный ключ в формат PKCS12 для использования в Java приложениях.
```

#### Шаг 12: Создание хранилища доверенных сертификатов (Truststore)

```bash
keytool -import -file CA-self-signed-certificate.pem -keystore Server-truststore.p12 -storetype PKCS12 -storepass password -noprompt
```

Использует встроенный инструмент JDK для импорта CA-сертификата в truststore для проверки клиентских сертификатов.

### Быстрый скрипт для генерации всех сертификатов

Запуск скрипта `src/test/resources/generate-certificates.sh`:

```bash
chmod +x generate-certificates.sh
./generate-certificates.sh
```

После генерации скопируйте следующие файлы в `src/main/resources/`:
- `Server-keystore.p12` (сертификат и ключ сервера)
- `Server-truststore.p12` (доверенные сертификаты для mTLS)

Файлы сертификатов можно оставить в `src/test/resources` для тестирования.

## Безопасность

### Что НЕ рекомендуется:

❌ Использовать SSL — протокол официально устаревший с 2015 года
❌ Отключать проверку сертификатов (особенно в production)
❌ Использовать слабые шифры (DES, MD5)
❌ Хранить пароли keystore в исходном коде

### Рекомендации:

✅ Использовать **TLS 1.2** или **TLS 1.3**
✅ Получать сертификаты от признанных CA (Let's Encrypt, Comodo)
✅ Регулярно обновлять сертификаты
✅ Использовать mTLS для критичных сервисов
✅ Хранить пароли в переменных окружения

## Полезные ссылки

- [RFC 8446 - TLS 1.3](https://tools.ietf.org/html/rfc8446)
- [Spring Boot SSL Documentation](https://spring.io/guides/tutorials/spring-boot-oauth2/)
- [OpenSSL Documentation](https://www.openssl.org/docs/)
- [OWASP Transport Layer Protection](https://cheatsheetseries.owasp.org/cheatsheets/Transport_Layer_Protection_Cheat_Sheet.html)

## Тестирование безопасности соединения
```bash
cd src/test/resources
```

### TLS с сертификатом сервера (V1 режим)

Запустите приложение с конфигурацией V1 (раскомментируйте в `application.yaml`):

```bash
# Попытка без указания CA (ошибка)
curl https://localhost:8443/api/tls
# curl: (60) SSL certificate problem: unable to get local issuer certificate

curl -k https://localhost:8443/api/tls

# С указанием нашего CA сертификата
curl --cacert CA-self-signed-certificate.pem https://localhost:8443/api/tls
# Response: TLS WORKS ✓
```

### mTLS с аутентификацией клиента (V2 режим)

Переключитесь на конфигурацию V2 (раскомментируйте в `application.yaml`).

Запуск скрипта `src/test/resources/setup-mtls.sh`:

```bash
chmod +x setup-mtls.sh
./setup-mtls.sh
```

**⚠️ ВАЖНО:** После изменения конфигурации и truststore **перезагрузите приложение**.

```bash
cd src/test/resources

Тестирование с curl:

```bash
# Без клиентского сертификата — ошибка
curl --cacert CA-self-signed-certificate.pem https://localhost:8443/api/tls
# curl: (56) LibreSSL SSL_read: ... error:1404C45C

# С клиентским сертификатом — успех
curl --cacert CA-self-signed-certificate.pem \
  --cert Client-combined-pem.pem \
  https://localhost:8443/api/tls
# Response: TLS WORKS ✓
```

### Проверка TLS параметров с OpenSSL

```bash
# Проверка поддерживаемых версий TLS и шифров
openssl s_client -connect localhost:8443 -showcerts

# Проверка конкретной версии TLS
openssl s_client -connect localhost:8443 -tls1_2

# Просмотр сертификата сервера
openssl s_client -connect localhost:8443 </dev/null | openssl x509 -noout -text
```

### Проверка с помощью nmap (опционально)

```bash
# Проверка поддерживаемых шифров (требуется nmap)
nmap --script ssl-enum-ciphers -p 8443 localhost
```

## Примечания

Этот проект демонстрирует теоретические основы и практическое применение TLS/SSL 
в Java-приложениях на базе Spring Boot.
Для production-окружения требуется использование сертификатов от доверенных центров сертификации
и строгое соблюдение best practices по безопасности.

---

```
cat CA-self-signed-certificate.pem
-----BEGIN CERTIFICATE-----
MIIE7zCCAtegAwIBAgIUNXZjvPYYTdvxtrAAIcP8tLdtZ1EwDQYJKoZIhvcNAQEL
BQAwIDEeMBwGA1UEAwwVQ2VydGlmaWNhdGUgYXV0aG9yaXR5MB4XDTI2MDMxNTE2
MjMxNVoXDTI3MDMxNTE2MjMxNVowIDEeMBwGA1UEAwwVQ2VydGlmaWNhdGUgYXV0
aG9yaXR5MIICIjANBgkqhkiG9w0BAQEFAAOCAg8AMIICCgKCAgEAuE+HOPW29AdL
4pIqpZA8TMW5CXTsRGEE7ZP8GnoC3gJQ6bCNygarB4oPrsnKvcsVqxYihnGvSQJG
RI0E1OGmRiuLtpiFSfY2BRL2ztzPZTkPHwQqmLjDyJPy4b29Mv2eoj83eBhgkzdt
DayKuL6RLJLiIMxaSJpD9FsPoowLeQP3DZqPRIGE4/fycSz3hG/slxG/lE1fsN5o
Mf8HaePfzH7lAAEz/yGRK4Vk2ZzZ5+CijvmcIghP2zavEei/6fW22lH5urWxf1YQ
fGSOgLPnNNMzbGbl4Nv/nRblBNSSXbryKAy+yEi6zszWUlmP9MiOmjE87CEOfczh
iQL3pqlOR2jhRKDRHxyaeAoXVFJf+7fSP0DWldtO2dMi5ezULrsmSdW/HrlcNK/d
vrO//+wzYb65fc9FytRmn6pX3uMAcE5P/kFJ/aRUp4kTvbWTngohB0GUduXZ4odK
PGhShESbtaVXAd7Q5qtGCOvZE0jmj10HRqvoTHtMFGQD8n79YpVFsQpv6kKz3+1V
8MKCHzGOdSt75S17cSQbha9RBeGfXqzcEXJ8tWscqHZT+iNeq1HZ5bzRfTe165oa
XeKKpHaz7tx0eC2GD86ZWmd6/wt6CJ7QuDDxqa4FZOXckVT59W2O0K/TcSN1gBzL
3jmxpxsWmcLcJ5/dayQYE/V6cbXLvdECAwEAAaMhMB8wHQYDVR0OBBYEFHgqO3Dd
3ZzZKIYgOYmWtq3nSUlbMA0GCSqGSIb3DQEBCwUAA4ICAQAW5hgKkP7FjQFzorZj
ijot5a6jG9pMIR3F533gVZWoZqZYHNepef3YA5tVTulepD19+qBhTUp3mGbzMJJj
JThckxbKBVbt0rGf8pOOnTGO6Ryegm+7/aEwm7AkaDb9Bw4YEzi8gsYPx+qSp9Xo
X0ZMZ2ju9s2HczHh+9pw0+Jeq1gl5K79tMCtXQKGxeQDyoULxZ+/cOeQJpLwkMnx
cy+3+hwVs09C5v9DOyw5fs0VPWFJZJeFTxC1zLQ7Zx4O0d9OwroSe2sIqgGQZzt/
O1t3OO2hxKluSlMotopq+vgEpfr7ajpZoPjI9bkzf5pafBswao0oJErstCmn2hMs
8ceJ5ESFPMps49zk8G/KosMpavnO7xjV1GYLwZkgf8ROubUCLyLSBYTxIKwM4OmR
z2+EC+wM+1OGWXqI+mVCg3A0dF1jnPbMCJIvauC9fTS1Aeny7P0jiIF8Ljb9IyHC
3gYevgNLaXBV7KMcw9JMc6f7Tpy72SM3AtnpgdpMqySMY2oeNzYduS9hHs/aPVQ8
iWJw+5TuMNSNbfhJb6UMyfsSUK8wNFqESO+kXFCftlxJZpKuxII+NBOEOesT5iCg
cbR3yOkACrJM+V6Pi/+LKy3UwN4ffFXkdqE/QR4aI8Mgj8TSteTCyUmxOoUoqozK
meCDvu+NereCyA52qQvAliAOqA==
-----END CERTIFICATE-----
```
```
openssl x509 -in CA-self-signed-certificate.pem -pubkey -noout

-----BEGIN PUBLIC KEY-----
MIICIjANBgkqhkiG9w0BAQEFAAOCAg8AMIICCgKCAgEAuE+HOPW29AdL4pIqpZA8
TMW5CXTsRGEE7ZP8GnoC3gJQ6bCNygarB4oPrsnKvcsVqxYihnGvSQJGRI0E1OGm
RiuLtpiFSfY2BRL2ztzPZTkPHwQqmLjDyJPy4b29Mv2eoj83eBhgkzdtDayKuL6R
LJLiIMxaSJpD9FsPoowLeQP3DZqPRIGE4/fycSz3hG/slxG/lE1fsN5oMf8HaePf
zH7lAAEz/yGRK4Vk2ZzZ5+CijvmcIghP2zavEei/6fW22lH5urWxf1YQfGSOgLPn
NNMzbGbl4Nv/nRblBNSSXbryKAy+yEi6zszWUlmP9MiOmjE87CEOfczhiQL3pqlO
R2jhRKDRHxyaeAoXVFJf+7fSP0DWldtO2dMi5ezULrsmSdW/HrlcNK/dvrO//+wz
Yb65fc9FytRmn6pX3uMAcE5P/kFJ/aRUp4kTvbWTngohB0GUduXZ4odKPGhShESb
taVXAd7Q5qtGCOvZE0jmj10HRqvoTHtMFGQD8n79YpVFsQpv6kKz3+1V8MKCHzGO
dSt75S17cSQbha9RBeGfXqzcEXJ8tWscqHZT+iNeq1HZ5bzRfTe165oaXeKKpHaz
7tx0eC2GD86ZWmd6/wt6CJ7QuDDxqa4FZOXckVT59W2O0K/TcSN1gBzL3jmxpxsW
mcLcJ5/dayQYE/V6cbXLvdECAwEAAQ==
-----END PUBLIC KEY-----
```
