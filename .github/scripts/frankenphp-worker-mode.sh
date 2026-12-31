#!/usr/bin/env bash
# CI helper for the FrankenPHP worker mode integration row.
#
# Source this file (or call it as a script) from the integration scripts:
#   source "$MAGENTO_ROOT/ci-module/.github/scripts/frankenphp-worker-mode.sh"
# and use:
#   frankenphp_worker_mode_install_packages  (run-magento-integration.sh)
#   frankenphp_worker_mode_start             (collect-samples.sh, run-benchmark.sh)
#   frankenphp_worker_mode_restart           (benchmark --worker-mode restart command)
#   frankenphp_worker_mode_stop              (run-benchmark.sh exit trap)
set -Eeuo pipefail

FRANKENPHP_WORKER_MODE_VERSION=${FRANKENPHP_WORKER_MODE_VERSION:-1.13.6}
FRANKENPHP_WORKER_MODE_BASE_URL="https://github.com/php/frankenphp/releases/download/v${FRANKENPHP_WORKER_MODE_VERSION}"
MAGENTO_ROOT=${MAGENTO_ROOT:-${RUNNER_TEMP:-${TMPDIR:-/tmp}}/magento}
MAGENTO_WEB_PORT=${MAGENTO_WEB_PORT:-8080}
FRANKENPHP_WORKER_MODE_SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)
FRANKENPHP_WORKER_MODE_CADDYFILE="$FRANKENPHP_WORKER_MODE_SCRIPT_DIR/frankenphp/Caddyfile"
FRANKENPHP_WORKER_MODE_RUNTIME_DIR="${RUNNER_TEMP:-${TMPDIR:-/tmp}}/m2energetic-ci/frankenphp"
FRANKENPHP_WORKER_MODE_PID_FILE="$MAGENTO_ROOT/var/energetic/ci-frankenphp.pid"
FRANKENPHP_WORKER_MODE_LOG="$MAGENTO_ROOT/var/log/energetic-ci-frankenphp.log"

frankenphp_worker_mode_binary_asset() {
    case "$(uname -s):$(uname -m)" in
        Linux:x86_64)
            printf '%s %s\n' frankenphp-linux-x86_64 f0639ab1cdb0dd8c311c1d37b3278952b3c2b328106e09672b23f344f01d110a
            ;;
        Linux:aarch64|Linux:arm64)
            printf '%s %s\n' frankenphp-linux-aarch64 6c73e46cd3475098f93d9f1565e1867fe8d034e688c463d0f6d869401521fd1c
            ;;
        *)
            printf 'Unsupported FrankenPHP worker mode platform: %s/%s\n' "$(uname -s)" "$(uname -m)" >&2
            return 1
            ;;
    esac
}

frankenphp_worker_mode_binary_path() {
    printf '%s/frankenphp-%s/frankenphp\n' "$FRANKENPHP_WORKER_MODE_RUNTIME_DIR" "$FRANKENPHP_WORKER_MODE_VERSION"
}

frankenphp_worker_mode_install_binary() {
    local binary asset checksum directory archive
    binary=$(frankenphp_worker_mode_binary_path)
    if [[ -x "$binary" ]]; then
        printf 'FrankenPHP %s binary is already installed: %s\n' "$FRANKENPHP_WORKER_MODE_VERSION" "$binary"
        return 0
    fi
    read -r asset checksum < <(frankenphp_worker_mode_binary_asset)
    directory=$(dirname "$binary")
    archive="$directory/$asset"
    mkdir -p "$directory"
    printf 'Downloading FrankenPHP %s (%s)\n' "$FRANKENPHP_WORKER_MODE_VERSION" "$asset"
    curl --fail --location --retry 3 --retry-delay 2 \
        "$FRANKENPHP_WORKER_MODE_BASE_URL/$asset" \
        --output "$archive"
    printf '%s  %s\n' "$checksum" "$archive" | sha256sum --check
    mv "$archive" "$binary"
    chmod +x "$binary"
    "$binary" version
}

frankenphp_worker_mode_pid() {
    local pid
    [[ -s "$FRANKENPHP_WORKER_MODE_PID_FILE" ]] || return 1
    pid=$(tr -d '\r\n' < "$FRANKENPHP_WORKER_MODE_PID_FILE")
    [[ "$pid" =~ ^[1-9][0-9]*$ ]] || return 1
    printf '%s\n' "$pid"
}

frankenphp_worker_mode_process_alive() {
    local pid state
    pid=$(frankenphp_worker_mode_pid) || return 1
    kill -0 "$pid" 2>/dev/null || return 1
    # A reparented FrankenPHP process stays a zombie until PID 1 reaps it, and
    # kill -0 succeeds on zombies. Treat Z/X as dead so stop() does not spin.
    if [[ -r "/proc/$pid/stat" ]]; then
        state=$(awk '{print $3}' "/proc/$pid/stat" 2>/dev/null || true)
        case "$state" in
            Z|X)
                return 1
                ;;
        esac
    fi
    return 0
}

