<p align="center">
  <img src="assets/banner.jpg" alt="Rill — x86_64 · zero-libc · self-hosting" width="100%" />
</p>

<p align="center">
  <a href="README.md">English</a> · <b>Русский</b>
</p>

# Rill

Компактный самособираемый скриптовый и системный язык для Linux `x86_64` без зависимостей от `libc`.

- **Интерпретатор на 23 КБ** (`bin/rill`, 23 688 Б): чистый ассемблер `x86_64` (`src/*.s`), прямые `syscall`, статический `-nostdlib` ELF.
- **Самособираемый компилятор** (`compiler.rill`): компилирует `.rill` в автономные ELF-бинарники `x86_64` без `libc` через `as` + `ld`, проходит побитовую тройную пересборку.
- **Безопасные команды и пайплайны**: `$ cmd $var | cmd2` запускается напрямую через `fork` + `pipe` + `execve` (без `/bin/sh -c`) с остановкой при ошибке.

![Rill Syntax Preview](assets/syntax-preview.svg)

## Бенчмарки (время / пиковая память)

Медиана по 3 запускам на Linux `x86_64` (`scripts/eval_bench.py`); пиковый RSS каждого процесса замерялся через `/usr/bin/time -f "%M"`. Все результаты полностью совпадают с `gcc -O2`.

| Задача | **Rill** (`rillc`) | C (`gcc -O0`) | C (`gcc -O2`) | C++ (`g++ -O2`) | Python 3 | Bash |
| :--- | ---: | ---: | ---: | ---: | ---: | ---: |
| **`01_fib36`** | **`89.7 ms` / `392 KiB`** | `136.6 ms` / `1,764 KiB` | `35.5 ms` / `1,828 KiB` | `35.6 ms` / `3,876 KiB` | `3,157.0 ms` / `9,944 KiB` | `>2s` |
| **`02_sieve`** | **`5.6 ms` / `3,584 KiB`** | `4.2 ms` / `3,236 KiB` | `3.6 ms` / `3,172 KiB` | `4.3 ms` / `5,324 KiB` | `63.3 ms` / `11,352 KiB` | `>2s` |
| **`03_quicksort`** | **`3.4 ms` / `392 KiB`** | `4.3 ms` / `1,956 KiB` | `3.2 ms` / `1,908 KiB` | `4.3 ms` / `4,128 KiB` | `69.2 ms` / `10,480 KiB` | `>2s` |
| **`04_knapsack_dp`** | **`0.9 ms` / `392 KiB`** | `1.5 ms` / `1,764 KiB` | `1.1 ms` / `1,764 KiB` | `2.3 ms` / `4,104 KiB` | `37.6 ms` / `10,072 KiB` | `998.1 ms` / `3,728 KiB` |
| **`05_collatz_max`** | **`32.2 ms` / `392 KiB`** | `54.0 ms` / `1,828 KiB` | `18.7 ms` / `1,760 KiB` | `20.6 ms` / `3,864 KiB` | `1,174.2 ms` / `10,008 KiB` | `>2s` |

- **Итог (геометрическое среднее по 5 задачам)**: **`1.32x`** быстрее `gcc -O0` (`1.53x` на 3 скрытых проверочных задачах), **`26.3x`** быстрее Python 3, **`0.71x`** от скорости `gcc -O2`.
- **Размеры бинарников**: скомпилированные бенчмарки на Rill занимают **`10.7–11.4 KB`** (против `12.6–13.4 KB` у C/C++), `bin/rill` — **`23.1 KB`**, `bin/rillc_v2` — **`211.6 KB`**.

## Быстрый старт

**Требования:** Linux `x86_64` с GNU `as` и `ld`.

```bash
./scripts/build.sh                                # собрать bin/rill (23 КБ)
./bin/rill check examples/factorial_list.rill     # статическая проверка (без запуска)
./bin/rill run examples/hello_pipe.rill           # запуск через интерпретатор
./bin/rill run compiler.rill examples/fib35.rill /tmp/fib35 && /tmp/fib35
```

<details>
<summary>Проверка самосборки (тройная пересборка до неподвижной точки)</summary>

```bash
./bin/rill run compiler.rill compiler.rill bin/rillc_v1
./bin/rillc_v1 compiler.rill bin/rillc_v2
./bin/rillc_v2 compiler.rill bin/rillc_v3
sha256sum bin/rillc_v1 bin/rillc_v2 bin/rillc_v3
# bfd46bf13f845e979273fa7183f70deb4907ff0a7da6e57b5e52962dff352c35  (все 3 идентичны)
```

</details>

## Примечания и поддержка редакторов

- **Модель памяти**: линейная арена на 256 MiB с выделением страниц по требованию (без GC и `free`). Вычислительные программы держатся на уровне `392 KiB` пикового RSS, а задачи с активной работой со строками — например, самосборка `compiler.rill` — доходят до `36.0 MiB`.
- **Платформа и возможности**: только Linux `x86_64`; типы `int64`, `string` и `list` ([docs/SPEC.md](docs/SPEC.md)); `compiler.rill` использует фиксированные временные пути `/tmp/rillc_tmp.{s,o}` (без поддержки параллельной компиляции).
- **Подсветка синтаксиса**: грамматика TextMate в [editors/vscode/rill.tmLanguage.json](editors/vscode/rill.tmLanguage.json); `.gitattributes` сопоставляет `*.rill` для отображения на GitHub.

## Лицензия

[MIT](LICENSE)
