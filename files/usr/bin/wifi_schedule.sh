#!/bin/ash
# shellcheck shell=dash

# Copyright (c) 2016, prpl Foundation
# Copyright  ANNO DOMINI  2024  Jan Chren ~rindeal  <dev.rindeal{a}gmail.com>
#
# Permission to use, copy, modify, and/or distribute this software for any purpose with or without
# fee is hereby granted, provided that the above copyright notice and this permission notice appear
# in all copies.
#
# THE SOFTWARE IS PROVIDED "AS IS" AND THE AUTHOR DISCLAIMS ALL WARRANTIES WITH REGARD TO THIS SOFTWARE
# INCLUDING ALL IMPLIED WARRANTIES OF MERCHANTABILITY AND FITNESS. IN NO EVENT SHALL THE AUTHOR BE LIABLE
# FOR ANY SPECIAL, DIRECT, INDIRECT, OR CONSEQUENTIAL DAMAGES OR ANY DAMAGES WHATSOEVER RESULTING FROM
# LOSS OF USE, DATA OR PROFITS, WHETHER IN AN ACTION OF CONTRACT, NEGLIGENCE OR OTHER TORTIOUS ACTION,
# ARISING OUT OF OR IN CONNECTION WITH THE USE OR PERFORMANCE OF THIS SOFTWARE.
#
# Author: Nils Koenig <openwrt@newk.it>
#
# Local RE350 override of wifischedule 1.1.0: correct the time-window check
# for schedules that span midnight (for example 10:00-01:00).

set -o pipefail


SCRIPT="$0"
PACKAGE="wifi_schedule"
GLOBAL="${PACKAGE}.@global[0]"
LOCKFILE="/tmp/${PACKAGE}.lock"
LOGGING=0 #default is off


# Converts the result of arithmetic expansion to a normal command return code
# Usage: if _arith_bool $(( 3*4 > 12 && foo <= bar )) ...
_arith_bool() { [ "$1" -ne 0 ] ;}

# Usage: if _uci_bool $(_uci_get_value "foo.bar") ...
_uci_bool() { [ "$1" -eq 1 ] ;}

# Usage: _join_by_char , foo bar baz
# Prints: `foo.bar,baz`
_join_by_char()
{
    local IFS
    IFS="$1"
    shift
    printf "%s" "$*"
}

## Usage: _log [emerg, alert, crit, err, warning, notice, info, debug] "Message ..."
_log()
{
    local severity="$1"
    shift
    _uci_bool "${LOGGING}" || return
    logger -t "${PACKAGE}" -p "user.${severity}" "$@"
}

_exit()
{
    lock -u "${LOCKFILE}"
    exit "$1"
}

_uci_get_value_raw() { uci get "$1" 2> /dev/null ;}

_uci_get_value()
{
    _uci_get_value_raw "$1"
    local rc=$?
    if [ "${rc}" -ne 0 ]; then
        _log "notice" "Could not determine UCI value '$1'"
    fi
    return "${rc}"
}

_cfg_global_is_enabled() {
    local value
    value="$(_uci_get_value "${GLOBAL}.enabled")"
    _uci_bool "${value}"
}

_cfg_global_is_unload_modules_enabled()
{
    local unload_modules
    unload_modules="$(_uci_get_value_raw "${GLOBAL}.unload_modules")" || return 1
    _uci_bool "${unload_modules}"
}

# Prints: `entry1_name$'\n'entry2_name$'\n'...`
_cfg_list_entries()
{
    uci show "${PACKAGE}" | awk -F= '$2 == "entry" { n = split($1, a, "."); print a[n] }'
}

_cfg_entry_is_enabled() {
    local value
    value="$(_uci_get_value "${PACKAGE}.${entry}.enabled")"
    _uci_bool "${value}"
}

_day_before()
{
    case "$1" in
        Monday)    echo Sunday ;;
        Tuesday)   echo Monday ;;
        Wednesday) echo Tuesday ;;
        Thursday)  echo Wednesday ;;
        Friday)    echo Thursday ;;
        Saturday)  echo Friday ;;
        Sunday)    echo Saturday ;;
        *)         echo "$1" ;;
    esac
}

_day_after()
{
    case "$1" in
        Monday)    echo Tuesday ;;
        Tuesday)   echo Wednesday ;;
        Wednesday) echo Thursday ;;
        Thursday)  echo Friday ;;
        Friday)    echo Saturday ;;
        Saturday)  echo Sunday ;;
        Sunday)    echo Monday ;;
        *)         echo "$1" ;;
    esac
}

