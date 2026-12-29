# SPDX-License-Identifier: BSD-2-Clause
# cover/sgdisk.sh -- GPT fdisk 1.0.10 (sgdisk, gdisk, fixparts; C++ with libuuid, popt, ncurses). binCFI's
# tests/apps creates a GPT with fixed GUIDs on a 4 MiB image, prints it and shows a partition. Here:
# multiple partitions with alignment, types, names, attributes, MBR conversion (a disk made by sfdisk), hybrid
# MBRs, backup and restore, replication, sorting, moving the backup header, verification, zapping, gdisk's
# interactive menus driven over stdin, and fixparts.
CV_PROGS=(/usr/sbin/sgdisk /usr/sbin/gdisk /usr/sbin/fixparts)
cv_setup() { truncate -s 64M disk.img; truncate -s 32M mbr.img; printf 'label: dos\nunit: sectors\n\nstart=2048, size=20480, type=83\nstart=22528, size=10240, type=82\nstart=32768, size=20480, type=5\nstart=34816, size=8192, type=83\n' | sfdisk -q mbr.img 2>&1; truncate -s 64M disk2.img; }
GU=(-U 11111111-2222-3333-4444-555555555555)
S() { x sgdisk "$@" 2>&1 | grep -v -E '^Warning: (Partition table header claims|The kernel)'; echo "[rc=${PIPESTATUS[0]}]"; }
sc_create_edit() { S -o "${GU[@]}" disk.img; S -n 1:2048:+8M -u 1:aaaaaaaa-0000-0000-0000-000000000001 -t 1:ef00 -c 1:EFI disk.img; S -n 2:0:+16M -u 2:aaaaaaaa-0000-0000-0000-000000000002 -t 2:8300 -c 2:"root ünïcode" disk.img
  S -a 4096 -n 3:0:+4M -u 3:aaaaaaaa-0000-0000-0000-000000000003 -t 3:8200 -c 3:swap -A 3:set:2 -A 3:set:63 disk.img; S -n 4:0:0 -u 4:aaaaaaaa-0000-0000-0000-000000000004 -t 4:fd00 disk.img
  S -p disk.img; S -i 2 disk.img; S -A 3:show disk.img; S -v disk.img; S -O disk.img; S -E disk.img; S -F disk.img; S -D disk.img; sha256sum disk.img | cut -c1-16; }
sc_backup_convert() { sgdisk -o "${GU[@]}" -n 1:0:+10M -u 1:bbbbbbbb-0000-0000-0000-000000000001 -n 2:0:+10M -u 2:bbbbbbbb-0000-0000-0000-000000000002 disk.img > /dev/null
  S -b bk.gpt disk.img; sha256sum bk.gpt | cut -c1-16; S -d 2 disk.img; S -p disk.img | tail -3; S -l bk.gpt disk.img; S -p disk.img | tail -3; S -R disk2.img disk.img; S -p disk2.img | tail -3
  S -s -e disk.img; S -t 1:0700 -c 1:data -A 1:set:0 disk.img; S -h 1:EE disk.img; S -O disk.img; S -p mbr.img | sed -E 's/(GUID\): ).*/\1(random, shown only)/'; cp mbr.img conv.img; S -g -U 22222222-3333-4444-5555-666666666666 -u 1:cccccccc-0000-0000-0000-000000000001 -u 2:cccccccc-0000-0000-0000-000000000002 -u 3:cccccccc-0000-0000-0000-000000000003 conv.img
  S -p conv.img | tail -4; S -m 1:2 conv.img; S -O conv.img; S -z disk2.img; S -p disk2.img | sed -E 's/(GUID\): ).*/\1(random, shown only)/'; S -L | head -5; S -P -n 1:0:+1M disk.img | tail -2; S -V | head -1; }
sc_gdisk_interactive() { printf 'o\ny\nx\ng\n33333333-4444-5555-6666-777777777777\nm\nn\n1\n2048\n+4M\n8300\nn\n2\n\n+4M\nef00\nc\n1\nmydata\nx\nc\n1\ndddddddd-0000-0000-0000-000000000001\nc\n2\ndddddddd-0000-0000-0000-000000000002\nm\np\nv\ni\n2\nw\ny\n' | x gdisk disk.img 2>&1 | grep -v -E 'GUID:|^Partition unique' | tail -40; echo "[rc=$?]"
  printf 'p\nq\n' | x gdisk -l disk.img 2>&1 | tail -6; printf 'r\nh\n1\nn\n\ny\nn\nw\ny\n' | x gdisk disk.img 2>&1 | tail -5; cp mbr.img fx.img; printf 'p\nw\ny\n' | x fixparts fx.img 2>&1 | tail -8; x sgdisk -p disk.img 2>&1 | tail -3; }
