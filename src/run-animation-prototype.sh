#!/usr/bin/env bash
# Throwaway presentation prototype. Does not source .env or start live games.
set -euo pipefail
cd "$(dirname "$0")"
# dartchess uses 64-bit bitboards, so this app requires Wasm on web.
exec flutter run -d chrome --wasm --target lib/main_animation_prototype.dart --web-port "${PORT:-8091}" "$@"
