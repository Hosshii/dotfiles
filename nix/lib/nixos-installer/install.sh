# default.nix がこのスクリプトを Nix アプリに組み込み、対象ホストの設定を環境変数で渡す。

usage() {
  cat <<USAGE
Usage: install-$installationConfiguration [--check] --keys DIRECTORY

Run as root from the official NixOS USB, booted in UEFI mode.
DIRECTORY is the extracted /var/lib/sbctl backup.
The configured disk is $systemDisk. The installation mounts it at /mnt.
--check validates the disk and keys without formatting or installing anything.
USAGE
}

fail() {
  printf '%s\n' "$*" >&2
  exit 1
}

target=/mnt
key_bundle=
check_only=false
while (( $# > 0 )); do
  case $1 in
    --help|-h)
      usage
      exit 0
      ;;
    --keys)
      (( $# >= 2 )) || fail 'Missing directory after --keys.'
      key_bundle=$2
      shift 2
      ;;
    --check)
      check_only=true
      shift
      ;;
    *)
      usage >&2
      fail "Unknown argument: $1"
      ;;
  esac
done

printf '%s\n' '[installer] Checking the live environment, target disk and key backup location' >&2

# 初期化・マウント・UEFI 起動項目の登録には root 権限が必要。
(( EUID == 0 )) || fail 'Run this installer as root.'

# Limine のインストーラーは Linux の efivars を通して UEFI の起動項目を登録する。
# USB をレガシー BIOS モードで起動した場合など、インターフェースのディレクトリがない環境はここで止める。
# この判定はディレクトリの存在確認まで。変数は Limine のインストール時に登録し、
# Secure Boot の状態は手順書に沿って実機で確認する。
[[ -d /sys/firmware/efi/efivars ]] || fail 'Boot the installer in UEFI mode.'

# 接続順が変わっても同じ SSD を指定できるように、SSD の識別子に由来する by-id のリンクを受け付ける。
# リンク先がブロックデバイスであることを確認してから、パーティション単体を TYPE で除外する。
[[ $systemDisk =~ ^/dev/disk/by-id/[[:alnum:]_.:+-]+$ && -L $systemDisk && -b $systemDisk ]] ||
  fail 'Configure a whole disk using a /dev/disk/by-id symlink.'
device=$(realpath -- "$systemDisk")
[[ $(lsblk -dnro TYPE -- "$device") == disk ]] || fail 'The destination must be a whole disk.'

check_disk() {
  local layout type mountpoints partitions uuid label parent_disk

  # 事前確認時に解決したデバイス名と比較し、待機中に by-id のリンク先が変わった場合は止める。
  [[ -b $systemDisk && $(realpath -- "$systemDisk") == "$device" ]] || fail 'The destination changed.'

  # ディスク配下も含めて、マウント済みの領域、使用中のスワップ、LUKS や LVM などの
  # 稼働中のデバイスマッピングがないことを確かめる。
  layout=$(lsblk -nr -o TYPE,MOUNTPOINTS -- "$device")
  while read -r type mountpoints; do
    [[ -z $mountpoints ]] || fail 'The destination has mounted filesystems or active swap.'
    [[ $type == disk || $type == part ]] || fail 'The destination has an active device mapping.'
  done <<< "$layout"

  # Windows の ESP などは PARTUUID で保護する。NixOS は Disko の GPT ラベルでマウントするため、
  # 同じラベルを持つ旧 SSD が接続中なら参照先が曖昧になる前に停止する。
  partitions=$(lsblk --json --list --paths -o PARTUUID,PARTLABEL,PKNAME |
    jq -r '.blockdevices[] | [(.partuuid // "-"), (.partlabel // "-"), (.pkname // "-")] | @tsv')
  while IFS=$'\t' read -r uuid label parent_disk; do
    if [[ " $protectedPartitions " == *" $uuid "* ]]; then
      [[ $parent_disk != "-" && $parent_disk != "$device" ]] ||
        fail 'The destination contains a protected partition.'
    fi
    if [[ " $partitionLabels " == *" $label "* && $parent_disk != "$device" ]]; then
      fail 'A NixOS partition label is already on another disk. Disconnect that disk first.'
    fi
  done <<< "$partitions"
}

check_mount_target() {
  local contents
  [[ ! -L $target ]] || fail "$target must not be a symlink."
  if [[ -e $target ]]; then
    [[ -d $target ]] || fail "$target must be a directory."
    if mountpoint -q "$target"; then
      fail "$target is already mounted."
    fi
    contents=$(find "$target" -mindepth 1 -maxdepth 1 -print -quit)
    [[ -z $contents ]] || fail "$target must be empty."
  fi
}

[[ -n $key_bundle && -d $key_bundle ]] || fail 'Provide the extracted sbctl directory with --keys.'
key_bundle=$(realpath -- "$key_bundle")

