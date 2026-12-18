#!/usr/bin/env bash
# 在 GitHub Actions (ubuntu x86_64) 上构建思源笔记 LoongArch64 旧世界 ABI1.0 包
# 用法：scripts/build-siyuan-loongarch64.sh <版本号，如 3.9.0>
set -euo pipefail

VERSION="${1:?用法：$0 <版本号>}"
VERSION="${VERSION#v}"
TAG="v${VERSION}"
WORK="${RUNNER_TEMP:-/tmp}/siyuan-build"
OUT="$(pwd)/dist"
GO_VERSION="${GO_VERSION:-go1.27.1}"
ELECTRON_VERSION="${ELECTRON_VERSION:-v31.7.7}"

log() { printf '\n[%s] %s\n' "$(date '+%H:%M:%S')" "$*"; }

mkdir -p "$WORK" "$OUT"
cd "$WORK"

# ---------- 1. 旧世界 Go（在 x86_64 runner 上运行，交叉编译 GOARCH=loong64） ----------
if [ ! -x "$WORK/go/bin/go" ]; then
    log "下载旧世界 Go $GO_VERSION (amd64 宿主版)"
    curl -fsSL --retry 5 -o go.tar.gz \
        "https://github.com/loong64-abi1-0/golang/releases/download/${GO_VERSION}/${GO_VERSION}.linux-amd64.tar.gz"
    rm -rf "$WORK/go" && mkdir -p "$WORK/go"
    tar -xzf go.tar.gz -C "$WORK/go" --strip-components=1
fi
export PATH="$WORK/go/bin:$PATH"
export GOTOOLCHAIN=local
go version

# ---------- 2. 旧世界 GCC 交叉工具链 ----------
if [ ! -x "$WORK/gcc/bin/loongarch64-linux-gnu-gcc" ]; then
    log "下载旧世界 GCC 8 交叉工具链"
    curl -fsSL --retry 5 -o gcc.tar.xz \
        "https://github.com/loong64/loong64-abi1.0-toolchains/releases/download/20250722/loongson-gnu-toolchain-8.3-x86_64-loongarch64-linux-gnu-rc1.6.tar.xz"
    rm -rf "$WORK/gcc" && mkdir -p "$WORK/gcc"
    tar -xJf gcc.tar.xz -C "$WORK/gcc" --strip-components=1
fi

# ---------- 3. 上游源码 ----------
if [ ! -d "$WORK/siyuan-${VERSION}/kernel" ]; then
    log "下载并解压思源源码 $TAG"
    curl -fsSL --retry 5 -o "src-${VERSION}.tar.gz" \
        "https://codeload.github.com/siyuan-note/siyuan/tar.gz/refs/tags/${TAG}"
    tar -xzf "src-${VERSION}.tar.gz" -C "$WORK"
fi

# ---------- 4. 编译内核 ----------
KERNEL_DIR="$WORK/siyuan-${VERSION}/kernel"
cd "$KERNEL_DIR"
export GOPROXY="https://goproxy.cn,direct"
export CGO_ENABLED=1
export GOOS=linux
export GOARCH=loong64
export CC="$WORK/gcc/bin/loongarch64-linux-gnu-gcc"
export CXX="$WORK/gcc/bin/loongarch64-linux-gnu-g++"

# go-ole v1.3.0 缺少 loong64 的 VARIANT 定义，复制模块并补上
if ! grep -q '^replace github.com/go-ole/go-ole =>' go.mod; then
    log "为 go-ole 补充 loong64 架构定义"
    go mod download github.com/go-ole/go-ole
    OLE_VER="$(go list -m -f '{{.Version}}' github.com/go-ole/go-ole)"
    OLE_SRC="$(go list -m -f '{{.Dir}}' github.com/go-ole/go-ole)"
    OLE_LOCAL="$WORK/patches/go-ole-$OLE_VER"
    rm -rf "$OLE_LOCAL"
    mkdir -p "$WORK/patches"
    cp -a "$OLE_SRC" "$OLE_LOCAL"
    chmod -R u+w "$OLE_LOCAL"
    cat > "$OLE_LOCAL/variant_loong64.go" <<'EOF'
