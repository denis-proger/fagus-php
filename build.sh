#!/usr/bin/env bash
# Собирает содержимое пакета mpfit/fagus из upstream nforst/fagus и патчей из patches/:
#   1. клонирует UPSTREAM_REPO на тег UPSTREAM_TAG во временную папку и накладывает patches/*.patch;
#   2. собирает fagus-cli в ubuntu:22.04 — там glibc 2.35, как в образе docker/php проекта, поэтому
#      бинарник не может потребовать glibc новее (glibc совместима только назад);
#   3. проверяет, что бинарник требует glibc не новее MAX_GLIBC, и запускает его там же;
#   4. кладёт бинарник в php/fagus/bin/fagus, PHP-клиент — в php/fagus/src, лицензии и
#      THIRD-PARTY-NOTICES — в корень, и печатает sha256 бинарника для README.
#
# Нужен только Docker. Тулчейн Rust и крейты кэшируются в томах fagus-u2204-rustup и
# fagus-u2204-cargo: первый запуск ~5 мин, повторный ~2 мин.
#
# Использование: ./build.sh
#   UPSTREAM_REPO=/путь/к/локальному/клону ./build.sh   — собрать без сети до GitHub
set -euo pipefail

UPSTREAM_REPO=${UPSTREAM_REPO:-https://github.com/nforst/fagus}
UPSTREAM_TAG=v1.1.1
RUST_TOOLCHAIN=1.99.1
BUILD_IMAGE=ubuntu:22.04
MAX_GLIBC=2.35

root=$(cd "$(dirname "$0")" && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

echo "== upstream $UPSTREAM_REPO @ $UPSTREAM_TAG"
git clone -q --no-checkout "$UPSTREAM_REPO" "$work/fagus"
git -C "$work/fagus" -c advice.detachedHead=false checkout -q "$UPSTREAM_TAG"
echo "   commit $(git -C "$work/fagus" rev-parse HEAD)"
for patch in "$root"/patches/*.patch; do
    echo "== патч $(basename "$patch")"
    git -C "$work/fagus" apply "$patch"
done

echo "== сборка в $BUILD_IMAGE, Rust $RUST_TOOLCHAIN"
docker run --rm \
    -v "$work/fagus":/src \
    -v fagus-u2204-rustup:/root/.rustup \
    -v fagus-u2204-cargo:/root/.cargo \
    -e RUST_TOOLCHAIN="$RUST_TOOLCHAIN" \
    -e MAX_GLIBC="$MAX_GLIBC" \
    -e HOST_UID="$(id -u)" \
    -e HOST_GID="$(id -g)" \
    -w /src \
    "$BUILD_IMAGE" bash -euc '
        export DEBIAN_FRONTEND=noninteractive
        apt-get update -qq
        apt-get install -y -qq --no-install-recommends ca-certificates curl gcc libc6-dev binutils >/dev/null
        if [ ! -x /root/.cargo/bin/rustup ]; then
            cd /tmp
            curl -fsSLo rustup-init https://static.rust-lang.org/rustup/dist/x86_64-unknown-linux-gnu/rustup-init
            curl -fsSLo rustup-init.sha256 https://static.rust-lang.org/rustup/dist/x86_64-unknown-linux-gnu/rustup-init.sha256
            echo "$(cut -d" " -f1 rustup-init.sha256)  rustup-init" | sha256sum -c -
            chmod +x rustup-init
            ./rustup-init -y --profile minimal --default-toolchain none --no-modify-path
            cd /src
        fi
        export PATH=/root/.cargo/bin:$PATH
        rustup toolchain install "$RUST_TOOLCHAIN" --profile minimal >/dev/null 2>&1
        RUSTUP_TOOLCHAIN="$RUST_TOOLCHAIN" CARGO_TARGET_DIR=/src/target/ubuntu-22.04 \
            cargo build --release --locked -p fagus-cli 2>&1 | grep -E "^(error|warning: unused)|Finished" || true
        binary=/src/target/ubuntu-22.04/release/fagus
        test -x "$binary"
        required=$(objdump -T "$binary" | grep -o "GLIBC_[0-9.]*" | sed "s/GLIBC_//" | sort -V | tail -1)
        echo "   glibc: требуется $required, допустимо $MAX_GLIBC"
        if [ "$(printf "%s\n%s\n" "$required" "$MAX_GLIBC" | sort -V | tail -1)" != "$MAX_GLIBC" ]; then
            echo "   бинарник требует glibc новее $MAX_GLIBC" >&2
            exit 1
        fi
        echo "   $("$binary" --version) запускается в '"$BUILD_IMAGE"'"
        chown -R "$HOST_UID:$HOST_GID" /src/target
    '

echo "== раскладка пакета"
rm -rf "$root/php/fagus/src"
mkdir -p "$root/php/fagus/bin"
cp -R "$work/fagus/php/fagus/src" "$root/php/fagus/src"
install -m 755 "$work/fagus/target/ubuntu-22.04/release/fagus" "$root/php/fagus/bin/fagus"
cp "$work/fagus/LICENSE-MIT" "$work/fagus/LICENSE-APACHE" "$work/fagus/THIRD-PARTY-NOTICES" "$root/"
echo "   sha256 $(sha256sum "$root/php/fagus/bin/fagus" | cut -d" " -f1)  php/fagus/bin/fagus"
