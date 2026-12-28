#!/bin/bash
#
# fetch-map-sources.sh - download OpenStreetMap by continent and keep only what the World regions need: rivers, lakes and
# major roads. Only the build machine does this; the app never fetches any of it.
#
# The files come from Geofabrik (ODbL), 87 GB in all: download one, check it against map-sources.md5, filter it, delete
# the download. Europe alone is 36 GB. While a file is filtered, or waits for the Mac's one-heavy-job lock, the next one
# downloads, if the disk has room for both; it stops rather than leave under KEEP_FREE_GB free. Run it again after any
# stop: a half download carries on, a finished continent is skipped. All eight files are one day's data, so a way or a
# lake that two of them hold is the same in both.
#
# To move to newer data, change the date and the sums in map-sources.md5 together (Geofabrik keeps a dated file for some
# days, and shows its sum at <file>.md5) and use a new, empty destination.
#
# Usage: Scripts/map-store/fetch-map-sources.sh [destination]
#        destination defaults to "$HOME/Library/Caches/Fernlet/map-build/sources"

set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DEST="${1:-$HOME/Library/Caches/Fernlet/map-build/sources}"
KEEP_FREE_GB="${KEEP_FREE_GB:-16}"
SITE="https://download.geofabrik.de"
LOCK="$HOME/Library/Caches/heavy-job.lock"
KEEP=(w/highway=motorway,trunk,primary wr/waterway=river,riverbank wr/natural=water wr/landuse=reservoir)

mkdir -p "$DEST"
free_bytes() { echo $(($(df -k "$DEST" | awk 'NR==2{print $4}') * 1024)); }
size_of() { stat -f %z "$1" 2>/dev/null || echo 0; }

# Filters one checked download, then deletes it.
filter() {
  local raw="$1" kept="$2"
  # Version numbers are left out: one day's data has one version of each object.
  lockf -k "$LOCK" nice osmium tags-filter "$raw" "${KEEP[@]}" -f pbf,add_metadata=false -O -o "$kept.partial" --no-progress
  osmium fileinfo -F pbf "$kept.partial" > /dev/null
  mv "$kept.partial" "$kept"
  rm "$raw"
  echo "$(basename "$kept"): $(($(size_of "$kept") / 1000000)) MB, $(($(free_bytes) / 1000000000)) GB free, $(date '+%H:%M')"
}

# Downloads one file, going on from where a stopped download ended, and checks it.
fetch() {
  local sum="$1" name="$2" raw="$3" want="$4" tries=0
  while [ "$(size_of "$raw")" -lt "$want" ]; do
    tries=$((tries + 1))
    [ "$tries" -gt 60 ] && { echo "$name: the download keeps stopping" >&2; exit 1; }
    curl -fsSL -C - --speed-limit 50000 --speed-time 60 -o "$raw" "$SITE/$name" || sleep 20
  done
  if [ "$(md5 -q "$raw")" != "$sum" ]; then
    echo "$name: wrong checksum; look at it, then delete $raw to start it again" >&2
    exit 1
  fi
  echo "$name: downloaded and checked, $(date '+%H:%M')"
}

filtering=""
finish_filter() {
  [ -z "$filtering" ] && return 0
  wait "$filtering" || { echo "a filter failed" >&2; exit 1; }
  filtering=""
}
trap '[ -n "$filtering" ] && wait "$filtering"' EXIT

while read -r sum name; do
  kept="$DEST/${name%.osm.pbf}.kept.osm.pbf"
  raw="$DEST/$name"
  [ -f "$kept" ] && { echo "$name: already filtered"; continue; }

  want="$(curl -fsIL --retry 5 "$SITE/$name" | tr -d '\r' | awk 'tolower($1)=="content-length:"{n=$2} END{print n}')"
  # A tenth on top for the filtered copy.
  need=$((want - $(size_of "$raw") + want / 10 + KEEP_FREE_GB * 1000000000))
  [ "$(free_bytes)" -lt "$need" ] && finish_filter
  if [ "$(free_bytes)" -lt "$need" ]; then
    echo "$name: needs $((need / 1000000000)) GB free, there is $(($(free_bytes) / 1000000000)) GB" >&2
    exit 1
  fi
  fetch "$sum" "$name" "$raw" "$want"
  finish_filter
  filter "$raw" "$kept" &
  filtering=$!
done < "$HERE/map-sources.md5"
finish_filter
echo "all continents filtered"
