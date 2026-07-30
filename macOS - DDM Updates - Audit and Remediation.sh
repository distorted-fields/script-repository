#!/bin/bash
# =============================================================
# Purpose: Audit and conservatively remediate local macOS DDM software update failures.
#          Designed for NinjaOne/RMM root execution.
#
# NinjaOne script variables expected:
#   runMode       Dropdown: "Audit" or "Remediate"
#   dryRun        Boolean: true or false
#   deleteCaches  Boolean: true or false
#   lookbackTime  Integer hours; example 8 becomes "8h"
# =============================================================
set -euo pipefail
# =============================================================
readonly SCRIPT_NAME="${0##*/}"
readonly DEFAULT_LOOKBACK="8h"
readonly DEFAULT_MIN_FREE_GB="25"
readonly DEFAULT_INSTALL_LOG_LINES="12000"
readonly DEFAULT_LOG_TAIL_COUNT="12"
readonly DIAGNOSTIC_ROOT="/var/tmp/ddm-update-audit"

readonly EXIT_OK=0
readonly EXIT_REMEDIATION_REQUIRES_ROOT=77

MODE="audit"
LOOKBACK="$DEFAULT_LOOKBACK"
MIN_FREE_GB="$DEFAULT_MIN_FREE_GB"
INSTALL_LOG_LINES="$DEFAULT_INSTALL_LOG_LINES"
JSON_OUTPUT=0
DRY_RUN=0
DELETE_CACHES=0

CLEAR_CACHE=0
KICKSTART_DAEMON=0
DIAGNOSTIC_DIR=""

emit() {
  local level="$1"
  local key="$2"
  local message="$3"

  if [[ "$JSON_OUTPUT" -eq 1 ]]; then
    local escaped
    escaped="$(printf '%s' "$message" | /usr/bin/sed \
      -e 's/\\/\\\\/g' \
      -e 's/"/\\"/g' \
      -e $'s/\t/\\t/g')"
    printf '{"level":"%s","key":"%s","message":"%s"}\n' "$level" "$key" "$escaped"
  else
    case "$message" in
      *$'\n'*)
        printf '[%s] %s:\n' "$level" "$key"
        printf '%s\n' "$message" | /usr/bin/sed 's/^/  /'
        ;;
      *)
        printf '[%s] %s: %s\n' "$level" "$key" "$message"
        ;;
    esac
  fi
}

is_positive_integer() {
  local value="$1"
  [[ "$value" =~ ^[0-9]+$ ]] && [[ "$value" -gt 0 ]]
}

normalize_boolean() {
  local value
  value="$(trim_value "${1:-false}" | /usr/bin/tr '[:upper:]' '[:lower:]')"

  case "$value" in
    true|yes|y|1|on) return 0 ;;
    *) return 1 ;;
  esac
}

trim_value() {
  printf '%s' "${1:-}" | /usr/bin/sed -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//'
}

read_ninjaone_variables() {
  local run_mode_raw
  local dry_run_raw
  local delete_caches_raw
  local lookback_time_raw
  local normalized_mode

  run_mode_raw="$(trim_value "${runMode}")"
  dry_run_raw="$(trim_value "${dryRun}")"
  delete_caches_raw="$(trim_value "${deleteCaches}")"
  lookback_time_raw="$(trim_value "${lookbackTime}")"

  normalized_mode="$(printf '%s' "$run_mode_raw" | /usr/bin/tr '[:upper:]' '[:lower:]')"
  case "$normalized_mode" in
    audit)
      MODE="audit"
      ;;
    remediate)
      MODE="remediate"
      ;;
    *)
      MODE="audit"
      emit "WARN" "variables" "Invalid runMode value '$run_mode_raw'. Falling back to Audit."
      ;;
  esac

  if normalize_boolean "$dry_run_raw"; then
    DRY_RUN=1
  else
    DRY_RUN=0
  fi

  if normalize_boolean "$delete_caches_raw"; then
    DELETE_CACHES=1
  else
    DELETE_CACHES=0
  fi

  if is_positive_integer "$lookback_time_raw"; then
    LOOKBACK="${lookback_time_raw}h"
  else
    LOOKBACK="$DEFAULT_LOOKBACK"
    emit "WARN" "variables" "Invalid lookbackTime value '$lookback_time_raw'. Falling back to $DEFAULT_LOOKBACK."
  fi
}

is_root() {
  [[ "$(/usr/bin/id -u)" -eq 0 ]]
}

current_console_user() {
  /usr/bin/stat -f %Su /dev/console 2>/dev/null || printf 'unknown'
}

free_space_gb() {
  local mount="/System/Volumes/Data"
  [[ -d "$mount" ]] || mount="/"

  /bin/df -g "$mount" 2>/dev/null | /usr/bin/awk 'NR == 2 { print $4 }'
}

