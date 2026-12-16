#!/usr/bin/env bash
# Puts together the cross toolchain Theos uses on Linux (docs/linux-build.md), from swift.org's Swift in ~/swift and the
# cctools of the Theos Linux toolchain. Run once after installing them, then extract-xcode-sdk.py.
#
#   $THEOS/toolchain/linux/iphone/bin   what Theos calls for C and Objective-C: Swift's clang, linking with the cctools
#                                       ld64 (swift.org's ld64.lld refuses to link for iOS);
#                                       Swift's LLVM strip/ar/nm/ranlib/objdump; cctools lipo/libtool/otool/strings...
#   $THEOS/toolchain/swift/bin          Swift's tools; lib/swift beside it is Xcode's resource directory, which
#                                       extract-xcode-sdk.py puts there (Theos passes -resource-dir bin/../lib/swift)
set -euo pipefail
THEOS="${THEOS:-$HOME/theos}"
SWIFT="${SWIFT:-$HOME/swift}/usr/bin"
T="$THEOS/toolchain/linux"
[ -x "$SWIFT/swiftc" ] || { echo "no Swift in ${SWIFT%/usr/bin}" >&2; exit 1; }
[ -d "$T/cctools" ] || mv "$T/iphone" "$T/cctools"
B="$T/iphone/bin" C="$T/cctools/bin"
mkdir -p "$B"
for name in clang clang++; do
  cat > "$B/$name" <<EOF
#!/bin/sh
for a in "\$@"; do case "\$a" in -c|-E|-S|-M|-MM|-fsyntax-only) exec $SWIFT/$name "\$@";; esac; done
exec $SWIFT/$name -fuse-ld=$C/ld "\$@"
EOF
  chmod +x "$B/$name"
done
ln -sf "$SWIFT/llvm-objcopy" "$B/strip"
for t in ar ranlib nm objdump; do ln -sf "$SWIFT/llvm-$t" "$B/$t"; done
for t in lipo libtool codesign_allocate install_name_tool otool strings vtool; do ln -sf "$C/$t" "$B/$t"; done
ln -sf "$(command -v ldid)" "$B/ldid"

S="$THEOS/toolchain/swift"
[ -L "$S" ] && rm "$S"
mkdir -p "$S/bin" "$S/lib"
for tool in "$SWIFT"/*; do ln -sf "$tool" "$S/bin/$(basename "$tool")"; done
echo "==> $B"
echo "==> $S/bin"