frankenphp_worker_mode_is_running() {
    local pid
    pid=$(frankenphp_worker_mode_pid) || return 1
    frankenphp_worker_mode_process_alive || return 1
    [[ -r "/proc/$pid/cmdline" ]] || return 1
    tr '\0' ' ' < "/proc/$pid/cmdline" | grep -Fq 'frankenphp'
}

frankenphp_worker_mode_wait() {
    local timeout=${1:-60}
    local attempt
    local status
    for ((attempt = 0; attempt < timeout; attempt++)); do
        status=$(curl --silent --output /dev/null --max-time 3 \
            --write-out '%{http_code}' "http://127.0.0.1:$MAGENTO_WEB_PORT/" 2>/dev/null || true)
        if [[ "$status" == 200 ]]; then
            printf 'FrankenPHP worker mode is ready on 127.0.0.1:%s\n' "$MAGENTO_WEB_PORT"
            return 0
        fi
        # Only the process liveness is decisive here: right after spawning, the
        # subshell may not have exec'd the binary yet, so its cmdline can still
        # read "bash" for a moment.
        if ! frankenphp_worker_mode_process_alive; then
            printf 'FrankenPHP worker mode exited before becoming ready.\n' >&2
            frankenphp_worker_mode_diagnostics >&2
            cat "$FRANKENPHP_WORKER_MODE_LOG" >&2 2>/dev/null || true
            return 1
        fi
        sleep 1
    done
    printf 'FrankenPHP worker mode did not return HTTP 200 within %s seconds (last status %s).\n' \
        "$timeout" "${status:-none}" >&2
    frankenphp_worker_mode_diagnostics >&2
    cat "$FRANKENPHP_WORKER_MODE_LOG" >&2 2>/dev/null || true
    return 1
}

frankenphp_worker_mode_diagnostics() {
    local pid
    printf 'FrankenPHP worker mode diagnostics: pid file %s -> %s\n' \
        "$FRANKENPHP_WORKER_MODE_PID_FILE" \
        "$(frankenphp_worker_mode_pid || printf 'missing')"
    pid=$(frankenphp_worker_mode_pid || true)
    if [[ -n "$pid" ]]; then
        ps -o pid,ppid,stat,etime,cmd -p "$pid" 2>/dev/null || true
    fi
    ps -eo pid,ppid,stat,etime,cmd 2>/dev/null | grep -F 'frankenphp' | grep -Fv grep || true
}

frankenphp_worker_mode_start() {
    local binary
    if frankenphp_worker_mode_is_running; then
        frankenphp_worker_mode_wait 60
        return 0
    fi
    frankenphp_worker_mode_install_binary
    binary=$(frankenphp_worker_mode_binary_path)
    mkdir -p "$MAGENTO_ROOT/var/energetic" "$MAGENTO_ROOT/var/log"
    rm -f "$FRANKENPHP_WORKER_MODE_PID_FILE"
    (
        cd "$MAGENTO_ROOT"
        export MAGENTO_ROOT MAGENTO_WEB_PORT FRANKENPHP_WORKER_ENABLE=1
        exec "$binary" run \
            --config "$FRANKENPHP_WORKER_MODE_CADDYFILE" \
            --adapter caddyfile
    ) >> "$FRANKENPHP_WORKER_MODE_LOG" 2>&1 &
    printf '%s\n' "$!" > "$FRANKENPHP_WORKER_MODE_PID_FILE"
    frankenphp_worker_mode_wait 60
}

frankenphp_worker_mode_stop() {
    local pid attempt
    if [[ ! -s "$FRANKENPHP_WORKER_MODE_PID_FILE" ]]; then
        return 0
    fi
    pid=$(tr -d '\r\n' < "$FRANKENPHP_WORKER_MODE_PID_FILE")
    if [[ "$pid" =~ ^[1-9][0-9]*$ ]] && frankenphp_worker_mode_process_alive; then
        kill -TERM "$pid" 2>/dev/null || true
        for attempt in {1..30}; do
            frankenphp_worker_mode_process_alive || break
            sleep 0.2
        done
        if frankenphp_worker_mode_process_alive; then
            kill -KILL "$pid" 2>/dev/null || true
        fi
        wait "$pid" 2>/dev/null || true
    fi
    rm -f "$FRANKENPHP_WORKER_MODE_PID_FILE"
}

frankenphp_worker_mode_restart() {
    frankenphp_worker_mode_stop
    frankenphp_worker_mode_start
}