cache_size_human() {
  if [[ -d /Library/Updates ]]; then
    /usr/bin/du -sh /Library/Updates 2>/dev/null | /usr/bin/awk '{ print $1 }'
  else
    printf 'missing'
  fi
}

latest_install_log_errors() {
  [[ -r /var/log/install.log ]] || return 0

  /usr/bin/tail -n "$INSTALL_LOG_LINES" /var/log/install.log 2>/dev/null | \
    /usr/bin/grep -E 'SUMacControllerError.*Code=[0-9]+' | \
    /usr/bin/sed 's/^/install.log: /' | \
    /usr/bin/tail -n "$DEFAULT_LOG_TAIL_COUNT" || true
}

latest_unified_log_errors() {
  /usr/bin/log show \
    --style compact \
    --last "$LOOKBACK" \
    --predicate '(subsystem == "com.apple.SoftwareUpdate" OR subsystem == "com.apple.su" OR subsystem == "com.apple.ManagedClient") AND (eventMessage CONTAINS[c] "SUMacControllerError" OR eventMessage CONTAINS[c] "softwareupdate.failure-reason" OR eventMessage CONTAINS[c] "DDMPersistedErrorKey" OR eventMessage CONTAINS[c] "declaration")' \
    2>/dev/null | \
    /usr/bin/grep -E 'SUMacControllerError.*Code=[0-9]+' | \
    /usr/bin/sed 's/^/unified.log: /' | \
    /usr/bin/tail -n "$DEFAULT_LOG_TAIL_COUNT" || true
}

extract_error_codes() {
  /usr/bin/grep -Eo 'Code=[0-9]+' | \
    /usr/bin/sed 's/Code=//' | \
    /usr/bin/tail -n "$DEFAULT_LOG_TAIL_COUNT" | \
    /usr/bin/sort -u || true
}

software_update_process_summary() {
  /bin/ps ax -o pid=,comm=,args= 2>/dev/null | \
    /usr/bin/grep -Ei 'softwareupdate|softwareupdated|suhelperd|osinstallersetupd' | \
    /usr/bin/grep -v grep | \
    /usr/bin/head -n "$DEFAULT_LOG_TAIL_COUNT" || true
}

software_update_ui_process_summary() {
  /bin/ps ax -o pid=,comm=,args= 2>/dev/null | \
    /usr/bin/grep -Ei 'System Settings|SoftwareUpdateSettingsExtension' | \
    /usr/bin/grep -v grep | \
    /usr/bin/head -n "$DEFAULT_LOG_TAIL_COUNT" || true
}

sip_enabled() {
  /usr/bin/csrutil status 2>/dev/null | /usr/bin/grep -qi 'enabled'
}

diagnose_code() {
  local code="$1"

  case "$code" in
    7301)
      printf 'No applicable update found. Validate target OS/build against Apple Software Lookup or GDMF, model eligibility, deferrals, and whether the device already satisfies the declaration. Local cache cleanup is not the primary remedy.'
      ;;
    7507)
      printf 'Software Update is busy or access was denied. Another client likely owns the update session, such as System Settings, command-line softwareupdate, an MDM agent, or a prior softwareupdated operation.'
      ;;
    7509)
      printf 'Software Update ownership was lost or interrupted. Common causes include sleep/lid close, reboot, network loss, or another client taking control mid-cycle.'
      ;;
    7700)
      printf 'Download or validation failed. Common causes include low disk space, network/CDN interruption, or corrupted cached update assets.'
      ;;
    7701)
      printf 'DDM declaration problem. The Mac appears to have received an incomplete, stale, or conflicting software update declaration. Remediation belongs in the MDM policy/declaration delivery path.'
      ;;
    7703)
      printf 'Downloaded update could not be prepared. Common causes include corrupted or incomplete assets, APFS/update volume issues, or installer asset mismatch.'
      ;;
    7749)
      printf 'Prepared asset mismatch or invalid stash state. Often seen when a prepared update belongs to another client/session or the installer asset does not match this Mac current build.'
      ;;
    *)
      printf 'Unmapped SUMacControllerError. Preserve logs and inspect softwareupdate.failure-reason plus install.log before remediation.'
      ;;
  esac
}

safe_to_clear_cache_for_code() {
  case "$1" in
    7700|7703|7749) return 0 ;;
    *) return 1 ;;
  esac
}

safe_to_kickstart_for_code() {
  case "$1" in
    7507|7509|7700|7703|7749) return 0 ;;
    *) return 1 ;;
  esac
}

