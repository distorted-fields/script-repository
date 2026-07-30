#!/usr/bin/env bash
# =============================================================
# Purpose: 
# Run this script from NinjaOne. It installs a LaunchDaemon that:
# 1. On first run, waits for MDM profiles and the old NinjaOne agent to be
#    removed, then reinstalls target NinjaOne agent from PKG_URL.
# 2. On later hourly runs, checks MDM enrollment and runs profiles renew only
#    while MDM is still absent.
# 3. Removes itself after MDM enrollment is detected.
# =============================================================
set -u
# =============================================================

# Variables
# =============================================================
PKG_URL=""
RERUN_INTERVAL_MINUTES=60
# =============================================================

LAUNCHD_LABEL="com.weylandcorp-migration-assistant"
CACHE_DIR="/usr/local/weylandcorp"
WORKER_SCRIPT="${CACHE_DIR}/weylandcorp-migration-assistant.sh"
PKG_URL_FILE="${CACHE_DIR}/pkg-url.txt"
LAUNCHD_PLIST="/Library/LaunchDaemons/${LAUNCHD_LABEL}.plist"
LOG_FILE="/var/log/weylandcorp-migration-assistant-bootstrap.log"
LAUNCHD_STDOUT_LOG="/var/log/weylandcorp-migration-assistant.launchd.out"
LAUNCHD_STDERR_LOG="/var/log/weylandcorp-migration-assistant.launchd.err"
LAUNCHD_START_INTERVAL_SECONDS=""

log() {
    local message="$1"
    local timestamp

    timestamp="$(/bin/date '+%Y-%m-%d %H:%M:%S')"
    /bin/echo "${timestamp} ${message}"
    /bin/echo "${timestamp} ${message}" >> "${LOG_FILE}" 2>/dev/null || true
}

require_root() {
    if [[ "${EUID}" -ne 0 ]]; then
        log "This script must run as root. NinjaOne scripts normally run as root."
        exit 1
    fi
}

