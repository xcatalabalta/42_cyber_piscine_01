#!/usr/bin/env bash
if [ -n "$ZSH_VERSION" ]; then
    case $ZSH_EVAL_CONTEXT in
        *:file*) ;;
        *) echo "Run it with: source setup.sh" >&2; exit 1 ;;
    esac
elif [ -n "$BASH_VERSION" ]; then
    if [ "${BASH_SOURCE[0]}" = "$0" ]; then
        echo "Run it with: source setup.sh" >&2
        exit 1
    fi
else
    echo "Use bash or zsh." >&2
    return 1 2>/dev/null || exit 1
fi
deactivate 2>/dev/null || true
rm -f ft_otp.key
rm -rf venv
echo "Checking package versions:"
pip list
echo "Checking environment variables:"
env | grep FT_OTP_PASS
unset FT_OTP_PASS
echo "Checking environment variables after unset:"
env | grep FT_OTP_PASS