#!/usr/bin/env bash
set -euo pipefail

key_dir="${1:?A directory for Python runtime key files is required}"
umask 077
mkdir -p "$key_dir"
env_file="$key_dir/.env"

signing_key=""
if [[ -f "$env_file" ]]; then
  signing_key="$(awk '
    sub(/^[[:space:]]*(export[[:space:]]+)?UI_BAKERY_PYTHON_RUNTIME_SIGNING_KEY[[:space:]]*=[[:space:]]*/, "") { key = $0 }
    END { print key }
  ' "$env_file")"
fi
if [[ -z "$signing_key" ]]; then
  signing_key="$(openssl genpkey -algorithm ED25519 -outform DER | openssl base64 -A)"
fi

verification_key="$(printf '%s' "$signing_key" | openssl base64 -A -d |
  openssl pkey -inform DER -pubout -outform DER | openssl base64 -A)"
temporary_file="$(mktemp "$env_file.XXXXXX")"
if [[ -f "$env_file" ]]; then
  awk '!/^[[:space:]]*(export[[:space:]]+)?UI_BAKERY_PYTHON_RUNTIME_(SIGNING|VERIFICATION)_KEY[[:space:]]*=/' "$env_file" > "$temporary_file"
fi
printf 'UI_BAKERY_PYTHON_RUNTIME_SIGNING_KEY=%s\n' "$signing_key" >> "$temporary_file"
printf 'UI_BAKERY_PYTHON_RUNTIME_VERIFICATION_KEY=%s\n' "$verification_key" >> "$temporary_file"
mv "$temporary_file" "$env_file"
