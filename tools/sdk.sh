# source 전용. Command Line Tools는 컴파일러보다 새 SDK를 기본으로 잡을 때가 있다.
# 컴파일러의 Swift major.minor로 만든 SDK 중 가장 새것을 SDKROOT로 고른다. SDKROOT를 주면 그걸 쓴다.
if [[ -z "${SDKROOT:-}" ]]; then
  compiler=$(swiftc --version 2>&1 | sed -nE 's/.*Apple Swift version ([0-9]+\.[0-9]+).*/\1/p' | head -1)
  sdk_dir="$(xcode-select -p)/SDKs"
  [[ -d "$sdk_dir" ]] || sdk_dir="$(xcode-select -p)/Platforms/MacOSX.platform/Developer/SDKs"
  while IFS= read -r sdk; do
    iface=$(ls "$sdk"/usr/lib/swift/Swift.swiftmodule/*.swiftinterface 2>/dev/null | head -1)
    [[ -n "$iface" ]] || continue
    built=$(sed -nE 's/^\/\/ swift-compiler-version: Apple Swift version ([0-9]+\.[0-9]+).*/\1/p' "$iface" | head -1)
    if [[ "$built" == "$compiler" ]]; then export SDKROOT="$sdk"; break; fi
  done < <(find "$sdk_dir" -maxdepth 1 -name 'MacOSX[0-9]*.sdk' -print | sort -V -r)
fi
echo "SDK: ${SDKROOT:-default}"
