#!/usr/bin/env bash
set -euo pipefail

_current_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" &>/dev/null && pwd)"
_root_dir="$(cd "$_current_dir/.." && pwd)"
_build_dir="$_root_dir/build"
_release_dir="$_build_dir/release"
_app_dir="$_release_dir/Helium.AppDir"

_app_name="helium"
_version=$(python3 "$_root_dir/helium-chromium/utils/helium_version.py" \
                   --tree "$_root_dir/helium-chromium" \
                   --platform-tree "$_root_dir" \
                   --print)

_arch=$(cat "$_build_dir/src/out/Default/args.gn" \
                | grep ^target_cpu \
                | tail -1 \
                | sed 's/.*=//' \
                | cut -d'"' -f2)

if [ "$_arch" = "x64" ]; then
    _arch="x86_64"
fi

_release_name="$_app_name-$_version-$_arch"
_update_info="gh-releases-zsync|imputnet|helium-linux|latest|$_app_name-*-$_arch.AppImage.zsync"
_tarball_name="${_release_name}_linux"
_tarball_dir="$_release_dir/$_tarball_name"

_files="$(cat "$_root_dir/package/runtime-files.txt")"

echo "copying release files and creating $_tarball_name.tar.xz"

rm -rf "$_tarball_dir"
mkdir -p "$_tarball_dir"

for file in $_files; do
    cp -r "$_build_dir/src/out/Default/$file" "$_tarball_dir" &
done

mkdir -p "$_tarball_dir/locales"
cp "$_build_dir/src/out/Default/locales/"*.pak "$_tarball_dir/locales/"

cp "$_root_dir/package/helium.desktop" "$_tarball_dir"
cp "$_root_dir/package/apparmor.cfg" "$_tarball_dir"
cp "$_root_dir/package/helium-wrapper.sh" "$_tarball_dir/helium-wrapper"

wait
(cd "$_tarball_dir" && ln -sf helium chrome)

_syms_zip="$_release_dir/${_release_name}_symbols.zip"
rm -f "$_syms_zip"
find "$_tarball_dir" -type f -exec file {} + \
    | awk -F: '/ELF/ {print $1}' \
    | sed "s|^$_tarball_dir/||" \
    | (cd "$_build_dir/src/out/Default" && zip -q "$_syms_zip" -@)

if command -v eu-strip >/dev/null 2>&1; then
    _strip_cmd=eu-strip
else
    _strip_cmd="strip --strip-unneeded"
fi

find "$_tarball_dir" -type f -exec file {} + \
    | awk -F: '/ELF/ {print $1}' \
    | xargs $_strip_cmd

_size="$(du -sk "$_tarball_dir" | cut -f1)"

pushd "$_release_dir"

TAR_PATH="$_release_dir/$_tarball_name.tar.xz"
tar vcf - "$_tarball_name" \
    | pv -s"${_size}k" \
    | xz -e9 > "$TAR_PATH" &

# create AppImage
rm -rf "$_app_dir"
mkdir -p "$_app_dir/opt/helium/" "$_app_dir/usr/share/icons/hicolor/256x256/apps/"
cp -r "$_tarball_dir"/* "$_app_dir/opt/helium/"
cp "$_root_dir/package/helium.desktop" "$_app_dir"

cp "$_root_dir/package/helium-wrapper-appimage.sh" "$_app_dir/AppRun"

for out in "$_app_dir/helium.png" "${_app_dir}/usr/share/icons/hicolor/256x256/apps/helium.png"; do
    cp "${_app_dir}/opt/helium/product_logo_256.png" "$out"
done

export APPIMAGETOOL_APP_NAME="Helium"
export VERSION="$_version"

_uruntime_arch="$_arch"
if [ "$_uruntime_arch" = "arm64" ]; then
    _uruntime_arch="aarch64"
fi

_uruntime_version="v0.8.5"
_uruntime_file="$_build_dir/uruntime-appimage-squashfs-lite-${_uruntime_version}-${_uruntime_arch}"
case "$_uruntime_arch" in
    x86_64) _uruntime_sha256="95fcae18298788ee08e8fc29c4e33ac85dcd2b01fb631dda33d60b8ab8e5b4a5" ;;
    aarch64) _uruntime_sha256="48dbb5d7ff4bdfdbfbfaf675e6ab21fa6646df693915c066a7443576967045e1" ;;
    *) echo "unsupported architecture: $_arch" >&2; exit 1 ;;
esac
if [ ! -f "$_uruntime_file" ]; then
    _uruntime_tmp="$_uruntime_file.tmp"
    curl -fsSL -o "$_uruntime_tmp" \
        "https://github.com/VHSgunzo/uruntime/releases/download/${_uruntime_version}/uruntime-appimage-squashfs-lite-${_uruntime_arch}"
    echo "$_uruntime_sha256  $_uruntime_tmp" | sha256sum -c -
    sed -i 's|URUNTIME_MOUNT=[0-9]|URUNTIME_MOUNT=0|' "$_uruntime_tmp"
    chmod +x "$_uruntime_tmp"
    mv -f "$_uruntime_tmp" "$_uruntime_file"
fi

# check whether CI GPG secrets are available
if [[ -n "${GPG_PRIVATE_KEY:-}" && -n "${GPG_PASSPHRASE:-}" ]]; then
    echo "$GPG_PRIVATE_KEY" | gpg --batch --import --passphrase "$GPG_PASSPHRASE"
    export APPIMAGETOOL_SIGN_PASSPHRASE="$GPG_PASSPHRASE"
fi

appimagetool \
    -u "$_update_info" \
    --runtime-file "$_uruntime_file" \
    "$_app_dir" \
    "$_release_name.AppImage" "$@" &
popd
wait

if [ "${MAKE_DEB:-0}" = 1 ]; then
    "$_root_dir/package/mkdeb.sh" "$TAR_PATH"
fi

if [ -n "${SIGN_TARBALL:-}" ]; then
    gpg --batch --pinentry-mode loopback \
        --detach-sign --passphrase "$GPG_PASSPHRASE" \
        --output "$TAR_PATH.asc" "$TAR_PATH"
fi

rm -rf "$_tarball_dir" "$_app_dir"
