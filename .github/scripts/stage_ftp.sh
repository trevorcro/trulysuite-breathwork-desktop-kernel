#!/bin/bash
# Puts a desktop run's sealed output on trulysuite.com's FTP, in
# /trulysuite.com/staging/<short>/<platform>/ (outside public/: never served),
# for desktop_github_build.ps1 -Collect to fetch (deploy.ps1 -StagingGet) and
# clear (2026-12-18, the user: GitHub's own downloads were too slow).
# Copied into each desktop kernel repo as .github/scripts/stage_ftp.sh.
#   bash .github/scripts/stage_ftp.sh <folder> <short> <platform> <run id>
# Each file goes up as run-<run id>-<name>, first as .part and renamed once
# whole, so a half-sent file is never fetched. FTPS (--ssl-reqd) as
# deploy.ps1. The login: the repo secrets TS_FTP_USER / TS_FTP_PASSWORD, in a
# short-lived curl config file, never on a command line or in the log. No
# secrets: nothing is done (the artifact is the way down).
set -euo pipefail
D="$1"; SHORT="$2"; PLAT="$3"; RUN="$4"
if [ -z "${TS_FTP_USER:-}" ] || [ -z "${TS_FTP_PASSWORD:-}" ]; then
  echo "No TS_FTP_USER / TS_FTP_PASSWORD secrets: staging skipped (the artifact is the way down)."
  exit 0
fi
HOST="${TS_FTP_HOST:-p1420.use1.mysecurecloudhost.com}"
CFG="${RUNNER_TEMP:-/tmp}/stage-ftp-$RUN.cfg"
# curl config quoting: backslash and double quote escaped.
esc() { local s="${1//\\/\\\\}"; printf '%s' "${s//\"/\\\"}"; }
umask 077
printf 'user = "%s:%s"\n' "$(esc "$TS_FTP_USER")" "$(esc "$TS_FTP_PASSWORD")" > "$CFG"
trap 'rm -f "$CFG"' EXIT
BASE="ftp://$HOST/trulysuite.com/staging/$SHORT/$PLAT"
for f in "$D"/*; do
  [ -f "$f" ] || continue
  N="run-$RUN-$(basename "$f")"
  MB=$(( $(stat -c %s "$f") / 1048576 ))
  OK=0
  for TRY in 1 2 3 4 5; do
    START=$(date +%s)
    if curl --ssl-reqd --config "$CFG" --fail --silent --show-error --ftp-create-dirs \
        --keepalive-time 30 --connect-timeout 60 --retry 2 \
        -T "$f" "$BASE/$N.part" -Q "-RNFR $N.part" -Q "-RNTO $N"; then
      echo "Staged $N ($MB MB in $(( $(date +%s) - START )) s)"
      OK=1; break
    fi
    echo "Try $TRY of $N failed"
    curl --ssl-reqd --config "$CFG" --silent --list-only -Q "*DELE $N.part" "$BASE/" > /dev/null 2>&1 || true
    sleep $(( TRY * 10 ))
  done
  [ "$OK" = 1 ] || { echo "Could not stage $N"; exit 1; }
done
