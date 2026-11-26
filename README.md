# mpfit/fagus

Composer-пакет с [fagus](https://github.com/nforst/fagus) — движком HTML и CSS → PDF без браузера —
и нашим патчем, который добавляет вывод страниц в PNG. Устроен как `h4cc/wkhtmltopdf-amd64`: готовый
бинарник лежит в пакете, Composer ставит его в `vendor/` и делает исполняемым.

| | |
|---|---|
| upstream | `nforst/fagus` **v1.1.1**, коммит `cd3a67467d7600c141b21f94c507c0e94c899dcb` |
| патч | `patches/0001-png-output-and-laravel-10.patch`, sha256 `17a68284b1fdf3bbb2d28496399fbdceab63aad640faeff5bf41a550c2ec33a1` |
| бинарник | `php/fagus/bin/fagus`, linux x86_64, sha256 `c4aa9d53f7e670adee3e2299cf0c963364c391991fb840569e17c055fc372102` |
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

## Что меняет патч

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

Изменённые файлы upstream (Apache-2.0, §4(b)):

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
