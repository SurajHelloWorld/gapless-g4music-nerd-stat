#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
top=$(rpm --eval '%{_topdir}')
mkdir -p "$top/SOURCES"
git archive --format=tar.gz --prefix=gapless-enhanced-4.6.2/ HEAD > "$top/SOURCES/gapless-enhanced-4.6.2.tar.gz"
rpmbuild -ba ./gapless-enhanced.spec
