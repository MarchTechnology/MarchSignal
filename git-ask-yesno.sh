#!/bin/sh
# Git for Windows passes the question as one argument. Keep it literal.
MSYS2_ARG_CONV_EXCL='*'
export MSYS2_ARG_CONV_EXCL
exec "$MARCHSIGNAL_PWSH" -NoLogo -NoProfile -File "$MARCHSIGNAL_GIT_SCRIPT" "$@"