_cfg_entry_is_now_within_timewindow()
{
    local entry="$1"
    local starttime stoptime daysofweek
    local nowdow nowhhmm nowts startts stopts prevdow
    starttime=$( _uci_get_value "${PACKAGE}.${entry}.starttime" ) || return 1
    stoptime=$(  _uci_get_value "${PACKAGE}.${entry}.stoptime"  ) || return 1
    daysofweek=$(_uci_get_value "${PACKAGE}.${entry}.daysofweek") || return 1

    nowhhmm="$(date "+%H:%M")"
    nowts=$(  date +%s -d "${nowhhmm}") || return 1
    startts=$(date +%s -d "${starttime}") || return 1
    stopts=$( date +%s -d "${stoptime}") || return 1

    if [ "${stopts}" -lt "${startts}" ]; then
        # The window spans midnight. The early-morning part belongs to the
        # previous day's start event.
        if [ "${nowts}" -lt "${stopts}" ]; then
            prevdow=$(_day_before "$(date +%A)")
            echo "${daysofweek}" | grep -q "${prevdow}" || return 1
            return 0
        fi

        # The evening part starts today.
        if [ "${nowts}" -ge "${startts}" ]; then
            nowdow="$(date +%A)"
            echo "${daysofweek}" | grep -q "${nowdow}" || return 1
            return 0
        fi

        return 1
    fi

    # Same-day window.
    nowdow="$(date +%A)"
    echo "${daysofweek}" | grep -q "${nowdow}" || return 1
    _arith_bool $(( nowts >= startts && nowts < stopts ))
}

_cfg_can_wifi_run_now()
{
    local entry
    for entry in $(_cfg_list_entries)
    do
        test -n "${entry}" || continue
        _cfg_entry_is_enabled "${entry}" || continue
        _cfg_entry_is_now_within_timewindow "${entry}" && return 0
    done
    return 1
}

_cron_restart() { service cron restart > /dev/null ;}

# shellcheck disable=SC2312
_crontab_append_line() { (crontab -l ; printf "%s\n" "$(_join_by_char ' ' "$@")") | crontab - ;}

