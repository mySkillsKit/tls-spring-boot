# Trend Bar Service — Анализ задачи и план реализации

## 1. Что нужно сделать (анализ требований)

### Предметная область

Сервис агрегирует потоковые ценовые котировки (quotes) в свечи (trend bars / OHLC-бары)
для валютных пар (symbols) по нескольким временным периодам одновременно.

```
Quote: { symbol: EURUSD, price: 10550, timestamp: 1234567890 }
         ↓
TrendBarService
         ↓
TrendBar(M1): { open:10550, high:10560, low:10540, close:10548, ts: 1234567800 }
TrendBar(H1): { open:10550, high:10580, low:10510, close:10548, ts: 1234566000 }
TrendBar(D1): { ... }
```

### Данные из репозитория spotware/Trend-bar-service

**Модели (уже заданы):**

```java
// Symbol.java
public enum Symbol { EURUSD, EURJPY, GBPUSD }

// Quote.java
public record Quote(long price, Symbol symbol, long timestamp) {}

// TrendBar.java — скелет (нужно дополнить)
public class TrendBar {
    private PeriodType periodType;
    private long openPrice, closePrice, highPrice, lowPrice, timestamp;
}
```

**Технический стек:**
- Java 21, Maven
- Spring Framework 6.1 — **только для DI** (запрещено использовать Spring для планировщика, событий, REST и т.д.)
- Logback для логирования
- Хранилище: только heap (in-memory, никакой БД)
- Нет Web-слоя, нет UI

### Ключевые функциональные требования

| # | Требование |
|---|-----------|
| 1 | Принимать quotes и строить текущие TrendBar по каждому `(Symbol × PeriodType)` |
| 2 | Обновлять open/high/low/close по мере прихода quotes |
| 3 | Закрывать (завершать) TrendBar при переходе через границу периода |
| 4 | Хранить завершённые TrendBar в памяти |
| 5 | Возвращать историю: `getHistory(symbol, period, fromTs, toTs)` |
| 6 | **Асинхронная** обработка: внутренняя очередь + отдельный поток-воркер |
| 7 | Интеграционные тесты под высокой нагрузкой |
| 8 | TDD-подход |

### Ключевые ограничения

- Quotes гарантированно приходят в **хронологическом порядке** (monotonically increasing timestamp)
- Высокая частота: тысячи quotes/минуту
- Spring **только** как DI-контейнер (`@Component`, `@Configuration`, `@Autowired`)

---

## 2. Архитектура решения

### Компонентная схема

```
 QuoteProvider (внешний производитель)
        │  onQuote(Quote)
        ▼
 ┌──────────────────────────────┐
 │  AsyncQuoteProcessor         │
 │  LinkedBlockingQueue<Quote>  │  ← producer thread
 │  worker thread               │  ← consumer thread
 └──────────┬───────────────────┘
            │
            ▼
 ┌──────────────────────────────┐
 │  TrendBarService             │
 │  processQuote(Quote)         │
 └────┬─────────────────────────┘
      │  для каждого PeriodType
      ▼
 ┌──────────────────────────────┐
 │  TrendBarAccumulator         │  один экземпляр на (Symbol × PeriodType)
 │  - currentBar: TrendBar      │
 │  - обновляет OHLC            │
 │  - детектирует смену периода │
 └────┬─────────────────────────┘
      │  completedBar
      ▼
 ┌──────────────────────────────┐
 │  InMemoryTrendBarRepository  │
 │  Map<Symbol,                 │
 │    Map<PeriodType,           │
 │      List<TrendBar>>>        │
 └──────────────────────────────┘
      ▲
      │  getHistory(symbol, period, from, to)
 HistoryQueryService
```

### Слои

```
com.spotware.trendbar
├── model/                   — уже задано (Symbol, Quote, TrendBar)
│     └── PeriodType.java    — добавить
├── service/
│     ├── QuoteProvider.java              — интерфейс: onQuote(Quote)
│     ├── TrendBarHistoryService.java     — интерфейс: getHistory(...)
│     ├── TrendBarService.java            — реализация обоих интерфейсов
│     └── AsyncQuoteProcessor.java        — очередь + воркер
├── accumulator/
│     └── TrendBarAccumulator.java        — OHLC-машина состояний
├── repository/
│     ├── TrendBarRepository.java         — интерфейс
│     └── InMemoryTrendBarRepository.java — in-memory реализация
└── config/
      └── AppConfig.java                  — Spring @Configuration
```

---

## 3. Детальный план реализации (фазы)

### Фаза 1: Доменная модель (TDD: начать с тестов)