frankenphp_worker_mode_install_packages() {
    local source_root=${WORKER_MODE_SOURCE_ROOT:?WORKER_MODE_SOURCE_ROOT must point at the worker mode fork checkouts}
    local application_source="$source_root/opengento-application"
    local frankenphp_base_source="$source_root/opengento-franken-php-base"
    local worker_mode_source="$source_root/mage-os-module-worker-mode"
    local directory

    for directory in "$application_source" "$frankenphp_base_source" "$worker_mode_source"; do
        [[ -f "$directory/composer.json" ]] || {
            printf 'Worker mode fork checkout is missing: %s\n' "$directory" >&2
            return 1
        }
    done

    printf '\n[%s] Adding the worker mode fork checkouts to Magento Composer\n' "$(date -u '+%Y-%m-%dT%H:%M:%SZ')"
    (
        cd "$MAGENTO_ROOT"
        composer config allow-plugins.opengento/magento2-frankenphp-plugin true
        # The FrankenPHP base deploys pub/index.php over the Magento entrypoint, which the
        # Magento composer installer only allows when magento-force is set.
        composer config extra.magento-force override
        composer config repositories.opengento-application \
            "{\"type\":\"path\",\"url\":\"$application_source\",\"options\":{\"symlink\":true,\"versions\":{\"opengento/module-application\":\"0.14.0\"}}}" --json
        composer config repositories.opengento-franken-php-base \
            "{\"type\":\"path\",\"url\":\"$frankenphp_base_source\",\"options\":{\"symlink\":true,\"versions\":{\"opengento/magento2-frankenphp-base\":\"0.10.1\"}}}" --json
        composer config repositories.mage-os-module-worker-mode \
            "{\"type\":\"path\",\"url\":\"$worker_mode_source\",\"options\":{\"symlink\":true,\"versions\":{\"mage-os/module-worker-mode\":\"1.999.0\"}}}" --json
        composer require --no-interaction --no-progress --prefer-dist \
            'opengento/magento2-frankenphp-base:^0.10.1' \
            'mage-os/module-worker-mode:^1.0'
        # The FrankenPHP composer plugin may be installed during the require run; a
        # follow-up install lets its POST_INSTALL_CMD deploy the pub/ entrypoints.
        composer install --no-interaction --no-progress --prefer-dist
    )

    for directory in \
        "$MAGENTO_ROOT/vendor/opengento/module-application" \
        "$MAGENTO_ROOT/vendor/opengento/magento2-frankenphp-base" \
        "$MAGENTO_ROOT/vendor/mage-os/module-worker-mode"; do
        [[ -L "$directory" ]] || {
            printf 'Composer did not create the expected worker mode path-repository symlink: %s\n' "$directory" >&2
            return 1
        }
    done
    [[ "$(cd "$MAGENTO_ROOT/vendor/opengento/module-application" && pwd -P)" == "$(cd "$application_source" && pwd -P)" ]] || {
        printf 'Composer resolved opengento/module-application to an unexpected source.\n' >&2
        return 1
    }
    [[ "$(cd "$MAGENTO_ROOT/vendor/opengento/magento2-frankenphp-base" && pwd -P)" == "$(cd "$frankenphp_base_source" && pwd -P)" ]] || {
        printf 'Composer resolved opengento/magento2-frankenphp-base to an unexpected source.\n' >&2
        return 1
    }
    [[ "$(cd "$MAGENTO_ROOT/vendor/mage-os/module-worker-mode" && pwd -P)" == "$(cd "$worker_mode_source" && pwd -P)" ]] || {
        printf 'Composer resolved mage-os/module-worker-mode to an unexpected source.\n' >&2
        return 1
    }

    printf '\n[%s] Enabling the worker mode modules and deploying the FrankenPHP entrypoints\n' "$(date -u '+%Y-%m-%dT%H:%M:%SZ')"
    (
        cd "$MAGENTO_ROOT"
        php bin/magento module:enable Opengento_Application MageOS_WorkerMode
        php bin/magento setup:upgrade --no-interaction
        php bin/magento module:status --enabled | grep -Fx 'Opengento_Application'
        php bin/magento module:status --enabled | grep -Fx 'MageOS_WorkerMode'
    )

    for entrypoint in worker.php index.php static.php get.php; do
        [[ -s "$MAGENTO_ROOT/pub/$entrypoint" ]] || {
            printf 'The FrankenPHP base did not deploy pub/%s\n' "$entrypoint" >&2
            return 1
        }
    done
    grep -Fq 'frankenphp_handle_request' "$MAGENTO_ROOT/pub/worker.php" || {
        printf 'pub/worker.php is not the FrankenPHP worker entrypoint.\n' >&2
        return 1
    }
    grep -Fq 'Opengento\Application\Kernel' "$MAGENTO_ROOT/pub/worker.php" || {
        printf 'pub/worker.php does not use the forked Opengento Application Kernel.\n' >&2
        return 1
    }
}

if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
    case "${1:-}" in
        start) frankenphp_worker_mode_start ;;
        stop) frankenphp_worker_mode_stop ;;
        restart) frankenphp_worker_mode_restart ;;
        wait) frankenphp_worker_mode_wait "${2:-60}" ;;
        install-binary) frankenphp_worker_mode_install_binary ;;
        install-packages) frankenphp_worker_mode_install_packages ;;
        *)
            printf 'Usage: %s <start|stop|restart|wait [seconds]|install-binary|install-packages>\n' "$0" >&2
            exit 2
            ;;
    esac
fi