//go:build loong64
// +build loong64

package ole

type VARIANT struct {
	VT         VT
	wReserved1 uint16
	wReserved2 uint16
	wReserved3 uint16
	Val        int64
	_          [8]byte
}
EOF
    printf '\nreplace github.com/go-ole/go-ole => %s\n' "$OLE_LOCAL" >> go.mod
fi

log "编译内核"
go build -tags "fts5 sqlcipher" \
    -ldflags "-s -w -X github.com/siyuan-note/siyuan/kernel/util.Mode=prod" \
    -o "$WORK/SiYuan-Kernel" .
# 内核是 loongarch64 二进制，在 x86_64 runner 上不能直接执行，本机运行时才自检
if [ "$(uname -m)" = "loongarch64" ]; then
    "$WORK/SiYuan-Kernel" --version | head -1
else
    file "$WORK/SiYuan-Kernel" | cut -c1-160
fi

# ---------- 5. 官方 x86_64 AppImage 取前端/应用资源 ----------
cd "$WORK"
if [ ! -d "$WORK/x86/squashfs-root/resources/app" ]; then
    log "下载并解包官方 AppImage"
    curl -fsSL --retry 5 -o app.AppImage \
        "https://github.com/siyuan-note/siyuan/releases/download/${TAG}/siyuan-${VERSION}-linux.AppImage"
    chmod +x app.AppImage
    rm -rf "$WORK/x86" && mkdir -p "$WORK/x86"
    (cd "$WORK/x86" && "$WORK/app.AppImage" --appimage-extract >/dev/null)
fi

# ---------- 6. 旧世界 Electron 31.7.7 ----------
cd "$WORK"
if [ ! -d "$WORK/electron" ]; then
    log "下载旧世界 Electron $ELECTRON_VERSION"
    curl -fsSL --retry 5 -o electron.zip \
        "https://github.com/loong64-abi1-0/electron/releases/download/${ELECTRON_VERSION}/electron-${ELECTRON_VERSION}-linux-loong64.zip"
    rm -rf "$WORK/electron" && mkdir -p "$WORK/electron"
    unzip -q electron.zip -d "$WORK/electron"
    if [ -f "$WORK/electron/electron" ] && [ ! -f "$WORK/electron/siyuan" ]; then
        mv "$WORK/electron/electron" "$WORK/electron/siyuan"
    fi
    chmod +x "$WORK/electron/siyuan"
fi

# ---------- 7. 组装 ----------
PKG_NAME="siyuan-${VERSION}-linux-loongarch64"
PKG_DIR="$WORK/out/$PKG_NAME"
log "组装 $PKG_DIR"
rm -rf "$WORK/out" && mkdir -p "$PKG_DIR/resources"
cp -a "$WORK/electron/." "$PKG_DIR/"

# beta/alpha 的官方包里可能缺少 changelogs 等非核心目录，存在才复制，缺失的建空目录
for r in app appearance changelogs guide stage; do
    if [ -d "$WORK/x86/squashfs-root/resources/$r" ]; then
        cp -a "$WORK/x86/squashfs-root/resources/$r" "$PKG_DIR/resources/"
    else
        log "官方包没有 resources/$r，跳过"
        mkdir -p "$PKG_DIR/resources/$r"
    fi
done
mkdir -p "$PKG_DIR/resources/kernel"
cp "$WORK/SiYuan-Kernel" "$PKG_DIR/resources/kernel/SiYuan-Kernel"
chmod +x "$PKG_DIR/resources/kernel/SiYuan-Kernel"

# ---------- 8. 打包 ----------
cd "$WORK/out"
TAR="$PKG_NAME.tar.gz"
tar -czf "$TAR" "$PKG_NAME"
sha256sum "$TAR" > "$TAR.sha256"
cp "$TAR" "$TAR.sha256" "$OUT/"
log "完成"
ls -lh "$OUT/$TAR"
