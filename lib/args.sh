# shellcheck shell=bash

# parse_args <name:VAR:kind>... -- [args...]
# kind: value (--name=v | --name v), path (value, then realpath), bool (--name sets VAR=1).
# --help prints the usage and exits 0. An unknown argument or a value flag with no value
# prints the error and the usage to stderr and exits 2. A space-form value starting with
# -- counts as missing; write --name=--value to pass one.
parse_args() {
    # _args_ prefix: printf -v assigns through dynamic scope, so a caller variable
    # named like one of these locals would be shadowed.
    local _args_spec=() _args_arg _args_s _args_name _args_var _args_kind _args_val _args_res _args_use _args_hit
    while [ "$#" -gt 0 ] && [ "$1" != "--" ]; do
        _args_spec+=("$1")
        shift
    done
    shift || true

    _args_use="Usage: $0"
    for _args_s in "${_args_spec[@]}"; do
        _args_name=${_args_s%%:*}
        if [ "${_args_s##*:}" = bool ]; then
            _args_use+=" [--$_args_name]"
        else
            _args_res=$(printf '%s' "$_args_name" | tr '[:lower:]' '[:upper:]')
            _args_use+=" [--$_args_name $_args_res]"
        fi
    done
    _args_use+=" [--help]"

    while [ "$#" -gt 0 ]; do
        _args_arg=$1
        if [ "$_args_arg" = "--help" ]; then
            printf '%s\n' "$_args_use"
            exit 0
        fi
        _args_hit=0
        for _args_s in "${_args_spec[@]}"; do
            _args_name=${_args_s%%:*}
            _args_var=${_args_s#*:}
            _args_kind=${_args_var#*:}
            _args_var=${_args_var%%:*}
            if [ "$_args_kind" = bool ]; then
                [ "$_args_arg" = "--$_args_name" ] || continue
                printf -v "$_args_var" '%s' 1
                _args_hit=1
                shift
                break
            fi
            case "$_args_arg" in
            "--$_args_name="*)
                _args_val=${_args_arg#*=}
                shift
                ;;
            "--$_args_name")
                if [ "$#" -lt 2 ] || [[ $2 == --* ]]; then
                    printf '%s: option --%s requires a value\n%s\n' "$0" "$_args_name" "$_args_use" >&2
                    exit 2
                fi
                _args_val=$2
                shift 2
                ;;
            *) continue ;;
            esac
            _args_hit=1
            # Keep the given value when realpath fails; the caller's -d guard then rejects it.
            if [ "$_args_kind" = path ]; then
                _args_res=$(realpath "$_args_val") || _args_res=$_args_val
                _args_val=$_args_res
            fi
            printf -v "$_args_var" '%s' "$_args_val"
            break
        done
        if [ "$_args_hit" -eq 0 ]; then
            printf '%s: unknown option: %s\n%s\n' "$0" "$_args_arg" "$_args_use" >&2
            exit 2
        fi
    done
    return 0
}