configure_start_interval() {
    if [[ ! "${RERUN_INTERVAL_MINUTES}" =~ ^[0-9]+$ ]] || (( 10#${RERUN_INTERVAL_MINUTES} < 1 )); then
        log "RERUN_INTERVAL_MINUTES must be a whole number greater than 0."
        exit 1
    fi

    LAUNCHD_START_INTERVAL_SECONDS=$((10#${RERUN_INTERVAL_MINUTES} * 60))
}

write_package_url_file() {
    /bin/mkdir -p "${CACHE_DIR}"
    /usr/bin/printf '%s\n' "${PKG_URL}" > "${PKG_URL_FILE}"
    /usr/sbin/chown root:wheel "${PKG_URL_FILE}"
    /bin/chmod 600 "${PKG_URL_FILE}"
}

write_worker_script() {
    /bin/mkdir -p "${CACHE_DIR}"

    /bin/cat > "${WORKER_SCRIPT}" <<'WORKER_EOF'
#!/bin/bash

# Worker for hourly MDM prompt after first-run NinjaOne reinstall.

set -u

WAIT_SECONDS=300
CHECK_INTERVAL=15
LOG_FILE="/var/log/weylandcorp-migration-assistant.log"
BOOTSTRAP_LOG_FILE="/var/log/weylandcorp-migration-assistant-bootstrap.log"
LAUNCHD_STDOUT_LOG="/var/log/weylandcorp-migration-assistant.launchd.out"
LAUNCHD_STDERR_LOG="/var/log/weylandcorp-migration-assistant.launchd.err"
WORK_DIR="/var/tmp/weylandcorp-migration-assistant"
LAUNCHD_LABEL="com.weylandcorp-migration-assistant"
LAUNCHD_PLIST="/Library/LaunchDaemons/${LAUNCHD_LABEL}.plist"
CACHE_DIR="/usr/local/weylandcorp"
PKG_URL_FILE="${CACHE_DIR}/pkg-url.txt"
FIRST_RUN_STATE_FILE="${CACHE_DIR}/first-run-complete"
NINJA_AGENT_DIR="/Applications/NinjaRMMAgent"
PKG_URL=""
PKG_PATH=""

log() {
    local message="$1"
    local timestamp

    timestamp="$(/bin/date '+%Y-%m-%d %H:%M:%S')"
    /bin/echo "${timestamp} ${message}"
    /bin/echo "${timestamp} ${message}" >> "${LOG_FILE}" 2>/dev/null || true
}

run_privileged() {
    if [[ "${EUID}" -eq 0 ]]; then
        "$@"
    else
        /usr/bin/sudo "$@"
    fi
}

configure_package() {
    local package_url_path
    local package_name

    if [[ -f "${PKG_URL_FILE}" ]]; then
        PKG_URL="$(/usr/bin/head -n 1 "${PKG_URL_FILE}" | /usr/bin/tr -d '\r\n')"
    fi

    if [[ -z "${PKG_URL}" ]]; then
        log "No package URL is configured."
        return 1
    fi

    package_url_path="${PKG_URL%%\?*}"
    package_name="${package_url_path##*/}"

    if [[ -z "${package_name}" ]]; then
        package_name="ninjaone-agent.pkg"
    fi

    PKG_PATH="${WORK_DIR}/${package_name}"
    return 0
}

cleanup_launchdaemon() {
    log "MDM enrollment detected. Removing LaunchDaemon and cached workflow files."

    if [[ "${EUID}" -eq 0 ]]; then
        /bin/rm -f "${FIRST_RUN_STATE_FILE}" "${PKG_URL_FILE}" >/dev/null 2>&1 || true
        /bin/rm -rf "${CACHE_DIR}" "${WORK_DIR}" >/dev/null 2>&1 || true
        /bin/rm -f "${LAUNCHD_PLIST}" "${LOG_FILE}" "${BOOTSTRAP_LOG_FILE}" "${LAUNCHD_STDOUT_LOG}" "${LAUNCHD_STDERR_LOG}" >/dev/null 2>&1 || true
        (
            /bin/sleep 2
            /bin/launchctl bootout "system/${LAUNCHD_LABEL}" >/dev/null 2>&1 || true
        ) &
    else
        /usr/bin/sudo /bin/rm -f "${FIRST_RUN_STATE_FILE}" "${PKG_URL_FILE}" >/dev/null 2>&1 || true
        /usr/bin/sudo /bin/rm -rf "${CACHE_DIR}" "${WORK_DIR}" >/dev/null 2>&1 || true
        /usr/bin/sudo /bin/rm -f "${LAUNCHD_PLIST}" "${LOG_FILE}" "${BOOTSTRAP_LOG_FILE}" "${LAUNCHD_STDOUT_LOG}" "${LAUNCHD_STDERR_LOG}" >/dev/null 2>&1 || true
        (
            /bin/sleep 2
            /usr/bin/sudo /bin/launchctl bootout "system/${LAUNCHD_LABEL}" >/dev/null 2>&1 || true
        ) &
    fi
}

profiles_list() {
    run_privileged /usr/bin/profiles list 2>/dev/null || true
}

profiles_list_has_output() {
    local output
    local compact_output

    output="$(profiles_list)"

    if /usr/bin/printf '%s\n' "${output}" | /usr/bin/grep -Eiq 'There are no configuration profiles|No configuration profiles'; then
        return 1
    fi

    compact_output="$(/usr/bin/printf '%s' "${output}" | /usr/bin/tr -d '[:space:]')"
    [[ -n "${compact_output}" ]]
}

mdm_enrollment_is_active() {
    local status_output

    status_output="$(run_privileged /usr/bin/profiles status -type enrollment 2>/dev/null || true)"

    /usr/bin/printf '%s\n' "${status_output}" | /usr/bin/grep -Eiq 'MDM enrollment:[[:space:]]*Yes'
}

wait_for_profiles_removed() {
    local elapsed=0

    while (( elapsed <= WAIT_SECONDS )); do
        if ! profiles_list_has_output; then
            log "No installed profiles detected."
            return 0
        fi

        log "Profiles still present; checking again in ${CHECK_INTERVAL} seconds."
        /bin/sleep "${CHECK_INTERVAL}"
        elapsed=$((elapsed + CHECK_INTERVAL))
    done

    log "Timed out after ${WAIT_SECONDS} seconds waiting for profiles to be removed."
    return 1
}

wait_for_ninja_agent_removed() {
    local elapsed=0

    while (( elapsed <= WAIT_SECONDS )); do
        if [[ ! -d "${NINJA_AGENT_DIR}" ]]; then
            log "NinjaOne agent directory is no longer present."
            return 0
        fi

        log "NinjaOne agent directory still present at ${NINJA_AGENT_DIR}; checking again in ${CHECK_INTERVAL} seconds."
        /bin/sleep "${CHECK_INTERVAL}"
        elapsed=$((elapsed + CHECK_INTERVAL))
    done

    log "Timed out after ${WAIT_SECONDS} seconds waiting for ${NINJA_AGENT_DIR} to be removed."
    return 1
}

install_ninja_package() {
    if ! configure_package; then
        return 1
    fi

    log "Downloading NinjaOne package."
    /bin/mkdir -p "${WORK_DIR}"

    if ! /usr/bin/curl --fail --location --silent --show-error --output "${PKG_PATH}" "${PKG_URL}"; then
        log "Failed to download NinjaOne package."
        return 1
    fi

    log "Installing NinjaOne package."
    if ! run_privileged /usr/sbin/installer -pkg "${PKG_PATH}" -target /; then
        log "NinjaOne package installation failed."
        return 1
    fi

    log "NinjaOne package installation completed."
    return 0
}

mark_first_run_complete() {
    /bin/mkdir -p "${CACHE_DIR}"
    /bin/date '+%Y-%m-%d %H:%M:%S' > "${FIRST_RUN_STATE_FILE}"
    run_privileged /usr/sbin/chown root:wheel "${FIRST_RUN_STATE_FILE}" 2>/dev/null || true
    run_privileged /bin/chmod 600 "${FIRST_RUN_STATE_FILE}" 2>/dev/null || true
}

run_first_pass() {
    log "First run: waiting for profile removal, agent removal, then reinstalling NinjaOne."

    if ! wait_for_profiles_removed; then
        exit 1
    fi

    if ! wait_for_ninja_agent_removed; then
        exit 1
    fi

    if ! install_ninja_package; then
        exit 1
    fi

    mark_first_run_complete
    log "First run complete. Running immediate MDM enrollment check."
    run_hourly_mdm_check
}

run_hourly_mdm_check() {
    log "Hourly run: checking MDM enrollment."

    if mdm_enrollment_is_active; then
        cleanup_launchdaemon
        exit 0
    fi

    log "MDM enrollment not detected. Running profiles renew -type enrollment."
    if ! run_privileged /usr/bin/profiles renew -type enrollment; then
        log "profiles renew -type enrollment failed."
        exit 1
    fi

    log "profiles renew -type enrollment completed."
    
    log "Waiting 60 seconds to see if user completes the enrollment prompt."
    /bin/sleep 60

    if mdm_enrollment_is_active; then
        cleanup_launchdaemon
        exit 0
    fi

    log "Waiting 60 more seconds to see if user completes the enrollment prompt."
    /bin/sleep 60

    if mdm_enrollment_is_active; then
        cleanup_launchdaemon
        exit 0
    fi

    log "MDM enrollment not detected after 120 seconds. Will check again on the next hourly run."
}

main() {
    if [[ ! -f "${FIRST_RUN_STATE_FILE}" ]]; then
        run_first_pass
        exit 0
    fi

    run_hourly_mdm_check
}

main "$@"
WORKER_EOF

    /usr/sbin/chown root:wheel "${WORKER_SCRIPT}"
    /bin/chmod 755 "${WORKER_SCRIPT}"
}

write_launchdaemon() {
    /bin/cat > "${LAUNCHD_PLIST}" <<PLIST_EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN"
  "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key>
  <string>${LAUNCHD_LABEL}</string>

  <key>ProgramArguments</key>
  <array>
    <string>${WORKER_SCRIPT}</string>
  </array>

  <key>RunAtLoad</key>
  <true/>

  <key>StartInterval</key>
  <integer>${LAUNCHD_START_INTERVAL_SECONDS}</integer>

  <key>StandardOutPath</key>
  <string>${LAUNCHD_STDOUT_LOG}</string>

  <key>StandardErrorPath</key>
  <string>${LAUNCHD_STDERR_LOG}</string>
</dict>
</plist>
PLIST_EOF

    /usr/sbin/chown root:wheel "${LAUNCHD_PLIST}"
    /bin/chmod 644 "${LAUNCHD_PLIST}"
}

start_launchdaemon() {
    /bin/launchctl bootout "system/${LAUNCHD_LABEL}" >/dev/null 2>&1 || true

    if ! /bin/launchctl bootstrap system "${LAUNCHD_PLIST}"; then
        log "Failed to bootstrap ${LAUNCHD_LABEL}."
        exit 1
    fi

    /bin/launchctl kickstart -k "system/${LAUNCHD_LABEL}" >/dev/null 2>&1 || true
}

main() {
    require_root
    configure_start_interval
    log "Installing cached hourly MDM prompt after agent reinstall workflow."
    write_package_url_file
    write_worker_script
    write_launchdaemon
    start_launchdaemon
    log "LaunchDaemon started. First run begins immediately; later runs occur every ${RERUN_INTERVAL_MINUTES} minutes."
}

main "$@"
