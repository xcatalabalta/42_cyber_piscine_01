#!/usr/bin/env bash
python -m venv venv
source venv/bin/activate
pip install -r requirements.txt
echo "To save time:"
echo "FT_OTP_PASS="YOUR_PASSPHRASE HERE";export FT_OTP_PASS"
echo "If not set, you will be prompted for a passphrase when saving or loading the key."