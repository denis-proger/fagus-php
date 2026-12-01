# mpfit/fagus

Composer-пакет с [fagus](https://github.com/nforst/fagus) — движком HTML и CSS → PDF без браузера —
и нашими патчами, которые добавляют вывод страниц в PNG. Устроен как `h4cc/wkhtmltopdf-amd64`: готовый
бинарник лежит в пакете, Composer ставит его в `vendor/` и делает исполняемым.

| | |
|---|---|
| upstream | `nforst/fagus` **v1.1.1**, коммит `cd3a67467d7600c141b21f94c507c0e94c899dcb` |
| патчи | `patches/0001-png-output-and-laravel-10.patch`, sha256 `17a68284b1fdf3bbb2d28496399fbdceab63aad640faeff5bf41a550c2ec33a1`<br>`patches/0002-png-height-monochrome-first-page.patch`, sha256 `e5c9434c1117859038d7e98316d67099a03586cac02ddebcd8f4f17b31f68779` |
| бинарник | `php/fagus/bin/fagus`, linux x86_64, sha256 `a8f51dca3c56307580c1b149c7ddc02657eff53386d942b743e33fefe248fe26` |
| сборка | `ubuntu:22.04`, Rust 1.99.1, `cargo build --release --locked -p fagus-cli` (`build.sh`) |
| требует | linux x86_64, glibc ≥ 2.35 (Ubuntu 22.04 и новее), PHP ≥ 8.3 с `proc_open` |

## Что в пакете

- `php/fagus/src` — PHP-клиент upstream (`Fagus\Engine`, `Fagus\Document`, `Fagus\Pdf`, …) с патчем.
  Laravel-обвязки upstream (`Fagus\Laravel\*`) и Composer-плагина, который качает бинарник с GitHub, в
  пакете нет: тип пакета — `library`, бинарник уже внутри.
- `php/fagus/bin/fagus` — бинарник. `Fagus\Binary::locate()` находит его сам (`bin/` рядом с `src/`),
  путь в `new Engine()` передавать не нужно. Он же указан в `"bin"`: Composer при установке выставляет
  ему бит исполнения и кладёт прокси в `vendor/bin/fagus`.
- `LICENSE-MIT`, `LICENSE-APACHE`, `THIRD-PARTY-NOTICES` — лицензии upstream и крейтов, из которых
  собран бинарник.

## Что меняют патчи

### 0001 — вывод PNG

- **PNG вместо PDF.** `Document::png(float $dpi = 96.0)` — страницы рисуются растеризатором движка
  (тем, что upstream использует для SVG-фильтров) на белом листе; `Pdf::images()` — по PNG на страницу,
  `Pdf::bytes()` при этом пуст. 96 dpi — один пиксель на CSS-пиксель. Вылеты под обрез и метки не
  рисуются, повёрнутые страницы рисуются прямо.
- **Протокол воркера:** поле запроса `png` (dpi); ответ `P` с `png: true` и блобом на страницу. Если
  бинарник поле не понял и вернул PDF, клиент бросает `EngineException::withoutPng()`.
- **CLI:** `fagus render --png <dpi>` (пишет первую страницу: песочница не даёт создавать файлы после
  старта) и `--stylesheet <file>` (повторяемый).
- **`composer.json` upstream:** убран `"conflict": {"laravel/framework": "<13.0"}` — в нём не было
  технической причины. В этом пакете Laravel-обвязки нет, так что конфликт его не касается.

### 0002 — обрезка по высоте, 1 бит, первая страница (1.1.1-p2)

Для этикеток термопринтера: готовый PNG без доводки в Imagick.

- **`Document::png(float $dpi = 96.0, ?int $height = null, bool $monochrome = false, bool $firstPageOnly = false)`**,
  без новых аргументов — как в 0001.
- `$height` — рисуются только верхние `$height` строк точек каждой страницы. Страница сохраняет свой размер для
  вёрстки: на странице выше изображения строка, вылезшая за его край, обрезается, а не уходит на следующую
  страницу. Нижняя часть страницы не растеризуется вовсе.
- `$monochrome` — 1 бит на точку (оттенки серого, 1 — белый) вместо 8-битного RGB. Порог — арифметика
  ImageMagick 6 Q16 (`-colorspace Gray -threshold 50%`): Rec. 709 по sRGB без линеаризации, `round(luma × 257)`,
  белый — больше 32767; сверено с ImageMagick 6.9.11 на всех 2²⁴ цветах. Строки без фильтра, биты добивки строки
  до байта — белые: распакованные данные `IDAT` — сам битмап, по байту 0 перед строкой. Сжатие — zlib уровня по
  умолчанию (`Compression::Balanced`): быстрый deflate `Compression::Fast` настроен на 8-битные данные и на
  1-битных этикетках давал файл в разы больше.
- `$firstPageOnly` — растеризуется только первая страница.
- **Протокол воркера:** поля запроса `pngHeight`, `pngMonochrome`, `pngFirstPageOnly` рядом с `png`.
- **CLI:** `--png-height <PIXELS>` и `--png-monochrome` к `--png`; CLI и так пишет первую страницу и теперь рисует
  только её.
- В Rust: `fagus::PngOptions` и `Document::png_options()`; `Document::png(dpi)` — то же с опциями по умолчанию.

Изменённые файлы upstream (Apache-2.0, §4(b)), патч 0001:

```
composer.json                               |   3 -
crates/fagus-cli/src/main.rs                |  25 +++++-
crates/fagus-cli/src/request.rs             |  15 +++-
crates/fagus-cli/src/worker.rs              |  27 ++++++-
crates/fagus-pdf/src/lib.rs                 |   3 +
crates/fagus-pdf/src/png.rs                 | 116 ++++++++++++++++++++++++++++ (новый)
crates/fagus/src/lib.rs                     |  43 +++++++++++
php/fagus/src/Document.php                  |  23 ++++++
php/fagus/src/Engine.php                    |   7 +-
php/fagus/src/Exception/EngineException.php |   5 ++
php/fagus/src/Pdf.php                       |  16 +++-
php/laravel/src/PendingPdf.php              |   5 ++
```

Патч 0002:

```
crates/fagus-cli/src/main.rs    |  18 ++-
crates/fagus-cli/src/request.rs |  16 ++-
crates/fagus-cli/src/worker.rs  |  18 +++
crates/fagus-pdf/src/png.rs     | 263 +++++++++++++++++++++++++++++++++++-----
crates/fagus/src/lib.rs         |  22 ++--
php/fagus/src/Document.php      |  32 ++++-
php/laravel/src/PendingPdf.php  |   4 +-
```

## Использование

```php
use Fagus\Document;
use Fagus\Engine;

$engine = new Engine(systemFonts: true); // воркер живёт, пока живёт $engine

$png = Document::html($html)
    ->stylesheet('@page { size: 464px 320px; margin: 0 }')
    ->png(96)
    ->render($engine)
    ->images()[0];

// Этикетка термопринтера: страница вдвое выше, растр — её верх, 1 бит.
$label = Document::html($html)
    ->stylesheet('@page { size: 464px 640px; margin: 0 }')
    ->png(96, height: 320, monochrome: true, firstPageOnly: true)
    ->render($engine)
    ->images()[0];

$pdf = Document::html($html)->render($engine)->bytes();
```

`systemFonts: true` — шрифты через fontconfig образа, те же, что видит wkhtmltopdf; без него fagus берёт
только `@font-face` документа и свой Inter.

## Пересборка и обновление

```bash
./build.sh
```

Скрипт клонирует upstream на `UPSTREAM_TAG`, накладывает `patches/*.patch`, собирает бинарник в
`ubuntu:22.04`, проверяет, что тот требует glibc не новее 2.35, и раскладывает пакет. Нужен только
Docker. Сборка воспроизводима: тот же тег, патч и тулчейн дают тот же sha256.

Новая версия upstream: поменять `UPSTREAM_TAG` в `build.sh`, перенести патч (`git apply` на новый тег,
поправить, `git diff` в `patches/`), запустить `build.sh`, обновить таблицу выше, поставить тег
`v<upstream>-p<номер>` (например, `v1.1.1-p1`) и в проекте `composer update mpfit/fagus`.

### Почему ubuntu:22.04

Бинарник связан с glibc динамически, а glibc совместима только назад: собранное на новой glibc не
запускается на старой (`version 'GLIBC_2.36' not found`). Образ `docker/php` проекта — Ubuntu 22.04 с
glibc 2.35; сборка на нём гарантирует, что бинарник не потребует ничего новее. Сейчас самое новое,
что он требует, — `hypotf@GLIBC_2.35`; на Ubuntu 20.04 (2.31) он не стартует.
