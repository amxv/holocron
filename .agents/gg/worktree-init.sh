#!/usr/bin/env bash
set -euo pipefail

mise exec node@26.15.0 -- npm run ci:all
