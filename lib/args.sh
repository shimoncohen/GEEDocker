# shellcheck shell=bash

# parse_args <name:VAR:kind>... -- [args...]
# kind: value (--name=v | --name v), path (value, then realpath), bool (--name sets VAR=1).
# Flags not in the spec are ignored and not shifted, like the loops this replaces.
parse_args() {
    # _args_ prefix: printf -v assigns through dynamic scope, so a caller variable
    # named like one of these locals would be shadowed.
    local _args_spec=() _args_arg _args_s _args_name _args_var _args_kind _args_val _args_res
    while [ "$#" -gt 0 ] && [ "$1" != "--" ]; do
        _args_spec+=("$1")
        shift
    done
    shift || true

    for _args_arg in "$@"; do
        for _args_s in "${_args_spec[@]}"; do
            _args_name=${_args_s%%:*}
            _args_var=${_args_s#*:}
            _args_kind=${_args_var#*:}
            _args_var=${_args_var%%:*}
            if [ "$_args_kind" = bool ]; then
                [ "$_args_arg" = "--$_args_name" ] || continue
                printf -v "$_args_var" '%s' 1
                shift
                break
            fi
            case "$_args_arg" in
            "--$_args_name="*)
                _args_val=${_args_arg#*=}
                shift
                ;;
            "--$_args_name")
                _args_val=${2-}
                shift
                shift || true # nothing left to shift after a trailing flag; do not end a set -e caller
                ;;
            *) continue ;;
            esac
            # Keep the given value when realpath fails; the caller's -d guard then rejects it.
            if [ "$_args_kind" = path ]; then
                _args_res=$(realpath "$_args_val") || _args_res=$_args_val
                _args_val=$_args_res
            fi
            printf -v "$_args_var" '%s' "$_args_val"
            break
        done
    done
}