## Usage: _crontab_rm_script_entries_by_arg          # this removes all script entries
## Usage: _crontab_rm_script_entries_by_arg recheck  # this removes just entries with recheck argument
_crontab_rm_script_entries_by_arg()
{
    # this loop will create regexp that looks like this:
    #
    #     ^\b${SCRIPT}\b\s+\b${@}\b
    #
    local regex="(:?^|[[:space:]])${SCRIPT}"
    local arg
    for arg in "$@"
    do
        regex="${regex}[[:space:]]+${arg}"
    done
    regex="${regex}(:?$|[[:space:]])"

    crontab -l | awk -v cmd_col_pos=6 -v regex="${regex}" '
        {
            is_blank_or_comment = $0 ~ /^[[:space:]]*(:?#.*)?$/
            is_env_var          = $0 ~ /^[[:space:]]*[a-zA-Z_][a-zA-Z0-9_]*[[:space:]]*=.*$/

            # find index of the cmdline cell start
            match($0, "[[:space:]]*([^[:space:]]+[[:space:]]+){" cmd_col_pos - 1 "}")
            # get the cmdline cell
            cmdline = substr($0, RLENGTH + 1)

            if ( is_blank_or_comment || is_env_var || cmdline !~ regex )
                print
        }' | crontab -
}

_crontab_add_from_cfg_entry()
{
    local entry="$1"
    local starttime stoptime daysofweek forcewifidown 
    starttime=$(    _uci_get_value "${PACKAGE}.${entry}.starttime" ) || return 1
    stoptime=$(     _uci_get_value "${PACKAGE}.${entry}.stoptime"  ) || return 1
    daysofweek=$(   _uci_get_value "${PACKAGE}.${entry}.daysofweek") || return 1
    forcewifidown=$(_uci_get_value "${PACKAGE}.${entry}.forcewifidown")
    
    # parse `HH:MM` to `Xhh` and `Xmm` variables
    local starthh stophh startmm stopmm
    starthh=$(echo "${starttime}" | cut -c 1-2) startmm=$(echo "${starttime}" | cut -c 4-5) || true
    stophh=$( echo "${stoptime}"  | cut -c 1-2) stopmm=$( echo "${stoptime}"  | cut -c 4-5) || true

    # BusyBox ash has no 10#N syntax and would treat a leading zero as octal.
    # Strip one leading zero instead; times are always two digits here.
    local startmins stopmins
    startmins=$(( ${starthh#0} * 60 + ${startmm#0} ))
    stopmins=$(( ${stophh#0} * 60 + ${stopmm#0} ))

    local fdow sdow
    # shellcheck disable=SC2046,SC2086
    fdow=$(_join_by_char "," $(printf "%.3s\n" ${daysofweek}))

    # A window that spans midnight stops on the following day.
    local stopdays=""
    if [ "${stopmins}" -lt "${startmins}" ]; then
        local day
        for day in ${daysofweek}; do
            stopdays="${stopdays} $(_day_after "${day}")"
        done
    else
        stopdays="${daysofweek}"
    fi
    # shellcheck disable=SC2046,SC2086
    sdow=$(_join_by_char "," $(printf "%.3s\n" ${stopdays}))

    if [ "${starttime}" != "${stoptime}" ]
    then
        _crontab_append_line "${startmm} ${starthh} * * ${fdow} ${SCRIPT} start ${entry}"
    fi

    local stopmode="stop"
    if _uci_bool "${forcewifidown}" ; then
        stopmode="forcestop"
    fi

    _crontab_append_line "${stopmm} ${stophh} * * ${sdow} ${SCRIPT} ${stopmode} ${entry}"

    return 0
}

_crontab_reset_from_cfg()
{
    local entry

    _crontab_rm_script_entries_by_arg

    if ! _cfg_global_is_enabled; then
        for entry in $(_cfg_list_entries)
        do
            test -n "${entry}" || continue
            _cfg_entry_is_enabled "${entry}" || continue
            logger -t "${PACKAGE}" "entry '${entry}' is enabled but the global schedule switch is off"
            break
        done
        return
    fi

    for entry in $(_cfg_list_entries)
    do
        test -n "${entry}" || continue
        _cfg_entry_is_enabled "${entry}" || continue
        _crontab_add_from_cfg_entry "${entry}"
    done
}

# region: kernel module unload feature

get_module_list()
{
    local mod_list
    local _if
    for _if in $(_wifi_get_interfaces)
    do
        local mod mod_dep
        # trunk-ignore(shellcheck/SC2312)
        mod=$(basename "$(readlink -f "/sys/class/net/${_if}/device/driver")")
        mod_dep=$(modinfo "${mod}" | awk '$1 ~ /^depends:/ { print $2 }')
        mod_list=$(printf "%s\n%s,%s" "${mod_list}" "${mod}" "${mod_dep}" | sort -u)
    done
    # trunk-ignore(shellcheck/SC2250)
    echo "$mod_list" | tr ',' ' '
}

save_module_list_uci()
{
    local list
    list=$(get_module_list)
    uci set "${GLOBAL}.modules=${list}"
    uci commit "${PACKAGE}"
}

_unload_modules()
{
    local list retries
    list=$(_uci_get_value "${GLOBAL}.modules")
    retries=$(_uci_get_value "${GLOBAL}.modules_retries") || return 1
    _log "info" "unload_modules ${list} (retries: ${retries})"
    local i=0
    # trunk-ignore(shellcheck/SC2250)
    while _arith_bool $(( i < retries )) && test -n "$list"
    do
        : $(( i += 1 ))
        local mod
        local first=0
        for mod in ${list}
        do
            if [ "${first}" -eq 0 ]; then
                list=""
                first=1
            fi
            
            if ! rmmod "${mod}" >/dev/null 2>&1 ; then
                # trunk-ignore(shellcheck/SC2250)
                list="$list $mod"
            fi
        done
    done
}

_load_modules()
{
    local list retries
    list=$(   _uci_get_value "${GLOBAL}.modules") || return 1
    retries=$(_uci_get_value "${GLOBAL}.modules_retries") || return 1
    _log "info" "load_modules ${list} (retries: ${retries})"
    local i=0
    # trunk-ignore(shellcheck/SC2250)
    while _arith_bool $(( i < retries )) && test -n "$list"
    do
        : $(( i += 1 ))
        local mod
        local first=0
        for mod in ${list}
        do
            if [ "${first}" -eq 0 ]; then
                list=""
                first=1
            fi
            modprobe "${mod}" > /dev/null 2>&1
            rc=$?
            if [ "${rc}" -ne 255 ]; then
                # trunk-ignore(shellcheck/SC2250)
                list="$list $mod"
            fi
        done
    done
}

# endregion: kernel module unload feature

# Prints: `phy0-ap0$'\n'phy0-ap1$'\n'`
_wifi_get_interfaces() { iwinfo | awk '/[^[:alnum:]]ESSID[^[:alnum:]]/ { print $1 }' ;}

# Prints: `radio0$'\n'radio1$'\n'`
_wifi_get_devices() { uci show "wireless" | awk -F= '$2 == "wifi-device" { n = split($1, a, "."); print a[n] }' ;}

# The rfkill/radio-device toggle is kept as a fallback only (and for the
# experimental unload_modules option). On mt76x2e a full radio teardown can
# leave the AP running with weak TX/no association until a reboot.
_wifi_rfkill_set_all_to()
{
    local status="$1"
    _arith_bool $(( status == 0 || status == 1 )) || return 1
    for radio in $(_wifi_get_devices)
    do
        uci set "wireless.${radio}.disabled=${status}"
    done
    uci commit
    /sbin/wifi
}

_wifi_rfkill_unblock_all() { _wifi_rfkill_set_all_to 0 ;}
_wifi_rfkill_block_all()   { _wifi_rfkill_set_all_to 1 ;}

_hostapd_ctrl_dir="/var/run/hostapd"

# Prints: `phy0-ap0$'\n'phy1-ap0$'\n'`
_wifi_get_hostapd_ifaces()
{
    local sock
    for sock in "${_hostapd_ctrl_dir}"/*; do
        [ -S "${sock}" ] || continue
        [ "${sock##*/}" = "global" ] && continue
        printf '%s\n' "${sock##*/}"
    done
}

# Stop/start the AP BSS via hostapd without tearing down/reinitializing the
# radio. Prints 0 on success, 2 if there is no hostapd control socket (or
# hostapd_cli is missing), and 1 if a hostapd command failed.
_wifi_hostapd_set_all_to()
{
    local action="$1"
    local wanted="$2"
    local iface state response found=0

    command -v hostapd_cli >/dev/null 2>&1 || return 2

    # shellcheck disable=SC2046
    for iface in $(_wifi_get_hostapd_ifaces)
    do
        found=1
        state=$(hostapd_cli -p "${_hostapd_ctrl_dir}" -i "${iface}" status 2>/dev/null | sed -n 's/^state=//p')
        [ "${state}" = "${wanted}" ] && continue
        # hostapd_cli exits 0 even when hostapd replies FAIL, so check the
        # response as well (enable/disable reply OK on success).
        if ! response=$(hostapd_cli -p "${_hostapd_ctrl_dir}" -i "${iface}" "${action}" 2>&1)
        then
            _log "warning" "hostapd_cli ${action} failed for '${iface}' (state: ${state:-unknown})"
            return 1
        fi
        response=$(printf '%s' "${response}" | tr -d '\r\n')
        case "${response}" in
            OK) ;;
            *)
                _log "warning" "hostapd_cli ${action} failed for '${iface}' (state: ${state:-unknown}, reply: ${response:-empty})"
                return 1
                ;;
        esac
    done

    [ "${found}" -eq 1 ] || return 2
    return 0
}

_wifi_set_all_aps()
{
    local action="$1"
    local wanted="$2"
    local rfkill_status="$3"
    local rc=0

    _wifi_hostapd_set_all_to "${action}" "${wanted}" || rc=$?

    case "${rc}" in
        0) return 0 ;;
        2)
            _log "notice" "hostapd control unavailable, falling back to radio ${action}"
            _wifi_rfkill_set_all_to "${rfkill_status}"
            ;;
        *) return 1 ;;
    esac
}

wifi_disable()
{
    _crontab_rm_script_entries_by_arg "recheck"
    _cron_restart
    if _cfg_global_is_unload_modules_enabled
    then
        _wifi_rfkill_block_all
        _unload_modules
    else
        _wifi_set_all_aps disable DISABLED 1
    fi
}

wifi_soft_disable()
{
    if ! command -v iwinfo >/dev/null 2>&1 ; then
        _log "info" "iwinfo not available, skipping"
        return 1
    fi

    local has_assoc=false
    local mac_filter='([[:xdigit:]]{1,2}:){5}[[:xdigit:]]{1,2}'

    local ignore_stations ignore_stations_filter
    ignore_stations=$(_uci_get_value_raw "${GLOBAL}.ignore_stations")
    # shellcheck disable=SC2086
    ignore_stations_filter=$(_join_by_char "|" ${ignore_stations})

    # check if no stations are associated
    local _if
    for _if in $(_wifi_get_interfaces)
    do
        local stations ignored_stations
        stations=$(iwinfo "${_if}" assoclist | grep -o -E "${mac_filter}")
        if [ -n "${ignore_stations}" ]; then
            local all_stations="${stations}"
            # shellcheck disable=SC2086
            stations=$(printf "%s\n" ${stations} | grep -vwi -E "${ignore_stations_filter}")
            # shellcheck disable=SC2086
            ignored_stations="$(printf "%s\n" ${all_stations} ${stations} | sort | uniq -u)"
        fi

        test -n "${stations}" || continue

        has_assoc=true

        # shellcheck disable=SC2086
        _log "info" "Clients connected on '${_if}': $(_join_by_char ' ' ${stations})" || true
        if test -n "${ignored_stations}"
        then
        # shellcheck disable=SC2086
        _log "info" "Clients ignored on   '${_if}': $(_join_by_char ' ' ${ignored_stations})" || true
        fi
    done

    _crontab_rm_script_entries_by_arg "recheck"

    local rc=0
    if [ "${has_assoc}" = "false" ]
    then
        if _cfg_can_wifi_run_now
        then
            _log "info" "Do not disable wifi since there is an allow timewindow, skip rechecking."
        else
            _log "notice" "No stations associated, disable wifi."
            wifi_disable || rc=$?
        fi
    else
        _log "notice" "Could not disable wifi due to associated stations, retrying..."
        local recheck_interval
        recheck_interval=$(_uci_get_value "${GLOBAL}.recheck_interval")
        if test -n "${recheck_interval}" && _arith_bool $(( recheck_interval > 0 )) ; then
            _crontab_append_line "*/${recheck_interval} * * * * /bin/nice -n 19 ${SCRIPT} recheck"
        fi
    fi

    _cron_restart
    return "${rc}"
}

wifi_enable()
{
    _crontab_rm_script_entries_by_arg "recheck"
    _cron_restart
    if _cfg_global_is_unload_modules_enabled
    then
        _load_modules
        _wifi_rfkill_unblock_all
    else
        _wifi_set_all_aps enable ENABLED 0
    fi
}

wifi_startup()
{
    _cfg_global_is_enabled || return 0

    if _cfg_can_wifi_run_now
    then
        _log "notice" "enable wifi"
        wifi_enable
    else
        _log "notice" "disable wifi"
        wifi_disable
    fi
}

usage()
{
    echo "$0 cron|start|startup|stop|forcestop|recheck|getmodules|savemodules|help"
    echo ""
    echo "    UCI Config File: /etc/config/${PACKAGE}"
    echo ""
    echo "    cron: Create cronjob entries."
    echo "    start: Start wifi."
    echo "    startup: Checks current timewindow and enables/disables WIFI accordingly."
    echo "    stop: Stop wifi gracefully, i.e. check if there are stations associated and if so keep retrying."
    echo "    forcestop: Stop wifi immediately."
    echo "    recheck: Recheck if wifi can be disabled now."
    echo "    getmodules: Returns a list of modules used by the wireless driver(s)"
    echo "    savemodules: Saves a list of automatic determined modules to UCI"
    echo "    help: This description."
    echo ""
}

# shellcheck disable=SC2317
_cleanup()
{
    lock -u "${LOCKFILE}"
    rm "${LOCKFILE}"
}

###############################################################################
# MAIN
###############################################################################
main() {
    trap _cleanup EXIT

    LOGGING=$(_uci_get_value "${GLOBAL}.logging") || _exit 1
    _log "info" "${SCRIPT}" "$@"
    lock "${LOCKFILE}"

    local rc=0
    case "$1" in
        cron)
            _crontab_reset_from_cfg
            _cron_restart
            wifi_startup || rc=$?
            ;;
        start) wifi_enable || rc=$? ;;
        startup) wifi_startup || rc=$? ;;
        forcestop) wifi_disable || rc=$? ;;
        stop) wifi_soft_disable || rc=$? ;;
        recheck) wifi_soft_disable || rc=$? ;;
        getmodules) get_module_list || rc=$? ;;
        savemodules) save_module_list_uci || rc=$? ;;
        help|--help|-h|*) usage ;;
    esac

    _exit "${rc}"
}

main "${@}"