**`PeriodType.java`** — enum с длительностью периода:
```java
public enum PeriodType {
    M1(Duration.ofMinutes(1)),
    H1(Duration.ofHours(1)),
    D1(Duration.ofDays(1));

    private final long durationMs;
    // periodStart(long timestamp) → выравнивание на начало периода
}
```

**`TrendBar.java`** — дополнить:
- добавить Builder для удобного создания
- метод `withClose(long price)` — возвращает новый бар с обновлённым close/high/low
- поля сделать неизменяемыми (или использовать mutable `MutableTrendBar` внутри аккумулятора)

**Тесты:**
```
PeriodTypeTest: periodStart выравнивает timestamp на M1/H1/D1
TrendBarTest:   open фиксируется, high/low обновляются, close меняется
```

---

### Фаза 2: Аккумулятор (ядро бизнес-логики)

**`TrendBarAccumulator`** — один на пару `(Symbol, PeriodType)`:

```java
class TrendBarAccumulator {
    private final Symbol symbol;
    private final PeriodType periodType;
    private MutableTrendBar current;          // текущий незавершённый бар

    // Принимает quote, возвращает завершённый бар если граница периода пересечена
    Optional<TrendBar> onQuote(Quote quote) {
        long periodStart = periodType.periodStart(quote.timestamp());
        if (current == null) {
            current = new MutableTrendBar(periodStart, quote.price());
            return Optional.empty();
        }
        if (periodStart > current.timestamp()) {
            TrendBar completed = current.build();   // закрыть текущий
            current = new MutableTrendBar(periodStart, quote.price()); // открыть новый
            return Optional.of(completed);
        }
        current.update(quote.price());  // обновить high/low/close
        return Optional.empty();
    }
}
```

**Тесты:**
```
AccumulatorTest:
  - первый quote → бар открыт, нет завершённого
  - quotes в одном периоде → обновляется OHLC, нет завершённого
  - quote в новом периоде → возвращается завершённый бар, открывается новый
  - переход через несколько периодов (пустые периоды — не создаём их, они просто отсутствуют)
```

---

### Фаза 3: Хранилище истории

**`TrendBarRepository`** (интерфейс):
```java
void save(TrendBar bar);
List<TrendBar> findBySymbolAndPeriodBetween(Symbol symbol, PeriodType period,
                                             long fromTs, long toTs);
```

**`InMemoryTrendBarRepository`**:
- `ConcurrentHashMap<Symbol, Map<PeriodType, CopyOnWriteArrayList<TrendBar>>>`
- Список отсортирован по timestamp (bars приходят в порядке → просто appending)
- `findBy...` — бинарный поиск по timestamp + subList

**Тесты:**
```
RepositoryTest:
  - сохранить несколько баров, запросить диапазон → только нужные
  - пустой диапазон → пустой список
  - граничные значения from/to включительно
```

---

### Фаза 4: TrendBarService (оркестратор)

```java
@Component
class TrendBarService implements QuoteProvider, TrendBarHistoryService {

    // Map: Symbol → (PeriodType → Accumulator)
    private final Map<Symbol, Map<PeriodType, TrendBarAccumulator>> accumulators;
    private final TrendBarRepository repository;

    void processQuote(Quote quote) {
        for (PeriodType period : PeriodType.values()) {
            TrendBarAccumulator acc = accumulatorFor(quote.symbol(), period);
            acc.onQuote(quote).ifPresent(repository::save);
        }
    }

    List<TrendBar> getHistory(Symbol symbol, PeriodType period, long from, long to) {
        return repository.findBySymbolAndPeriodBetween(symbol, period, from, to);
    }
}
```

---

### Фаза 5: Асинхронная обработка

**`AsyncQuoteProcessor`** — обёртка над `TrendBarService`:

```java
@Component
class AsyncQuoteProcessor implements QuoteProvider, AutoCloseable {

    private final BlockingQueue<Quote> queue = new LinkedBlockingQueue<>();
    private final ExecutorService executor;
    private final TrendBarService delegate;

    @PostConstruct
    void start() {
        executor = Executors.newSingleThreadExecutor();
        executor.submit(this::processLoop);
    }

    @Override
    public void onQuote(Quote quote) {
        queue.put(quote);   // не блокирующий для fast producer
    }

    private void processLoop() {
        while (!Thread.currentThread().isInterrupted()) {
            Quote q = queue.take();
            delegate.processQuote(q);
        }
    }

    @PreDestroy
    public void close() {
        executor.shutdownNow();
    }
}
```

**Ключевые моменты:**
- `onQuote` вызывается из внешнего (producer) потока → только кладёт в очередь
- `processLoop` работает в одном фоновом потоке → нет конкурентного доступа к аккумуляторам
- `getHistory` может вызываться из любого потока → нужна thread-safe коллекция в репозитории

