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

Объединяет сертификат и приватный ключ в формат PKCS12 для использования в Java приложениях.

#### Шаг 11: Создание хранилища доверенных сертификатов (Truststore)

```bash
keytool -import -file CA-self-signed-certificate.pem -keystore Server-truststore.p12 -storetype PKCS12 -storepass password -noprompt
```

Использует встроенный инструмент JDK для импорта CA-сертификата в truststore для проверки клиентских сертификатов.

### Быстрый скрипт для генерации всех сертификатов

Создайте файл `generate-certificates.sh`:

Запуск скрипта:

```bash
chmod +x generate-certificates.sh
./generate-certificates.sh
```

После генерации скопируйте `Server-keystore.p12` и `Server-truststore.p12` в `src/main/resources/`.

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

##  TLS с сертификатом сервера **application.yml**
```bash

curl https://localhost:8443/tls

->
curl: (60) SSL certificate problem: unable to get local issuer certificate
More details here: https://curl.se/docs/sslcerts.html

curl failed to verify the legitimacy of the server and therefore could not
establish a secure connection to it. To learn more about this situation and
how to fix it, please visit the web page mentioned above.
```

```bash
# Как видим, curl не доверяет сертификату сервера. 
# Сделаем еще один запрос, указав наш CA сертификат в ключе --cacert:
curl -k https://localhost:8443/tls

curl --cacert CA-self-signed-certificate.pem https://localhost:8443/tls
-> TLS WORKS
```

## mTLS с аутентификацией клиента **application.yml**
```bash
curl -k https://localhost:8443/tls
-> curl: (56) LibreSSL SSL_read: LibreSSL/3.3.6: error:1404C45C:SSL routines:ST_OK:reason(1116), errno 0


# сервер закрыл соединение, так как curl не предоставил никакого сертификата. 
# Дополним запрос клиентским сертификатом и его закрытым ключом:
curl --cacert CA-self-signed-certificate.pem --cert Client-certificate.pem:password --key Client-private-key.key https://localhost:8443/tls   



```

# Проверка версии TLS
openssl s_client -connect https://localhost:8443/tls -tls1_2

# Просмотр сертификата
openssl s_client -connect https://localhost:8443/tls -showcerts

# Проверка поддерживаемых шифров
nmap --script ssl-enum-ciphers -p 8443 localhost
```

## Примечания

Этот проект демонстрирует теоретические основы и практическое применение TLS/SSL в Java-приложениях на базе Spring Boot.
Для production-окружения требуется использование сертификатов от доверенных центров сертификации
и строгое соблюдение best practices по безопасности.

---
