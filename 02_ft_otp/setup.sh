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
rm -rf venv
python3 -m venv venv
source venv/bin/activate
pip install -r requirements.txt
echo "To save time:"
echo "FT_OTP_PASS="YOUR_PASSPHRASE HERE";export FT_OTP_PASS"
echo "If not set, you will be prompted for a passphrase when saving or loading the key."
echo "To generate a hex key:"
echo "
echo -n "YOUR TEXT HERE OF AT LEAST 32 CHARACTERS" > clave.txt;xxd -p clave.txt | tr -d '\n' > clave.hex"
cat << 'EOF'
To generate a hex key:
    printf '%s' "YOUR TEXT OF AT LEAST 32 CHARACTERS" | xxd -p | tr -d '\n' > clave.hex
EOF