#!/usr/bin/env bash
set -euo pipefail

mise exec node@24.22.1 -- npm run ci:all