create_diagnostic_dir() {
  local timestamp
  timestamp="$(/bin/date '+%Y%m%d-%H%M%S')"
  DIAGNOSTIC_DIR="${DIAGNOSTIC_ROOT}-${timestamp}"

  if [[ "$DRY_RUN" -eq 1 ]]; then
    emit "DRYRUN" "diagnostics" "Would create diagnostic directory: $DIAGNOSTIC_DIR"
    return 0
  fi

  /bin/mkdir -p "$DIAGNOSTIC_DIR" 2>/dev/null || {
    emit "WARN" "diagnostics" "Unable to create diagnostic directory: $DIAGNOSTIC_DIR"
    DIAGNOSTIC_DIR=""
    return 0
  }

  emit "INFO" "diagnostics" "Writing diagnostic context to $DIAGNOSTIC_DIR"
}

preserve_diagnostics() {
  [[ -n "$DIAGNOSTIC_DIR" ]] || create_diagnostic_dir
  [[ -n "$DIAGNOSTIC_DIR" ]] || return 0
  [[ "$DRY_RUN" -eq 0 ]] || return 0

  if [[ -r /var/log/install.log ]]; then
    /usr/bin/tail -n "$INSTALL_LOG_LINES" /var/log/install.log > "$DIAGNOSTIC_DIR/install.log.tail" 2>/dev/null || true
  fi

  /usr/bin/log show \
    --style compact \
    --last "$LOOKBACK" \
    --predicate '(subsystem == "com.apple.SoftwareUpdate" OR subsystem == "com.apple.su" OR subsystem == "com.apple.ManagedClient")' \
    > "$DIAGNOSTIC_DIR/unified-softwareupdate-managedclient.log" 2>/dev/null || true

  {
    printf 'script=%s\n' "$SCRIPT_NAME"
    printf 'mode=%s\n' "$MODE"
    printf 'lookback=%s\n' "$LOOKBACK"
    printf 'timestamp=%s\n' "$(/bin/date '+%Y-%m-%dT%H:%M:%S%z')"
    printf 'macos=%s\n' "$(/usr/bin/sw_vers -productVersion 2>/dev/null || printf unknown)"
    printf 'build=%s\n' "$(/usr/bin/sw_vers -buildVersion 2>/dev/null || printf unknown)"
    printf 'model=%s\n' "$(/usr/sbin/sysctl -n hw.model 2>/dev/null || printf unknown)"
    printf 'free_gb=%s\n' "$(free_space_gb)"
    printf 'updates_cache=%s\n' "$(cache_size_human)"
  } > "$DIAGNOSTIC_DIR/summary.txt" 2>/dev/null || true
}

