#!/usr/bin/env bash
set -euo pipefail

key_dir="${1:?A directory for Python runtime key files is required}"
umask 077
mkdir -p "$key_dir"
signing_file="$key_dir/python-runtime-signing.env"
verification_file="$key_dir/python-runtime-verification.env"

if [[ ! -s "$signing_file" ]]; then
  signing_key="$(openssl genpkey -algorithm ED25519 | openssl pkcs8 -topk8 -nocrypt -outform DER | openssl base64 -A)"
  temporary_file="$(mktemp "$signing_file.XXXXXX")"
  printf 'UI_BAKERY_PYTHON_RUNTIME_SIGNING_KEY=%s\n' "$signing_key" > "$temporary_file"
  mv "$temporary_file" "$signing_file"
else
  IFS='=' read -r key_name signing_key < "$signing_file"
  [[ "$key_name" == UI_BAKERY_PYTHON_RUNTIME_SIGNING_KEY && -n "$signing_key" ]]
fi

verification_key="$(printf '%s' "$signing_key" | openssl base64 -A -d |
  openssl pkey -inform DER -pubout -outform DER | openssl base64 -A)"
temporary_file="$(mktemp "$verification_file.XXXXXX")"
printf 'UI_BAKERY_PYTHON_RUNTIME_VERIFICATION_KEY=%s\n' "$verification_key" > "$temporary_file"
mv "$temporary_file" "$verification_file"