---

### Фаза 6: Spring-конфигурация

```java
@Configuration
class AppConfig {

    @Bean
    TrendBarRepository trendBarRepository() {
        return new InMemoryTrendBarRepository();
    }

    @Bean
    TrendBarService trendBarService(TrendBarRepository repo) {
        return new TrendBarService(repo);
    }

    @Bean
    AsyncQuoteProcessor asyncQuoteProcessor(TrendBarService service) {
        return new AsyncQuoteProcessor(service);
    }
}
```

---

### Фаза 7: Интеграционные тесты (высокая нагрузка)

```java
@SpringJUnitConfig(AppConfig.class)
class HighLoadIntegrationTest {

    @Autowired AsyncQuoteProcessor processor;
    @Autowired TrendBarHistoryService historyService;

    @Test
    void shouldHandleMillionQuotesCorrectly() throws Exception {
        // Генерируем 1 000 000 quotes за имитируемые 24 часа для EURUSD
        long startTs = Instant.now().toEpochMilli();
        int totalQuotes = 1_000_000;
        long timeSpanMs = Duration.ofHours(24).toMillis();

        for (int i = 0; i < totalQuotes; i++) {
            long ts = startTs + (long) i * timeSpanMs / totalQuotes;
            processor.onQuote(new Quote(10000 + (i % 100), Symbol.EURUSD, ts));
        }

        // Дождаться обработки очереди
        awaitQueueDrained();

        // Проверить: количество M1 баров ≈ 24*60 = 1440
        List<TrendBar> m1bars = historyService.getHistory(
            Symbol.EURUSD, PeriodType.M1, startTs, startTs + timeSpanMs);
        assertThat(m1bars).hasSizeBetween(1438, 1440);

        // Проверить: количество H1 баров ≈ 24
        List<TrendBar> h1bars = historyService.getHistory(
            Symbol.EURUSD, PeriodType.H1, startTs, startTs + timeSpanMs);
        assertThat(h1bars).hasSize(24);

        // Проверить корректность OHLC
        m1bars.forEach(bar -> {
            assertThat(bar.highPrice()).isGreaterThanOrEqualTo(bar.openPrice());
            assertThat(bar.highPrice()).isGreaterThanOrEqualTo(bar.closePrice());
            assertThat(bar.lowPrice()).isLessThanOrEqualTo(bar.openPrice());
            assertThat(bar.lowPrice()).isLessThanOrEqualTo(bar.closePrice());
        });
    }
}
```

---

## 4. Порядок разработки (TDD последовательность)

```
1. PeriodTypeTest           → PeriodType.java
2. TrendBarTest             → TrendBar.java (дополнить)
3. AccumulatorTest          → TrendBarAccumulator.java
4. RepositoryTest           → InMemoryTrendBarRepository.java
5. TrendBarServiceTest      → TrendBarService.java
6. AsyncQuoteProcessorTest  → AsyncQuoteProcessor.java
7. HighLoadIntegrationTest  → полная интеграция + Spring-конфигурация
```

---

## 5. Риски и решения

| Риск | Решение |
|------|---------|
| Producer быстрее consumer → переполнение очереди | `LinkedBlockingQueue` с capacity + back-pressure либо отдельный воркер на каждый Symbol |
| `getHistory` во время записи | `CopyOnWriteArrayList` или `ReadWriteLock` в репозитории |
| Пропущенные периоды (нет quotes → нет бара) | Это корректное поведение — не создаём пустые бары |
| Незакрытый текущий бар при `getHistory` | По спеку не требуется: история включает только **завершённые** бары |
| Точное выравнивание D1 на UTC-полночь | `PeriodType.periodStart` использует `ZonedDateTime` / `Instant` с `UTC` |

---

## 6. Итог

**Что нужно написать с нуля:**

| Файл | Описание |
|------|----------|
| `PeriodType.java` | Enum: M1/H1/D1 + вычисление начала периода |
| `TrendBar.java` | Дополнить: Builder, неизменяемые поля |
| `TrendBarAccumulator.java` | OHLC-машина состояний на (Symbol, PeriodType) |
| `InMemoryTrendBarRepository.java` | Thread-safe in-memory хранилище |
| `TrendBarService.java` | Оркестратор: маршрутизирует quotes по аккумуляторам |
| `AsyncQuoteProcessor.java` | Очередь + фоновый поток |
| `AppConfig.java` | Spring DI-конфигурация |
| `*Test.java` × 7 | Юнит + интеграционные тесты |

**Что уже дано:** `Symbol.java`, `Quote.java`, скелет `TrendBar.java`, `pom.xml`

**Ориентировочный объём:** ~600–800 строк production-кода + ~500 строк тестов
