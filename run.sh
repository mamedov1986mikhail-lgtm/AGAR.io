#!/usr/bin/env bash
# Сборка и запуск AGAR.io на Ubuntu.
# Положите этот файл в корень проекта, рядом с CMakeLists.txt.
set -euo pipefail

TCP_PORT="${TCP_PORT:-7777}"
UDP_PORT="${UDP_PORT:-7778}"
SERVER_PID=""

usage() {
    cat <<EOF
Использование:
  ./run.sh server              собрать и запустить сервер
  ./run.sh client              собрать и запустить клиент (адрес из player.cfg или меню)
  ./run.sh client IP[:ПОРТ]    клиент с указанным адресом сервера
  ./run.sh both                сервер и клиент на этом ПК
  ./run.sh build               только собрать проект

Другие порты сервера:
  TCP_PORT=9000 UDP_PORT=9001 ./run.sh server
EOF
}

die() {
    echo "Ошибка: $*" >&2
    exit 1
}

# build [цель CMake]; без цели собирается всё.
build() {
    command -v cmake >/dev/null 2>&1 ||
        die "не найден cmake. Установите: sudo apt install build-essential cmake"
    cmake -S . -B build -DCMAKE_BUILD_TYPE=Release
    if [[ $# -gt 0 ]]; then
        cmake --build build --target "$1" -j "$(nproc)"
    else
        cmake --build build -j "$(nproc)"
    fi
}

check_display() {
    [[ -n "${DISPLAY:-}${WAYLAND_DISPLAY:-}" ]] ||
        die "нет графической среды. Запустите клиент в терминале на рабочем столе."
}

server_args() {
    SERVER_ARGS=(--tcp "$TCP_PORT" --udp "$UDP_PORT" --records records.txt)
}

stop_server() {
    if [[ -n "$SERVER_PID" ]] && kill -0 "$SERVER_PID" 2>/dev/null; then
        kill "$SERVER_PID" 2>/dev/null || true
        wait "$SERVER_PID" 2>/dev/null || true
        echo "Сервер остановлен."
    fi
}

# Все пути считаются от папки скрипта, откуда бы его ни запустили.
cd "$(dirname "$(readlink -f "$0")")"

MODE="${1:-help}"

case "$MODE" in
    help | -h | --help)
        usage
        exit 0
        ;;
    server | client | both | build) ;;
    *)
        usage
        exit 1
        ;;
esac

[[ -f CMakeLists.txt ]] || die "рядом со скриптом нет CMakeLists.txt"

case "$MODE" in
    build)
        build
        ;;
    server)
        build agar_server
        server_args
        echo "IP-адреса этого ПК: $(hostname -I 2>/dev/null || echo 'не определены')"
        echo "Порты: TCP $TCP_PORT, UDP $UDP_PORT. Остановка: Ctrl+C."
        exec ./build/agar_server "${SERVER_ARGS[@]}"
        ;;
    client)
        check_display
        build agar_client
        if [[ -n "${2:-}" ]]; then
            exec ./build/agar_client "$2"
        fi
        exec ./build/agar_client
        ;;
    both)
        check_display
        build agar_server
        build agar_client
        server_args
        trap stop_server EXIT
        trap 'exit 130' INT
        trap 'exit 143' TERM
        ./build/agar_server "${SERVER_ARGS[@]}" >server.log 2>&1 &
        SERVER_PID=$!
        sleep 1
        if ! kill -0 "$SERVER_PID" 2>/dev/null; then
            cat server.log >&2
            die "сервер не запустился (возможно, порт уже занят)"
        fi
        echo "Сервер запущен, журнал: server.log"
        ./build/agar_client "127.0.0.1:$TCP_PORT"
        ;;
esac