check_key_bundle() {
  local unexpected_file key private_key certificate private_public certificate_public

  # 初期化前に sbctl のバックアップを検査する。ディレクトリ内のシンボリックリンクなどを除外し、
  # 後で root がコピーするときにバックアップ外のファイルを参照することを防ぐ。
  unexpected_file=$(find "$key_bundle" ! -type f ! -type d -print -quit)
  [[ -z $unexpected_file ]] ||
    fail 'The key backup must contain only regular files and directories.'

  # GUID は sbctl の所有者 ID。PK、KEK、db は UEFI のプラットフォーム鍵、鍵交換鍵、署名データベース用の鍵。
  # 秘密鍵から得た公開鍵を証明書の公開鍵と比較し、取り違えをディスク初期化前に検出する。
  [[ -s $key_bundle/GUID ]] || fail 'The key backup is missing the sbctl GUID.'
  for key in PK KEK db; do
    private_key="$key_bundle/keys/$key/$key.key"
    certificate="$key_bundle/keys/$key/$key.pem"
    [[ -s $private_key && -s $certificate ]] || fail "The backup is missing the $key key or certificate."
    private_public=$(openssl pkey -in "$private_key" -passin pass: -pubout)
    certificate_public=$(openssl x509 -in "$certificate" -noout -pubkey)
    [[ -n $private_public && $private_public == "$certificate_public" ]] ||
      fail "The $key certificate does not match its private key."
  done
}

# 確認モードはディスクと鍵の検証までで終了し、ビルドやディスクへの変更に進まない。
printf 'Target: %s -> %s\n' "$systemDisk" "$device"
lsblk -o NAME,MODEL,SERIAL,SIZE,TYPE,FSTYPE,PARTLABEL,PARTUUID,MOUNTPOINTS -- "$device"
if "$check_only"; then
  printf '%s\n' '[installer] Checking the target mount point, disk layout and Secure Boot keys' >&2
  check_mount_target
  check_disk
  check_key_bundle
  printf '%s\n' 'Disk and backup checks passed.'
  exit 0
fi

# システムのビルドに成功してから初期化に進む。Disko CLI も消去前にスクリプトをビルドする。
nix_flags=(--extra-experimental-features 'nix-command flakes' --no-update-lock-file --no-link --print-out-paths)
flake="path:$installationFlake"
printf '[installer] Building the NixOS system for %s\n' "$installationConfiguration" >&2
system=$(nix build "${nix_flags[@]}" "$flake#nixosConfigurations.$installationConfiguration.config.system.build.toplevel")

# 固定の /mnt を共有するため、初期化からアンマウントまでインストーラーを一件ずつ実行する。
printf '%s\n' '[installer] Checking the target mount point, disk layout and Secure Boot keys' >&2
umask 077
exec {mount_lock}>/run/nixos-installer.lock
flock -n "$mount_lock" || fail 'Another NixOS installation is in progress.'
check_mount_target
check_key_bundle
# システムのビルド中に接続状況が変わる場合に備え、Disko を呼ぶ前に対象ディスクを再検査する。
check_disk
mkdir -p -- "$target"
trap '
  if mountpoint -q "$target"; then
    printf "%s\n" "[installer] Unmounting the target filesystems" >&2
    umount -R "$target"
  fi
' EXIT

# ここで初めてディスクを初期化する。ルートと ESP の両方がマウントされてから先へ進み、
# ライブ環境の一時領域に鍵やインストール結果を書き込むことを防ぐ。
printf '%s\n' '[installer] Preparing the target disk with Disko (confirmation required)' >&2
DISKO_SKIP_SWAP=1 disko --mode destroy,format,mount --flake "$flake#$installationConfiguration" < /dev/tty
if ! mountpoint -q "$target" || ! mountpoint -q "$target/boot"; then
  fail 'Disko did not mount the root and EFI filesystems.'
fi
# nixos-install は新しい環境の /var/lib/sbctl を使って Limine を署名するため、先に鍵を配置する。
printf '%s\n' '[installer] Restoring the Secure Boot keys' >&2
install -d -m 0700 "$target/var/lib/sbctl"
cp -R --no-preserve=mode,ownership -- "$key_bundle/." "$target/var/lib/sbctl/"
printf '%s\n' '[installer] Installing NixOS' >&2
nixos-install --no-channel-copy --no-root-password --system "$system" --root "$target"

# 新しい環境の sbctl と復元した鍵で署名を確認する。検証結果が出力に含まれるため、
# 終了コードに加えて署名済みの表示も確認する。UEFI が署名を信頼するかは実機起動で確認する。
printf '%s\n' '[installer] Verifying the Limine signature' >&2
target_system=/nix/var/nix/profiles/system/sw/bin
verification=$(nixos-enter --root "$target" -- \
  "$target_system/sbctl" verify /boot/EFI/limine/BOOTX64.EFI)
printf '%s\n' "$verification"
grep -Fq '/boot/EFI/limine/BOOTX64.EFI is signed' <<< "$verification" ||
  fail 'Limine signature verification failed. Review the installation before rebooting.'

# 初回ログイン用のパスワードを、新しい環境のアカウントに対話で設定する。
printf '%s\n' '[installer] Setting the initial login password' >&2
nixos-enter --root "$target" -- "$target_system/passwd" "$installationUser"
printf '%s\n' 'Installation completed. Shut down, remove the USB, then follow the Secure Boot checks.'