remove_update_cache() {
  if [[ ! -d /Library/Updates ]]; then
    emit "INFO" "cache" "/Library/Updates does not exist."
    return 0
  fi

  if [[ "$DELETE_CACHES" -ne 1 ]]; then
    emit "WARN" "cache" "Cache-class failure detected, but /Library/Updates deletion was skipped because NinjaOne variable deleteCaches is not true."
    return 0
  fi

  preserve_diagnostics

  if [[ "$DRY_RUN" -eq 1 ]]; then
    emit "DRYRUN" "cache" "Would remove cached update assets from /Library/Updates/*"
    return 0
  fi

  emit "ACTION" "cache" "Removing cached update assets from /Library/Updates/*"
  if /bin/rm -rf /Library/Updates/* 2>/dev/null; then
    emit "OK" "cache" "Cleared /Library/Updates."
  else
    local rm_status=$?
    emit "ERROR" "cache" "Failed to clear /Library/Updates. Exit code $rm_status. The update cache may be locked, protected, or in use by Software Update."
  fi
}

kickstart_softwareupdated() {
  preserve_diagnostics

  if [[ "$DRY_RUN" -eq 1 ]]; then
    emit "DRYRUN" "daemon" "Would run: /bin/launchctl kickstart -k system/com.apple.softwareupdated"
    return 0
  fi

  if sip_enabled; then
    emit "WARN" "daemon" "Skipping softwareupdated kickstart because SIP is enabled and launchd can block kickstart of protected Apple system services. A reboot or letting the current Software Update transaction finish is the safer remediation path."
    return 0
  fi

  emit "ACTION" "daemon" "Restarting Apple's software update daemon."
  if /bin/launchctl kickstart -k system/com.apple.softwareupdated; then
    emit "OK" "daemon" "softwareupdated was kickstarted."
  else
    local kick_status=$?
    emit "WARN" "daemon" "softwareupdated kickstart returned exit code $kick_status."
  fi
}

collect_device_context() {
  local os_version
  local build_version
  local model_identifier
  local console_user
  local free_gb
  local updates_cache_size
  local processes
  local ui_processes

  os_version="$(/usr/bin/sw_vers -productVersion 2>/dev/null || printf unknown)"
  build_version="$(/usr/bin/sw_vers -buildVersion 2>/dev/null || printf unknown)"
  model_identifier="$(/usr/sbin/sysctl -n hw.model 2>/dev/null || printf unknown)"
  console_user="$(current_console_user)"
  free_gb="$(free_space_gb)"
  updates_cache_size="$(cache_size_human)"

  emit "INFO" "script" "$SCRIPT_NAME mode=$MODE lookback=$LOOKBACK min_free_gb=$MIN_FREE_GB dry_run=$DRY_RUN delete_caches=$DELETE_CACHES"
  emit "INFO" "device" "macOS=$os_version build=$build_version model=$model_identifier console_user=$console_user"
  emit "INFO" "storage" "free_gb=${free_gb:-unknown} updates_cache=$updates_cache_size"

  if [[ -n "${free_gb:-}" ]] && is_positive_integer "$free_gb" && [[ "$free_gb" -lt "$MIN_FREE_GB" ]]; then
    emit "WARN" "storage" "Free space is below ${MIN_FREE_GB}GB. This commonly blocks download, prepare, or install and cannot be fully rectified by DDM scripting alone."
  fi

  processes="$(software_update_process_summary)"
  if [[ -n "$processes" ]]; then
    emit "INFO" "processes" "$processes"
  fi

  ui_processes="$(software_update_ui_process_summary)"
  if [[ -n "$ui_processes" ]]; then
    emit "INFO" "software_update_ui_processes" "$ui_processes"
    emit "WARN" "conflict" "A Software Update UI or settings extension process is active. This does not always mean the user has System Settings open, but it can indicate Software Update UI state is loaded."
  fi
}

main() {
  if [[ "$#" -gt 0 ]]; then
    emit "WARN" "arguments" "Command-line arguments are ignored. Configure runMode, dryRun, deleteCaches, and lookbackTime in NinjaOne."
  fi

  read_ninjaone_variables

  if [[ "$MODE" == "remediate" ]] && ! is_root; then
    emit "ERROR" "privileges" "Remediation requires root because it may restart system services or delete cached update assets."
    exit "$EXIT_REMEDIATION_REQUIRES_ROOT"
  fi

  collect_device_context

  local install_errors
  local unified_errors
  local all_errors
  local codes

  install_errors="$(latest_install_log_errors)"
  unified_errors="$(latest_unified_log_errors)"
  all_errors="$(printf '%s\n%s\n' "$install_errors" "$unified_errors" | /usr/bin/sed '/^[[:space:]]*$/d')"
  codes="$(printf '%s\n' "$all_errors" | extract_error_codes)"

  if [[ -z "$codes" ]]; then
    emit "OK" "diagnosis" "No recent SUMacControllerError codes found in /var/log/install.log tail or unified logs for the requested lookback."
    emit "INFO" "next" "Check MDM-side DDM status reports: softwareupdate.install-state, softwareupdate.pending-version, softwareupdate.install-reason, and softwareupdate.failure-reason."
    return "$EXIT_OK"
  fi

  emit "INFO" "raw_errors" "$all_errors"

  local code
  local diagnosis
  while IFS= read -r code; do
    [[ -n "$code" ]] || continue
    diagnosis="$(diagnose_code "$code")"
    emit "DIAGNOSIS" "SUMacControllerError-$code" "$diagnosis"

    if safe_to_clear_cache_for_code "$code"; then
      CLEAR_CACHE=1
    fi

    if safe_to_kickstart_for_code "$code"; then
      KICKSTART_DAEMON=1
    fi
  done <<< "$codes"

  if printf '%s\n' "$codes" | /usr/bin/grep -Eq '^(7301|7701)$'; then
    emit "SERVER" "mdm" "At least one error points to MDM declaration or Apple Software Lookup applicability. Validate TargetOSVersion/TargetBuildVersion, declaration queueing, GDMF AssetSets/macOS support, and stale policy delivery before repeating local remediation."
  fi

  if [[ "$MODE" == "audit" ]]; then
    emit "OK" "audit" "Audit complete. Set NinjaOne runMode to Remediate for safe local actions; set dryRun to true first to preview changes."
    return "$EXIT_OK"
  fi

  if [[ "$CLEAR_CACHE" -eq 1 ]]; then
    remove_update_cache
  fi

  if [[ "$KICKSTART_DAEMON" -eq 1 ]]; then
    kickstart_softwareupdated
  fi

  if [[ "$CLEAR_CACHE" -eq 0 && "$KICKSTART_DAEMON" -eq 0 ]]; then
    emit "INFO" "remediation" "No safe local remediation action was selected for the detected code set."
  fi

  if [[ -n "$DIAGNOSTIC_DIR" && "$DRY_RUN" -eq 0 ]]; then
    emit "INFO" "diagnostics" "Diagnostic context saved to $DIAGNOSTIC_DIR"
  fi

  emit "INFO" "retry" "Trigger the MDM policy/declaration re-sync from the MDM server after remediation. If the same code returns, use the diagnosis above as the escalation path."
  return "$EXIT_OK"
}

main "$@"
